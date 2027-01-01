import Foundation

/// Manages shared filesystem locations inside the App Group container
/// (`group.cn.llkeys.keys.rimelince`) or an injected root URL for testing.
public final class AppGroupStore: @unchecked Sendable {
    public let rootURL: URL
    /// True when backed by the real App Group container (or an explicit test rootURL),
    /// false when it had to fall back to the process-private Application Support directory.
    public let isUsingAppGroupContainer: Bool

    public init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
            self.isUsingAppGroupContainer = true
        } else if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: LinceConstants.appGroupId
        ) {
            self.rootURL = groupURL
            self.isUsingAppGroupContainer = true
        } else {
            // Fallback for unsigned simulator runs or non-entitled previews
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.rootURL = appSupport.appendingPathComponent(LinceConstants.appBundleId, isDirectory: true)
            self.isUsingAppGroupContainer = false
        }
    }

    public var sharedDataURL: URL { rootURL.appendingPathComponent("rime/shared", isDirectory: true) }
    public var userDataURL: URL { rootURL.appendingPathComponent("rime/user", isDirectory: true) }
    public var syncURL: URL { userDataURL.appendingPathComponent("sync", isDirectory: true) }
    public var bundleStateURL: URL { rootURL.appendingPathComponent("rime/bundle-state.json") }
    public var personalContextDirURL: URL { rootURL.appendingPathComponent("personal-context-prefs", isDirectory: true) }
    public var personalContextPairsURL: URL { personalContextDirURL.appendingPathComponent("pairs.tsv") }
    public var backupsDirURL: URL { rootURL.appendingPathComponent("backups", isDirectory: true) }
    public var correctionPriorURL: URL { userDataURL.appendingPathComponent("lince-correction-prior.bin") }
    public var customPhraseURL: URL { userDataURL.appendingPathComponent("custom_phrase.txt") }
    public var dislikedCandidatesURL: URL { personalContextDirURL.appendingPathComponent("disliked-candidates.json") }

    public var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: LinceConstants.appGroupId) ?? .standard
    }

    public func ensureDirectories() throws {
        let fm = FileManager.default
        for url in [sharedDataURL, userDataURL, syncURL, personalContextDirURL, backupsDirURL] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// Reads the latest installed bundle state from the shared container.
    public func readBundleState() -> InstalledBundleState? {
        guard let data = try? Data(contentsOf: bundleStateURL) else { return nil }
        return try? JSONDecoder().decode(InstalledBundleState.self, from: data)
    }

    /// Monotonic token identifying the last successful deployment (used by Keyboard Extension to detect reloads).
    public var currentDeployRevision: String? {
        guard let state = readBundleState(), state.effectiveStatus == .deployed else { return nil }
        return state.deployToken ?? "\(state.contentSha256)-\(Int(state.deployedAt.timeIntervalSince1970))"
    }

    /// Returns true ONLY if a deployment succeeded (`status == .deployed`) and the compiled build exists.
    public var isDeployed: Bool {
        let fm = FileManager.default
        let buildDir = userDataURL.appendingPathComponent("build", isDirectory: true)
        guard let state = readBundleState(), state.effectiveStatus == .deployed else {
            return false
        }
        return fm.fileExists(atPath: buildDir.appendingPathComponent("default.yaml").path)
    }
}
