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
    private var engineStartTask: Task<Void, Never>?
    private var engineStartToken: UInt64 = 0
    private var attachSessionToken: UInt64 = 0
    private var isAttached: Bool = false
    private var loadedDeployRevision: String?
    private var lastWasProtectedEditor: Bool = false
    private var lastTrailingHanContext: String = ""
    private var activeNativeGeneration: Int64 = 0
    private var lastAudioClickTime: CFTimeInterval = 0
    private weak var controller: UIInputViewController?
    var onHeightChanged: ((CGFloat) -> Void)?
    private var lastShiftTapTime: Date = .distantPast
    private var inputPipelineSeq: UInt64 = 0
    private var hasActiveMarkedText: Bool = false
    private var lastMarkedText: String?
    private var lastMarkedSelectedRange: NSRange?
    private var suppressHostTextDidChangeUntil: CFTimeInterval = 0
    private var correctionTask: Task<Void, Never>?
    private var swipeTask: Task<Void, Never>?
    private var swipeAlternatesTask: Task<Void, Never>?
    private var swipeGestureId: UInt64 = 0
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
    @Published var isEngineLoading: Bool = false {
        didSet {
            if isPad && oldValue != isEngineLoading {
                onHeightChanged?(totalKeyboardHeight)
            }
        }
    }
    @Published var presentation: RimePresentation = .empty
    @Published var panelMode: KeyboardPanelMode = .letters {
        didSet {
            if oldValue != panelMode {
                onHeightChanged?(totalKeyboardHeight)
            }
        }
    }
    @Published var shiftState: ShiftState = .off
    @Published var isAsciiMode: Bool = false
    @Published var isTraditionalChinese: Bool = false
    @Published var returnKeyTitle: String = "换行"
    @Published var isSendReturnKey: Bool = false
    @Published var isExpandedCandidates: Bool = false {
        didSet {
            if oldValue != isExpandedCandidates {
                onHeightChanged?(totalKeyboardHeight)
            }
        }
    }
    @Published var expandedCandidates: [ExpandedCandidateItem] = []
    @Published var isTrackpadMode: Bool = false
    @Published var isSwipingActive: Bool = false
    @Published var containerWidth: CGFloat = 0
    @Published var activeSchemaId: String
    @Published var themeId: LinceThemeId
    @Published var showDoublePinyinHints: Bool
    @Published var swipeTypingEnabled: Bool
    @Published var numberRowEnabled: Bool
    @Published var keyboardHeightPreset: KeyboardHeightPreset
    @Published var oneHandMode: OneHandMode
    @Published var isManualPrivacyMode: Bool = false
    @Published var transientToast: String? {
        didSet {
            if isPad && (oldValue == nil) != (transientToast == nil) {
                onHeightChanged?(totalKeyboardHeight)
            }
        }
    }
    @Published var needsGlobeKey: Bool = true
    @Published var hasFullAccess: Bool = false

    var isUsingAppGroupContainer: Bool { store.isUsingAppGroupContainer }

    /// Swipe decoder currently produces Full Pinyin; restrict swipe to Full Pinyin so
    /// Double Pinyin schemas never receive incompatible full-pinyin replay sequences.
    var isSwipeEffectivelyEnabled: Bool {
        swipeTypingEnabled && !isAsciiMode && activeSchemaId == LinceSchemaId.fullPinyin.rawValue
    }

    var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// Number row only appears on the iPhone 26-key QWERTY panel (iPad full 5-row keyboard
    /// already has its own dedicated top number/symbol row).
    var showsNumberRowInCurrentPanel: Bool {
        !isPad && numberRowEnabled && panelMode == .letters
    }

    var keysAreaHeight: CGFloat {
        if isPad {
            // Scale proportionally to actual rendered keyboard width so 10.9"/11"/13" iPads
            // match Apple's official full-size iPad keyboard aspect ratio (~0.335 * width).
            let effectiveWidth: CGFloat = containerWidth > 100
                ? containerWidth
                : max(UIScreen.main.bounds.width, UIScreen.main.bounds.height)
            if panelMode == .letters {
                return min(468, max(340, round(effectiveWidth * 0.335)))
            }
            return min(420, max(310, round(effectiveWidth * 0.305)))
        }
        let addNumberRow = showsNumberRowInCurrentPanel
        let base = keyboardHeightPreset.keysHeight + (addNumberRow ? 38 : 0)
        // Guarantee comfortable row height even when Compact + Number Row are combined on QWERTY
        let safeMin: CGFloat = addNumberRow ? 236 : 194
        return max(base, safeMin)
    }

    /// On iPad 5-row keyboard, hide our redundant idle quick-punctuation bar so iPadOS's
    /// Shortcut Bar sits directly flush above Row 1. Reveal immediately when candidates/toast appear.
    var showsCandidateBar: Bool {
        if !isPad {
            return true
        }
        return !presentation.candidates.isEmpty || isEngineLoading || transientToast != nil || isExpandedCandidates
    }

    var candidateBarHeight: CGFloat {
        showsCandidateBar ? 46 : 0
    }

    var totalKeyboardHeight: CGFloat {
        let topPad: CGFloat = showsCandidateBar ? 4 : 0
        return topPad + candidateBarHeight + keysAreaHeight
    }

    init(store: AppGroupStore = AppGroupStore()) {
        self.store = store
        let settings = LinceSettingsStore(defaults: store.sharedDefaults)
        self.settings = settings
        self.activeSchemaId = settings.activeSchemaId
        self.themeId = settings.themeId
        self.showDoublePinyinHints = settings.doublePinyinKeyHints
        self.swipeTypingEnabled = settings.swipeTypingEnabled
        self.numberRowEnabled = settings.numberRowEnabled
        self.keyboardHeightPreset = settings.keyboardHeightPreset
        self.oneHandMode = settings.oneHandMode
        self.isTraditionalChinese = settings.traditionalChinese
    }

    func attach(to controller: UIInputViewController) {
        self.controller = controller
        self.attachSessionToken &+= 1
        self.isAttached = true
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
        numberRowEnabled = settings.numberRowEnabled
        keyboardHeightPreset = settings.keyboardHeightPreset
        oneHandMode = settings.oneHandMode
        isTraditionalChinese = settings.traditionalChinese
        isDeployed = store.isDeployed
        updateReturnKeyTitle()
        onHeightChanged?(totalKeyboardHeight)
    }

    func setOneHandMode(_ mode: OneHandMode) {
        triggerKeyFeedback()
        oneHandMode = mode
        settings.oneHandMode = mode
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

        if backend != nil {
            beginInputSession()
            return
        }

        // Non-blocking cold start: render the 26-key surface immediately at 0ms while
        // `DirectRimeBackend` initializes off the main thread.
        guard engineStartTask == nil else { return }
        engineStartToken &+= 1
        let startToken = engineStartToken
        isEngineLoading = true
        let storeRef = self.store
        let settingsRef = self.settings
        engineStartTask = Task.detached(priority: .userInitiated) { [weak self] in
            let b = DirectRimeBackend(store: storeRef)
            do {
                try b.start(fullCheck: false, minLogLevel: 2)
                let sess = LinceInputSession(backend: b, settings: settingsRef)
                await MainActor.run {
                    guard let self, self.isAttached, self.engineStartToken == startToken else {
                        b.stopAsync()
                        return
                    }
                    self.engineStartTask = nil
                    self.isEngineLoading = false
                    self.backend = b
                    self.session = sess
                    self.loadedDeployRevision = currentRev
                    self.beginInputSession()
                }
            } catch {
                b.stopAsync()
                await MainActor.run {
                    guard let self, self.engineStartToken == startToken else { return }
                    self.engineStartTask = nil
                    self.isEngineLoading = false
                    self.stopAndResetBackend()
                }
            }
        }
    }

    private func stopAndResetBackend() {
        engineStartToken &+= 1
        engineStartTask?.cancel()
        engineStartTask = nil
        isEngineLoading = false
        cancelAsyncTasks()
        activeNativeGeneration = 0
        lastTrailingHanContext = ""
        let oldSession = session
        let oldBackend = backend
        session = nil
        backend = nil
        loadedDeployRevision = nil
        oldSession?.endAsync()
        oldBackend?.stopAsync()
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
        lastTrailingHanContext = HostContextCollector.trailingHanContext(
            from: before,
            isProtectedEditor: isSecure
        )
        let pres = session.begin(
            program: "ios-keyboard",
            isProtectedEditor: isSecure,
            documentBeforeCursor: before
        )
        activeNativeGeneration = pres.snapshot.generation
        applyPresentation(pres, allowCommit: false)
    }

    func handleTextDidChange() {
        updateReturnKeyTitle()
        guard isAttached else { return }
        let now = CACurrentMediaTime()
        if now < suppressHostTextDidChangeUntil {
            return
        }
        guard let session else { return }
        let proxy = controller?.textDocumentProxy
        let isSecure = isManualPrivacyMode || (proxy?.isSecureTextEntry == true)
        let privacyChanged = (isSecure != lastWasProtectedEditor)
        // Skip internal marked-text echo changes when privacy state did not change
        if hasActiveMarkedText && !privacyChanged {
            return
        }
        let before = isSecure ? nil : proxy?.documentContextBeforeInput
        let trailingHan = HostContextCollector.trailingHanContext(
            from: before,
            isProtectedEditor: isSecure
        )
        guard privacyChanged || trailingHan != lastTrailingHanContext else {
            return
        }
        lastWasProtectedEditor = isSecure
        lastTrailingHanContext = trailingHan
        let seq = inputPipelineSeq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.updateHostContext(documentBeforeCursor: before, isProtectedEditor: isSecure)
            guard privacyChanged else { return }
            DispatchQueue.main.async {
                guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
            }
        }
    }

    func handleMemoryWarning() {
        invalidateExpandedLoads()
        isExpandedCandidates = false
        expandedCandidates.removeAll(keepingCapacity: false)
    }

    func teardown() {
        isAttached = false
        attachSessionToken &+= 1
        engineStartToken &+= 1
        swipeGestureId &+= 1
        if let session {
            inputPipelineSeq = session.backend.markNewInputEvent()
        } else {
            inputPipelineSeq &+= 1
        }
        engineStartTask?.cancel()
        engineStartTask = nil
        isEngineLoading = false
        cancelAsyncTasks()
        clearMarkedTextIfNeeded()
        activeNativeGeneration = 0
        isManualPrivacyMode = false
        isTrackpadMode = false
        isSwipingActive = false
        session?.endAsync()
    }

    func toggleManualPrivacyMode() {
        triggerKeyFeedback()
        isManualPrivacyMode.toggle()
        let effectivePrivate = isManualPrivacyMode || (controller?.textDocumentProxy.isSecureTextEntry == true)
        lastWasProtectedEditor = effectivePrivate
        showToast(isManualPrivacyMode ? "隐私模式已开启（不学习、不读上下文）" : "已恢复普通模式")
        guard let session else { return }
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.updateHostContext(documentBeforeCursor: nil, isProtectedEditor: effectivePrivate)
            DispatchQueue.main.async {
                guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
            }
        }
    }

    func insertDynamicPhrase(trigger: String) {
        guard let expanded = DynamicPhraseExpander.expand(trigger: trigger) else { return }
        insertPlainText(expanded, commitComposition: true)
    }

    /// Unified plain-text insertion path for digits, dynamic phrases, and symbols that
    /// cleanly commits/clears any active composition before inserting into the host.
    func insertPlainText(_ text: String, commitComposition: Bool = true) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            commitTextToHost(text)
            return
        }
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let current = session.currentPresentation
            var updated: RimePresentation?
            if current.snapshot.isComposing {
                updated = commitComposition ? session.commitComposition() : session.clearComposition()
            } else if current.isPredicting {
                updated = session.clearComposition()
            }
            DispatchQueue.main.async {
                guard let self, self.isAttached else { return }
                if let updated {
                    if !updated.snapshot.commit.isEmpty && updated.snapshot.generation == self.activeNativeGeneration {
                        self.commitTextToHost(updated.snapshot.commit)
                    }
                    if self.inputPipelineSeq == seq {
                        self.applyPresentation(updated, allowCommit: false)
                    }
                }
                guard self.inputPipelineSeq == seq else { return }
                self.commitTextToHost(text)
            }
        }
    }

    // MARK: - Key Handling (Coalesced non-blocking FIFO pipeline + double-gated utility correction)

    func tapLetter(_ lower: String) {
        let touchTime = CFAbsoluteTimeGetCurrent()
        triggerKeyFeedback()
        cancelAsyncTasks()

        let charStr = (shiftState == .off) ? lower : lower.uppercased()
        if shiftState == .shifted { shiftState = .off }

        if isAsciiMode || !isDeployed || session == nil {
            commitTextToHost(charStr)
            return
        }

        guard let session, let scalar = charStr.unicodeScalars.first else { return }
        let sym = Int32(scalar.value)
        let mask: Int32 = (charStr != lower) ? (1 << 0) : 0
        let seq = session.backend.markNewInputEvent(now: touchTime)
        inputPipelineSeq = seq

        // Dispatch onto `rime-main` high-priority input lane without blocking @MainActor.
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let result = session.processKeyCoalesced(sym: sym, mask: mask, expectedSeq: seq)
            guard !result.commit.isEmpty || result.presentation != nil else { return }
            DispatchQueue.main.async {
                guard let self, self.isAttached else { return }
                if !result.commit.isEmpty && result.generation == self.activeNativeGeneration {
                    self.commitTextToHost(result.commit)
                }
                guard let pres = result.presentation, self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
                session.backend.recordEndToEndLatency(ms: (CFAbsoluteTimeGetCurrent() - touchTime) * 1000.0)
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
        correctionTask = Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: 115_000_000) // 115ms burst debounce
            guard !Task.isCancelled else { return }
            guard let corrected = session.runDeferredCorrection(
                expectedGeneration: gen,
                expectedRevision: rev,
                expectedSeq: expectedSeq,
                minIdleSeconds: 0.11
            ) else {
                return
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      self.inputPipelineSeq == expectedSeq,
                      self.activeNativeGeneration == gen,
                      self.presentation.snapshot.generation == gen,
                      self.presentation.snapshot.revision == rev else { return }
                self.applyPresentation(corrected, allowCommit: false)
            }
        }
    }

    /// Two-stage non-blocking swipe pipeline:
    /// 1. Pure-Swift trajectory decoding runs off `rime-main` on a background thread.
    /// 2. Best pinyin replays on `rime-main` high-priority `.input` lane -> immediate primary candidates.
    /// 3. Runner-up alternates probe asynchronously on `.utility` -> `.correction` lane.
    func handleSwipe(
        points: [CGPoint],
        keyCenters: [String: CGPoint],
        keyWidth: CGFloat,
        undoLeadingTap: Bool = false
    ) {
        guard isSwipeEffectivelyEnabled, isDeployed, let session else { return }
        let liftOffTime = CFAbsoluteTimeGetCurrent()
        cancelAsyncTasks()
        swipeGestureId &+= 1
        let gid = swipeGestureId
        let seq = session.backend.markNewInputEvent(now: liftOffTime)
        inputPipelineSeq = seq
        if settings.hapticFeedbackEnabled && hasFullAccess {
            selectionHaptic.selectionChanged()
        }

        // Preserve top-5 decoded paths so close pinyin competitors are not dropped before Rime probing
        let maxResults = 5

        swipeTask = Task.detached(priority: .userInitiated) { [weak self] in
            // Stage 0: Pure Swift decode OFF `rime-main` so the native owner thread stays free
            let decoded = session.decodeSwipeTrajectory(
                points: points,
                keyCenters: keyCenters,
                keyWidth: keyWidth,
                maxResults: maxResults
            )
            guard !Task.isCancelled,
                  session.backend.isInputSeqCurrent(seq),
                  let best = decoded.first,
                  !best.pinyin.isEmpty else {
                return
            }
            let alternates = Array(decoded.dropFirst().map(\.pinyin))

            // Stage 1: Fast primary replay on `rime-main` `.input` lane (no buildCorrection wait)
            session.backend.enqueueAsync(kind: .input) { [weak self] in
                guard session.backend.isInputSeqCurrent(seq) else { return }
                let pres = session.applySwipePrimary(
                    pinyin: best.pinyin,
                    undoLeadingTap: undoLeadingTap
                )
                DispatchQueue.main.async {
                    guard let self,
                          self.isAttached,
                          self.swipeGestureId == gid,
                          self.inputPipelineSeq == seq else { return }
                    if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
                        self.commitTextToHost(pres.snapshot.commit)
                    }
                    self.applyPresentation(pres, allowCommit: false)
                    session.backend.recordEndToEndLatency(ms: (CFAbsoluteTimeGetCurrent() - liftOffTime) * 1000.0)

                    // Stage 2: Background runner-up alternate probing on `.utility`
                    guard !alternates.isEmpty,
                          pres.snapshot.isComposing,
                          pres.snapshot.commit.isEmpty else { return }
                    let gen = pres.snapshot.generation
                    let rev = pres.snapshot.revision
                    self.swipeAlternatesTask = Task.detached(priority: .utility) { [weak self] in
                        guard !Task.isCancelled else { return }
                        guard let enriched = session.applySwipeAlternates(
                            alternates: alternates,
                            expectedGeneration: gen,
                            expectedRevision: rev,
                            expectedSeq: seq
                        ) else {
                            return
                        }
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            guard let self,
                                  self.isAttached,
                                  self.swipeGestureId == gid,
                                  self.inputPipelineSeq == seq,
                                  self.activeNativeGeneration == gen,
                                  self.presentation.snapshot.generation == gen,
                                  self.presentation.snapshot.revision == rev else { return }
                            self.applyPresentation(enriched, allowCommit: false)
                        }
                    }
                }
            }
        }
    }

    func tapSymbol(_ text: String) {
        insertPlainText(text, commitComposition: true)
    }

    func tapBackspace() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else {
            controller?.textDocumentProxy.deleteBackward()
            return
        }
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let current = session.currentPresentation
            if current.isPredicting {
                let cleared = session.clearComposition()
                DispatchQueue.main.async {
                    guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                    self.applyPresentation(cleared, allowCommit: false)
                    self.controller?.textDocumentProxy.deleteBackward()
                }
                return
            }
            if current.snapshot.isComposing {
                let pres = session.processKey(sym: 0xff08, runCorrection: false)
                DispatchQueue.main.async {
                    guard let self, self.isAttached else { return }
                    if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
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
                guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                self.controller?.textDocumentProxy.deleteBackward()
            }
        }
    }

    func tapSpace() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session, !isAsciiMode else {
            commitTextToHost(" ")
            return
        }
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let current = session.currentPresentation
            if current.snapshot.isComposing && !current.candidates.isEmpty {
                let pres = session.selectCandidate(displayedIndex: 0)
                DispatchQueue.main.async {
                    guard let self, self.isAttached else { return }
                    if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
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
                guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                if let cleared {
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
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let current = session.currentPresentation
            if current.snapshot.isComposing {
                let pres = session.processKey(sym: 0xff0d, runCorrection: false)
                DispatchQueue.main.async {
                    guard let self, self.isAttached else { return }
                    if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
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
                guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                if let cleared {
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
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.toggleAscii()
            DispatchQueue.main.async {
                guard let self, self.isAttached else { return }
                if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
                    self.commitTextToHost(pres.snapshot.commit)
                }
                guard self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
            }
        }
    }

    func toggleTraditionalChinese() {
        triggerKeyFeedback()
        cancelAsyncTasks()
        let next = !isTraditionalChinese
        isTraditionalChinese = next
        settings.traditionalChinese = next
        guard let session else { return }
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.setTraditional(next)
            DispatchQueue.main.async {
                guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
                if self.isExpandedCandidates && pres.snapshot.isComposing {
                    self.loadInitialExpandedCandidates()
                }
            }
        }
    }

    func dismissPrediction() {
        cancelAsyncTasks()
        isExpandedCandidates = false
        expandedCandidates.removeAll(keepingCapacity: false)
        guard let session else { return }
        let seq = session.backend.markNewInputEvent()
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.clearComposition()
            DispatchQueue.main.async {
                guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
            }
        }
    }

    func selectCandidate(_ item: CandidateItem, generation: Int64, revision: Int64) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else { return }
        let seq = session.backend.markNewInputEvent()
        let attachToken = attachSessionToken
        let expectedHost = controller
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            guard let pres = session.selectCandidate(
                item: item,
                expectedGeneration: generation,
                expectedRevision: revision
            ) else {
                return
            }
            DispatchQueue.main.async {
                guard let self,
                      self.isAttached,
                      self.attachSessionToken == attachToken,
                      self.controller === expectedHost,
                      self.inputPipelineSeq == seq else { return }
                if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
                    self.commitTextToHost(pres.snapshot.commit)
                }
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

    func selectCandidate(at displayedIndex: Int) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else { return }
        let seq = session.backend.markNewInputEvent()
        let attachToken = attachSessionToken
        let expectedHost = controller
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.selectCandidate(displayedIndex: displayedIndex)
            DispatchQueue.main.async {
                guard let self,
                      self.isAttached,
                      self.attachSessionToken == attachToken,
                      self.controller === expectedHost,
                      self.inputPipelineSeq == seq else { return }
                if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
                    self.commitTextToHost(pres.snapshot.commit)
                }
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
        let seq = session.backend.markNewInputEvent()
        let attachToken = attachSessionToken
        let expectedHost = controller
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.selectGlobalCandidate(globalIndex)
            DispatchQueue.main.async {
                guard let self,
                      self.isAttached,
                      self.attachSessionToken == attachToken,
                      self.controller === expectedHost,
                      self.inputPipelineSeq == seq else { return }
                if !pres.snapshot.commit.isEmpty && pres.snapshot.generation == self.activeNativeGeneration {
                    self.commitTextToHost(pres.snapshot.commit)
                }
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

    func deleteCandidate(globalIndex: Int) {
        triggerKeyFeedback()
        cancelAsyncTasks()
        guard let session else { return }
        let seq = session.backend.markNewInputEvent()
        let attachToken = attachSessionToken
        let expectedHost = controller
        inputPipelineSeq = seq
        session.backend.enqueueAsync(kind: .input) { [weak self] in
            let pres = session.deleteCandidate(globalIndex: globalIndex)
            DispatchQueue.main.async {
                guard let self,
                      self.isAttached,
                      self.attachSessionToken == attachToken,
                      self.controller === expectedHost,
                      self.inputPipelineSeq == seq else { return }
                self.applyPresentation(pres, allowCommit: false)
                self.showToast("已删除该词频")
                if self.isExpandedCandidates && pres.snapshot.isComposing {
                    self.loadInitialExpandedCandidates()
                }
            }
        }
    }

    func addCandidateToCustomDictionary(word: String) {
        let code = presentation.preeditText
            .replacingOccurrences(of: " ", with: "")
            .lowercased()
            .filter { $0 >= "a" && $0 <= "z" }
        guard !word.isEmpty, !code.isEmpty else { return }
        let manager = CustomDictionaryManager(store: store)
        do {
            try manager.addEntry(CustomDictEntry(word: word, code: code, weight: 100))
            showToast("已加入自定义词库：\(word)")
        } catch {
            showToast("添加失败")
        }
    }

    func dislikeCandidate(word: String) {
        triggerKeyFeedback()
        guard let session else { return }
        session.dislikedStore.add(word)
        let filtered = presentation.candidates.filter { $0.text != word }
        presentation = RimePresentation(
            snapshot: presentation.snapshot,
            preeditText: presentation.preeditText,
            preeditCaretOffset: presentation.preeditCaretOffset,
            correctedRanges: presentation.correctedRanges,
            candidates: filtered,
            isDoublePinyin: presentation.isDoublePinyin,
            isPredicting: presentation.isPredicting,
            hasCorrection: presentation.hasCorrection,
            personalOrderMap: presentation.personalOrderMap
        )
        showToast("不再推荐：\(word)")
    }

    private func showToast(_ message: String) {
        transientToast = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if self?.transientToast == message {
                self?.transientToast = nil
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
        expandedLoadTask = Task.detached(priority: .utility) { [weak self] in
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
                let seq = session.backend.markNewInputEvent()
                inputPipelineSeq = seq
                if settings.hapticFeedbackEnabled && hasFullAccess {
                    selectionHaptic.selectionChanged()
                }
                session.backend.enqueueAsync(kind: .input) { [weak self] in
                    let pres = session.setCaretPosition(nextCaret)
                    DispatchQueue.main.async {
                        guard let self, self.isAttached, self.inputPipelineSeq == seq else { return }
                        self.applyPresentation(pres, allowCommit: false)
                    }
                }
            }
        } else {
            controller?.textDocumentProxy.adjustTextPosition(byCharacterOffset: delta)
            if settings.hapticFeedbackEnabled && hasFullAccess {
                selectionHaptic.selectionChanged()
            }
        }
    }

    func updateContainerWidth(_ width: CGFloat) {
        guard abs(containerWidth - width) > 1.0 else { return }
        containerWidth = width
        onHeightChanged?(totalKeyboardHeight)
    }

    func setSwipingActive(_ active: Bool) {
        if isSwipingActive != active {
            isSwipingActive = active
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
            expandedCandidates = presentation.candidates.map { item in
                ExpandedCandidateItem(
                    globalIndex: item.globalIndex,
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
        expandedLoadTask = Task.detached(priority: .utility) { [weak self] in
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
        swipeTask?.cancel()
        swipeTask = nil
        swipeAlternatesTask?.cancel()
        swipeAlternatesTask = nil
        invalidateExpandedLoads()
    }

    private func commitTextToHost(_ text: String) {
        guard let proxy = controller?.textDocumentProxy else { return }
        suppressHostTextDidChangeUntil = CACurrentMediaTime() + 0.08
        if hasActiveMarkedText {
            proxy.unmarkText()
            hasActiveMarkedText = false
            lastMarkedText = nil
            lastMarkedSelectedRange = nil
        }
        proxy.insertText(text)
    }

    private func clearMarkedTextIfNeeded() {
        guard hasActiveMarkedText, let proxy = controller?.textDocumentProxy else { return }
        suppressHostTextDidChangeUntil = CACurrentMediaTime() + 0.08
        proxy.unmarkText()
        hasActiveMarkedText = false
        lastMarkedText = nil
        lastMarkedSelectedRange = nil
    }

    private func syncInlineMarkedText(for pres: RimePresentation) {
        guard let proxy = controller?.textDocumentProxy else { return }
        if pres.snapshot.isComposing && !pres.preeditText.isEmpty {
            let marked = pres.preeditText
            let byteOffset = max(0, min(marked.utf8.count, pres.preeditCaretOffset))
            let utf8Index = marked.utf8.index(marked.utf8.startIndex, offsetBy: byteOffset)
            let utf16Offset = marked.utf16.distance(from: marked.utf16.startIndex, to: utf8Index)
            let range = NSRange(location: utf16Offset, length: 0)
            // Skip redundant host IPC when marked text & caret are unchanged
            if hasActiveMarkedText && lastMarkedText == marked && lastMarkedSelectedRange == range {
                return
            }
            suppressHostTextDidChangeUntil = CACurrentMediaTime() + 0.08
            proxy.setMarkedText(marked, selectedRange: range)
            hasActiveMarkedText = true
            lastMarkedText = marked
            lastMarkedSelectedRange = range
        } else if hasActiveMarkedText {
            suppressHostTextDidChangeUntil = CACurrentMediaTime() + 0.08
            proxy.unmarkText()
            hasActiveMarkedText = false
            lastMarkedText = nil
            lastMarkedSelectedRange = nil
        }
    }

    private func applyPresentation(_ pres: RimePresentation, allowCommit: Bool = true) {
        if pres.snapshot.generation > 0 {
            activeNativeGeneration = pres.snapshot.generation
        }
        if allowCommit && !pres.snapshot.commit.isEmpty {
            commitTextToHost(pres.snapshot.commit)
        }
        syncInlineMarkedText(for: pres)
        self.presentation = pres
        self.isAsciiMode = pres.snapshot.ascii
        if !pres.snapshot.schema.isEmpty {
            self.activeSchemaId = pres.snapshot.schema
        }
        if isPad {
            onHeightChanged?(totalKeyboardHeight)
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
            let now = CACurrentMediaTime()
            if now - lastAudioClickTime >= 0.028 {
                lastAudioClickTime = now
                UIDevice.current.playInputClick()
            }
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
