import Foundation
#if canImport(CoreText)
import CoreText
#endif

/// Checks whether a candidate string can be rendered by the system's Chinese font cascade
/// without producing missing-glyph `[?]` tofu boxes (e.g. CJK Extension C–I characters not
/// present in iOS system fonts).
public enum GlyphRenderability {
    #if canImport(CoreText)
    private static let baseFont: CTFont = CTFontCreateUIFontForLanguage(.system, 19, "zh-Hans" as CFString)
        ?? CTFontCreateWithName("PingFangSC-Regular" as CFString, 19, nil)
    #endif

    public static func isRenderable(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        // Fast path: standard ASCII and BMP CJK Unified Ideographs (U+4E00...U+9FFF) are always renderable
        var needsFontCheck = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v >= 0x20000 || (v >= 0x3400 && v <= 0x4DBF) || (v >= 0xF900 && v <= 0xFAFF) {
                needsFontCheck = true
                break
            }
        }
        guard needsFontCheck else { return true }

        #if canImport(CoreText)
        let cfStr = text as CFString
        let length = CFStringGetLength(cfStr)
        var offset = 0
        while offset < length {
            let c0 = CFStringGetCharacterAtIndex(cfStr, offset)
            let isSurrogatePair = (c0 >= 0xD800 && c0 <= 0xDBFF && offset + 1 < length)
            let unitLen = isSurrogatePair ? 2 : 1
            let range = CFRange(location: offset, length: unitLen)
            let fallbackFont = CTFontCreateForString(baseFont, cfStr, range)
            var chars: [UniChar] = [c0]
            if isSurrogatePair {
                chars.append(CFStringGetCharacterAtIndex(cfStr, offset + 1))
            }
            var glyphs: [CGGlyph] = Array(repeating: 0, count: unitLen)
            let ok = CTFontGetGlyphsForCharacters(fallbackFont, &chars, &glyphs, unitLen)
            if !ok || glyphs[0] == 0 {
                return false
            }
            offset += unitLen
        }
        return true
        #else
        return true
        #endif
    }
}
import CDirectRime

/// Known schema identifiers supported by rime-lince-ios.
public enum LinceSchemaId: String, CaseIterable, Codable, Sendable, Identifiable {
    case fullPinyin = "lince"
    case naturalDoublePinyin = "double_pinyin"
    case flypyDoublePinyin = "double_pinyin_flypy"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fullPinyin: return "全拼"
        case .naturalDoublePinyin: return "自然码双拼"
        case .flypyDoublePinyin: return "小鹤双拼"
        }
    }

    public var subtitle: String {
        switch self {
        case .fullPinyin: return "26 键全拼 · 混输与纠错"
        case .naturalDoublePinyin: return "26 键自然码双拼"
        case .flypyDoublePinyin: return "26 键小鹤双拼"
        }
    }

    public var isDoublePinyin: Bool {
        self != .fullPinyin
    }
}

public struct CandidateItem: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let text: String
    public let comment: String
    public let label: String
    public let pageLocalIndex: Int
    public let globalIndex: Int
    public let isCorrection: Bool
    public let isHighlighted: Bool

    public init(
        text: String,
        comment: String,
        label: String,
        pageLocalIndex: Int,
        globalIndex: Int,
        isCorrection: Bool,
        isHighlighted: Bool
    ) {
        self.id = "\(globalIndex):\(text):\(isCorrection ? 1 : 0)"
        self.text = text
        self.comment = comment
        self.label = label
        self.pageLocalIndex = pageLocalIndex
        self.globalIndex = globalIndex
        self.isCorrection = isCorrection
        self.isHighlighted = isHighlighted
    }
}

public struct RimeSnapshot: Equatable, Sendable {
    public let generation: Int64
    public let revision: Int64
    public let optionsRevision: Int64
    public let handled: Bool
    public let ascii: Bool
    public let lastPage: Bool
    public let gate: Int
    public let cursor: Int
    public let page: Int
    public let highlighted: Int
    public let commit: String
    public let preedit: String
    public let schema: String
    public let schemaName: String
    public let preview: String
    public let candidates: [String]
    public let comments: [String]
    public let tabs: [String]
    public let labels: [String]
    public let hostContextAllowed: Bool
    public let hostContextPolicyRevision: Int64

