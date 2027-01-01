import Foundation

/// Frontend spelling edits mirroring Android's `PinyinCorrection`.
/// Generates ranked correction variants and formats the TSV payload for `engine-correction.cpp`.
public enum PinyinCorrection {
    public static let maxVariants = 96
    public static let maxFullPinyinVariants = 32
    private static let maxEdits = 3
    private static let syllableCost = 1.25

    private struct EditCosts {
        let duplicate: Double
        let deletion: Double
        let insertion: Double
        let nearbyDeletion: Double
        let transposition: Double
    }

    private static let doublePinyinCosts = EditCosts(
        duplicate: 2.0, deletion: 3.0, insertion: 3.5, nearbyDeletion: 3.0, transposition: 1.8
    )
    private static let fullPinyinCosts = EditCosts(
        duplicate: 1.0, deletion: 1.5, insertion: 1.75, nearbyDeletion: 1.25, transposition: 1.25
    )

    private static let supportedSchemas: Set<String> = [
        "lince", "double_pinyin", "double_pinyin_flypy", "double_pinyin_shoudao"
    ]

    public static func supports(schema: String) -> Bool {
        supportedSchemas.contains(schema)
    }

    public struct Variant: Equatable, Sendable {
        public let input: String
        public let cost: Double
        public let editCost: Double

        public init(input: String, cost: Double, editCost: Double? = nil) {
            self.input = input
            self.cost = cost
            self.editCost = editCost ?? cost
        }
    }

    private static let positions: [Character: (Double, Double)] = {
        var map: [Character: (Double, Double)] = [:]
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        for (rowIdx, row) in rows.enumerated() {
            for (colIdx, ch) in row.enumerated() {
                map[ch] = (Double(colIdx) + Double(rowIdx) * 0.5, Double(rowIdx))
            }
        }
        return map
    }()

    private static let alphabet: [Character] = Array("abcdefghijklmnopqrstuvwxyz")
    private static let vowels: Set<Character> = Set("aeiouv")

    private static func distance(_ a: Character, _ b: Character) -> Double {
        guard let p = positions[a], let q = positions[b] else { return .infinity }
        let dx = p.0 - q.0
        let dy = p.1 - q.1
        return dx * dx + dy * dy * 1.5
    }

    public static let relaxedHeader = "#relax-unsegmentable"
    public static let relaxedMinLength = 8
    public static let baseProbeCap = 2.0
    public static let relaxedProbeCap = 4.5
    public static let extraOver2Limit = 16

    public static func encodePayload(
        _ variants: [Variant],
        schema: String = "lince",
        raw: String = "",
        strength: AutocorrectionStrength = .standard
    ) -> String {
        guard !variants.isEmpty, strength != .off else { return "" }
        if schema != "lince" {
            return variants.map { String(format: "%@\t%.4f", $0.input, $0.editCost) }.joined(separator: "\n")
        }
        let activeBaseCap = strength.baseProbeCap
        let relaxed = strength != .conservative && !raw.isEmpty && raw.count >= relaxedMinLength && !isFullySegmentable(raw)
        let filtered: [Variant]
        if !relaxed {
            filtered = Array(variants.filter { $0.editCost <= activeBaseCap }.prefix(maxFullPinyinVariants))
        } else {
            let expensive = variants.enumerated()
                .filter { $0.element.editCost > activeBaseCap && $0.element.editCost <= relaxedProbeCap }
                .sorted { ($0.element.editCost, $0.offset) < ($1.element.editCost, $1.offset) }
                .prefix(extraOver2Limit)
                .map(\.offset)
            let selectedSet = Set(expensive)
            filtered = variants.enumerated()
                .filter { $0.element.editCost <= activeBaseCap || selectedSet.contains($0.offset) }
                .map(\.element)
        }
        guard !filtered.isEmpty else { return "" }
        let body = filtered.map { String(format: "%@\t%.4f", $0.input, $0.editCost) }.joined(separator: "\n")
        return relaxed ? "\(relaxedHeader)\n\(body)" : body
    }

