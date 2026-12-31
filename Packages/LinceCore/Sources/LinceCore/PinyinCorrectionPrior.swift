import Foundation

/// Immutable pinyin bigrams (`LCP1` binary format).
/// Only orders correction probes; Rime still decodes and scores every suggestion.
public final class PinyinCorrectionPrior: @unchecked Sendable {
    private let syllables: [String: Int]
    private let costs: [UInt16]

    private init(syllables: [String: Int], costs: [UInt16]) {
        self.syllables = syllables
        self.costs = costs
    }

    public func cost(_ raw: String) -> Double {
        let chars = Array(raw)
        let n = chars.count
        let width = syllables.count
        var paths = Array(repeating: [Int: Double](), count: n + 1)
        paths[0][0] = 0.0 // Row 0 contains unigram costs.

        for start in 0..<n {
            if paths[start].isEmpty { continue }
            if chars[start] == "'" {
                for (k, v) in paths[start] {
                    paths[start + 1][k] = min(paths[start + 1][k] ?? .infinity, v)
                }
                continue
            }
            let maxEnd = min(n, start + 6)
            for end in (start + 1)...maxEnd {
                let sub = String(chars[start..<end])
                guard let id = syllables[sub] else { continue }
                for (previous, score) in paths[start] {
                    let next = score + Double(costs[previous * width + id]) / 256.0
                    let existing = paths[end][id + 1] ?? .infinity
                    if next < existing {
                        paths[end][id + 1] = next
                    }
                }
            }
        }
        return paths[n].values.min() ?? .infinity
    }

    public static func load(from url: URL) throws -> PinyinCorrectionPrior {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> PinyinCorrectionPrior {
        var offset = 0
        func readUInt8() throws -> UInt8 {
            guard offset < data.count else { throw NSError(domain: "PinyinCorrectionPrior", code: 1) }
            let v = data[offset]
            offset += 1
            return v
        }
        func readUInt16BE() throws -> UInt16 {
            guard offset + 2 <= data.count else { throw NSError(domain: "PinyinCorrectionPrior", code: 2) }
            let v = (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
            offset += 2
            return v
        }
        func readUInt32BE() throws -> UInt32 {
            guard offset + 4 <= data.count else { throw NSError(domain: "PinyinCorrectionPrior", code: 3) }
            let v = (UInt32(data[offset]) << 24)
                | (UInt32(data[offset + 1]) << 16)
                | (UInt32(data[offset + 2]) << 8)
                | UInt32(data[offset + 3])
            offset += 4
            return v
        }

        let magic = try readUInt32BE()
        guard magic == 0x4c435031 else {
            throw NSError(domain: "PinyinCorrectionPrior", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid LCP1 header"])
        }
        let count = Int(try readUInt16BE())
        guard (1...512).contains(count) else {
            throw NSError(domain: "PinyinCorrectionPrior", code: 5)
        }

        var labels: [String: Int] = [:]
        labels.reserveCapacity(count)
        for id in 0..<count {
            let size = Int(try readUInt8())
            guard (1...6).contains(size), offset + size <= data.count else {
                throw NSError(domain: "PinyinCorrectionPrior", code: 6)
            }
            let slice = data[offset..<(offset + size)]
            offset += size
            guard slice.allSatisfy({ $0 >= 97 && $0 <= 122 }),
                  let str = String(bytes: slice, encoding: .ascii),
                  labels[str] == nil else {
                throw NSError(domain: "PinyinCorrectionPrior", code: 7)
            }
            labels[str] = id
        }

        let totalCosts = (count + 1) * count
        var costs = [UInt16]()
        costs.reserveCapacity(totalCosts)
        for _ in 0..<totalCosts {
            let c = try readUInt16BE()
            guard c <= 16384 else { throw NSError(domain: "PinyinCorrectionPrior", code: 8) }
            costs.append(c)
        }
        guard offset == data.count else {
            throw NSError(domain: "PinyinCorrectionPrior", code: 9, userInfo: [NSLocalizedDescriptionKey: "Trailing data"])
        }
        return PinyinCorrectionPrior(syllables: labels, costs: costs)
    }
}
