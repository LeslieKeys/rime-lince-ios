import Foundation
import CryptoKit

public struct LinceBundleManifest: Codable, Sendable {
    public struct FileEntry: Codable, Sendable {
        public let path: String
        public let sha256: String
        public let size: Int
        public let install: String?
    }

    public let formatVersion: Int
    public let resourceEpoch: Int
    public let schemas: [String]
    public let dependencies: [String]
    public let defaultSchema: String
    public let files: [FileEntry]
    public let sharedFiles: [FileEntry]
    public let contentSha256: String
}

public enum BundleDeployStatus: String, Codable, Sendable {
    case pending
    case deployed
    case failed
}

public struct InstalledBundleState: Codable, Sendable {
    public let contentSha256: String
    public let resourceEpoch: Int
    public let installedFiles: [String]
    public let installedSharedFiles: [String]
    public let deployedAt: Date
    /// Nil for legacy states written before explicit status tracking; treated as `.deployed`.
    public let status: BundleDeployStatus?
    /// Unique token regenerated on every successful deploy so live extensions detect reloads.
    public let deployToken: String?
    /// SHA-256 of `custom_phrase.txt` at the time of last successful deploy.
    public let customPhraseSha256: String?

    public var effectiveStatus: BundleDeployStatus {
        status ?? .deployed
    }

    public init(
        contentSha256: String,
        resourceEpoch: Int,
        installedFiles: [String],
        installedSharedFiles: [String],
        deployedAt: Date,
        status: BundleDeployStatus,
        deployToken: String?,
        customPhraseSha256: String? = nil
    ) {
        self.contentSha256 = contentSha256
        self.resourceEpoch = resourceEpoch
        self.installedFiles = installedFiles
        self.installedSharedFiles = installedSharedFiles
        self.deployedAt = deployedAt
        self.status = status
        self.deployToken = deployToken
        self.customPhraseSha256 = customPhraseSha256
    }
}

public struct PendingBundleInstall: Sendable {
    public let manifest: LinceBundleManifest
    public let managedFiles: [String]
    public let sharedFiles: [String]
}

public enum LinceBundleError: Error, LocalizedError {
    case bundleNotFound(URL)
    case manifestMissing(URL)
    case unsafePath(String)
    case deployFailed

    public var errorDescription: String? {
        switch self {
        case .bundleNotFound(let url): return "未找到内置方案资源目录：\(url.path)"
        case .manifestMissing(let url): return "缺少方案清单文件：\(url.path)"
        case .unsafePath(let path): return "检测到不安全的资源路径：\(path)"
        case .deployFailed: return "Rime 方案部署失败"
        }
    }
}

/// Installs and upgrades bundled Rime resources into the App Group container
/// while preserving user dictionaries (`*.userdb`), sync snapshots, `custom_phrase.txt`,
/// and custom patches (`*.custom.yaml`).
///
/// Transactional state contract:
/// - `installResources(from:)` writes `.pending` state.
/// - Caller runs `backend.deploy()`.
/// - Caller invokes `markDeploymentSucceeded(_:)` on success (writes `.deployed` + fresh `deployToken`),
///   or `markDeploymentFailed(_:)` on failure (writes `.failed` so next launch retries).
public final class LinceBundleInstaller: Sendable {
    public let store: AppGroupStore

    public init(store: AppGroupStore) {
        self.store = store
    }

    public func readInstalledState() -> InstalledBundleState? {
        store.readBundleState()
    }

