import Foundation
import SwiftUI
import LinceCore

@MainActor
final class LinceAppViewModel: ObservableObject {
    let store: AppGroupStore
    let settings: LinceSettingsStore
    let personalStore: PersonalContextPreferenceStore
    let backupManager: BackupManager
    let customDictManager: CustomDictionaryManager

    @Published var isDeployed: Bool = false
    @Published var isDeploying: Bool = false
    @Published var isKeyboardEnabled: Bool = false
    @Published var deployProgress: Double = 0
    @Published var deployStatusText: String = ""
    @Published var lastError: String?

    @Published var activeSchemaId: String
    @Published var autocorrectionEnabled: Bool
    @Published var doublePinyinPreedit: Bool
    @Published var doublePinyinKeyHints: Bool
    @Published var predictionEnabled: Bool
    @Published var emojiEnabled: Bool
    @Published var traditionalChinese: Bool
    @Published var hapticFeedbackEnabled: Bool
    @Published var swipeTypingEnabled: Bool
    @Published var themeId: LinceThemeId

    @Published var personalContextCount: Int = 0
    @Published var customDictEntries: [CustomDictEntry] = []
    @Published var hasPendingCustomDictDeploy: Bool = false

    init(store: AppGroupStore = AppGroupStore()) {
        self.store = store
        let settings = LinceSettingsStore(defaults: store.sharedDefaults)
        self.settings = settings
        self.personalStore = PersonalContextPreferenceStore(storageURL: store.personalContextPairsURL)
        self.backupManager = BackupManager(store: store, settings: settings)
        self.customDictManager = CustomDictionaryManager(store: store)

        self.activeSchemaId = settings.activeSchemaId
        self.autocorrectionEnabled = settings.autocorrectionEnabled
        self.doublePinyinPreedit = settings.doublePinyinPreedit
        self.doublePinyinKeyHints = settings.doublePinyinKeyHints
        self.predictionEnabled = settings.predictionEnabled
        self.emojiEnabled = settings.emojiEnabled
        self.traditionalChinese = settings.traditionalChinese
        self.hapticFeedbackEnabled = settings.hapticFeedbackEnabled
        self.swipeTypingEnabled = settings.swipeTypingEnabled
        self.themeId = settings.themeId

        refreshStatus()
    }

    func refreshStatus() {
        isDeployed = store.isDeployed
        isKeyboardEnabled = Self.checkKeyboardEnabled()
        personalContextCount = personalStore.entryCount()
        customDictEntries = customDictManager.loadEntries()
        hasPendingCustomDictDeploy = LinceBundleInstaller(store: store).hasPendingCustomPhraseChanges()
    }

    static func checkKeyboardEnabled(defaults: UserDefaults = .standard) -> Bool {
        guard let keyboards = defaults.stringArray(forKey: "AppleKeyboards") else { return false }
        return keyboards.contains(LinceConstants.keyboardBundleId)
    }

    func bundleURL() -> URL? {
        Bundle.main.url(forResource: "RimeBundle", withExtension: nil)
    }

    func autoDeployIfNeeded() async {
        guard let url = bundleURL() else {
            deployStatusText = "未找到内置方案资源包"
            return
        }
        let installer = LinceBundleInstaller(store: store)
        if installer.needsInstall(bundleURL: url) {
            await runDeploy(force: false)
        } else {
            refreshStatus()
        }
    }

    func runDeploy(force: Bool = true) async {
        guard !isDeploying else { return }
        guard let url = bundleURL() else {
            lastError = "应用包中缺少 RimeBundle 资源目录。"
            return
        }
        isDeploying = true
        lastError = nil
        deployProgress = 0.05
        deployStatusText = "准备离线部署…"

        let storeRef = self.store
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            let installer = LinceBundleInstaller(store: storeRef)
            var pendingInstall: PendingBundleInstall?
            do {
                if force || installer.needsInstall(bundleURL: url) {
                    pendingInstall = try installer.installResources(from: url) { message, progress in
                        Task { @MainActor in
                            self.deployStatusText = message
                            self.deployProgress = progress
                        }
                    }
                }
                await MainActor.run {
                    self.deployStatusText = "正在编译 Rime 词库与方案（首次约需数秒）…"
                    self.deployProgress = 0.88
                }
                let backend = DirectRimeBackend(store: storeRef)
                try backend.start(fullCheck: true, minLogLevel: 2)
                let ok = backend.deploy()
                backend.stop()
                guard ok else {
                    if let pendingInstall {
                        installer.markDeploymentFailed(pendingInstall)
                    } else {
                        installer.markCurrentDeploymentFailed()
                    }
                    throw LinceBundleError.deployFailed
                }
                if let pendingInstall {
                    try installer.markDeploymentSucceeded(pendingInstall)
                } else {
                    try installer.bumpDeployTokenAfterRedeploy()
                }
                return .success(())
            } catch {
                if let pendingInstall {
                    installer.markDeploymentFailed(pendingInstall)
                }
                return .failure(error)
            }
        }.value

