import Foundation
import SwiftUI
import UIKit
import LinceCore

enum KeyboardPanelMode: Equatable {
    case letters
    case numbersSymbols
    case emoji
}

enum ShiftState: Equatable {
    case off
    case shifted
    case capsLock
}

@MainActor
final class KeyboardViewModel: ObservableObject {
    let store: AppGroupStore
    let settings: LinceSettingsStore

    private var backend: DirectRimeBackend?
    private var session: LinceInputSession?
    private var loadedDeployRevision: String?
    private var lastWasProtectedEditor: Bool = false
    private weak var controller: UIInputViewController?
    private var lastShiftTapTime: Date = .distantPast
    private var inputPipelineSeq: UInt64 = 0
    private var hasActiveMarkedText: Bool = false
    private var suppressHostTextDidChangeCount: Int = 0
    private var correctionTask: Task<Void, Never>?
    private var expandedLoadTask: Task<Void, Never>?
    private var expandedLoadToken: UInt64 = 0
    private var expandedRawOffset: Int = 0
    private var expandedHasMore: Bool = false
    private var expandedIsLoading: Bool = false

    // Crisp, zero-latency Taptic Engine generators
    private let keyHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private let trackpadHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let selectionHaptic = UISelectionFeedbackGenerator()

    @Published var isDeployed: Bool = false
    @Published var presentation: RimePresentation = .empty
    @Published var panelMode: KeyboardPanelMode = .letters
    @Published var shiftState: ShiftState = .off
    @Published var isAsciiMode: Bool = false
    @Published var isTraditionalChinese: Bool = false
    @Published var returnKeyTitle: String = "换行"
    @Published var isSendReturnKey: Bool = false
    @Published var isExpandedCandidates: Bool = false
    @Published var expandedCandidates: [ExpandedCandidateItem] = []
    @Published var isTrackpadMode: Bool = false
    @Published var activeSchemaId: String
    @Published var themeId: LinceThemeId
    @Published var showDoublePinyinHints: Bool
    @Published var swipeTypingEnabled: Bool
    @Published var needsGlobeKey: Bool = true
    @Published var hasFullAccess: Bool = false

    var isUsingAppGroupContainer: Bool { store.isUsingAppGroupContainer }

    init(store: AppGroupStore = AppGroupStore()) {
        self.store = store
        let settings = LinceSettingsStore(defaults: store.sharedDefaults)
        self.settings = settings
        self.activeSchemaId = settings.activeSchemaId
        self.themeId = settings.themeId
        self.showDoublePinyinHints = settings.doublePinyinKeyHints
        self.swipeTypingEnabled = settings.swipeTypingEnabled
        self.isTraditionalChinese = settings.traditionalChinese
    }

    func attach(to controller: UIInputViewController) {
        self.controller = controller
        self.needsGlobeKey = controller.needsInputModeSwitchKey
        self.hasFullAccess = controller.hasFullAccess
        prepareHaptics()
        refreshPreferences()
        startEngineIfDeployed()
    }

    func refreshPreferences() {
        activeSchemaId = settings.activeSchemaId
        themeId = settings.themeId
        showDoublePinyinHints = settings.doublePinyinKeyHints
        swipeTypingEnabled = settings.swipeTypingEnabled
        isTraditionalChinese = settings.traditionalChinese
        isDeployed = store.isDeployed
        updateReturnKeyTitle()
    }

    func startEngineIfDeployed() {
        isDeployed = store.isDeployed
        guard isDeployed else {
            stopAndResetBackend()
            return
        }

        let currentRev = store.currentDeployRevision
        if backend != nil && currentRev != loadedDeployRevision {
            stopAndResetBackend()
        }

        if backend == nil {
            let b = DirectRimeBackend(store: store)
            do {
                try b.start(fullCheck: false, minLogLevel: 2)
                self.backend = b
                self.session = LinceInputSession(backend: b, settings: settings)
                self.loadedDeployRevision = currentRev
            } catch {
                stopAndResetBackend()
                return
            }
        }
        beginInputSession()
    }

