import XCTest
import CoreGraphics
@testable import LinceCore

final class SwipeDecoderTests: XCTestCase {
    private static func makeStandardKeyCenters(keyWidth: CGFloat = 34, gapH: CGFloat = 5, rowH: CGFloat = 44, gapV: CGFloat = 7) -> [String: CGPoint] {
        let rows = [
            Array("qwertyuiop"),
            Array("asdfghjkl"),
            Array("zxcvbnm"),
        ]
        let totalW = 10 * keyWidth + 9 * gapH
        var centers: [String: CGPoint] = [:]
        for (rIdx, row) in rows.enumerated() {
            let rowW = CGFloat(row.count) * keyWidth + CGFloat(row.count - 1) * gapH
            let startX = (totalW - rowW) / 2
            let cy = CGFloat(rIdx) * (rowH + gapV) + rowH / 2
            for (cIdx, ch) in row.enumerated() {
                let cx = startX + CGFloat(cIdx) * (keyWidth + gapH) + keyWidth / 2
                centers[String(ch)] = CGPoint(x: cx, y: cy)
            }
        }
        return centers
    }

    private static func synthPath(word: String, centers: [String: CGPoint], stepsPerSegment: Int = 6) -> [CGPoint] {
        let keys = word.map { centers[String($0)]! }
        guard keys.count >= 2 else { return keys }
        var pts: [CGPoint] = []
        for i in 0..<(keys.count - 1) {
            let a = keys[i]
            let b = keys[i + 1]
            for s in 0..<stepsPerSegment {
                let t = CGFloat(s) / CGFloat(stepsPerSegment)
                pts.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        pts.append(keys.last!)
        return pts
    }

    func testDecodesCommonChinesePinyinSwipes() {
        let centers = Self.makeStandardKeyCenters()
        let cases = ["nihao", "zhongguo", "shenme", "xianzai", "women"]
        for word in cases {
            let path = Self.synthPath(word: word, centers: centers)
            let results = PinyinSwipeDecoder.decode(
                points: path,
                keyCenters: centers,
                keyWidth: 34,
                prior: nil,
                maxResults: 5
            )
            XCTAssertFalse(results.isEmpty, "Expected non-empty swipe candidates for \(word)")
            let topPinyins = results.map(\.pinyin)
            XCTAssertTrue(
                topPinyins.contains(word),
                "Expected '\(word)' in top-5 decoded swipe candidates, got: \(topPinyins)"
            )
        }
    }

    func testDecodesNoisyAndOneHandSwipes() {
        // Narrow One-Hand mode key grid (keyWidth = 26, rowH = 44) with deterministic hand-tremor jitter
        let centers = Self.makeStandardKeyCenters(keyWidth: 26, gapH: 4, rowH: 44, gapV: 7)
        let cases = ["nihao", "zhongguo", "beijing", "keyi", "xiexie"]
        for word in cases {
            let clean = Self.synthPath(word: word, centers: centers, stepsPerSegment: 8)
            let noisy = clean.enumerated().map { idx, pt -> CGPoint in
                // Deterministic +-4pt jitter on interior points, +-2.5pt at start/end
                let amp: CGFloat = (idx == 0 || idx == clean.count - 1) ? 2.5 : 4.0
                let jx = CGFloat(((idx * 37) % 11) - 5) / 5.0 * amp
                let jy = CGFloat(((idx * 53) % 11) - 5) / 5.0 * amp
                return CGPoint(x: pt.x + jx, y: pt.y + jy)
            }
            let results = PinyinSwipeDecoder.decode(
                points: noisy,
                keyCenters: centers,
                keyWidth: 26,
                prior: nil,
                maxResults: 5
            )
            let topPinyins = results.map(\.pinyin)
            XCTAssertTrue(
                topPinyins.contains(word),
                "Expected '\(word)' in top-5 noisy one-hand swipe candidates, got: \(topPinyins)"
            )
        }
    }

    func testTwentyCommonWordsTop1AndTop3Accuracy() {
        let centers = Self.makeStandardKeyCenters()
        let words = [
            "nihao", "zhongguo", "shenme", "xianzai", "women",
            "beijing", "xiexie", "keyi", "meiyou", "zhidao",
            "jintian", "mingtian", "pengyou", "shijian", "gongzuo",
            "xuexi", "zaijian", "kuaile", "wenti", "xihuan",
        ]
        var top1Hits = 0
        var top3Hits = 0
        var misses: [String] = []

        for word in words {
            let path = Self.synthPath(word: word, centers: centers, stepsPerSegment: 6)
            let results = PinyinSwipeDecoder.decode(
                points: path,
                keyCenters: centers,
                keyWidth: 34,
                prior: nil,
                maxResults: 5
            )
            let topPinyins = results.map(\.pinyin)
            if topPinyins.first == word { top1Hits += 1 }
            if topPinyins.prefix(3).contains(word) {
                top3Hits += 1
            } else {
                misses.append("\(word)->\(topPinyins.prefix(3))")
            }
        }

        XCTAssertGreaterThanOrEqual(
            top3Hits,
            18,
            "Expected >= 18/20 words in Top-3 (got Top-1: \(top1Hits)/20, Top-3: \(top3Hits)/20, misses: \(misses))"
        )
    }
}
