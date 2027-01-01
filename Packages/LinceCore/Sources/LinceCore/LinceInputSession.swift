import Foundation
import CoreGraphics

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

public struct CoalescedKeyResult: Sendable {
    public let presentation: RimePresentation?
    public let commit: String
    public let generation: Int64
    public let revision: Int64
    public let sequence: UInt64
}

/// High-level input session coordinator combining `DirectRimeBackend`,
/// `PinyinCorrection` (+ `LCP1` prior), `PersonalContextPreferenceStore`,
/// and `DirectRimePresentation`.
public final class LinceInputSession: @unchecked Sendable {
    public let backend: DirectRimeBackend
    public let settings: LinceSettingsStore
    public let personalStore: PersonalContextPreferenceStore
    public let dislikedStore: DislikedCandidatesStore
    private struct PersonalOrderCacheKey: Equatable {
        let context: String
        let schema: String
        let candidates: [String]
    }

    private let stateLock = NSLock()
    private var correctionPrior: PinyinCorrectionPrior?
    private var activeHostContext: String = ""
    private var isPrivateSession: Bool = false
    private var lastPresentation: RimePresentation = .empty
    private var lastPersonalOrderKey: PersonalOrderCacheKey?
    private var lastPersonalOrder: [Int]?

    public init(
        backend: DirectRimeBackend,
        settings: LinceSettingsStore = LinceSettingsStore(),
        personalStore: PersonalContextPreferenceStore? = nil,
        dislikedStore: DislikedCandidatesStore? = nil
    ) {
        self.backend = backend
        self.settings = settings
        self.personalStore = personalStore ?? PersonalContextPreferenceStore(
            storageURL: backend.store.personalContextPairsURL
        )
        self.dislikedStore = dislikedStore ?? DislikedCandidatesStore(
            storageURL: backend.store.dislikedCandidatesURL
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
        if privacyChanged {
            lastPersonalOrderKey = nil
            lastPersonalOrder = nil
        }
        let cachedPres = lastPresentation
        stateLock.unlock()

        // Avoid redundant native `setPrivateInput` + full `snapshot()` when privacy mode
        // did not change; local `activeHostContext` is already updated for next composition.
        guard privacyChanged else {
            return cachedPres
        }

        var snap = backend.setPrivateInput(isProtectedEditor)
        snap = syncUserSettings(into: snap)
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
        lastPersonalOrderKey = nil
        lastPersonalOrder = nil
        stateLock.unlock()
    }

    /// Non-blocking session end for UI teardown so `viewWillDisappear` never stalls `@MainActor`.
    public func endAsync() {
        stateLock.lock()
        activeHostContext = ""
        lastPresentation = .empty
        lastPersonalOrderKey = nil
        lastPersonalOrder = nil
        stateLock.unlock()
        backend.enqueueAsync(kind: .lifecycle) { [backend] in
            _ = backend.endInput()
        }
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

    /// Burst-optimized key processor for live typing on `rime-main`.
    /// Always feeds the key into Rime in strict FIFO order, but skips presentation
    /// transformation and UI marshaling when newer interactive keys are already queued
    /// behind `expectedSeq` (background candidate/correction tasks never trigger coalescing).
    public func processKeyCoalesced(
        sym: Int32,
        mask: Int32 = 0,
        expectedSeq: UInt64
    ) -> CoalescedKeyResult {
        let t0 = CFAbsoluteTimeGetCurrent()
        let qDepth = backend.pendingInputCount
        let snap = backend.processKey(sym: sym, mask: mask)
        let isStale = !backend.isInputSeqCurrent(expectedSeq) || backend.pendingInputCount > 0
        if isStale && snap.commit.isEmpty {
            backend.recordKeyMetrics(
                latencyMs: (CFAbsoluteTimeGetCurrent() - t0) * 1000.0,
                queueDepth: qDepth,
                coalesced: true
            )
            return CoalescedKeyResult(
                presentation: nil,
                commit: "",
                generation: snap.generation,
                revision: snap.revision,
                sequence: expectedSeq
            )
        }
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        backend.recordKeyMetrics(
            latencyMs: (CFAbsoluteTimeGetCurrent() - t0) * 1000.0,
            queueDepth: qDepth,
            coalesced: false
        )
        return CoalescedKeyResult(
            presentation: pres,
            commit: snap.commit,
            generation: snap.generation,
            revision: snap.revision,
            sequence: expectedSeq
        )
    }

    /// Computes and applies autocorrection for the current composition if still matching
    /// `expectedGeneration`, `expectedRevision`, and (optionally) `expectedSeq` + idle window.
    /// Double-gates before `rawInput()` and before expensive `buildCorrection()` so stale
    /// correction work never blocks subsequent typing on `rime-main`.
    public func runDeferredCorrection(
        expectedGeneration: Int64,
        expectedRevision: Int64,
        expectedSeq: UInt64? = nil,
        minIdleSeconds: CFTimeInterval = 0
    ) -> RimePresentation? {
        if let expectedSeq, !backend.isInputStable(expectedSeq: expectedSeq, minIdleSeconds: minIdleSeconds) {
            return nil
        }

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
        let payload = PinyinCorrection.encodePayload(
            variants,
            schema: currentPres.snapshot.schema,
            raw: raw.text,
            strength: settings.autocorrectionStrength
        )
        guard !payload.isEmpty else { return nil }

        // Atomically verify stability, generation, and revision on `rime-main` right before mutating native state
        guard let correctedSnap = backend.buildCorrectionIfStable(
            variantsPayload: payload,
            expectedGeneration: expectedGeneration,
            expectedRevision: expectedRevision,
            expectedSeq: expectedSeq,
            minIdleSeconds: minIdleSeconds
        ), correctedSnap.generation == expectedGeneration, correctedSnap.isReady else {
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

    /// Pure Swift off-thread swipe trajectory decoder (safe to invoke from any background thread
    /// without occupying `rime-main`).
    public func decodeSwipeTrajectory(
        points: [CGPoint],
        keyCenters: [String: CGPoint],
        keyWidth: CGFloat,
        maxResults: Int = 3
    ) -> [PinyinSwipeDecoder.DecodedCandidate] {
        stateLock.lock()
        let prior = correctionPrior
        stateLock.unlock()
        return PinyinSwipeDecoder.decode(
            points: points,
            keyCenters: keyCenters,
            keyWidth: keyWidth,
            prior: prior,
            maxResults: maxResults
        )
    }

    /// Stage 1 (Fast Primary): replays `pinyin` into Rime on `rime-main` and immediately
    /// returns the primary presentation without blocking on alternate correction probing.
    @discardableResult
    public func applySwipePrimary(
        pinyin: String,
        undoLeadingTap: Bool
    ) -> RimePresentation {
        if undoLeadingTap {
            _ = backend.processKey(sym: 0xff08)
        }
        var snap = RimeSnapshot(native: .init())
        for scalar in pinyin.unicodeScalars {
            snap = backend.processKey(sym: Int32(scalar.value), mask: 0)
        }
        let pres = present(snap, runCorrection: false)
        stateLock.lock()
        lastPresentation = pres
        stateLock.unlock()
        return pres
    }

    /// Stage 2 (Background Runner-ups): injects alternate swipe pinyins via native
    /// `buildCorrection` on the low-priority `.correction` lane only if the session is
    /// still at `(expectedGeneration, expectedRevision, expectedSeq)`.
    public func applySwipeAlternates(
        alternates: [String],
        expectedGeneration: Int64,
        expectedRevision: Int64,
        expectedSeq: UInt64? = nil
    ) -> RimePresentation? {
        guard !alternates.isEmpty else { return nil }
        if let expectedSeq, !backend.isInputStable(expectedSeq: expectedSeq, minIdleSeconds: 0) {
            return nil
        }
        stateLock.lock()
        let currentPres = lastPresentation
        stateLock.unlock()
        guard currentPres.snapshot.generation == expectedGeneration,
              currentPres.snapshot.revision == expectedRevision,
              currentPres.snapshot.isComposing,
              currentPres.snapshot.commit.isEmpty else {
            return nil
        }
        let payload = alternates.enumerated().map { idx, py in
            String(format: "%@\t%.4f", py, 0.8 + Double(idx) * 0.25)
        }.joined(separator: "\n")
        guard !payload.isEmpty else { return nil }

        // Atomically verify stability, generation, and revision on `rime-main` right before mutating native state
        guard let probed = backend.buildCorrectionIfStable(
            variantsPayload: payload,
            expectedGeneration: expectedGeneration,
            expectedRevision: expectedRevision,
            expectedSeq: expectedSeq,
            minIdleSeconds: 0.0
        ), probed.generation == expectedGeneration, probed.isReady else {
            return nil
        }
        let pres = present(probed, runCorrection: false)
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

    /// Convenience combined helper for tests/synchronous callers.
    @discardableResult
    public func decodeAndApplySwipe(
        points: [CGPoint],
        keyCenters: [String: CGPoint],
        keyWidth: CGFloat,
        undoLeadingTap: Bool
    ) -> RimePresentation? {
        let decoded = decodeSwipeTrajectory(
            points: points,
            keyCenters: keyCenters,
            keyWidth: keyWidth,
            maxResults: 3
        )
        guard let best = decoded.first, !best.pinyin.isEmpty else {
            return nil
        }
        let primary = applySwipePrimary(pinyin: best.pinyin, undoLeadingTap: undoLeadingTap)
        if decoded.count > 1 && primary.snapshot.isComposing && primary.snapshot.commit.isEmpty {
            let alts = decoded.dropFirst().map(\.pinyin)
            if let enriched = applySwipeAlternates(
                alternates: alts,
                expectedGeneration: primary.snapshot.generation,
                expectedRevision: primary.snapshot.revision
            ) {
                return enriched
            }
        }
        return primary
    }

    /// Selects a specific `CandidateItem` from the candidate bar after verifying
    /// `(expectedGeneration, expectedRevision)` and matching `item.id` (or `pageLocalIndex + text`)
    /// on `rime-main`. Prevents selecting the wrong word when candidates have been reordered,
    /// filtered by `DislikedCandidatesStore`, or refreshed mid-tap by background alternates.
    public func selectCandidate(
        item: CandidateItem,
        expectedGeneration: Int64,
        expectedRevision: Int64
    ) -> RimePresentation? {
        stateLock.lock()
        let current = lastPresentation
        stateLock.unlock()

        guard current.snapshot.generation == expectedGeneration,
              current.snapshot.revision == expectedRevision else {
            return nil
        }

        guard let displayedIdx = current.candidates.firstIndex(where: {
            $0.id == item.id || ($0.pageLocalIndex == item.pageLocalIndex && $0.text == item.text)
        }) else {
            return nil
        }

        return selectCandidate(displayedIndex: displayedIdx)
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
            stateLock.lock()
            lastPersonalOrderKey = nil
            lastPersonalOrder = nil
            stateLock.unlock()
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
    public func deleteCandidate(globalIndex: Int) -> RimePresentation {
        let snap = backend.deleteCandidate(globalIndex: globalIndex)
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

    /// Parses native interleaved `[text, comment, text, comment, ...]` into clean,
    /// renderable `ExpandedCandidateItem` values, stripping `"纠错 · ..."` comments,
    /// marking `isCorrection`, and filtering out unrenderable `[?]` rare-CJK glyphs.
    public func loadExpandedCandidates(offset: Int = 0, limit: Int = 80) -> [ExpandedCandidateItem] {
        loadExpandedCandidatesPage(rawOffset: offset, limit: limit).items
    }

    /// Loads one renderable page of expanded candidates starting at `rawOffset` in the native
    /// Rime candidate list, transparently skipping unrenderable `[?]` tofu glyphs while
    /// preserving each item's exact native `globalIndex`.
    public func loadExpandedCandidatesPage(
        rawOffset: Int = 0,
        limit: Int = 40
    ) -> (items: [ExpandedCandidateItem], nextRawOffset: Int, hasMore: Bool) {
        stateLock.lock()
        let isDouble = lastPresentation.isDoublePinyin
        stateLock.unlock()

        var items: [ExpandedCandidateItem] = []
        items.reserveCapacity(limit)
        var cursor = rawOffset
        var hasMore = true
        var probes = 0

        // Fetch up to 4 native chunks if trailing chunks contain many unrenderable Extension C–I glyphs
        while items.count < limit && hasMore && probes < 4 {
            let interleaved = backend.loadCandidates(offset: cursor, limit: limit)
            let pairCount = interleaved.count / 2
            if pairCount < limit {
                hasMore = false
            }
            if pairCount == 0 {
                break
            }
            for pairIndex in 0..<pairCount {
                let text = interleaved[pairIndex * 2]
                guard GlyphRenderability.isRenderable(text), !dislikedStore.contains(text) else { continue }
                let rawComment = interleaved[pairIndex * 2 + 1]
                let isCorrection = rawComment.hasPrefix("纠错 · ")
                var cleanComment = isCorrection ? "" : rawComment
                if let range = cleanComment.range(of: "LC1:") {
                    cleanComment = String(cleanComment[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                }
                if isDouble { cleanComment = "" }
                items.append(
                    ExpandedCandidateItem(
                        globalIndex: cursor + pairIndex,
                        text: text,
                        comment: cleanComment,
                        isCorrection: isCorrection
                    )
                )
            }
            cursor += pairCount
            probes += 1
        }

        return (items: items, nextRawOffset: cursor, hasMore: hasMore)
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
                let payload = PinyinCorrection.encodePayload(
                    variants,
                    schema: snap.schema,
                    raw: raw.text,
                    strength: settings.autocorrectionStrength
                )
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
            let cacheKey = PersonalOrderCacheKey(
                context: hostContext,
                schema: snap.schema,
                candidates: snap.candidates
            )
            stateLock.lock()
            let cachedMatch = (lastPersonalOrderKey == cacheKey)
            let cachedValue = lastPersonalOrder
            stateLock.unlock()

            if cachedMatch {
                personalOrder = cachedValue
            } else {
                let computed = personalStore.computeTopKPermutation(
                    context: hostContext,
                    candidateTexts: snap.candidates
                )
                stateLock.lock()
                lastPersonalOrderKey = cacheKey
                lastPersonalOrder = computed
                stateLock.unlock()
                personalOrder = computed
            }
        }

        let basePres = DirectRimePresentation.transform(
            snapshot: snap,
            personalOrder: personalOrder
        )
        let filtered = basePres.candidates.filter { !dislikedStore.contains($0.text) }
        guard filtered.count != basePres.candidates.count else {
            return basePres
        }
        return RimePresentation(
            snapshot: basePres.snapshot,
            preeditText: basePres.preeditText,
            preeditCaretOffset: basePres.preeditCaretOffset,
            correctedRanges: basePres.correctedRanges,
            candidates: filtered,
            isDoublePinyin: basePres.isDoublePinyin,
            isPredicting: basePres.isPredicting,
            hasCorrection: basePres.hasCorrection,
            personalOrderMap: basePres.personalOrderMap
        )
    }
}
