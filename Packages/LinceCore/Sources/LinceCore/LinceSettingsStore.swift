import Foundation
import CoreGraphics

public enum AutocorrectionStrength: String, CaseIterable, Codable, Sendable, Identifiable {
    case off
    case conservative
    case standard
    case aggressive

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .off: return "关闭"
        case .conservative: return "保守"
        case .standard: return "标准"
        case .aggressive: return "积极"
        }
    }

    public var baseProbeCap: Double {
        switch self {
        case .off: return 0.0
        case .conservative: return 1.5
        case .standard: return 2.0
        case .aggressive: return 2.8
        }
    }
}

public enum KeyboardHeightPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case compact
    case standard
    case comfortable

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .compact: return "紧凑"
        case .standard: return "标准"
        case .comfortable: return "舒适"
        }
    }

    /// Total height of the 4-row QWERTY/symbol key area (excluding candidate bar and optional number row).
    public var keysHeight: CGFloat {
        switch self {
        case .compact: return 194
        case .standard: return 212
        case .comfortable: return 232
        }
    }
}

public enum OneHandMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case off
    case left
    case right

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .off: return "标准居中"
        case .left: return "左手模式"
        case .right: return "右手模式"
        }
    }
}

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

    public static let currentSettingsVersion = 2

    public init(defaults: UserDefaults = AppGroupStore().sharedDefaults) {
        self.defaults = defaults
        migrateIfNeeded()
    }

    private func migrateIfNeeded() {
        let ver = defaults.integer(forKey: "lince.settingsVersion")
        if ver < 2 {
            // Migrate v1 boolean `autocorrectionEnabled` to v2 `autocorrectionStrength`
            if defaults.string(forKey: "lince.autocorrectionStrength") == nil {
                let enabled = defaults.object(forKey: "lince.autocorrectionEnabled") as? Bool ?? true
                defaults.set(
                    (enabled ? AutocorrectionStrength.standard : AutocorrectionStrength.off).rawValue,
                    forKey: "lince.autocorrectionStrength"
                )
            }
            defaults.set(Self.currentSettingsVersion, forKey: "lince.settingsVersion")
        }
    }

    public var settingsVersion: Int {
        defaults.integer(forKey: "lince.settingsVersion")
    }

    public var activeSchemaId: String {
        get { defaults.string(forKey: "lince.activeSchemaId") ?? LinceSchemaId.fullPinyin.rawValue }
        set { defaults.set(newValue, forKey: "lince.activeSchemaId") }
    }

    public var autocorrectionStrength: AutocorrectionStrength {
        get {
            guard let raw = defaults.string(forKey: "lince.autocorrectionStrength"),
                  let parsed = AutocorrectionStrength(rawValue: raw) else {
                return autocorrectionEnabled ? .standard : .off
            }
            return parsed
        }
        set {
            defaults.set(newValue.rawValue, forKey: "lince.autocorrectionStrength")
            defaults.set(newValue != .off, forKey: "lince.autocorrectionEnabled")
        }
    }

    public var autocorrectionEnabled: Bool {
        get { defaults.object(forKey: "lince.autocorrectionEnabled") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "lince.autocorrectionEnabled")
            if !newValue {
                defaults.set(AutocorrectionStrength.off.rawValue, forKey: "lince.autocorrectionStrength")
            } else if defaults.string(forKey: "lince.autocorrectionStrength") == AutocorrectionStrength.off.rawValue {
                defaults.set(AutocorrectionStrength.standard.rawValue, forKey: "lince.autocorrectionStrength")
            }
        }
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

    public var numberRowEnabled: Bool {
        get { defaults.object(forKey: "lince.numberRowEnabled") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "lince.numberRowEnabled") }
    }

    public var keyboardHeightPreset: KeyboardHeightPreset {
        get {
            guard let raw = defaults.string(forKey: "lince.keyboardHeightPreset"),
                  let parsed = KeyboardHeightPreset(rawValue: raw) else {
                return .standard
            }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: "lince.keyboardHeightPreset") }
    }

    public var oneHandMode: OneHandMode {
        get {
            guard let raw = defaults.string(forKey: "lince.oneHandMode"),
                  let parsed = OneHandMode(rawValue: raw) else {
                return .off
            }
            return parsed
        }
        set { defaults.set(newValue.rawValue, forKey: "lince.oneHandMode") }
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
            "autocorrectionStrength": autocorrectionStrength.rawValue,
            "doublePinyinPreedit": doublePinyinPreedit,
            "doublePinyinKeyHints": doublePinyinKeyHints,
            "predictionEnabled": predictionEnabled,
            "emojiEnabled": emojiEnabled,
            "traditionalChinese": traditionalChinese,
            "hapticFeedbackEnabled": hapticFeedbackEnabled,
            "swipeTypingEnabled": swipeTypingEnabled,
            "numberRowEnabled": numberRowEnabled,
            "keyboardHeightPreset": keyboardHeightPreset.rawValue,
            "oneHandMode": oneHandMode.rawValue,
            "themeId": themeId.rawValue,
        ]
    }

    public func importDictionary(_ dict: [String: Any]) {
        if let v = dict["activeSchemaId"] as? String { activeSchemaId = v }
        if let v = dict["autocorrectionEnabled"] as? Bool { autocorrectionEnabled = v }
        if let v = dict["autocorrectionStrength"] as? String, let parsed = AutocorrectionStrength(rawValue: v) {
            autocorrectionStrength = parsed
        }
        if let v = dict["doublePinyinPreedit"] as? Bool { doublePinyinPreedit = v }
        if let v = dict["doublePinyinKeyHints"] as? Bool { doublePinyinKeyHints = v }
        if let v = dict["predictionEnabled"] as? Bool { predictionEnabled = v }
        if let v = dict["emojiEnabled"] as? Bool { emojiEnabled = v }
        if let v = dict["traditionalChinese"] as? Bool { traditionalChinese = v }
        if let v = dict["hapticFeedbackEnabled"] as? Bool { hapticFeedbackEnabled = v }
        if let v = dict["swipeTypingEnabled"] as? Bool { swipeTypingEnabled = v }
        if let v = dict["numberRowEnabled"] as? Bool { numberRowEnabled = v }
        if let v = dict["keyboardHeightPreset"] as? String, let parsed = KeyboardHeightPreset(rawValue: v) {
            keyboardHeightPreset = parsed
        }
        if let v = dict["oneHandMode"] as? String, let parsed = OneHandMode(rawValue: v) {
            oneHandMode = parsed
        }
        if let v = dict["themeId"] as? String, let parsed = LinceThemeId(rawValue: v) { themeId = parsed }
    }
}
