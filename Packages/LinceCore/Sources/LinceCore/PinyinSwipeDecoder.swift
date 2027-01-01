import Foundation
import CoreGraphics

/// Offline geometric + Mandarin syllable-beam decoder for 26-key QWERTY glide/swipe typing.
///
/// Resamples the touch polyline, detects directional corners (anchor points), and runs a
/// corner-aware syllable beam search across all legal Mandarin pinyin syllables. Straight
/// segments between keys can be traversed freely without hallucinating filler syllables,
/// while sharp corners act as strong letter anchors.
public enum PinyinSwipeDecoder {
    public struct DecodedCandidate: Equatable, Sendable {
        public let pinyin: String
        public let score: Double
    }

    private struct SyllableEntry {
        let text: String
        let chars: [String]
        let firstChar: String
    }

    private static let allSyllables: [SyllableEntry] = {
        PinyinCorrection.syllables.sorted().map { s in
            let chars = s.map(String.init)
            return SyllableEntry(text: s, chars: chars, firstChar: chars.first ?? "")
        }
    }()

    private static let syllablesByFirstChar: [String: [SyllableEntry]] = {
        var map: [String: [SyllableEntry]] = [:]
        for entry in allSyllables {
            map[entry.firstChar, default: []].append(entry)
        }
        return map
    }()

