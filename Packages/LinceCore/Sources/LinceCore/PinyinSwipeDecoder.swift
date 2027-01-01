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
        maxResults: Int = 5
    ) -> [DecodedCandidate] {
        guard points.count >= 2, keyWidth > 4, keyCenters.count >= 26 else { return [] }

        let totalLen = pathLength(points)
        guard totalLen >= keyWidth * 0.45 else { return [] }

        // 1. Resample into 24...56 evenly spaced points so corners and key centers are crisp
        let sampleCount = max(24, min(56, Int(totalLen / max(5, keyWidth * 0.25)) + 1))
        let resampled = resample(points: points, count: sampleCount)
        let m = resampled.count

        // 2. Precompute normalized distances from every sample point to every letter key
        let normScale = max(1.0, Double(keyWidth))
        var distTable: [[String: Double]] = Array(repeating: [:], count: m)
        var nearLettersAt: [[String]] = Array(repeating: [], count: m)
        for i in 0..<m {
            let p = resampled[i]
            var scored: [(String, Double)] = []
            scored.reserveCapacity(26)
            for (letter, center) in keyCenters {
                let dx = Double(p.x - center.x) / normScale
                let dy = (Double(p.y - center.y) / normScale) * 1.15
                let d = hypot(dx, dy)
                distTable[i][letter] = d
                if d <= 1.25 {
                    scored.append((letter, d))
                }
            }
            scored.sort { $0.1 < $1.1 }
            nearLettersAt[i] = Array(scored.prefix(4).map(\.0))
        }

        // 3. Detect directional corners (sharp turns >= ~35 deg) and cluster adjacent corner samples
        var rawCorner = Array(repeating: false, count: m)
        for i in 2..<(m - 2) {
            let v1x = resampled[i].x - resampled[i - 2].x
            let v1y = resampled[i].y - resampled[i - 2].y
            let v2x = resampled[i + 2].x - resampled[i].x
            let v2y = resampled[i + 2].y - resampled[i].y
            let len1 = hypot(v1x, v1y)
            let len2 = hypot(v2x, v2y)
            guard len1 > 2, len2 > 2 else { continue }
            let cosAngle = max(-1.0, min(1.0, Double((v1x * v2x + v1y * v2y) / (len1 * len2))))
            if cosAngle < 0.80 {
                rawCorner[i] = true
            }
        }
        // Collapse consecutive corner flags to the sharpest local peak
        var corners: [Int] = [0]
        var i = 2
        while i < m - 2 {
            if rawCorner[i] {
                var bestIdx = i
                var bestCos = 2.0
                var j = i
                while j < m - 2 && rawCorner[j] {
                    let v1x = resampled[j].x - resampled[j - 2].x
                    let v1y = resampled[j].y - resampled[j - 2].y
                    let v2x = resampled[j + 2].x - resampled[j].x
                    let v2y = resampled[j + 2].y - resampled[j].y
                    let c = Double((v1x * v2x + v1y * v2y) / max(0.001, hypot(v1x, v1y) * hypot(v2x, v2y)))
                    if c < bestCos {
                        bestCos = c
                        bestIdx = j
                    }
                    j += 1
                }
                if bestIdx - (corners.last ?? 0) >= 2 {
                    corners.append(bestIdx)
                }
                i = j
            } else {
                i += 1
            }
        }
        if (corners.last ?? -1) != m - 1 {
            corners.append(m - 1)
        }

        var isCorner = Array(repeating: false, count: m)
        for c in corners { isCorner[c] = true }

        // Next corner index strictly after `pos` (allows jumping freely across straight segments!)
        var nextCornerAfter = Array(repeating: m - 1, count: m)
        var cPtr = 0
        for pos in 0..<m {
            while cPtr < corners.count && corners[cPtr] <= pos {
                cPtr += 1
            }
            nextCornerAfter[pos] = (cPtr < corners.count) ? corners[cPtr] : (m - 1)
        }

        // 4. Corner-aware syllable Beam DP over resampled path positions [0 ..< m]
        struct BeamState {
            let pinyin: String
            let score: Double
            let syllableCount: Int
        }

        let beamWidth = 18
        var dp: [[String: BeamState]] = Array(repeating: [:], count: m)
        dp[0][""] = BeamState(pinyin: "", score: 0.0, syllableCount: 0)

        let maxSyllables = min(6, max(2, corners.count + 2))

        for startIdx in 0..<m {
            let states = dp[startIdx].values.sorted { $0.score < $1.score }.prefix(beamWidth)
            guard !states.isEmpty else { continue }

            // Gather candidate start positions for the next syllable:
            // Either right at `startIdx` (for pos 0) or from `startIdx - 1` (supports double letters
            // like `zhong`+`guo`) up to the next corner
            let searchWindowStart = (startIdx == 0) ? 0 : (startIdx - 1)
            let searchWindowEnd: Int
            if startIdx == 0 {
                searchWindowEnd = 0
            } else {
                searchWindowEnd = min(m - 1, nextCornerAfter[startIdx - 1] + 1)
            }

            // Deduplicate (firstLetter -> best matching position in [searchWindowStart ... searchWindowEnd])
            var bestStartPosForLetter: [String: (pos: Int, dist: Double)] = [:]
            for pos in searchWindowStart...searchWindowEnd {
                for letter in nearLettersAt[pos] {
                    let d = distTable[pos][letter] ?? 2.0
                    let eff = isCorner[pos] ? (d - 0.15) : d
                    if let prev = bestStartPosForLetter[letter] {
                        if eff < prev.dist {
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
                let startPenalty = (startIdx == 0) ? (firstDist * 2.5) : (firstDist * 1.1)
                guard let candidates = syllablesByFirstChar[firstLetter] else { continue }

                for syl in candidates {
                    guard let match = alignSyllable(
                        syl,
                        from: firstPos,
                        m: m,
                        distTable: distTable,
                        isCorner: isCorner,
                        nextCornerAfter: nextCornerAfter
                    ) else { continue }

                    let endIdx = match.endIdx
                    // Slight cost per syllable (0.55) prevents over-splitting long syllables
                    let sylCost = startPenalty + match.cost + 0.55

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
        var finalMap: [String: Double] = [:]
        let endWindowStart = max(0, m - 2)
        for pos in endWindowStart..<m {
            for st in dp[pos].values where !st.pinyin.isEmpty {
                let lastCh = String(st.pinyin.last!)
                let endDist = distTable[m - 1][lastCh] ?? 2.0
                var score = st.score + endDist * 2.5
                if let prior {
                    score += 0.14 * (prior.cost(st.pinyin) - 2.6 * Double(st.pinyin.count))
                }
                if let prev = finalMap[st.pinyin] {
                    finalMap[st.pinyin] = min(prev, score)
                } else {
                    finalMap[st.pinyin] = score
                }
            }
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

    /// Monotonically aligns `syl.chars[1...]` across straight segments without skipping corners.
    private static func alignSyllable(
        _ syl: SyllableEntry,
        from startIdx: Int,
        m: Int,
        distTable: [[String: Double]],
        isCorner: [Bool],
        nextCornerAfter: [Int]
    ) -> SyllableAlignment? {
        let count = syl.chars.count
        if count == 1 {
            return SyllableAlignment(endIdx: startIdx, cost: 0.0)
        }

        var cursor = startIdx
        var totalCost = 0.0
        for charIdx in 1..<count {
            let target = syl.chars[charIdx]
            // Allow gliding freely across straight segments up to 1 step past the next corner
            let searchEnd = min(m - 1, nextCornerAfter[cursor] + 1)
            var bestPos = -1
            var bestEff = 1.25
            for pos in cursor...searchEnd {
                let d = distTable[pos][target] ?? 9.0
                let eff = isCorner[pos] ? (d - 0.15) : d
                if eff < bestEff {
                    bestEff = eff
                    bestPos = pos
                }
            }
            guard bestPos != -1 else { return nil }
            let rawDist = distTable[bestPos][target] ?? 1.5
            totalCost += rawDist * 0.95
            if isCorner[bestPos] && rawDist < 0.45 {
                totalCost -= 0.35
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