    public init(native s: DRSnapshot) {
        self.generation = s.generation
        self.revision = s.revision
        self.optionsRevision = s.optionsRevision
        self.handled = s.handled
        self.ascii = s.ascii
        self.lastPage = s.lastPage
        self.gate = s.gate.rawValue
        self.cursor = Int(s.cursor)
        self.page = Int(s.page)
        self.highlighted = Int(s.highlighted)
        self.commit = s.commit
        self.preedit = s.preedit
        self.schema = s.schema
        self.schemaName = s.schemaName
        self.preview = s.preview
        self.candidates = s.candidates
        self.comments = s.comments
        self.tabs = s.tabs
        self.labels = s.labels
        self.hostContextAllowed = s.hostContextAllowed
        self.hostContextPolicyRevision = s.hostContextPolicyRevision
    }

    public var isReady: Bool { gate == DRGate.ready.rawValue }
    public var isComposing: Bool { !preedit.isEmpty }
    public var isPredicting: Bool { preedit.isEmpty && !candidates.isEmpty }
}

public struct RimePresentation: Equatable, Sendable {
    public let snapshot: RimeSnapshot
    public let preeditText: String
    public let preeditCaretOffset: Int
    /// Ranges in `preeditText` (UTF-16 offsets) that represent corrected letters (rendered italic).
    public let correctedRanges: [NSRange]
    public let candidates: [CandidateItem]
    public let isDoublePinyin: Bool
    public let isPredicting: Bool
    public let hasCorrection: Bool
    /// Mapping from displayed index -> native page-local index when personal context reranking reorders candidates.
    public let personalOrderMap: [Int]?

    public init(
        snapshot: RimeSnapshot,
        preeditText: String,
        preeditCaretOffset: Int,
        correctedRanges: [NSRange],
        candidates: [CandidateItem],
        isDoublePinyin: Bool,
        isPredicting: Bool,
        hasCorrection: Bool,
        personalOrderMap: [Int]?
    ) {
        self.snapshot = snapshot
        self.preeditText = preeditText
        self.preeditCaretOffset = preeditCaretOffset
        self.correctedRanges = correctedRanges
        self.candidates = candidates
        self.isDoublePinyin = isDoublePinyin
        self.isPredicting = isPredicting
        self.hasCorrection = hasCorrection
        self.personalOrderMap = personalOrderMap
    }

    public static let empty = RimePresentation(
        snapshot: RimeSnapshot(native: DRSnapshot()),
        preeditText: "",
        preeditCaretOffset: 0,
        correctedRanges: [],
        candidates: [],
        isDoublePinyin: false,
        isPredicting: false,
        hasCorrection: false,
        personalOrderMap: nil
    )
}

/// Stateless presentation transformer mirroring Android's `DirectRimePresentation`.
public enum DirectRimePresentation {
    private static let doublePinyinSchemas: Set<String> = [
        "double_pinyin",
        "double_pinyin_14",
        "double_pinyin_flypy",
        "double_pinyin_flypy_14",
        "double_pinyin_shoudao",
    ]

    /// Correction comment prefix produced by `engine-correction.cpp`: `"纠错 · <corrected_spelling>"`.
    private static let correctionPrefix = "纠错 · "

