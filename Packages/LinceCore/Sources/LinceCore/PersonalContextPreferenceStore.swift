import Foundation

/// Bounded, privacy-isolated, time-decayed personal `(context, candidate)` ordering store
/// mirroring Android's `PersonalContextPreferenceStore`.
public final class PersonalContextPreferenceStore: @unchecked Sendable {
    public struct Entry: Equatable, Sendable {
        public var count: Int
        public var score: Double
        public var lastUpdatedMs: Int64
    }

    public static let defaultTopK = 5
    public static let maxEntries = 2_000
    public static let halfLifeMs: Int64 = 30 * 24 * 60 * 60 * 1000
    public static let minRetainedScore = 0.25
    public static let maxItemScore = 12.0
    public static let minConfirmCount = 2
    public static let minActiveScore = 1.5
    public static let minActiveMargin = 0.5
    public static let activeSelectionWeight = 1.5
    public static let routineAcceptanceWeight = 0.25
    public static let competitorDecay = 0.6
    private static let maxCandidateCodePoints = 16
    private static let maxCount = 1_000_000
    private static let decayLambda = log(2.0) / Double(halfLifeMs)

    private static let commonSingleCharContexts: Set<Unicode.Scalar> = Set(
        "的了是在我你他她它就都也很和与把被给到有不没这那吗呢吧啊哦着过".unicodeScalars
    )

