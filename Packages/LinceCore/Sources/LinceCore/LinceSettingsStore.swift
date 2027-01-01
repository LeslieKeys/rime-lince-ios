import Foundation

public enum LinceThemeId: String, CaseIterable, Codable, Sendable, Identifiable {
    case systemMaterial = "system_material"
    case linceForest = "lince_forest"
    case warmApricot = "warm_apricot"
    case midnightInk = "midnight_ink"

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .systemMaterial: return "跟随系统"
        case .linceForest: return "猞猁林绿"
        case .warmApricot: return "暖杏橙"
        case .midnightInk: return "午夜墨黑"
        }
    }
}

/// Shared settings persisted in the App Group `UserDefaults` (`group.cn.llkeys.keys.rimelince`).
public final class LinceSettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = AppGroupStore().sharedDefaults) {
        self.defaults = defaults
    }

    public var activeSchemaId: String {
        get { defaults.string(forKey: "lince.activeSchemaId") ?? LinceSchemaId.fullPinyin.rawValue }
        set { defaults.set(newValue, forKey: "lince.activeSchemaId") }
    }

    public var autocorrectionEnabled: Bool {
        get { defaults.object(forKey: "lince.autocorrectionEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "lince.autocorrectionEnabled") }
    }

    public var doublePinyinPreedit: Bool {
        get { defaults.object(forKey: "lince.doublePinyinPreedit") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "lince.doublePinyinPreedit") }
    }

    public var doublePinyinKeyHints: Bool {
        get { defaults.object(forKey: "lince.doublePinyinKeyHints") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "lince.doublePinyinKeyHints") }
    }

    public var predictionEnabled: Bool {
        get { defaults.object(forKey: "lince.predictionEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "lince.predictionEnabled") }
    }

    public var emojiEnabled: Bool {
        get { defaults.object(forKey: "lince.emojiEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "lince.emojiEnabled") }
    }

    public var traditionalChinese: Bool {
        get { defaults.object(forKey: "lince.traditionalChinese") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "lince.traditionalChinese") }
    }

    public var hapticFeedbackEnabled: Bool {
        get { defaults.object(forKey: "lince.hapticFeedbackEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "lince.hapticFeedbackEnabled") }
    }

    public var swipeTypingEnabled: Bool {
        get { defaults.object(forKey: "lince.swipeTypingEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "lince.swipeTypingEnabled") }
    }

    public var themeId: LinceThemeId {
        get {
            guard let raw = defaults.string(forKey: "lince.themeId"),
                  let parsed = LinceThemeId(rawValue: raw) else {
                return .systemMaterial
            }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: "lince.themeId") }
    }

    public func exportDictionary() -> [String: Any] {
        [
            "activeSchemaId": activeSchemaId,
            "autocorrectionEnabled": autocorrectionEnabled,
            "doublePinyinPreedit": doublePinyinPreedit,
            "doublePinyinKeyHints": doublePinyinKeyHints,
            "predictionEnabled": predictionEnabled,
            "emojiEnabled": emojiEnabled,
            "traditionalChinese": traditionalChinese,
            "hapticFeedbackEnabled": hapticFeedbackEnabled,
            "swipeTypingEnabled": swipeTypingEnabled,
            "themeId": themeId.rawValue,
        ]
    }

    public func importDictionary(_ dict: [String: Any]) {
        if let v = dict["activeSchemaId"] as? String { activeSchemaId = v }
        if let v = dict["autocorrectionEnabled"] as? Bool { autocorrectionEnabled = v }
        if let v = dict["doublePinyinPreedit"] as? Bool { doublePinyinPreedit = v }
        if let v = dict["doublePinyinKeyHints"] as? Bool { doublePinyinKeyHints = v }
        if let v = dict["predictionEnabled"] as? Bool { predictionEnabled = v }
        if let v = dict["emojiEnabled"] as? Bool { emojiEnabled = v }
        if let v = dict["traditionalChinese"] as? Bool { traditionalChinese = v }
        if let v = dict["hapticFeedbackEnabled"] as? Bool { hapticFeedbackEnabled = v }
        if let v = dict["swipeTypingEnabled"] as? Bool { swipeTypingEnabled = v }
        if let v = dict["themeId"] as? String, let parsed = LinceThemeId(rawValue: v) { themeId = parsed }
    }
}