    public static func transform(
        snapshot: RimeSnapshot,
        pageSize: Int = 5,
        correctedDiffRanges: [NSRange] = [],
        personalOrder: [Int]? = nil
    ) -> RimePresentation {
        let isDouble = doublePinyinSchemas.contains(snapshot.schema)
        let baseOffset = max(0, snapshot.page) * max(1, pageSize)

        var rawItems: [CandidateItem] = []
        rawItems.reserveCapacity(snapshot.candidates.count)
        var anyCorrection = false
        var highlightedCorrectionSpelling: String?

        for i in 0..<snapshot.candidates.count {
            let text = snapshot.candidates[i]
            let rawComment = i < snapshot.comments.count ? snapshot.comments[i] : ""
            let label = i < snapshot.labels.count ? snapshot.labels[i] : "\(i + 1)"

            let (cleanComment, isCorr, corrSpelling) = parseComment(rawComment, hideForDoublePinyin: isDouble)
            if isCorr {
                anyCorrection = true
                if i == snapshot.highlighted || (highlightedCorrectionSpelling == nil && i == 0) {
                    highlightedCorrectionSpelling = corrSpelling
                }
            }

            rawItems.append(
                CandidateItem(
                    text: text,
                    comment: cleanComment,
                    label: label,
                    pageLocalIndex: i,
                    globalIndex: baseOffset + i,
                    isCorrection: isCorr,
                    isHighlighted: i == snapshot.highlighted
                )
            )
        }

        let orderedItems: [CandidateItem]
        let effectiveMap: [Int]?
        let isValidPermutation: Bool = {
            guard let personalOrder, personalOrder.count == rawItems.count, !anyCorrection else {
                return false
            }
            var seen = Set<Int>()
            seen.reserveCapacity(rawItems.count)
            for idx in personalOrder {
                guard idx >= 0 && idx < rawItems.count && seen.insert(idx).inserted else {
                    return false
                }
            }
            return true
        }()
        if let personalOrder, isValidPermutation {
            orderedItems = personalOrder.enumerated().map { displayIdx, nativeIdx in
                let item = rawItems[nativeIdx]
                return CandidateItem(
                    text: item.text,
                    comment: item.comment,
                    label: item.label,
                    pageLocalIndex: item.pageLocalIndex,
                    globalIndex: item.globalIndex,
                    isCorrection: item.isCorrection,
                    isHighlighted: displayIdx == 0
                )
            }
            effectiveMap = personalOrder
        } else {
            orderedItems = rawItems
            effectiveMap = nil
        }

        let visibleItems = orderedItems.filter { GlyphRenderability.isRenderable($0.text) }
        let finalItems = visibleItems.isEmpty ? orderedItems : visibleItems

        let preeditText = snapshot.preedit
        let caret = max(0, min(snapshot.cursor, preeditText.utf8.count))
        let computedRanges: [NSRange]
        if !correctedDiffRanges.isEmpty {
            computedRanges = correctedDiffRanges
        } else if let target = highlightedCorrectionSpelling {
            computedRanges = computePreeditDiffRanges(preedit: preeditText, corrected: target)
        } else {
            computedRanges = []
        }

        return RimePresentation(
            snapshot: snapshot,
            preeditText: preeditText,
            preeditCaretOffset: caret,
            correctedRanges: anyCorrection ? computedRanges : [],
            candidates: finalItems,
            isDoublePinyin: isDouble,
            isPredicting: snapshot.isPredicting,
            hasCorrection: anyCorrection,
            personalOrderMap: effectiveMap
        )
    }

    private static func parseComment(_ raw: String, hideForDoublePinyin: Bool) -> (String, Bool, String?) {
        var comment = raw
        var isCorrection = false
        var correctedSpelling: String?

        if comment.hasPrefix(correctionPrefix) {
            isCorrection = true
            correctedSpelling = String(comment.dropFirst(correctionPrefix.count))
            return ("", true, correctedSpelling)
        }
        if let range = comment.range(of: "LC1:") {
            comment = String(comment[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        if hideForDoublePinyin {
            return ("", isCorrection, correctedSpelling)
        }
        return (comment, isCorrection, correctedSpelling)
    }

    /// Computes UTF-16 ranges in `preedit` whose ASCII letters differ from `corrected`
    /// so the UI can italicize the corrected span.
    public static func computePreeditDiffRanges(preedit: String, corrected: String) -> [NSRange] {
        let preChars = Array(preedit.utf16)
        // Map non-space ASCII letters in preedit to their UTF-16 indices
        var letterIndices: [Int] = []
        var rawLetters: [UInt16] = []
        for (idx, codeUnit) in preChars.enumerated() {
            if (codeUnit >= 97 && codeUnit <= 122) || (codeUnit >= 65 && codeUnit <= 90) {
                letterIndices.append(idx)
                rawLetters.append(codeUnit >= 65 && codeUnit <= 90 ? codeUnit + 32 : codeUnit)
            }
        }
        let targetLetters = Array(corrected.lowercased().utf16)
        guard !rawLetters.isEmpty, !targetLetters.isEmpty else { return [] }

        var prefixLen = 0
        let minLen = min(rawLetters.count, targetLetters.count)
        while prefixLen < minLen && rawLetters[prefixLen] == targetLetters[prefixLen] {
            prefixLen += 1
        }
        var suffixLen = 0
        while suffixLen < (minLen - prefixLen)
            && rawLetters[rawLetters.count - 1 - suffixLen] == targetLetters[targetLetters.count - 1 - suffixLen] {
            suffixLen += 1
        }

        let diffStart = prefixLen
        let diffEnd = max(diffStart, rawLetters.count - suffixLen)
        if diffStart < diffEnd && diffStart < letterIndices.count {
            let startUTF16 = letterIndices[diffStart]
            let endUTF16 = letterIndices[min(diffEnd - 1, letterIndices.count - 1)] + 1
            return [NSRange(location: startUTF16, length: endUTF16 - startUTF16)]
        } else if diffStart < letterIndices.count {
            // Pure insertion in corrected (missing letter in raw): highlight adjacent letter
            let loc = letterIndices[max(0, min(diffStart, letterIndices.count - 1))]
            return [NSRange(location: loc, length: 1)]
        }
        return []
    }
}