        isDeploying = false
        switch result {
        case .success:
            deployProgress = 1.0
            deployStatusText = "方案部署完成"
            refreshStatus()
        case .failure(let error):
            lastError = error.localizedDescription
            deployStatusText = "部署失败"
        }
    }

    // MARK: - Setting Mutations

    func selectSchema(_ schema: LinceSchemaId) {
        activeSchemaId = schema.rawValue
        settings.activeSchemaId = schema.rawValue
    }

    func setAutocorrection(_ value: Bool) {
        autocorrectionEnabled = value
        settings.autocorrectionEnabled = value
    }

    func setDoublePinyinPreedit(_ value: Bool) {
        doublePinyinPreedit = value
        settings.doublePinyinPreedit = value
    }

    func setDoublePinyinKeyHints(_ value: Bool) {
        doublePinyinKeyHints = value
        settings.doublePinyinKeyHints = value
    }

    func setPrediction(_ value: Bool) {
        predictionEnabled = value
        settings.predictionEnabled = value
    }

    func setEmoji(_ value: Bool) {
        emojiEnabled = value
        settings.emojiEnabled = value
    }

    func setTraditional(_ value: Bool) {
        traditionalChinese = value
        settings.traditionalChinese = value
    }

    func setHaptic(_ value: Bool) {
        hapticFeedbackEnabled = value
        settings.hapticFeedbackEnabled = value
    }

    func setSwipeTyping(_ value: Bool) {
        swipeTypingEnabled = value
        settings.swipeTypingEnabled = value
    }

    func selectTheme(_ theme: LinceThemeId) {
        themeId = theme
        settings.themeId = theme
    }

    func clearPersonalContext() {
        personalStore.clear()
        refreshStatus()
    }

    // MARK: - Custom Dictionary

    func addCustomEntry(word: String, code: String, weight: Int?) throws {
        try customDictManager.addEntry(CustomDictEntry(word: word, code: code, weight: weight))
        refreshStatus()
    }

    func removeCustomEntry(_ entry: CustomDictEntry) throws {
        try customDictManager.removeEntry(entry)
        refreshStatus()
    }

    func importCustomDictionary(from url: URL, mode: CustomDictImportMode) throws -> CustomDictImportResult {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let result = try customDictManager.importFile(from: url, mode: mode)
        refreshStatus()
        return result
    }

    func generateTemplateFile(format: CustomDictTemplateFormat) throws -> URL {
        try customDictManager.writeTemplateFile(format: format)
    }

    func exportBackup() throws -> URL {
        let backend = DirectRimeBackend(store: store)
        if store.isDeployed {
            try? backend.start(fullCheck: false, minLogLevel: 2)
        }
        defer { backend.stop() }
        return try backupManager.exportBackup(using: store.isDeployed ? backend : nil)
    }

    func importBackup(from url: URL) throws -> BackupImportResult {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let backend = DirectRimeBackend(store: store)
        if store.isDeployed {
            try? backend.start(fullCheck: false, minLogLevel: 2)
        }
        defer { backend.stop() }
        let result = try backupManager.importBackup(from: url, using: store.isDeployed ? backend : nil)
        // Reload settings into published state
        activeSchemaId = settings.activeSchemaId
        autocorrectionEnabled = settings.autocorrectionEnabled
        doublePinyinPreedit = settings.doublePinyinPreedit
        doublePinyinKeyHints = settings.doublePinyinKeyHints
        predictionEnabled = settings.predictionEnabled
        emojiEnabled = settings.emojiEnabled
        traditionalChinese = settings.traditionalChinese
        hapticFeedbackEnabled = settings.hapticFeedbackEnabled
        swipeTypingEnabled = settings.swipeTypingEnabled
        themeId = settings.themeId
        refreshStatus()
        return result
    }
}
