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
    private var correctionTask: Task<Void, Never>?
    private var expandedLoadTask: Task<Void, Never>?
    private var expandedLoadToken: UInt64 = 0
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
    @Published var isExpandedCandidates: Bool = false
    @Published var expandedCandidates: [ExpandedCandidateItem] = []
    @Published var isTrackpadMode: Bool = false
    @Published var activeSchemaId: String
    @Published var themeId: LinceThemeId
    @Published var showDoublePinyinHints: Bool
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
        guard let session else { return }
        let proxy = controller?.textDocumentProxy
        let isSecure = proxy?.isSecureTextEntry == true
        let privacyChanged = (isSecure != lastWasProtectedEditor)
        lastWasProtectedEditor = isSecure
        let before = isSecure ? nil : proxy?.documentContextBeforeInput
        let pres = session.updateHostContext(documentBeforeCursor: before, isProtectedEditor: isSecure)
        if privacyChanged || pres != presentation {
            applyPresentation(pres, allowCommit: false)
        }
    }

    func handleMemoryWarning() {
        invalidateExpandedLoads()
        isExpandedCandidates = false
        expandedCandidates.removeAll(keepingCapacity: false)
    }

    func teardown() {
        cancelAsyncTasks()
        isTrackpadMode = false
        session?.end()
    }

    // MARK: - Key Handling (Zero-lag main path + async correction)

    func tapLetter(_ lower: String) {
        triggerKeyFeedback()
        cancelAsyncTasks()

        if isAsciiMode || !isDeployed {
            let output = (shiftState == .off) ? lower : lower.uppercased()
            controller?.textDocumentProxy.insertText(output)
            if shiftState == .shifted { shiftState = .off }
            return
        }

        guard let session else { return }
        let charStr = (shiftState == .off) ? lower : lower.uppercased()
        if shiftState == .shifted { shiftState = .off }
        guard let scalar = charStr.unicodeScalars.first else { return }
        let sym = Int32(scalar.value)
        let mask: Int32 = (charStr != lower) ? (1 << 0) : 0

        // Fast synchronous path without blocking on autocorrection (< 1ms)
        let pres = session.processKey(sym: sym, mask: mask, runCorrection: false)
        applyPresentation(pres)

        // Schedule deferred autocorrection off the main thread
        if settings.autocorrectionEnabled
            && !lastWasProtectedEditor
            && !pres.snapshot.ascii
            && pres.snapshot.isComposing
            && pres.snapshot.commit.isEmpty
            && pres.snapshot.page == 0 {
            let gen = pres.snapshot.generation
            let rev = pres.snapshot.revision
            correctionTask = Task.detached(priority: .userInitiated) { [weak self] in
                try? await Task.sleep(nanoseconds: 25_000_000) // 25ms burst debounce
                guard !Task.isCancelled else { return }
                guard let corrected = session.runDeferredCorrection(expectedGeneration: gen, expectedRevision: rev) else {
                    return
                }
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self,
                          self.presentation.snapshot.generation == gen,
                          self.presentation.snapshot.revision == rev else { return }
                    self.applyPresentation(corrected, allowCommit: false)
                }
            }
        }
    }

    func tapSymbol(_ text: String) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        if let session {
            if presentation.snapshot.isComposing {
                let committed = session.commitComposition()
                applyPresentation(committed)
            } else if presentation.isPredicting {
                let cleared = session.clearComposition()
                applyPresentation(cleared)
            }
        }
        controller?.textDocumentProxy.insertText(text)
    }

    func tapBackspace() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            controller?.textDocumentProxy.deleteBackward()
            return
        }
        if presentation.isPredicting {
            let cleared = session.clearComposition()
            applyPresentation(cleared)
            controller?.textDocumentProxy.deleteBackward()
            return
        }
        if presentation.snapshot.isComposing {
            let pres = session.processKey(sym: 0xff08, runCorrection: false)
            applyPresentation(pres)
            if isExpandedCandidates {
                if pres.snapshot.isComposing {
                    loadInitialExpandedCandidates()
                } else {
                    isExpandedCandidates = false
                    expandedCandidates.removeAll(keepingCapacity: false)
                }
            }
            return
        }
        controller?.textDocumentProxy.deleteBackward()
    }

    func tapSpace() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session, !isAsciiMode else {
            controller?.textDocumentProxy.insertText(" ")
            return
        }
        if presentation.snapshot.isComposing && !presentation.candidates.isEmpty {
            selectCandidate(at: 0)
            return
        }
        if presentation.isPredicting {
            let cleared = session.clearComposition()
            applyPresentation(cleared)
        }
        controller?.textDocumentProxy.insertText(" ")
    }

    func tapReturn() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            controller?.textDocumentProxy.insertText("\n")
            return
        }
        if presentation.snapshot.isComposing {
            let pres = session.processKey(sym: 0xff0d, runCorrection: false)
            applyPresentation(pres)
            return
        }
        if presentation.isPredicting {
            let cleared = session.clearComposition()
            applyPresentation(cleared)
        }
        controller?.textDocumentProxy.insertText("\n")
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
        let pres = session.selectCandidate(displayedIndex: displayedIndex)
        applyPresentation(pres)
        if !pres.snapshot.isComposing {
            isExpandedCandidates = false
            expandedCandidates.removeAll(keepingCapacity: false)
        } else if isExpandedCandidates {
            loadInitialExpandedCandidates()
        }
    }

    func selectExpandedCandidate(at globalIndex: Int) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else { return }
        let pres = session.selectGlobalCandidate(globalIndex)
        applyPresentation(pres)
        if !pres.snapshot.isComposing {
            isExpandedCandidates = false
            expandedCandidates.removeAll(keepingCapacity: false)
        } else {
            loadInitialExpandedCandidates()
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
        let expectedOffset = expandedCandidates.count
        let expectedGen = presentation.snapshot.generation
        let expectedRev = presentation.snapshot.revision
        let pageSize = 40
        expandedLoadToken &+= 1
        let token = expandedLoadToken
        expandedIsLoading = true
        expandedLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let nextBatch = session.loadExpandedCandidates(offset: expectedOffset, limit: pageSize)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      self.isExpandedCandidates,
                      self.expandedLoadToken == token,
                      self.presentation.snapshot.generation == expectedGen,
                      self.presentation.snapshot.revision == expectedRev,
                      self.expandedCandidates.count == expectedOffset else { return }
                self.expandedIsLoading = false
                self.expandedHasMore = (nextBatch.count == pageSize)
                if !nextBatch.isEmpty {
                    self.expandedCandidates.append(contentsOf: nextBatch)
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
        let expectedGen = presentation.snapshot.generation
        let expectedRev = presentation.snapshot.revision
        let pageSize = 40
        let token = expandedLoadToken
        expandedIsLoading = true
        expandedHasMore = false
        expandedLoadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let batch = session.loadExpandedCandidates(offset: 0, limit: pageSize)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      self.isExpandedCandidates,
                      self.expandedLoadToken == token,
                      self.presentation.snapshot.generation == expectedGen,
                      self.presentation.snapshot.revision == expectedRev else { return }
                self.expandedIsLoading = false
                self.expandedHasMore = (batch.count == pageSize)
                self.expandedCandidates = batch
            }
        }
    }

    private func cancelAsyncTasks() {
        correctionTask?.cancel()
        correctionTask = nil
        invalidateExpandedLoads()
    }

    private func applyPresentation(_ pres: RimePresentation, allowCommit: Bool = true) {
        if allowCommit && !pres.snapshot.commit.isEmpty {
            controller?.textDocumentProxy.insertText(pres.snapshot.commit)
            handleTextDidChange()
        }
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
            keyHaptic.prepare()
            UIDevice.current.playInputClick()
        }
    }

    private func updateReturnKeyTitle() {
        let type = controller?.textDocumentProxy.returnKeyType ?? .default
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
