import Foundation
import CryptoKit
import Security

public enum BackupCryptoError: Error, LocalizedError {
    case passwordRequired
    case wrongPasswordOrCorrupted

    public var errorDescription: String? {
        switch self {
        case .passwordRequired: return "此备份已加密，请输入备份密码"
        case .wrongPasswordOrCorrupted: return "密码错误或备份文件已损坏"
        }
    }
}

private struct EncryptedBackupEnvelope: Codable {
    let magic: String
    let formatVersion: Int?
    let kdf: String?
    let iterations: Int?
    let algorithm: String?
    let saltBase64: String
    let combinedCiphertextBase64: String
}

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

    public func exportBackup(using backend: DirectRimeBackend? = nil, password: String? = nil) throws -> URL {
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
        let plainData = try JSONEncoder().encode(payload)

        if let password, !password.isEmpty {
            let iterations = 25_000
            let salt = Self.randomBytes(count: 16)
            let key = Self.deriveKey(password: password, salt: salt, iterations: iterations)
            let sealed = try AES.GCM.seal(plainData, using: key)
            guard let combined = sealed.combined else {
                throw BackupCryptoError.wrongPasswordOrCorrupted
            }
            let envelope = EncryptedBackupEnvelope(
                magic: "LINCEENC1",
                formatVersion: 2,
                kdf: "SHA256-iter",
                iterations: iterations,
                algorithm: "AES-GCM-256",
                saltBase64: salt.base64EncodedString(),
                combinedCiphertextBase64: combined.base64EncodedString()
            )
            let outURL = store.backupsDirURL.appendingPathComponent("rime-lince_\(stamp)_\(shortId).lincebak.enc.json")
            try JSONEncoder().encode(envelope).write(to: outURL, options: .atomic)
            return outURL
        }

        let outURL = store.backupsDirURL.appendingPathComponent("rime-lince_\(stamp)_\(shortId).lincebak.json")
        try plainData.write(to: outURL, options: .atomic)
        return outURL
    }

    public static func isEncryptedBackup(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let env = try? JSONDecoder().decode(EncryptedBackupEnvelope.self, from: data) else {
            return false
        }
        return env.magic == "LINCEENC1"
    }

    public func importBackup(from url: URL, using backend: DirectRimeBackend? = nil, password: String? = nil) throws -> BackupImportResult {
        try store.ensureDirectories()
        let rawData = try Data(contentsOf: url)
        let data: Data
        if let env = try? JSONDecoder().decode(EncryptedBackupEnvelope.self, from: rawData), env.magic == "LINCEENC1" {
            guard let password, !password.isEmpty else {
                throw BackupCryptoError.passwordRequired
            }
            guard let salt = Data(base64Encoded: env.saltBase64),
                  let combined = Data(base64Encoded: env.combinedCiphertextBase64) else {
                throw BackupCryptoError.wrongPasswordOrCorrupted
            }
            let iterations = max(1_000, min(500_000, env.iterations ?? 25_000))
            let key = Self.deriveKey(password: password, salt: salt, iterations: iterations)
            do {
                let box = try AES.GCM.SealedBox(combined: combined)
                data = try AES.GCM.open(box, using: key)
            } catch {
                throw BackupCryptoError.wrongPasswordOrCorrupted
            }
        } else {
            data = rawData
        }
        let payload = try JSONDecoder().decode(LinceBackupPayload.self, from: data)

        // Restore settings preserving Bool / Int / String types
        var converted: [String: Any] = [:]
        for (k, v) in payload.settings {
            if v == "true" { converted[k] = true }
            else if v == "false" { converted[k] = false }
            else if let intVal = Int(v) { converted[k] = intVal }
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
        var deploySucceeded = false
        if let backend {
            if !snapshotPaths.isEmpty {
                let failedPaths = backend.restoreUserDictionaries(from: snapshotPaths)
                failedDicts = failedPaths.map { pathToFilename[$0] ?? URL(fileURLWithPath: $0).lastPathComponent }
                restoredDicts = max(0, snapshotPaths.count - failedPaths.count)
                deploySucceeded = restoredDicts > 0
            } else if restoredCustomPhrase {
                deploySucceeded = backend.deploy()
                if !deploySucceeded {
                    failedDicts.append("custom_phrase.txt")
                }
            }
            // Only bump deployToken when deployment actually succeeded so failed deploys retry on next launch
            if deploySucceeded {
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

    private static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes)
    }

    private static func deriveKey(password: String, salt: Data, iterations: Int = 25_000) -> SymmetricKey {
        var material = Data(password.utf8)
        material.append(salt)
        var digest = Data(SHA256.hash(data: material))
        for _ in 0..<iterations {
            digest.append(salt)
            digest = Data(SHA256.hash(data: digest))
        }
        return SymmetricKey(data: digest)
    }
}
