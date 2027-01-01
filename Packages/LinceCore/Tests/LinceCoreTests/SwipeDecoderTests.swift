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
}