    private let storageURL: URL
    private let clockMs: @Sendable () -> Int64
    private let asyncIO: Bool
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "cn.llkeys.keys.rimelince.personal-context-io", qos: .utility)

    private var loaded = false
    private var flushScheduled = false
    private var data: [String: [String: Entry]] = [:]
    private var totalEntries = 0

    public init(
        storageURL: URL,
        clockMs: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
        asyncIO: Bool = true
    ) {
        self.storageURL = storageURL
        self.clockMs = clockMs
        self.asyncIO = asyncIO
    }

    public func recordSelection(
        context: String,
        candidate: String,
        displayedRank: Int = 2,
        competingTop1: String? = nil,
        nowMs: Int64? = nil
    ) {
        let now = nowMs ?? clockMs()
        guard Self.isValidKey(context: context, candidate: candidate), displayedRank >= 1 else { return }

        lock.lock()
        ensureLoadedLocked()
        if displayedRank >= 2,
           let top1 = competingTop1,
           top1 != candidate,
           top1.unicodeScalars.count == candidate.unicodeScalars.count,
           var bucket = data[context],
           let rival = bucket[top1] {
            let downweighted = Self.decay(score: rival.score, lastUpdatedMs: rival.lastUpdatedMs, nowMs: now) * Self.competitorDecay
            if downweighted < Self.minRetainedScore {
                bucket.removeValue(forKey: top1)
                totalEntries -= 1
                if bucket.isEmpty {
                    data.removeValue(forKey: context)
                } else {
                    data[context] = bucket
                }
            } else {
                bucket[top1] = Entry(count: rival.count, score: downweighted, lastUpdatedMs: now)
                data[context] = bucket
            }
        }

        let weight = displayedRank >= 2 ? Self.activeSelectionWeight : Self.routineAcceptanceWeight
        if let existing = data[context]?[candidate] {
            let decayed = Self.decay(score: existing.score, lastUpdatedMs: existing.lastUpdatedMs, nowMs: now)
            let nextCount = min(existing.count + 1, Self.maxCount)
            let nextScore = min(decayed + weight, Self.maxItemScore)
            data[context, default: [:]][candidate] = Entry(count: nextCount, score: nextScore, lastUpdatedMs: now)
        } else {
            if totalEntries >= Self.maxEntries {
                evictOneLocked(nowMs: now)
            }
            data[context, default: [:]][candidate] = Entry(count: 1, score: weight, lastUpdatedMs: now)
            totalEntries += 1
        }
        lock.unlock()
        scheduleFlush()
    }

    public func computeTopKPermutation(
        context: String?,
        candidateTexts: [String],
        topK: Int = defaultTopK,
        nowMs: Int64? = nil
    ) -> [Int]? {
        guard let ctx = context, Self.isValidContext(ctx), candidateTexts.count >= 2, topK >= 2 else {
            return nil
        }
        let now = nowMs ?? clockMs()
        let windowSize = min(topK, candidateTexts.count)
        let top1Length = candidateTexts[0].unicodeScalars.count
        var scores = Array(repeating: 0.0, count: windowSize)
        var best = 0.0

        lock.lock()
        ensureLoadedLocked()
        if let bucket = data[ctx] {
            for i in 0..<windowSize {
                let text = candidateTexts[i]
                if text.unicodeScalars.count != top1Length { continue }
                guard let entry = bucket[text], entry.count >= Self.minConfirmCount else { continue }
                let s = Self.decay(score: entry.score, lastUpdatedMs: entry.lastUpdatedMs, nowMs: now)
                if s >= Self.minActiveScore {
                    scores[i] = s
                    if s > best { best = s }
                }
            }
        }
        lock.unlock()

        if best < Self.minActiveScore || (best - scores[0]) < Self.minActiveMargin {
            return nil
        }
        // Stable insertion sort preserving original Rime order on ties
        var order = Array(0..<windowSize)
        for i in 1..<windowSize {
            let key = order[i]
            let keyScore = scores[key]
            var j = i - 1
            while j >= 0 && scores[order[j]] < keyScore {
                order[j + 1] = order[j]
                j -= 1
            }
            order[j + 1] = key
        }
        return order
    }

    public func entryCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        ensureLoadedLocked()
        return totalEntries
    }

    public func clear() {
        lock.lock()
        data.removeAll()
        totalEntries = 0
        loaded = true
        lock.unlock()

        let url = storageURL
        let work = {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: url.appendingPathExtension("tmp"))
        }
        if asyncIO { ioQueue.async(execute: work) } else { work() }
    }

    public func flushBlocking() {
        let lines = snapshotLines()
        writeSnapshot(lines)
    }

    // MARK: - Internal helpers

    private func ensureLoadedLocked() {
        guard !loaded else { return }
        loaded = true
        guard let content = try? String(contentsOf: storageURL, encoding: .utf8) else { return }
        let now = clockMs()
        for raw in content.split(whereSeparator: \.isNewline) {
            if totalEntries >= Self.maxEntries { break }
            let parts = raw.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count == 5,
                  let count = Int(parts[2]), count >= 1,
                  let score = Double(parts[3]), score.isFinite, score > 0,
                  let ts = Int64(parts[4]) else { continue }
            let ctx = String(parts[0])
            let cand = String(parts[1])
            guard Self.isValidKey(context: ctx, candidate: cand) else { continue }
            let decayed = Self.decay(score: score, lastUpdatedMs: ts, nowMs: now)
            guard decayed >= Self.minRetainedScore else { continue }
            if data[ctx]?[cand] == nil { totalEntries += 1 }
            data[ctx, default: [:]][cand] = Entry(count: count, score: min(decayed, Self.maxItemScore), lastUpdatedMs: now)
        }
    }

    private func scheduleFlush() {
        if !asyncIO {
            writeSnapshot(snapshotLines())
            return
        }
        lock.lock()
        if flushScheduled {
            lock.unlock()
            return
        }
        flushScheduled = true
        lock.unlock()

        ioQueue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.flushScheduled = false
            self.lock.unlock()
            self.writeSnapshot(self.snapshotLines())
        }
    }

    private func snapshotLines() -> [String] {
        let now = clockMs()
        var lines: [String] = []
        lock.lock()
        defer { lock.unlock() }
        for ctx in Array(data.keys) {
            guard var bucket = data[ctx] else { continue }
            for cand in Array(bucket.keys) {
                guard let entry = bucket[cand] else { continue }
                let decayed = Self.decay(score: entry.score, lastUpdatedMs: entry.lastUpdatedMs, nowMs: now)
                if decayed < Self.minRetainedScore {
                    bucket.removeValue(forKey: cand)
                    totalEntries -= 1
                } else {
                    lines.append("\(ctx)\t\(cand)\t\(entry.count)\t\(decayed)\t\(now)")
                }
            }
            if bucket.isEmpty {
                data.removeValue(forKey: ctx)
            } else {
                data[ctx] = bucket
            }
        }
        return lines
    }

    private func writeSnapshot(_ lines: [String]) {
        let fm = FileManager.default
        if lines.isEmpty {
            try? fm.removeItem(at: storageURL)
            return
        }
        let parent = storageURL.deletingLastPathComponent()
        try? fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let content = lines.joined(separator: "\n") + "\n"
        try? content.write(to: storageURL, atomically: true, encoding: .utf8)
    }

    private func evictOneLocked(nowMs: Int64) {
        var worstCtx: String?
        var worstCand: String?
        var worstScore = Double.infinity
        var worstTs = Int64.max
        for (ctx, bucket) in data {
            for (cand, entry) in bucket {
                let s = Self.decay(score: entry.score, lastUpdatedMs: entry.lastUpdatedMs, nowMs: nowMs)
                if s < worstScore || (s == worstScore && entry.lastUpdatedMs < worstTs) {
                    worstScore = s
                    worstTs = entry.lastUpdatedMs
                    worstCtx = ctx
                    worstCand = cand
                }
            }
        }
        if let ctx = worstCtx, let cand = worstCand, var bucket = data[ctx] {
            if bucket.removeValue(forKey: cand) != nil {
                totalEntries -= 1
                if bucket.isEmpty { data.removeValue(forKey: ctx) } else { data[ctx] = bucket }
            }
        }
    }

    public static func decay(score: Double, lastUpdatedMs: Int64, nowMs: Int64) -> Double {
        let dt = max(0, nowMs - lastUpdatedMs)
        if dt == 0 { return score }
        return score * exp(-decayLambda * Double(dt))
    }

    public static func isHanScalar(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x20000...0x2A6DF).contains(v)
            || (0x2A700...0x2B73F).contains(v)
            || (0x2B740...0x2B81F).contains(v)
            || (0x2B820...0x2CEAF).contains(v)
            || (0xF900...0xFAFF).contains(v)
    }

    public static func isValidContext(_ context: String) -> Bool {
        let scalars = context.unicodeScalars
        let count = scalars.count
        guard (1...maxCandidateCodePoints).contains(count) else { return false }
        for s in scalars where !isHanScalar(s) {
            return false
        }
        if count == 1, let first = scalars.first, commonSingleCharContexts.contains(first) {
            return false
        }
        return true
    }

    public static func isValidKey(context: String, candidate: String) -> Bool {
        guard isValidContext(context) else { return false }
        let scalars = candidate.unicodeScalars
        guard (1...maxCandidateCodePoints).contains(scalars.count) else { return false }
        for s in scalars where CharacterSet.controlCharacters.contains(s) {
            return false
        }
        return true
    }
}