    private func stopAndResetBackend() {
        cancelAsyncTasks()
        session?.end()
        backend?.stop()
        session = nil
        backend = nil
        loadedDeployRevision = nil
        isExpandedCandidates = false
        expandedCandidates.removeAll(keepingCapacity: false)
        presentation = .empty
    }

    func beginInputSession() {
        updateReturnKeyTitle()
        guard let session else { return }
        let proxy = controller?.textDocumentProxy
        let isSecure = proxy?.isSecureTextEntry == true
        lastWasProtectedEditor = isSecure
        let before = isSecure ? nil : proxy?.documentContextBeforeInput
        let pres = session.begin(
            program: "ios-keyboard",
            isProtectedEditor: isSecure,
            documentBeforeCursor: before
        )
        applyPresentation(pres, allowCommit: false)
    }

    func handleTextDidChange() {
        updateReturnKeyTitle()
        if suppressHostTextDidChangeCount > 0 {
            suppressHostTextDidChangeCount -= 1
            return
        }
        guard let session else { return }
        let proxy = controller?.textDocumentProxy
        let isSecure = proxy?.isSecureTextEntry == true
        let privacyChanged = (isSecure != lastWasProtectedEditor)
        lastWasProtectedEditor = isSecure
        let before = isSecure ? nil : proxy?.documentContextBeforeInput
        let seq = inputPipelineSeq
        session.backend.enqueueAsync { [weak self] in
            let pres = session.updateHostContext(documentBeforeCursor: before, isProtectedEditor: isSecure)
            DispatchQueue.main.async {
                guard let self, self.inputPipelineSeq == seq else { return }
                if privacyChanged || pres != self.presentation {
                    self.applyPresentation(pres, allowCommit: false)
                }
            }
        }
    }

    func handleMemoryWarning() {
        invalidateExpandedLoads()
        isExpandedCandidates = false
        expandedCandidates.removeAll(keepingCapacity: false)
    }

    func teardown() {
        cancelAsyncTasks()
        clearMarkedTextIfNeeded()
        isTrackpadMode = false
        session?.end()
    }

    // MARK: - Key Handling (Non-blocking FIFO pipeline + 110ms burst-debounced correction)

    func tapLetter(_ lower: String) {
        triggerKeyFeedback()
        cancelAsyncTasks()

        let charStr = (shiftState == .off) ? lower : lower.uppercased()
        if shiftState == .shifted { shiftState = .off }

        if isAsciiMode || !isDeployed {
            controller?.textDocumentProxy.insertText(charStr)
            return
        }

        guard let session, let scalar = charStr.unicodeScalars.first else { return }
        let sym = Int32(scalar.value)
        let mask: Int32 = (charStr != lower) ? (1 << 0) : 0
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq

        // Dispatch onto `rime-main` FIFO queue without blocking @MainActor
        session.backend.enqueueAsync { [weak self] in
            let pres = session.processKey(sym: sym, mask: mask, runCorrection: false)
            DispatchQueue.main.async {
                guard let self else { return }
                if !pres.snapshot.commit.isEmpty {
                    self.commitTextToHost(pres.snapshot.commit)
                }
                // Coalesce stale intermediate UI updates during rapid typing bursts
                guard self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
                self.scheduleDeferredCorrectionIfNeeded(session: session, pres: pres, expectedSeq: seq)
            }
        }
    }

    private func scheduleDeferredCorrectionIfNeeded(session: LinceInputSession, pres: RimePresentation, expectedSeq: UInt64) {
        guard settings.autocorrectionEnabled,
              !lastWasProtectedEditor,
              !pres.snapshot.ascii,
              pres.snapshot.isComposing,
              pres.snapshot.commit.isEmpty,
              pres.snapshot.page == 0 else { return }
        let gen = pres.snapshot.generation
        let rev = pres.snapshot.revision
        correctionTask = Task.detached(priority: .userInitiated) { [weak self] in
            try? await Task.sleep(nanoseconds: 110_000_000) // 110ms burst debounce: never contends with fast typing
            guard !Task.isCancelled else { return }
            guard let corrected = session.runDeferredCorrection(expectedGeneration: gen, expectedRevision: rev) else {
                return
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      self.inputPipelineSeq == expectedSeq,
                      self.presentation.snapshot.generation == gen,
                      self.presentation.snapshot.revision == rev else { return }
                self.applyPresentation(corrected, allowCommit: false)
            }
        }
    }

