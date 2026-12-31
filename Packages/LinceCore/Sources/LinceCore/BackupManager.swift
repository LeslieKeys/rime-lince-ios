import Foundation

public struct BackupImportResult: Equatable, Sendable {
    public let restoredDictCount: Int
    public let failedDicts: [String]
    public let restoredCustomPhrase: Bool

    public init(restoredDictCount: Int, failedDicts: [String], restoredCustomPhrase: Bool) {
        self.restoredDictCount = restoredDictCount
        self.failedDicts = failedDicts
        self.restoredCustomPhrase = restoredCustomPhrase
    }
}

public struct LinceBackupPayload: Codable {
    public let formatVersion: Int
    public let exportedAt: Date
    public let settings: [String: String]
    public let userDictSnapshots: [String: String]
    public let customPhrase: String?
}

/// Exports and restores settings, `custom_phrase.txt`, and `*.userdb.txt` sync snapshots
/// without exporting or overwriting managed Rime schema binaries (matching Android's backup policy).
public final class BackupManager: Sendable {
    public let store: AppGroupStore
    public let settings: LinceSettingsStore

    public init(store: AppGroupStore = AppGroupStore(), settings: LinceSettingsStore = LinceSettingsStore()) {
        self.store = store
        self.settings = settings
    }

    public func exportBackup(using backend: DirectRimeBackend? = nil) throws -> URL {
        try store.ensureDirectories()
        _ = backend?.syncUserData()

        let fm = FileManager.default
        var snapshots: [String: String] = [:]
        if let enumerator = fm.enumerator(at: store.syncURL, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in enumerator where url.lastPathComponent.hasSuffix(".userdb.txt") {
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    snapshots[url.lastPathComponent] = text
                }
            }
        }

        let customPhraseURL = store.userDataURL.appendingPathComponent("custom_phrase.txt")
        let customPhrase = try? String(contentsOf: customPhraseURL, encoding: .utf8)

        var encodedSettings: [String: String] = [:]
        for (k, v) in settings.exportDictionary() {
            encodedSettings[k] = "\(v)"
        }

        let payload = LinceBackupPayload(
            formatVersion: 1,
            exportedAt: Date(),
            settings: encodedSettings,
            userDictSnapshots: snapshots,
            customPhrase: customPhrase
        )

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withFractionalSeconds, .withDashSeparatorInDate]
        let stamp = formatter.string(from: Date())
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: ".", with: "-")
        let shortId = UUID().uuidString.prefix(8).lowercased()
        let outURL = store.backupsDirURL.appendingPathComponent("rime-lince_\(stamp)_\(shortId).lincebak.json")
        let data = try JSONEncoder().encode(payload)
        try data.write(to: outURL, options: .atomic)
        return outURL
    }

    public func importBackup(from url: URL, using backend: DirectRimeBackend? = nil) throws -> BackupImportResult {
        try store.ensureDirectories()
        let data = try Data(contentsOf: url)
        let payload = try JSONDecoder().decode(LinceBackupPayload.self, from: data)

        // Restore settings
        var converted: [String: Any] = [:]
        for (k, v) in payload.settings {
            if v == "true" { converted[k] = true }
            else if v == "false" { converted[k] = false }
            else { converted[k] = v }
        }
        settings.importDictionary(converted)

        // Restore custom_phrase.txt if included
        var restoredCustomPhrase = false
        if let phrase = payload.customPhrase {
            let customPhraseURL = store.userDataURL.appendingPathComponent("custom_phrase.txt")
            try phrase.write(to: customPhraseURL, atomically: true, encoding: .utf8)
            restoredCustomPhrase = true
        }

        // Batch-restore *.userdb.txt snapshots through Rime owner in one finalize/deploy cycle
        let restoreDir = store.syncURL.appendingPathComponent("ios-restore", isDirectory: true)
        try FileManager.default.createDirectory(at: restoreDir, withIntermediateDirectories: true)

        var snapshotPaths: [String] = []
        var pathToFilename: [String: String] = [:]
        for (filename, content) in payload.userDictSnapshots.sorted(by: { $0.key < $1.key })
            where filename.hasSuffix(".userdb.txt") && !filename.contains("/") {
            let dest = restoreDir.appendingPathComponent(filename)
            try content.write(to: dest, atomically: true, encoding: .utf8)
            snapshotPaths.append(dest.path)
            pathToFilename[dest.path] = filename
        }

        var restoredDicts = 0
        var failedDicts: [String] = []
        if let backend {
            if !snapshotPaths.isEmpty {
                let failedPaths = backend.restoreUserDictionaries(from: snapshotPaths)
                failedDicts = failedPaths.map { pathToFilename[$0] ?? URL(fileURLWithPath: $0).lastPathComponent }
                restoredDicts = max(0, snapshotPaths.count - failedPaths.count)
            } else if restoredCustomPhrase {
                _ = backend.deploy()
            }
            // Bump deployToken so any live keyboard extension reloads the restored userdb/custom phrases
            if restoredDicts > 0 || restoredCustomPhrase {
                try? LinceBundleInstaller(store: store).bumpDeployTokenAfterRedeploy()
            }
        } else {
            failedDicts = snapshotPaths.compactMap { pathToFilename[$0] }
        }

        return BackupImportResult(
            restoredDictCount: restoredDicts,
            failedDicts: failedDicts,
            restoredCustomPhrase: restoredCustomPhrase
        )
    }
}
