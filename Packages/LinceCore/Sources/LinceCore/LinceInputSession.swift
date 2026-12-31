import Foundation

public struct ExpandedCandidateItem: Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let globalIndex: Int
    public let text: String
    public let comment: String
    public let isCorrection: Bool

    public init(globalIndex: Int, text: String, comment: String, isCorrection: Bool) {
        self.id = "\(globalIndex):\(text):\(isCorrection ? 1 : 0)"
        self.globalIndex = globalIndex
        self.text = text
        self.comment = comment
        self.isCorrection = isCorrection
    }
}

/// High-level input session coordinator combining `DirectRimeBackend`,
/// `PinyinCorrection` (+ `LCP1` prior), `PersonalContextPreferenceStore`,
/// and `DirectRimePresentation`.
public final class LinceInputSession: @unchecked Sendable {
    public let backend: DirectRimeBackend
    public let settings: LinceSettingsStore
    public let personalStore: PersonalContextPreferenceStore
    private let stateLock = NSLock()
    private var correctionPrior: PinyinCorrectionPrior?
    private var activeHostContext: String = ""
    private var isPrivateSession: Bool = false
    private var lastPresentation: RimePresentation = .empty

    public init(
        backend: DirectRimeBackend,
        settings: LinceSettingsStore = LinceSettingsStore(),
        personalStore: PersonalContextPreferenceStore? = nil
    ) {
        self.backend = backend
        self.settings = settings
        self.personalStore = personalStore ?? PersonalContextPreferenceStore(
            storageURL: backend.store.personalContextPairsURL
        )
        self.correctionPrior = try? PinyinCorrectionPrior.load(from: backend.store.correctionPriorURL)
    }

    public var currentPresentation: RimePresentation {
        stateLock.lock()
        defer { stateLock.unlock() }
        return lastPresentation
    }

    public func reloadPriorIfNeeded() {
        stateLock.lock()
        let needsLoad = (correctionPrior == nil)
        stateLock.unlock()
        if needsLoad {
            let loaded = try? PinyinCorrectionPrior.load(from: backend.store.correctionPriorURL)
            stateLock.lock()
            if correctionPrior == nil {
                correctionPrior = loaded
            }
            stateLock.unlock()
        }
    }