    func handleSwipe(points: [CGPoint], keyCenters: [String: CGPoint], keyWidth: CGFloat) {
        guard swipeTypingEnabled, !isAsciiMode, isDeployed, let session else { return }
        cancelAsyncTasks()
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq
        if settings.hapticFeedbackEnabled && hasFullAccess {
            selectionHaptic.selectionChanged()
        }
        session.backend.enqueueAsync { [weak self] in
            guard let pres = session.decodeAndApplySwipe(
                points: points,
                keyCenters: keyCenters,
                keyWidth: keyWidth,
                undoLeadingTap: true
            ) else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                if !pres.snapshot.commit.isEmpty {
                    self.commitTextToHost(pres.snapshot.commit)
                }
                guard self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
            }
        }
    }

    func tapSymbol(_ text: String) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            controller?.textDocumentProxy.insertText(text)
            return
        }
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq
        session.backend.enqueueAsync { [weak self] in
            let current = session.currentPresentation
            var updated: RimePresentation?
            if current.snapshot.isComposing {
                updated = session.commitComposition()
            } else if current.isPredicting {
                updated = session.clearComposition()
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let updated {
                    if !updated.snapshot.commit.isEmpty {
                        self.commitTextToHost(updated.snapshot.commit)
                    }
                    if self.inputPipelineSeq == seq {
                        self.applyPresentation(updated, allowCommit: false)
                    }
                }
                self.commitTextToHost(text)
            }
        }
    }

    func tapBackspace() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            controller?.textDocumentProxy.deleteBackward()
            return
        }
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq
        session.backend.enqueueAsync { [weak self] in
            let current = session.currentPresentation
            if current.isPredicting {
                let cleared = session.clearComposition()
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.inputPipelineSeq == seq {
                        self.applyPresentation(cleared, allowCommit: false)
                    }
                    self.controller?.textDocumentProxy.deleteBackward()
                }
                return
            }
            if current.snapshot.isComposing {
                let pres = session.processKey(sym: 0xff08, runCorrection: false)
                DispatchQueue.main.async {
                    guard let self else { return }
                    if !pres.snapshot.commit.isEmpty {
                        self.commitTextToHost(pres.snapshot.commit)
                    }
                    guard self.inputPipelineSeq == seq else { return }
                    self.applyPresentation(pres, allowCommit: false)
                    if self.isExpandedCandidates {
                        if pres.snapshot.isComposing {
                            self.loadInitialExpandedCandidates()
                        } else {
                            self.isExpandedCandidates = false
                            self.expandedCandidates.removeAll(keepingCapacity: false)
                        }
                    }
                }
                return
            }
            DispatchQueue.main.async {
                self?.controller?.textDocumentProxy.deleteBackward()
            }
        }
    }

    func tapSpace() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session, !isAsciiMode else {
            controller?.textDocumentProxy.insertText(" ")
            return
        }
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq
        session.backend.enqueueAsync { [weak self] in
            let current = session.currentPresentation
            if current.snapshot.isComposing && !current.candidates.isEmpty {
                let pres = session.selectCandidate(displayedIndex: 0)
                DispatchQueue.main.async {
                    guard let self else { return }
                    if !pres.snapshot.commit.isEmpty {
                        self.commitTextToHost(pres.snapshot.commit)
                    }
                    guard self.inputPipelineSeq == seq else { return }
                    self.applyPresentation(pres, allowCommit: false)
                    if !pres.snapshot.isComposing {
                        self.isExpandedCandidates = false
                        self.expandedCandidates.removeAll(keepingCapacity: false)
                    } else if self.isExpandedCandidates {
                        self.loadInitialExpandedCandidates()
                    }
                }
                return
            }
            var cleared: RimePresentation?
            if current.isPredicting {
                cleared = session.clearComposition()
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let cleared, self.inputPipelineSeq == seq {
                    self.applyPresentation(cleared, allowCommit: false)
                }
                self.commitTextToHost(" ")
            }
        }
    }

    func tapReturn() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            commitTextToHost("\n")
            return
        }
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq
        session.backend.enqueueAsync { [weak self] in
            let current = session.currentPresentation
            if current.snapshot.isComposing {
                let pres = session.processKey(sym: 0xff0d, runCorrection: false)
                DispatchQueue.main.async {
                    guard let self else { return }
                    if !pres.snapshot.commit.isEmpty {
                        self.commitTextToHost(pres.snapshot.commit)
                    }
                    if self.inputPipelineSeq == seq {
                        self.applyPresentation(pres, allowCommit: false)
                    }
                }
                return
            }
            var cleared: RimePresentation?
            if current.isPredicting {
                cleared = session.clearComposition()
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let cleared, self.inputPipelineSeq == seq {
                    self.applyPresentation(cleared, allowCommit: false)
                }
                self.commitTextToHost("\n")
            }
        }
    }

    func tapShift() {
        triggerKeyFeedback()
        let now = Date()
        switch shiftState {
        case .off:
            shiftState = .shifted
        case .shifted:
            if now.timeIntervalSince(lastShiftTapTime) < 0.35 {
                shiftState = .capsLock
            } else {
                shiftState = .off
            }
        case .capsLock:
            shiftState = .off
        }
        lastShiftTapTime = now
    }

    func toggleAsciiMode() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            isAsciiMode.toggle()
            return
        }
        let pres = session.toggleAscii()
        applyPresentation(pres)
    }

    func toggleTraditionalChinese() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        let next = !isTraditionalChinese
        isTraditionalChinese = next
        settings.traditionalChinese = next
        guard let session else { return }
        let pres = session.setTraditional(next)
        applyPresentation(pres, allowCommit: false)
        if isExpandedCandidates && pres.snapshot.isComposing {
            loadInitialExpandedCandidates()
        }
    }

    func dismissPrediction() {
        cancelAsyncTasks()
        guard let session else { return }
        let pres = session.clearComposition()
        applyPresentation(pres)
        isExpandedCandidates = false
        expandedCandidates.removeAll(keepingCapacity: false)
    }

    func selectCandidate(at displayedIndex: Int) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else { return }
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq
        session.backend.enqueueAsync { [weak self] in
            let pres = session.selectCandidate(displayedIndex: displayedIndex)
            DispatchQueue.main.async {
                guard let self else { return }
                if !pres.snapshot.commit.isEmpty {
                    self.commitTextToHost(pres.snapshot.commit)
                }
                guard self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
                if !pres.snapshot.isComposing {
                    self.isExpandedCandidates = false
                    self.expandedCandidates.removeAll(keepingCapacity: false)
                } else if self.isExpandedCandidates {
                    self.loadInitialExpandedCandidates()
                }
            }
        }
    }

    func selectExpandedCandidate(at globalIndex: Int) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else { return }
        inputPipelineSeq &+= 1
        let seq = inputPipelineSeq
        session.backend.enqueueAsync { [weak self] in
            let pres = session.selectGlobalCandidate(globalIndex)
            DispatchQueue.main.async {
                guard let self else { return }
                if !pres.snapshot.commit.isEmpty {
                    self.commitTextToHost(pres.snapshot.commit)
                }
                guard self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
                if !pres.snapshot.isComposing {
                    self.isExpandedCandidates = false
                    self.expandedCandidates.removeAll(keepingCapacity: false)
                } else {
                    self.loadInitialExpandedCandidates()
                }
            }
        }
    }

    func toggleExpandedCandidates() {
        triggerKeyFeedback()
        isExpandedCandidates.toggle()
        if isExpandedCandidates {
            loadInitialExpandedCandidates()
        } else {
            invalidateExpandedLoads()
            expandedCandidates.removeAll(keepingCapacity: false)
        }
    }

    func loadMoreExpandedCandidatesIfNeeded(currentIndex: Int) {
        guard isExpandedCandidates,
              expandedHasMore,
              !expandedIsLoading,
              currentIndex >= expandedCandidates.count - 8,
              let session else { return }
        let expectedRawOffset = expandedRawOffset
        let expectedGen = presentation.snapshot.generation
        let expectedRev = presentation.snapshot.revision
        let pageSize = 40
        expandedLoadToken &+= 1
        let token = expandedLoadToken
        expandedIsLoading = true
        expandedLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let page = session.loadExpandedCandidatesPage(rawOffset: expectedRawOffset, limit: pageSize)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      self.isExpandedCandidates,
                      self.expandedLoadToken == token,
                      self.presentation.snapshot.generation == expectedGen,
                      self.presentation.snapshot.revision == expectedRev,
                      self.expandedRawOffset == expectedRawOffset else { return }
                self.expandedIsLoading = false
                self.expandedRawOffset = page.nextRawOffset
                self.expandedHasMore = page.hasMore
                if !page.items.isEmpty {
                    self.expandedCandidates.append(contentsOf: page.items)
                }
            }
        }
    }

    // MARK: - Spacebar Trackpad Cursor Control

    func beginTrackpadMode() {
        guard !isTrackpadMode else { return }
        isTrackpadMode = true
        if settings.hapticFeedbackEnabled && hasFullAccess {
            trackpadHaptic.impactOccurred(intensity: 0.85)
            selectionHaptic.prepare()
        }
    }

    func moveCursor(byCharacterOffset delta: Int) {
        guard delta != 0 else { return }
        if presentation.snapshot.isComposing, let session {
            let currentCaret = presentation.preeditCaretOffset
            let maxCaret = presentation.preeditText.utf8.count
            let nextCaret = max(0, min(maxCaret, currentCaret + delta))
            if nextCaret != currentCaret {
                let pres = session.setCaretPosition(nextCaret)
                applyPresentation(pres, allowCommit: false)
                if settings.hapticFeedbackEnabled && hasFullAccess {
                    selectionHaptic.selectionChanged()
                }
            }
        } else {
            controller?.textDocumentProxy.adjustTextPosition(byCharacterOffset: delta)
            if settings.hapticFeedbackEnabled && hasFullAccess {
                selectionHaptic.selectionChanged()
            }
        }
    }

    func endTrackpadMode() {
        isTrackpadMode = false
    }

    func advanceToNextInputMode() {
        controller?.advanceToNextInputMode()
    }

    func dismissKeyboard() {
        controller?.dismissKeyboard()
    }

    // MARK: - Helpers

    private func invalidateExpandedLoads() {
        expandedLoadToken &+= 1
        expandedLoadTask?.cancel()
        expandedLoadTask = nil
        expandedIsLoading = false
    }

    private func loadInitialExpandedCandidates() {
        invalidateExpandedLoads()
        guard let session else { return }
        // Immediately seed the drawer from already-rendered candidates so frame 1 of the
        // spring dropdown animation is populated with zero blank flash.
        if expandedCandidates.isEmpty && !presentation.candidates.isEmpty {
            expandedCandidates = presentation.candidates.enumerated().map { idx, item in
                ExpandedCandidateItem(
                    globalIndex: idx,
                    text: item.text,
                    comment: item.comment,
                    isCorrection: item.isCorrection
                )
            }
        }
        let expectedGen = presentation.snapshot.generation
        let expectedRev = presentation.snapshot.revision
        let pageSize = 40
        let token = expandedLoadToken
        expandedRawOffset = 0
        expandedIsLoading = true
        expandedHasMore = false
        expandedLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let page = session.loadExpandedCandidatesPage(rawOffset: 0, limit: pageSize)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      self.isExpandedCandidates,
                      self.expandedLoadToken == token,
                      self.presentation.snapshot.generation == expectedGen,
                      self.presentation.snapshot.revision == expectedRev else { return }
                self.expandedIsLoading = false
                self.expandedRawOffset = page.nextRawOffset
                self.expandedHasMore = page.hasMore
                self.expandedCandidates = page.items
            }
        }
    }

    private func cancelAsyncTasks() {
        correctionTask?.cancel()
        correctionTask = nil
        invalidateExpandedLoads()
    }

    private func commitTextToHost(_ text: String) {
        guard let proxy = controller?.textDocumentProxy else { return }
        if hasActiveMarkedText {
            suppressHostTextDidChangeCount += 1
            proxy.unmarkText()
            hasActiveMarkedText = false
        }
        suppressHostTextDidChangeCount += 1
        proxy.insertText(text)
    }

    private func clearMarkedTextIfNeeded() {
        guard hasActiveMarkedText, let proxy = controller?.textDocumentProxy else { return }
        suppressHostTextDidChangeCount += 1
        proxy.unmarkText()
        hasActiveMarkedText = false
    }

    private func syncInlineMarkedText(for pres: RimePresentation) {
        guard let proxy = controller?.textDocumentProxy else { return }
        if pres.snapshot.isComposing && !pres.preeditText.isEmpty {
            let marked = pres.preeditText
            let byteOffset = max(0, min(marked.utf8.count, pres.preeditCaretOffset))
            let utf8Index = marked.utf8.index(marked.utf8.startIndex, offsetBy: byteOffset)
            let utf16Offset = marked.utf16.distance(from: marked.utf16.startIndex, to: utf8Index)
            suppressHostTextDidChangeCount += 1
            proxy.setMarkedText(marked, selectedRange: NSRange(location: utf16Offset, length: 0))
            hasActiveMarkedText = true
        } else if hasActiveMarkedText {
            suppressHostTextDidChangeCount += 1
            proxy.unmarkText()
            hasActiveMarkedText = false
        }
    }

    private func applyPresentation(_ pres: RimePresentation, allowCommit: Bool = true) {
        if allowCommit && !pres.snapshot.commit.isEmpty {
            commitTextToHost(pres.snapshot.commit)
        }
        syncInlineMarkedText(for: pres)
        self.presentation = pres
        self.isAsciiMode = pres.snapshot.ascii
        if !pres.snapshot.schema.isEmpty {
            self.activeSchemaId = pres.snapshot.schema
        }
    }

    private func prepareHaptics() {
        guard settings.hapticFeedbackEnabled && hasFullAccess else { return }
        keyHaptic.prepare()
        trackpadHaptic.prepare()
        selectionHaptic.prepare()
    }

    private func triggerKeyFeedback() {
        if settings.hapticFeedbackEnabled && hasFullAccess {
            keyHaptic.impactOccurred(intensity: 0.78)
            UIDevice.current.playInputClick()
        }
    }

    private func updateReturnKeyTitle() {
        let type = controller?.textDocumentProxy.returnKeyType ?? .default
        isSendReturnKey = (type == .send)
        switch type {
        case .send: returnKeyTitle = "发送"
        case .search, .google, .yahoo: returnKeyTitle = "搜索"
        case .go: returnKeyTitle = "前往"
        case .done: returnKeyTitle = "完成"
        case .next: returnKeyTitle = "下一项"
        case .join: returnKeyTitle = "加入"
        case .route: returnKeyTitle = "路线"
        case .continue: returnKeyTitle = "继续"
        default: returnKeyTitle = "换行"
        }
    }

    var activeSchemaDisplayName: String {
        if isAsciiMode { return "English" }
        return LinceSchemaId(rawValue: activeSchemaId)?.displayName ?? "猞猁拼音"
    }
}
