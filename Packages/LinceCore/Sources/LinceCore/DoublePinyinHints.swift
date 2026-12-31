import Foundation

/// Keycap hints for Natural (自然码) and Xiaohe (小鹤) 26-key double-pinyin layouts.
public enum DoublePinyinHints {
    public static let flypy: [String: String] = [
        "q": "iu", "w": "ei", "e": "e", "r": "uan", "t": "ue", "y": "un", "u": "sh/u", "i": "ch/i", "o": "uo/o", "p": "ie",
        "a": "a", "s": "iong/ong", "d": "ai", "f": "en", "g": "eng", "h": "ang", "j": "an", "k": "uai/ing", "l": "uang/iang",
        "z": "ou", "x": "ia/ua", "c": "ao", "v": "zh/ui", "b": "in", "n": "iao", "m": "ian",
    ]

    public static let natural: [String: String] = [
        "q": "iu", "w": "ia/ua", "e": "e", "r": "uan", "t": "ue", "y": "uai/ing", "u": "sh/u", "i": "ch/i", "o": "uo/o", "p": "un",
        "a": "a", "s": "iong/ong", "d": "uang/iang", "f": "en", "g": "eng", "h": "ang", "j": "an", "k": "ao", "l": "ai",
        "z": "ei", "x": "ie", "c": "iao", "v": "zh/ui", "b": "ou", "n": "in", "m": "ian",
    ]

    public static func hint(for key: String, schema: String) -> String? {
        let lower = key.lowercased()
        switch schema {
        case LinceSchemaId.flypyDoublePinyin.rawValue:
            return flypy[lower]
        case LinceSchemaId.naturalDoublePinyin.rawValue:
            return natural[lower]
        default:
            return nil
        }
    }
}