    public func readManifest(from bundleURL: URL) throws -> LinceBundleManifest {
        let manifestURL = bundleURL.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw LinceBundleError.manifestMissing(manifestURL)
        }
        let data = try Data(contentsOf: manifestURL)
        return try JSONDecoder().decode(LinceBundleManifest.self, from: data)
    }

    public func currentCustomPhraseSha256() -> String? {
        guard let data = try? Data(contentsOf: store.customPhraseURL) else { return nil }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Returns true if `custom_phrase.txt` was modified since the last successful deployment.
    public func hasPendingCustomPhraseChanges() -> Bool {
        guard let installed = readInstalledState(), installed.effectiveStatus == .deployed else {
            return false
        }
        return installed.customPhraseSha256 != currentCustomPhraseSha256()
    }

    public func needsInstall(bundleURL: URL) -> Bool {
        guard store.isDeployed,
              let installed = readInstalledState(),
              installed.effectiveStatus == .deployed,
              let manifest = try? readManifest(from: bundleURL) else {
            return true
        }
        if installed.contentSha256 != manifest.contentSha256
            || installed.resourceEpoch != manifest.resourceEpoch {
            return true
        }
        return !verifyInstalledIntegrity(manifest: manifest)
    }

    /// Verifies that every managed and shared file declared in `manifest` exists on disk,
    /// matches its declared byte size, and matches its SHA-256 digest.
    public func verifyInstalledIntegrity(manifest: LinceBundleManifest) -> Bool {
        let fm = FileManager.default
        func check(_ entry: LinceBundleManifest.FileEntry, under root: URL) -> Bool {
            let url = root.appendingPathComponent(entry.path)
            guard let attrs = try? fm.attributesOfItem(atPath: url.path),
                  let fileSize = attrs[.size] as? NSNumber,
                  fileSize.intValue == entry.size else {
                return false
            }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                return false
            }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return digest.caseInsensitiveCompare(entry.sha256) == .orderedSame
        }

        for entry in manifest.sharedFiles {
            if !check(entry, under: store.sharedDataURL) { return false }
        }
        for entry in manifest.files where entry.install != "seed" {
            if !check(entry, under: store.userDataURL) { return false }
        }
        return true
    }

    /// Synchronizes bundled resources into `shared/` and `user/` directories and records `.pending` state.
    /// Does NOT mark deployment as succeeded until `markDeploymentSucceeded(_:)` is called after `backend.deploy()`.
    @discardableResult
    public func installResources(
        from bundleURL: URL,
        progress: (@Sendable (String, Double) -> Void)? = nil
    ) throws -> PendingBundleInstall {
        let fm = FileManager.default
        guard fm.fileExists(atPath: bundleURL.path) else {
            throw LinceBundleError.bundleNotFound(bundleURL)
        }
        try store.ensureDirectories()
        let manifest = try readManifest(from: bundleURL)
        let previousState = readInstalledState()

        // Write `.pending` state BEFORE modifying or deleting any files on disk so a
        // mid-install failure can never leave a stale `.deployed` state behind.
        let plannedManaged = manifest.files.filter { $0.install != "seed" }.map(\.path)
        let plannedShared = manifest.sharedFiles.map(\.path)
        let initialPending = PendingBundleInstall(
            manifest: manifest,
            managedFiles: plannedManaged,
            sharedFiles: plannedShared
        )
        try writeState(pending: initialPending, status: .pending, deployToken: nil)

        let totalFiles = Double(max(1, manifest.sharedFiles.count + manifest.files.count))
        var completed = 0.0

        progress?("正在准备共享预设与 OpenCC 词库…", 0.05)
        let sharedSrcRoot = bundleURL.appendingPathComponent("shared", isDirectory: true)
        var newSharedPaths: [String] = []
        for entry in manifest.sharedFiles {
            try validateSafeRelativePath(entry.path)
            let src = sharedSrcRoot.appendingPathComponent(entry.path)
            let dst = store.sharedDataURL.appendingPathComponent(entry.path)
            try copyReplacing(from: src, to: dst)
            newSharedPaths.append(entry.path)
            completed += 1
            if Int(completed) % 10 == 0 {
                progress?("正在安装共享资源…", 0.05 + 0.25 * (completed / totalFiles))
            }
        }

        if let prev = previousState {
            let currentSet = Set(newSharedPaths)
            for oldPath in prev.installedSharedFiles where !currentSet.contains(oldPath) {
                try? fm.removeItem(at: store.sharedDataURL.appendingPathComponent(oldPath))
            }
        }

        progress?("正在安装猞猁拼音方案与词库…", 0.30)
        let dataSrcRoot = bundleURL.appendingPathComponent("data", isDirectory: true)
        var newManagedPaths: [String] = []
        for entry in manifest.files {
            try validateSafeRelativePath(entry.path)
            let src = dataSrcRoot.appendingPathComponent(entry.path)
            let dst = store.userDataURL.appendingPathComponent(entry.path)
            let isSeed = (entry.install == "seed")
            if isSeed {
                if !fm.fileExists(atPath: dst.path) {
                    try copyReplacing(from: src, to: dst)
                }
            } else {
                try copyReplacing(from: src, to: dst)
                newManagedPaths.append(entry.path)
            }
            completed += 1
            if Int(completed) % 10 == 0 {
                progress?("正在安装方案文件…", 0.30 + 0.55 * (completed / totalFiles))
            }
        }

        if let prev = previousState {
            let currentSet = Set(newManagedPaths)
            for oldPath in prev.installedFiles where !currentSet.contains(oldPath) {
                try? fm.removeItem(at: store.userDataURL.appendingPathComponent(oldPath))
            }
        }

        let pending = PendingBundleInstall(
            manifest: manifest,
            managedFiles: newManagedPaths,
            sharedFiles: newSharedPaths
        )
        try writeState(pending: pending, status: .pending, deployToken: nil)
        progress?("资源复制完成，准备编译词库…", 0.85)
        return pending
    }

    /// Commits `.deployed` state with a fresh `deployToken` after `backend.deploy()` succeeds.
    public func markDeploymentSucceeded(_ pending: PendingBundleInstall) throws {
        let token = UUID().uuidString
        try writeState(pending: pending, status: .deployed, deployToken: token)
    }

    /// Records a fresh `deployToken` and current `customPhraseSha256` after a redeploy
    /// (e.g. custom dictionary or backup update) without re-copying bundle files.
    public func bumpDeployTokenAfterRedeploy() throws {
        guard let prev = readInstalledState(), prev.effectiveStatus == .deployed else { return }
        let updated = InstalledBundleState(
            contentSha256: prev.contentSha256,
            resourceEpoch: prev.resourceEpoch,
            installedFiles: prev.installedFiles,
            installedSharedFiles: prev.installedSharedFiles,
            deployedAt: Date(),
            status: .deployed,
            deployToken: UUID().uuidString,
            customPhraseSha256: currentCustomPhraseSha256()
        )
        let encoded = try JSONEncoder().encode(updated)
        try encoded.write(to: store.bundleStateURL, options: .atomic)
    }

    /// Marks the pending install as `.failed` so `store.isDeployed` is false and `needsInstall` retries on next launch.
    public func markDeploymentFailed(_ pending: PendingBundleInstall) {
        try? writeState(pending: pending, status: .failed, deployToken: nil)
    }

    /// Marks current state as `.failed` if a redeploy failed.
    public func markCurrentDeploymentFailed() {
        guard let prev = readInstalledState() else { return }
        let failed = InstalledBundleState(
            contentSha256: prev.contentSha256,
            resourceEpoch: prev.resourceEpoch,
            installedFiles: prev.installedFiles,
            installedSharedFiles: prev.installedSharedFiles,
            deployedAt: Date(),
            status: .failed,
            deployToken: nil,
            customPhraseSha256: prev.customPhraseSha256
        )
        if let encoded = try? JSONEncoder().encode(failed) {
            try? encoded.write(to: store.bundleStateURL, options: .atomic)
        }
    }

    private func writeState(pending: PendingBundleInstall, status: BundleDeployStatus, deployToken: String?) throws {
        let state = InstalledBundleState(
            contentSha256: pending.manifest.contentSha256,
            resourceEpoch: pending.manifest.resourceEpoch,
            installedFiles: pending.managedFiles,
            installedSharedFiles: pending.sharedFiles,
            deployedAt: Date(),
            status: status,
            deployToken: deployToken,
            customPhraseSha256: status == .deployed ? currentCustomPhraseSha256() : nil
        )
        let encoded = try JSONEncoder().encode(state)
        try encoded.write(to: store.bundleStateURL, options: .atomic)
    }

    private func validateSafeRelativePath(_ path: String) throws {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\\"),
              !path.contains(":"),
              !path.split(separator: "/").contains("..") else {
            throw LinceBundleError.unsafePath(path)
        }
    }

    private func copyReplacing(from src: URL, to dst: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dst.path) {
            try fm.removeItem(at: dst)
        }
        try fm.copyItem(at: src, to: dst)
    }
}
