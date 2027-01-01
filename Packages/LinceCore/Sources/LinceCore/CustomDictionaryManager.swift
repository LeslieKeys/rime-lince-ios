import Foundation

public struct CustomDictEntry: Equatable, Hashable, Identifiable, Sendable {
    public var id: String { "\(word)\t\(code)" }
    public var word: String
    public var code: String
    public var weight: Int?

    public init(word: String, code: String, weight: Int? = nil) {
        self.word = word
        self.code = code
        self.weight = weight
    }

    public var tsvLine: String {
        if let weight {
            return "\(word)\t\(code)\t\(weight)"
        }
        return "\(word)\t\(code)"
    }
}

public enum CustomDictTemplateFormat: String, CaseIterable, Identifiable, Sendable {
    case customPhraseTxt = "custom_phrase.txt"
    case rimeDictYaml = "lince_custom.dict.yaml"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .customPhraseTxt: return "自定义短语模板 (.txt / TSV)"
        case .rimeDictYaml: return "Rime 标准词库模板 (.dict.yaml)"
        }
    }

    public var suggestedFilename: String { rawValue }
}

public enum CustomDictImportMode: String, CaseIterable, Sendable {
    case merge
    case skipDuplicates
    case replace
}

public struct CustomDictConflictPreview: Equatable, Sendable {
    public let newCount: Int
    public let duplicateCount: Int
    public let overrideCount: Int
    public let malformedCount: Int
    public let abnormalWeightCount: Int
    public let totalIncoming: Int
}

public struct CustomDictImportResult: Equatable, Sendable {
    public let importedCount: Int
    public let skippedLines: Int
    public let totalCount: Int
}

public enum CustomDictError: Error, LocalizedError {
    case unreadableFile
    case noValidEntries

    public var errorDescription: String? {
        switch self {
        case .unreadableFile: return "无法读取该词库文件（请确保为 UTF-8 编码文本）"
        case .noValidEntries: return "未解析到有效词条（每行需为「词条<Tab>编码」或「词条<Tab>编码<Tab>权重」）"
        }
    }
}

/// Manages `custom_phrase.txt` in the shared Rime user directory for both iOS and macOS.
/// Supports importing `.txt` / `.tsv` / `.dict.yaml` files, exporting templates, and inline editing.
public final class CustomDictionaryManager: Sendable {
    public let store: AppGroupStore

    public init(store: AppGroupStore = AppGroupStore()) {
        self.store = store
    }

    public var fileURL: URL { store.customPhraseURL }

    public func loadEntries() -> [CustomDictEntry] {
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        return Self.parse(text: content).entries
    }