    public static func isFullySegmentable(_ raw: String) -> Bool {
        let parts = raw.split(separator: "'", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        for part in parts {
            let s = String(part)
            guard !s.isEmpty else { return false }
            let chars = Array(s)
            let n = chars.count
            var dp = Array(repeating: false, count: n + 1)
            dp[0] = true
            for i in 0..<n where dp[i] {
                let maxLen = min(6, n - i)
                for len in 1...maxLen {
                    let sub = String(chars[i..<(i + len)])
                    if syllables.contains(sub) {
                        dp[i + len] = true
                    }
                }
            }
            if !dp[n] { return false }
        }
        return true
    }

    public static func rankedVariants(
        raw: String,
        schema: String,
        prior: PinyinCorrectionPrior? = nil
    ) -> [Variant] {
        let minLen = (schema == "lince") ? 3 : 2
        guard supports(schema: schema),
              raw.count >= minLen, raw.count <= 24,
              raw.allSatisfy({ ($0 >= "a" && $0 <= "z") || $0 == "'" }),
              raw.first != "'", raw.last != "'", !raw.contains("''") else {
            return []
        }

        let isDouble = (schema != "lince")
        if !isDouble {
            let variants = fullPinyinVariants(raw: raw)
            guard let prior, !variants.isEmpty else { return variants }
            let ranked = variants.map { v in
                let adjusted = v.editCost + 0.1 * (prior.cost(v.input) - 3.0 * Double(v.input.count))
                return Variant(input: v.input, cost: adjusted, editCost: v.editCost)
            }
            if ranked.count <= 1 { return ranked }
            return [ranked[0]] + ranked.dropFirst().sorted { $0.cost < $1.cost }
        }

        var edits: [String: Double] = [:]
        func add(_ value: String, _ cost: Double) {
            guard value != raw, (2...25).contains(value.count) else { return }
            let parts = value.split(separator: "'", omittingEmptySubsequences: false)
            if parts.contains(where: { $0.isEmpty || $0.count % 2 != 0 }) { return }
            edits[value] = min(edits[value] ?? .infinity, cost)
        }
        singleEdits(raw: raw, costs: doublePinyinCosts, add: add)
        return edits
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
            .prefix(maxVariants)
            .map { Variant(input: $0.key, cost: $0.value, editCost: $0.value) }
    }

    private static func singleEdits(raw: String, costs: EditCosts, add: (String, Double) -> Void) {
        let chars = Array(raw)
        let n = chars.count
        for i in 0..<n {
            let c = chars[i]
            if c == "'" { continue }
            let prev: Character? = i > 0 ? chars[i - 1] : nil
            let next: Character? = i + 1 < n ? chars[i + 1] : nil
            let duplicate = (prev == c || next == c)
            let nearby = costs.nearbyDeletion < costs.deletion
                && ((prev.map { distance(c, $0) <= 2.0 } ?? false)
                    || (next.map { distance(c, $0) <= 2.0 } ?? false))
            var removed = chars
            removed.remove(at: i)
            let delCost = duplicate ? costs.duplicate : (nearby ? costs.nearbyDeletion : costs.deletion)
            add(String(removed), delCost)

            if let nxt = next, nxt >= "a" && nxt <= "z", nxt != c {
                var swapped = chars
                swapped.swapAt(i, i + 1)
                add(String(swapped), costs.transposition)
            }
            for rep in alphabet {
                let d = distance(c, rep)
                if rep != c && d <= 2.0 {
                    var replaced = chars
                    replaced[i] = rep
                    add(String(replaced), 1.0 + (d - 1.0) * 0.5)
                }
            }
        }
        for i in 0...n {
            for c in alphabet {
                var inserted = chars
                inserted.insert(c, at: i)
                add(String(inserted), costs.insertion)
            }
        }
    }

    private struct SyllableEdit {
        let end: Int
        let text: String
        let cost: Double
        let edits: Int
    }

    private static func syllableEditCost(raw: [Character], target: [Character]) -> Double? {
        let common = min(raw.count, target.count)
        var first = 0
        while first < common && raw[first] == target[first] { first += 1 }

        func sameTail(_ rStart: Int, _ tStart: Int) -> Bool {
            var i = rStart
            var j = tStart
            while i < raw.count && j < target.count {
                if raw[i] != target[j] { return false }
                i += 1
                j += 1
            }
            return i == raw.count && j == target.count
        }

        switch raw.count - target.count {
        case 0:
            if first == common { return nil }
            let d = distance(raw[first], target[first])
            if d <= 2.0 && sameTail(first + 1, first + 1) {
                return 1.0 + (d - 1.0) * 0.5
            } else if first + 1 < common
                && raw[first] == target[first + 1]
                && raw[first + 1] == target[first]
                && sameTail(first + 2, first + 2) {
                return fullPinyinCosts.transposition
            }
            return nil
        case 1:
            guard sameTail(first + 1, first) else { return nil }
            let c = raw[first]
            let prev: Character? = first > 0 ? raw[first - 1] : nil
            let next: Character? = first + 1 < raw.count ? raw[first + 1] : nil
            if prev == c || next == c { return fullPinyinCosts.duplicate }
            if (prev.map { distance(c, $0) <= 2.0 } ?? false) || (next.map { distance(c, $0) <= 2.0 } ?? false) {
                return fullPinyinCosts.nearbyDeletion
            }
            return fullPinyinCosts.deletion
        case -1:
            return sameTail(first, first + 1) ? fullPinyinCosts.insertion : nil
        default:
            return nil
        }
    }

    private static func fullPinyinVariants(raw: String) -> [Variant] {
        let chars = Array(raw)
        let n = chars.count
        var paths = Array(repeating: Array(repeating: [String: Double](), count: maxEdits + 1), count: n + 1)
        paths[0][0][""] = 0.0

        for start in 0..<n {
            var matches: [SyllableEdit] = []
            if chars[start] == "'" {
                matches.append(SyllableEdit(end: start + 1, text: "'", cost: 0.0, edits: 0))
            } else {
                var boundary = n
                for k in start..<n where chars[k] == "'" {
                    boundary = k
                    break
                }
                let maxEnd = min(boundary, start + 7)
                for end in (start + 1)...maxEnd {
                    let partChars = Array(chars[start..<end])
                    let part = String(partChars)
                    let partIsValid = syllables.contains(part)
                    if partIsValid {
                        matches.append(SyllableEdit(end: end, text: part, cost: syllableCost, edits: 0))
                    }
                    let minL = max(1, partChars.count - 1)
                    let maxL = partChars.count + 1
                    for length in minL...maxL {
                        guard let candidates = syllablesByLengthChars[length] else { continue }
                        for (valueStr, valueChars) in candidates {
                            guard let cost = syllableEditCost(raw: partChars, target: valueChars) else { continue }
                            var initialCost = 0.0
                            if partChars[0] != valueChars[0] {
                                initialCost += partIsValid ? 0.125 : (partChars.count <= 2 ? 0.0625 : 0.0)
                                if !vowels.contains(partChars[0]) && vowels.contains(valueChars[0]) {
                                    initialCost += 0.25
                                }
                            }
                            matches.append(SyllableEdit(end: end, text: valueStr, cost: cost + initialCost + syllableCost, edits: 1))
                        }
                    }
                }
            }

            for used in 0...maxEdits {
                if paths[start][used].isEmpty { continue }
                let best = paths[start][used]
                    .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
                    .prefix(maxFullPinyinVariants)
                for (prefix, cost) in best {
                    for m in matches {
                        let nextUsed = used + m.edits
                        if nextUsed > maxEdits || prefix.count + m.text.count > 25 { continue }
                        let value = prefix + m.text
                        let nextCost = cost + m.cost
                        let existing = paths[m.end][nextUsed][value] ?? .infinity
                        if nextCost < existing {
                            paths[m.end][nextUsed][value] = nextCost
                        }
                    }
                }
                paths[start][used].removeAll(keepingCapacity: false)
            }
        }

        var results: [String: Double] = [:]
        for bucket in paths[n] {
            for (value, cost) in bucket where value != raw && (2...25).contains(value.count) {
                results[value] = min(results[value] ?? .infinity, cost)
            }
        }
        return results
            .sorted { ($0.value, $0.key) < ($1.value, $1.key) }
            .prefix(maxFullPinyinVariants)
            .map { Variant(input: $0.key, cost: $0.value, editCost: keyboardEditCost(raw: chars, target: Array($0.key))) }
    }

    private static func keyboardEditCost(raw: [Character], target: [Character]) -> Double {
        let costs = fullPinyinCosts
        let m = raw.count
        let n = target.count
        var dp = Array(repeating: Array(repeating: Double.infinity, count: n + 1), count: m + 1)
        dp[0][0] = 0.0

        func deletion(_ i: Int) -> Double {
            let c = raw[i]
            if c == "'" { return .infinity }
            let prev: Character? = i > 0 ? raw[i - 1] : nil
            let next: Character? = i + 1 < m ? raw[i + 1] : nil
            if prev == c || next == c { return costs.nearbyDeletion }
            if (prev.map { distance(c, $0) <= 2.0 } ?? false) || (next.map { distance(c, $0) <= 2.0 } ?? false) {
                return costs.nearbyDeletion
            }
            return costs.deletion
        }

        for i in 0...m {
            for j in 0...n {
                let cost = dp[i][j]
                if cost.isInfinite { continue }
                if i < m {
                    dp[i + 1][j] = min(dp[i + 1][j], cost + deletion(i))
                }
                if j < n && target[j] != "'" {
                    dp[i][j + 1] = min(dp[i][j + 1], cost + costs.insertion)
                }
                if i < m && j < n {
                    let d = distance(raw[i], target[j])
                    let sub = (raw[i] == target[j]) ? 0.0 : (d <= 2.0 ? 1.0 + (d - 1.0) * 0.5 : .infinity)
                    dp[i + 1][j + 1] = min(dp[i + 1][j + 1], cost + sub)
                    if i + 1 < m && j + 1 < n && raw[i] != "'" && raw[i + 1] != "'"
                        && raw[i] == target[j + 1] && raw[i + 1] == target[j] {
                        dp[i + 2][j + 2] = min(dp[i + 2][j + 2], cost + costs.transposition)
                    }
                }
            }
        }
        return dp[m][n]
    }

    public static let syllables: Set<String> = Set("""
        a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu
        ca cai can cang cao ce cen ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu cuan cui cun cuo
        da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo e ei en eng er
        fa fan fang fei fen feng fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo
        ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo
        ji jia jian jiang jiao jie jin jing jiong jiu ju juan jue jun ka kai kan kang kao ke kei ken keng kong kou ku kua kuai kuan kuang kui kun kuo
        la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan lun luo lv lve lue
        ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu
        na nai nan nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nuo nv nve nue
        o ou pa pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu
        qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun ran rang rao re ren reng ri rong rou ru ruan rui run ruo
        sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui sun suo
        ta tai tan tang tao te teng ti tian tiao tie ting tong tou tu tuan tui tun tuo
        wa wai wan wang wei wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun
        ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun
        za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    private static let syllablesByLengthChars: [Int: [(String, [Character])]] = {
        var map: [Int: [(String, [Character])]] = [:]
        for s in syllables {
            let chars = Array(s)
            map[chars.count, default: []].append((s, chars))
        }
        return map
    }()
}
