import Foundation

/// Persists user-disliked candidates ("不再推荐此词") in the App Group container so
/// unwanted words are filtered out from candidate bars and expanded drawers offline.
/// Updates the in-memory set synchronously and flushes JSON persistence asynchronously
/// on a dedicated `.utility` serial queue to avoid main-thread I/O in keyboard extensions.
public final class DislikedCandidatesStore: @unchecked Sendable {
    private let storageURL: URL
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "cn.llkeys.keys.rimelince.disliked-io", qos: .utility)
    private var disliked: Set<String> = []

    public init(storageURL: URL) {
        self.storageURL = storageURL
        load()
    }

    public func contains(_ candidate: String) -> Bool {
        lock.lock()
        let hit = disliked.contains(candidate)
        lock.unlock()
        return hit
    }

    public func allWords() -> [String] {
        lock.lock()
        let list = disliked.sorted()
        lock.unlock()
        return list
    }

    public func count() -> Int {
        lock.lock()
        let c = disliked.count
        lock.unlock()
        return c
    }

    public func add(_ candidate: String) {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        let inserted = disliked.insert(trimmed).inserted
        let snapshot = inserted ? Array(disliked).sorted() : nil
        lock.unlock()
        if let snapshot {
            persistAsync(snapshot)
        }
    }

    public func remove(_ candidate: String) {
        lock.lock()
        let removed = disliked.remove(candidate) != nil
        let snapshot = removed ? Array(disliked).sorted() : nil
        lock.unlock()
        if let snapshot {
            persistAsync(snapshot)
        }
    }

    public func clear() {
        lock.lock()
        let hadItems = !disliked.isEmpty
        disliked.removeAll()
        lock.unlock()
        if hadItems {
            persistAsync([])
        }
    }

    /// Waits for any queued background persistence writes to complete (useful in tests).
    public func flush() {
        ioQueue.sync {}
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let list = try? JSONDecoder().decode([String].self, from: data) else {
            return
        }
        lock.lock()
        disliked = Set(list)
        lock.unlock()
    }

    private func persistAsync(_ list: [String]) {
        let url = storageURL
        ioQueue.async {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if let data = try? JSONEncoder().encode(list) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}

/// Offline dynamic phrase placeholder expander (e.g. `;date`, `;time`, `;week`, `;datetime`).
public enum DynamicPhraseExpander {
    public struct TemplateItem: Identifiable, Sendable {
        public let id: String
        public let trigger: String
        public let title: String
        public let category: String
        public let preview: String
    }

    private static let formatterLock = NSLock()
    private static var formatters: [String: DateFormatter] = [:]

    private static func format(_ date: Date, pattern: String) -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        let df: DateFormatter
        if let existing = formatters[pattern] {
            df = existing
        } else {
            let created = DateFormatter()
            created.locale = Locale(identifier: "zh_CN")
            created.dateFormat = pattern
            formatters[pattern] = created
            df = created
        }
        return df.string(from: date)
    }

    public static func expand(trigger: String, now: Date = Date()) -> String? {
        let key = trigger.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch key {
        case ";date", "rq":
            return format(now, pattern: "yyyy-MM-dd")
        case ";time", "sj":
            return format(now, pattern: "HH:mm")
        case ";datetime":
            return format(now, pattern: "yyyy-MM-dd HH:mm")
        case ";week", "xq":
            return format(now, pattern: "EEEE")
        default:
            return nil
        }
    }

    public static func builtInTemplates(now: Date = Date()) -> [TemplateItem] {
        [
            TemplateItem(id: "date", trigger: ";date", title: "当前日期", category: "动态日期", preview: expand(trigger: ";date", now: now) ?? ""),
            TemplateItem(id: "time", trigger: ";time", title: "当前时间", category: "动态日期", preview: expand(trigger: ";time", now: now) ?? ""),
            TemplateItem(id: "week", trigger: ";week", title: "今天星期", category: "动态日期", preview: expand(trigger: ";week", now: now) ?? ""),
            TemplateItem(id: "datetime", trigger: ";datetime", title: "日期与时间", category: "动态日期", preview: expand(trigger: ";datetime", now: now) ?? ""),
        ]
    }
}