    public func saveEntries(_ entries: [CustomDictEntry]) throws {
        try store.ensureDirectories()
        let header = """
        # Rime custom_phrase.txt (猞猁拼音自定义词库)
        # 格式：词条<Tab>编码[<Tab>权重]
        # 编码使用小写拼音（无需空格或按方案编码），权重越大排序越靠前
        """
        let body = entries.map(\.tsvLine).joined(separator: "\n")
        let full = body.isEmpty ? header + "\n" : header + "\n" + body + "\n"
        try full.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    public func addEntry(_ entry: CustomDictEntry) throws {
        let trimmedWord = entry.word.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = entry.code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedWord.isEmpty, !trimmedCode.isEmpty else {
            throw CustomDictError.noValidEntries
        }
        var current = loadEntries()
        let clean = CustomDictEntry(word: trimmedWord, code: trimmedCode, weight: entry.weight)
        current.removeAll { $0.word == clean.word && $0.code == clean.code }
        current.insert(clean, at: 0)
        try saveEntries(current)
    }

    public func removeEntry(_ entry: CustomDictEntry) throws {
        var current = loadEntries()
        current.removeAll { $0.word == entry.word && $0.code == entry.code }
        try saveEntries(current)
    }

    /// Analyzes an incoming dictionary file against existing entries before importing.
    public func previewImport(from url: URL) throws -> CustomDictConflictPreview {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else {
            throw CustomDictError.unreadableFile
        }
        let parsed = Self.parse(text: raw)
        let existing = loadEntries()
        var existingByKey: [String: CustomDictEntry] = [:]
        for e in existing { existingByKey[e.id] = e }

        var newCount = 0
        var duplicateCount = 0
        var overrideCount = 0
        var abnormalWeightCount = 0
        for item in parsed.entries {
            if let w = item.weight, (w < 0 || w > 100_000) {
                abnormalWeightCount += 1
            }
            if let old = existingByKey[item.id] {
                if old.weight == item.weight {
                    duplicateCount += 1
                } else {
                    overrideCount += 1
                }
            } else {
                newCount += 1
            }
        }
        return CustomDictConflictPreview(
            newCount: newCount,
            duplicateCount: duplicateCount,
            overrideCount: overrideCount,
            malformedCount: parsed.skipped,
            abnormalWeightCount: abnormalWeightCount,
            totalIncoming: parsed.entries.count
        )
    }

    /// Imports entries from a `.txt`, `.tsv`, or `.dict.yaml` file into `custom_phrase.txt`.
    @discardableResult
    public func importFile(from url: URL, mode: CustomDictImportMode = .merge) throws -> CustomDictImportResult {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else {
            throw CustomDictError.unreadableFile
        }
        let parsed = Self.parse(text: raw)
        guard !parsed.entries.isEmpty else {
            throw CustomDictError.noValidEntries
        }

        var finalEntries: [CustomDictEntry]
        if mode == .replace {
            finalEntries = []
        } else {
            finalEntries = loadEntries()
        }

        var indexByKey: [String: Int] = [:]
        for (i, e) in finalEntries.enumerated() {
            indexByKey[e.id] = i
        }
        for incoming in parsed.entries {
            if let existingIdx = indexByKey[incoming.id] {
                if mode != .skipDuplicates {
                    finalEntries[existingIdx] = incoming
                }
            } else {
                indexByKey[incoming.id] = finalEntries.count
                finalEntries.append(incoming)
            }
        }

        try saveEntries(finalEntries)
        return CustomDictImportResult(
            importedCount: parsed.entries.count,
            skippedLines: parsed.skipped,
            totalCount: finalEntries.count
        )
    }

    /// Generates a ready-to-edit template string in either TSV or Rime `.dict.yaml` format.
    public static func templateContent(for format: CustomDictTemplateFormat) -> String {
        switch format {
        case .customPhraseTxt:
            return """
            # 猞猁拼音自定义词库模板 (TSV / Tab 分隔)
            # 每行格式：词条<Tab>编码<Tab>权重（权重可省略，默认置顶优先）
            # 注意：列与列之间请使用 Tab 制表符分隔，以 # 开头的行为注释
            猞猁拼音\tshelipinyin\t100
            我的邮箱\twdyx\t100
            自定义词库\tzdyck\t100
            Hello World\thw\t50
            """
        case .rimeDictYaml:
            return """
            # Rime 词库模板 (UTF-8)
            # 导入时将自动解析 `...` 之后的词条并合并到自定义词库
            ---
            name: lince_custom
            version: "1.0"
            sort: by_weight
            ...
            猞猁拼音\tshe li pin yin\t100
            人工智能\tren gong zhi neng\t80
            自定义词库\tzi ding yi ci ku\t60
            """
        }
    }

    /// Writes a template file to a temporary URL suitable for sharing/exporting.
    public func writeTemplateFile(format: CustomDictTemplateFormat) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lince-templates", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(format.suggestedFilename)
        try Self.templateContent(for: format).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Parses both plain `custom_phrase.txt` / TSV and Rime `.dict.yaml` (skipping YAML frontmatter before `...`).
    public static func parse(text: String) -> (entries: [CustomDictEntry], skipped: Int) {
        let normalized = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var body = normalized
        if let frontmatterEnd = normalized.range(of: "\n...\n") {
            body = String(normalized[frontmatterEnd.upperBound...])
        } else if normalized.hasPrefix("---\n"), let endRange = normalized.range(of: "\n...") {
            body = String(normalized[endRange.upperBound...])
        }

        var entries: [CustomDictEntry] = []
        var skipped = 0
        for rawLine in body.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed == "---" || trimmed == "..." {
                continue
            }
            let columns = rawLine.split(separator: "\t", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: .whitespaces)
            }
            guard columns.count >= 2 else {
                skipped += 1
                continue
            }
            let word = columns[0]
            // Normalize spaced pinyin from .dict.yaml ("she li") -> "sheli" for custom_phrase table_translator
            let code = columns[1].replacingOccurrences(of: " ", with: "").lowercased()
            guard !word.isEmpty, !code.isEmpty else {
                skipped += 1
                continue
            }
            let weight: Int? = columns.count >= 3 ? Int(columns[2]) : nil
            entries.append(CustomDictEntry(word: word, code: code, weight: weight))
        }
        return (entries, skipped)
    }
}