    public static func decode(
        points: [CGPoint],
        keyCenters: [String: CGPoint],
        keyWidth: CGFloat,
        prior: PinyinCorrectionPrior? = nil,
        maxResults: Int = 3
    ) -> [DecodedCandidate] {
        guard points.count >= 3, keyWidth > 4, keyCenters.count >= 26 else { return [] }

        let totalLen = pathLength(points)
        guard totalLen >= keyWidth * 0.45 else { return [] }

        // Infer vertical row spacing directly from actual key frames (handles compact/comfortable/iPad/one-hand)
        let keyHeight: CGFloat = {
            if let q = keyCenters["q"], let a = keyCenters["a"], abs(a.y - q.y) > 8 {
                return abs(a.y - q.y)
            }
            return keyWidth * 1.42
        }()

        // Pre-pack 26 key centers into a fixed deterministic array (eliminates per-sample Dictionary hashing)
        let keyArray: [(letter: String, x: Double, y: Double)] = keyCenters
            .map { ($0.key, Double($0.value.x), Double($0.value.y)) }
            .sorted { $0.letter < $1.letter }

        // 1. Dynamically cap resample density to 24...48 points based on stroke length
        let sampleCount = max(24, min(48, Int(totalLen / max(5.5, keyWidth * 0.28)) + 1))
        let resampled = resample(points: points, count: sampleCount)
        let m = resampled.count

        // 2. Precompute anisotropic normalized distances (dx / keyW, dy / keyH)
        let normX = max(1.0, Double(keyWidth))
        let normY = max(1.0, Double(keyHeight))
        var distTable: [[String: Double]] = Array(repeating: [:], count: m)
        var nearLettersAt: [[String]] = Array(repeating: [], count: m)
        for i in 0..<m {
            let px = Double(resampled[i].x)
            let py = Double(resampled[i].y)
            var scored: [(String, Double)] = []
            scored.reserveCapacity(8)
            var rowDist: [String: Double] = Dictionary(minimumCapacity: 26)
            for k in keyArray {
                let dx = (px - k.x) / normX
                let dy = (py - k.y) / normY
                let d = hypot(dx, dy)
                rowDist[k.letter] = d
                if d <= 1.20 {
                    scored.append((k.letter, d))
                }
            }
            distTable[i] = rowDist
            scored.sort { $0.1 < $1.1 }
            nearLettersAt[i] = Array(scored.prefix(4).map(\.0))
        }

        // 3. Noise-resistant directional corner detection:
        //    Measure turn angles on a 1-pass smoothed copy so finger tremor along straight segments
        //    never creates fake micro-corners, while keeping unsmoothed `resampled` for exact key distances.
        var anglePts = resampled
        if m >= 5 {
            for i in 1..<(m - 1) {
                anglePts[i] = CGPoint(
                    x: resampled[i - 1].x * 0.25 + resampled[i].x * 0.5 + resampled[i + 1].x * 0.25,
                    y: resampled[i - 1].y * 0.25 + resampled[i].y * 0.5 + resampled[i + 1].y * 0.25
                )
            }
        }
        let cornerWin = 2
        var rawCorner = Array(repeating: false, count: m)
        var cornerCos = Array(repeating: 1.0, count: m)
        if m > cornerWin * 2 + 1 {
            for i in cornerWin..<(m - cornerWin) {
                let v1x = anglePts[i].x - anglePts[i - cornerWin].x
                let v1y = anglePts[i].y - anglePts[i - cornerWin].y
                let v2x = anglePts[i + cornerWin].x - anglePts[i].x
                let v2y = anglePts[i + cornerWin].y - anglePts[i].y
                let len1 = hypot(v1x, v1y)
                let len2 = hypot(v2x, v2y)
                guard len1 > 2, len2 > 2 else { continue }
                let cosAngle = max(-1.0, min(1.0, Double((v1x * v2x + v1y * v2y) / (len1 * len2))))
                cornerCos[i] = cosAngle
                if cosAngle < 0.78 {
                    rawCorner[i] = true
                }
            }
        }
        // Collapse consecutive corner flags to the sharpest local turning point
        var corners: [Int] = [0]
        var idx = cornerWin
        while idx < m - cornerWin {
            if rawCorner[idx] {
                var bestIdx = idx
                var bestCos = 2.0
                var j = idx
                while j < m - cornerWin && rawCorner[j] {
                    if cornerCos[j] < bestCos {
                        bestCos = cornerCos[j]
                        bestIdx = j
                    }
                    j += 1
                }
                if bestIdx - (corners.last ?? 0) >= 2 {
                    corners.append(bestIdx)
                }
                idx = j
            } else {
                idx += 1
            }
        }
        if (corners.last ?? -1) != m - 1 {
            corners.append(m - 1)
        }

        var isCorner = Array(repeating: false, count: m)
        for c in corners {
            isCorner[c] = true
        }
        let interiorCorners = corners.filter { $0 > 1 && $0 < m - 2 }

        // Next corner index strictly after `pos`
        var nextCornerAfter = Array(repeating: m - 1, count: m)
        var cPtr = 0
        for pos in 0..<m {
            while cPtr < corners.count && corners[cPtr] <= pos {
                cPtr += 1
            }
            nextCornerAfter[pos] = (cPtr < corners.count) ? corners[cPtr] : (m - 1)
        }

        // Prefix count of interior corners strictly before `pos` for O(1) skipped-corner penalty
        var interiorCornersBefore = Array(repeating: 0, count: m + 1)
        var runningCorners = 0
        var icPtr = 0
        for pos in 0...m {
            while icPtr < interiorCorners.count && interiorCorners[icPtr] < pos {
                runningCorners += 1
                icPtr += 1
            }
            interiorCornersBefore[pos] = runningCorners
        }

        @inline(__always)
        func missedCornerPenalty(from a: Int, to b: Int) -> Double {
            guard b > a + 3 else { return 0.0 }
            let count = max(0, interiorCornersBefore[max(0, b - 1)] - interiorCornersBefore[min(m, a + 2)])
            return Double(count) * 0.45
        }

        @inline(__always)
        func letterMatchCost(_ d: Double) -> Double {
            if d <= 0.65 {
                return d * 0.95
            }
            return 0.6175 + (d - 0.65) * 1.65
        }

        // 4. Corner-aware syllable Beam DP over resampled path positions [0 ..< m]
        struct BeamState {
            let pinyin: String
            let score: Double
            let syllableCount: Int
        }

        let beamWidth = 24
        var dp: [[String: BeamState]] = Array(repeating: [:], count: m)
        dp[0][""] = BeamState(pinyin: "", score: 0.0, syllableCount: 0)

        let maxSyllables = min(6, max(2, corners.count + 2))

        for startIdx in 0..<m {
            let states = dp[startIdx].values.sorted { $0.score < $1.score }.prefix(beamWidth)
            guard !states.isEmpty else { continue }

            let searchWindowStart = (startIdx == 0) ? 0 : (startIdx - 1)
            let searchWindowEnd: Int
            if startIdx == 0 {
                searchWindowEnd = 0
            } else {
                searchWindowEnd = min(m - 1, nextCornerAfter[startIdx - 1] + 1)
            }

            var bestStartPosForLetter: [String: (pos: Int, eff: Double)] = [:]
            for pos in searchWindowStart...searchWindowEnd {
                let skipPen = (startIdx == 0) ? 0.0 : missedCornerPenalty(from: startIdx - 1, to: pos)
                for letter in nearLettersAt[pos] {
                    let d = distTable[pos][letter] ?? 2.0
                    let eff = letterMatchCost(d) + skipPen - (isCorner[pos] && d < 0.42 ? 0.18 : 0.0)
                    if let prev = bestStartPosForLetter[letter] {
                        if eff < prev.eff {
                            bestStartPosForLetter[letter] = (pos, eff)
                        }
                    } else {
                        bestStartPosForLetter[letter] = (pos, eff)
                    }
                }
            }

            for (firstLetter, startMatch) in bestStartPosForLetter {
                let firstPos = startMatch.pos
                let firstDist = distTable[firstPos][firstLetter] ?? 2.0
                let startPenalty = (startIdx == 0)
                    ? (firstDist * 2.5)
                    : (letterMatchCost(firstDist) * 1.1 + missedCornerPenalty(from: startIdx - 1, to: firstPos))
                guard let candidates = syllablesByFirstChar[firstLetter] else { continue }

                for syl in candidates {
                    guard let match = alignSyllable(
                        syl,
                        from: firstPos,
                        m: m,
                        distTable: distTable,
                        isCorner: isCorner,
                        nextCornerAfter: nextCornerAfter,
                        missedCornerPenalty: missedCornerPenalty,
                        letterMatchCost: letterMatchCost
                    ) else { continue }

                    let endIdx = match.endIdx
                    let sylCost = startPenalty + match.cost + 0.50

                    let nextIdx = (endIdx >= m - 1) ? (m - 1) : (endIdx + 1)
                    for st in states {
                        if st.syllableCount >= maxSyllables { continue }
                        let nextPinyin = st.pinyin + syl.text
                        if nextPinyin.count > 24 { continue }
                        let totalScore = st.score + sylCost
                        if let existing = dp[nextIdx][nextPinyin] {
                            if totalScore < existing.score {
                                dp[nextIdx][nextPinyin] = BeamState(
                                    pinyin: nextPinyin,
                                    score: totalScore,
                                    syllableCount: st.syllableCount + 1
                                )
                            }
                        } else {
                            dp[nextIdx][nextPinyin] = BeamState(
                                pinyin: nextPinyin,
                                score: totalScore,
                                syllableCount: st.syllableCount + 1
                            )
                        }
                    }
                }
            }
        }

        // 5. Collect completed paths reaching the end of the stroke
        var geoMap: [String: Double] = [:]
        let endWindowStart = max(0, m - 2)
        for pos in endWindowStart..<m {
            for st in dp[pos].values where !st.pinyin.isEmpty {
                let lastCh = String(st.pinyin.last!)
                let endDist = distTable[m - 1][lastCh] ?? 2.0
                let geoScore = st.score + endDist * 2.5
                if let prev = geoMap[st.pinyin] {
                    geoMap[st.pinyin] = min(prev, geoScore)
                } else {
                    geoMap[st.pinyin] = geoScore
                }
            }
        }

        // Only allow language-model prior to break close geometric ties (within bestGeo + 1.2),
        // clamped so common words never override a clearly distinct gesture.
        let bestGeo = geoMap.values.min() ?? 0.0
        var finalMap: [String: Double] = [:]
        finalMap.reserveCapacity(geoMap.count)
        for (pinyin, geoScore) in geoMap {
            var score = geoScore
            if let prior, geoScore <= bestGeo + 1.2 {
                let rawPrior = 0.14 * (prior.cost(pinyin) - 2.6 * Double(pinyin.count))
                score += max(-0.85, min(0.85, rawPrior))
            }
            finalMap[pinyin] = score
        }

        return finalMap
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
            .prefix(maxResults)
            .map { DecodedCandidate(pinyin: $0.key, score: $0.value) }
    }