    @discardableResult
    public func begin(
        program: String = "ios-keyboard",
        isProtectedEditor: Bool = false,
        documentBeforeCursor: String? = nil
    ) -> RimePresentation {
        reloadPriorIfNeeded()
        let hostContext = HostContextCollector.trailingHanContext(
            from: documentBeforeCursor,
            isProtectedEditor: isProtectedEditor
        )
        stateLock.lock()
        isPrivateSession = isProtectedEditor
        activeHostContext = hostContext
        stateLock.unlock()
        let initial = backend.beginInput(
            program: program,
            noLearning: isProtectedEditor,
            reuseAcrossApps: true,
            resetAscii: false
        )
        let synced = syncUserSettings(into: initial)
        let pres = present(synced, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    /// Updates host editor context and privacy state. When switching between normal and
    /// password fields, `setPrivateInput` recreates the native Rime session, so all user
    /// settings (schema, prediction, emoji, traditionalization, double_pinyin_preedit) are
    /// re-synchronized and the updated presentation is returned.
    @discardableResult
    public func updateHostContext(documentBeforeCursor: String?, isProtectedEditor: Bool) -> RimePresentation {
        let hostContext = HostContextCollector.trailingHanContext(
            from: documentBeforeCursor,
            isProtectedEditor: isProtectedEditor
        )
        stateLock.lock()
        let privacyChanged = (isProtectedEditor != isPrivateSession)
        isPrivateSession = isProtectedEditor
        activeHostContext = hostContext
        stateLock.unlock()
        var snap = backend.setPrivateInput(isProtectedEditor)
        if privacyChanged {
            snap = syncUserSettings(into: snap)
        }
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    public func end() {
        _ = backend.endInput()
        stateLock.lock()
        activeHostContext = ""
        lastPresentation = .empty
        stateLock.unlock()
    }

    @discardableResult
    public func processKey(sym: Int32, mask: Int32 = 0, runCorrection: Bool = true) -> RimePresentation {
        let snap = backend.processKey(sym: sym, mask: mask)
        stateLock.lock()
        let isPrivate = isPrivateSession
        stateLock.unlock()
        let shouldCorrect = runCorrection
            && settings.autocorrectionEnabled
            && !isPrivate
            && !snap.ascii
            && snap.isComposing
            && snap.commit.isEmpty
            && snap.page == 0
        let pres = present(snap, runCorrection: shouldCorrect)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    /// Computes and applies autocorrection for the current composition if still matching
    /// `expectedGeneration` and `expectedRevision`. Designed to run off the main thread so
    /// key presses never block UI rendering.
    public func runDeferredCorrection(expectedGeneration: Int64, expectedRevision: Int64) -> RimePresentation? {
        stateLock.lock()
        let isPrivate = isPrivateSession
        let currentPres = lastPresentation
        let prior = correctionPrior
        stateLock.unlock()

        guard settings.autocorrectionEnabled,
              !isPrivate,
              currentPres.snapshot.generation == expectedGeneration,
              currentPres.snapshot.revision == expectedRevision,
              !currentPres.snapshot.ascii,
              currentPres.snapshot.isComposing,
              currentPres.snapshot.commit.isEmpty,
              currentPres.snapshot.page == 0,
              PinyinCorrection.supports(schema: currentPres.snapshot.schema),
              let raw = backend.rawInput(),
              raw.caret == raw.text.utf8.count else {
            return nil
        }
        let variants = PinyinCorrection.rankedVariants(
            raw: raw.text,
            schema: currentPres.snapshot.schema,
            prior: prior
        )
        guard !variants.isEmpty else { return nil }
        let payload = PinyinCorrection.encodePayload(variants, schema: currentPres.snapshot.schema, raw: raw.text)
        guard !payload.isEmpty else { return nil }
        let correctedSnap = backend.buildCorrection(variantsPayload: payload)
        guard correctedSnap.generation == expectedGeneration, correctedSnap.isReady else {
            return nil
        }
        let pres = present(correctedSnap, runCorrection: false)
        stateLock.lock()
        if lastPresentation.snapshot.generation == expectedGeneration &&
           lastPresentation.snapshot.revision == expectedRevision {
            lastPresentation = pres
            stateLock.unlock()
            return pres
        }
        stateLock.unlock()
        return nil
    }

    @discardableResult
    public func selectCandidate(displayedIndex: Int) -> RimePresentation {
        stateLock.lock()
        let current = lastPresentation
        let isPrivate = isPrivateSession
        let hostContext = activeHostContext
        stateLock.unlock()
        guard displayedIndex >= 0 && displayedIndex < current.candidates.count else {
            return current
        }
        let chosen = current.candidates[displayedIndex]
        let nativeIndex = chosen.pageLocalIndex

        // Record personal context preference for normal non-private `lince` compositions
        if !isPrivate,
           current.snapshot.hostContextAllowed,
           current.snapshot.schema == LinceSchemaId.fullPinyin.rawValue,
           !current.isPredicting,
           !current.hasCorrection,
           !hostContext.isEmpty {
            let competingTop1 = current.candidates.first?.text
            personalStore.recordSelection(
                context: hostContext,
                candidate: chosen.text,
                displayedRank: displayedIndex + 1,
                competingTop1: competingTop1
            )
        }

        let snap = backend.selectCandidate(pageLocalIndex: nativeIndex)
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    @discardableResult
    public func selectGlobalCandidate(_ globalIndex: Int) -> RimePresentation {
        let snap = backend.selectCandidate(globalIndex: globalIndex)
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    @discardableResult
    public func changePage(backward: Bool) -> RimePresentation {
        let snap = backend.changePage(backward: backward)
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    @discardableResult
    public func toggleAscii() -> RimePresentation {
        let snap = backend.toggleAscii()
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    @discardableResult
    public func setTraditional(_ enabled: Bool) -> RimePresentation {
        settings.traditionalChinese = enabled
        let snap = backend.setOption("traditionalization", enabled: enabled)
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    @discardableResult
    public func setCaretPosition(_ byteOffset: Int) -> RimePresentation {
        let snap = backend.setCaretPosition(byteOffset)
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    @discardableResult
    public func clearComposition() -> RimePresentation {
        let snap = backend.clearComposition()
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    @discardableResult
    public func commitComposition() -> RimePresentation {
        let snap = backend.commitComposition()
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    /// Parses native interleaved `[text, comment, text, comment, ...]` into clean
    /// `ExpandedCandidateItem` values, stripping `"纠错 · ..."` comments and marking `isCorrection`.
    public func loadExpandedCandidates(offset: Int = 0, limit: Int = 80) -> [ExpandedCandidateItem] {
        let interleaved = backend.loadCandidates(offset: offset, limit: limit)
        stateLock.lock()
        let isDouble = lastPresentation.isDoublePinyin
        stateLock.unlock()
        var items: [ExpandedCandidateItem] = []
        items.reserveCapacity(interleaved.count / 2)
        var pairIndex = 0
        var i = 0
        while i + 1 < interleaved.count {
            let text = interleaved[i]
            let rawComment = interleaved[i + 1]
            let isCorrection = rawComment.hasPrefix("纠错 · ")
            var cleanComment = isCorrection ? "" : rawComment
            if let range = cleanComment.range(of: "LC1:") {
                cleanComment = String(cleanComment[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            if isDouble { cleanComment = "" }
            items.append(
                ExpandedCandidateItem(
                    globalIndex: offset + pairIndex,
                    text: text,
                    comment: cleanComment,
                    isCorrection: isCorrection
                )
            )
            pairIndex += 1
            i += 2
        }
        return items
    }

    // MARK: - Settings Sync & Presentation

    private func syncUserSettings(into initial: RimeSnapshot) -> RimeSnapshot {
        var snap = initial
        let desiredSchema = settings.activeSchemaId
        if snap.schema != desiredSchema && !desiredSchema.isEmpty {
            snap = backend.selectSchema(desiredSchema)
        }
        snap = backend.setOption("prediction", enabled: settings.predictionEnabled)
        snap = backend.setOption("emoji", enabled: settings.emojiEnabled)
        snap = backend.setOption("traditionalization", enabled: settings.traditionalChinese)
        if desiredSchema != LinceSchemaId.fullPinyin.rawValue {
            snap = backend.setOption("double_pinyin_preedit", enabled: settings.doublePinyinPreedit)
        }
        return snap
    }

    private func present(_ initial: RimeSnapshot, runCorrection: Bool) -> RimePresentation {
        stateLock.lock()
        let prior = correctionPrior
        let isPrivate = isPrivateSession
        let hostContext = activeHostContext
        stateLock.unlock()

        var snap = initial
        if runCorrection,
           PinyinCorrection.supports(schema: snap.schema),
           let raw = backend.rawInput(),
           raw.caret == raw.text.utf8.count {
            let variants = PinyinCorrection.rankedVariants(
                raw: raw.text,
                schema: snap.schema,
                prior: prior
            )
            if !variants.isEmpty {
                let payload = PinyinCorrection.encodePayload(variants, schema: snap.schema, raw: raw.text)
                if !payload.isEmpty {
                    snap = backend.buildCorrection(variantsPayload: payload)
                }
            }
        }

        var personalOrder: [Int]? = nil
        if !isPrivate,
           snap.hostContextAllowed,
           snap.schema == LinceSchemaId.fullPinyin.rawValue,
           snap.page == 0,
           snap.isComposing,
           !hostContext.isEmpty {
            personalOrder = personalStore.computeTopKPermutation(
                context: hostContext,
                candidateTexts: snap.candidates
            )
        }

        return DirectRimePresentation.transform(
            snapshot: snap,
            personalOrder: personalOrder
        )
    }
}