    private struct SyllableAlignment {
        let endIdx: Int
        let cost: Double
    }

    /// Monotonically aligns `syl.chars[1...]` across straight segments while penalizing skipped corners.
    private static func alignSyllable(
        _ syl: SyllableEntry,
        from startIdx: Int,
        m: Int,
        distTable: [[String: Double]],
        isCorner: [Bool],
        nextCornerAfter: [Int],
        missedCornerPenalty: (Int, Int) -> Double,
        letterMatchCost: (Double) -> Double
    ) -> SyllableAlignment? {
        let count = syl.chars.count
        if count == 1 {
            return SyllableAlignment(endIdx: startIdx, cost: 0.0)
        }

        var cursor = startIdx
        var totalCost = 0.0
        for charIdx in 1..<count {
            let target = syl.chars[charIdx]
            let searchEnd = min(m - 1, nextCornerAfter[cursor] + 1)
            var bestPos = -1
            var bestObj = 1.45
            var bestRawDist = 2.0
            for pos in cursor...searchEnd {
                let d = distTable[pos][target] ?? 9.0
                guard d <= 1.20 else { continue }
                let cornerBonus = (isCorner[pos] && d < 0.42) ? -0.32 : 0.0
                let obj = letterMatchCost(d) + missedCornerPenalty(cursor, pos) + cornerBonus
                if obj < bestObj {
                    bestObj = obj
                    bestPos = pos
                    bestRawDist = d
                }
            }
            guard bestPos != -1 else { return nil }
            totalCost += letterMatchCost(bestRawDist) + missedCornerPenalty(cursor, bestPos)
            if isCorner[bestPos] && bestRawDist < 0.42 {
                totalCost -= 0.32
            }
            cursor = bestPos
        }
        return SyllableAlignment(endIdx: cursor, cost: totalCost)
    }

    private static func pathLength(_ points: [CGPoint]) -> CGFloat {
        var total: CGFloat = 0
        for i in 1..<points.count {
            total += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        return total
    }

    private static func resample(points: [CGPoint], count: Int) -> [CGPoint] {
        guard points.count >= 2, count >= 2 else { return points }
        let total = pathLength(points)
        guard total > 0 else { return Array(repeating: points[0], count: count) }
        let step = total / CGFloat(count - 1)
        var out: [CGPoint] = [points[0]]
        out.reserveCapacity(count)

        var accum: CGFloat = 0
        var prev = points[0]
        var i = 1
        while i < points.count && out.count < count {
            let cur = points[i]
            let seg = hypot(cur.x - prev.x, cur.y - prev.y)
            if accum + seg >= step {
                let t = (step - accum) / max(seg, 0.0001)
                let nx = prev.x + t * (cur.x - prev.x)
                let ny = prev.y + t * (cur.y - prev.y)
                let np = CGPoint(x: nx, y: ny)
                out.append(np)
                prev = np
                accum = 0
            } else {
                accum += seg
                prev = cur
                i += 1
            }
        }
        while out.count < count {
            out.append(points.last!)
        }
        return out
    }
}
