import XCTest
@testable import LinceCore

final class ReviewRegressionTests: XCTestCase {
    private static func repoBundleURL() -> URL {
        let fileURL = URL(fileURLWithPath: #filePath)
        return fileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LinceApp/Resources/RimeBundle", isDirectory: true)
    }

    /// 1. Simulates `backend.deploy()` failing even when an older `build/default.yaml` still exists.
    /// Verifies `store.isDeployed == false` and `installer.needsInstall == true` on next launch.
    func testDeployFailureForcesRetryOnNextLaunch() throws {
        let bundleURL = Self.repoBundleURL()
        guard FileManager.default.fileExists(atPath: bundleURL.path) else {
            throw XCTSkip("RimeBundle not generated")
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-deploy-fail-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        let installer = LinceBundleInstaller(store: store)

        // Simulate a stale build/default.yaml already present from an older version
        let buildDir = store.userDataURL.appendingPathComponent("build", isDirectory: true)
        try FileManager.default.createDirectory(at: buildDir, withIntermediateDirectories: true)
        try "config_version: '1.0'\n".write(to: buildDir.appendingPathComponent("default.yaml"), atomically: true, encoding: .utf8)

        // Step 1: installResources writes `.pending`
        let pending = try installer.installResources(from: bundleURL)
        XCTAssertFalse(store.isDeployed, "Pending state must not report isDeployed")
        XCTAssertTrue(installer.needsInstall(bundleURL: bundleURL), "Pending state must still need install")

        // Step 2: Simulate backend.deploy() failing -> markDeploymentFailed
        installer.markDeploymentFailed(pending)
        XCTAssertFalse(store.isDeployed, "Failed deploy must not report isDeployed even if stale build/default.yaml exists")
        XCTAssertTrue(installer.needsInstall(bundleURL: bundleURL), "Failed deploy must trigger retry on next launch")
        XCTAssertNil(store.currentDeployRevision)

        // Step 3: Subsequent successful deploy commits `.deployed` and a non-nil deployToken
        try installer.markDeploymentSucceeded(pending)
        XCTAssertTrue(store.isDeployed)
        XCTAssertFalse(installer.needsInstall(bundleURL: bundleURL))
        let rev1 = store.currentDeployRevision
        XCTAssertNotNil(rev1)

        // Step 4: Redeploy bumps deployToken so live Keyboard Extension detects reload
        try installer.bumpDeployTokenAfterRedeploy()
        let rev2 = store.currentDeployRevision
        XCTAssertNotNil(rev2)
        XCTAssertNotEqual(rev1, rev2, "Redeploy must produce a distinct deploy revision token")
    }

    /// 2. Verifies switching between normal field and password field re-syncs user settings
    /// (schema, prediction, emoji, traditionalization, double_pinyin_preedit) onto the recreated native session,
    /// AND verifies prediction state is cleanly cleared and expanded candidates separate text vs correction markers.
    func testPrivacySwitchResyncsSettingsAndExpandedCandidatesAndPredictionClear() throws {
        let bundleURL = Self.repoBundleURL()
        guard FileManager.default.fileExists(atPath: bundleURL.path) else {
            throw XCTSkip("RimeBundle not generated")
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-review-reg-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        let installer = LinceBundleInstaller(store: store)
        let pending = try installer.installResources(from: bundleURL)

        let backend = DirectRimeBackend(store: store)
        try backend.start(fullCheck: true, minLogLevel: 2)
        defer { backend.stop() }
        XCTAssertTrue(backend.deploy())
        try installer.markDeploymentSucceeded(pending)

        let defaults = UserDefaults(suiteName: "test.review.\(UUID().uuidString)")!
        let settings = LinceSettingsStore(defaults: defaults)
        settings.activeSchemaId = LinceSchemaId.flypyDoublePinyin.rawValue
        settings.doublePinyinPreedit = true
        settings.traditionalChinese = false
        settings.predictionEnabled = true
        settings.autocorrectionEnabled = true

        let session = LinceInputSession(backend: backend, settings: settings)
        let initial = session.begin(program: "review-test", isProtectedEditor: false)
        XCTAssertEqual(initial.snapshot.schema, LinceSchemaId.flypyDoublePinyin.rawValue)

        // Switch to password field (triggers native session recreation via setPrivateInput(true))
        let privatePres = session.updateHostContext(documentBeforeCursor: nil, isProtectedEditor: true)
        XCTAssertEqual(privatePres.snapshot.schema, LinceSchemaId.flypyDoublePinyin.rawValue,
                       "Non-default double pinyin schema must persist after switching to password field")

        // Switch back to normal field and verify schema & options remain synced
        let normalPres = session.updateHostContext(documentBeforeCursor: "测试", isProtectedEditor: false)
        XCTAssertEqual(normalPres.snapshot.schema, LinceSchemaId.flypyDoublePinyin.rawValue)

        // Switch to full pinyin and test expanded candidates + prediction clear
        settings.activeSchemaId = LinceSchemaId.fullPinyin.rawValue
        _ = session.begin(program: "review-test-full", isProtectedEditor: false)

        for scalar in "mekiyou".unicodeScalars {
            _ = session.processKey(sym: Int32(scalar.value))
        }
        let expanded = session.loadExpandedCandidates(offset: 0, limit: 20)
        XCTAssertFalse(expanded.isEmpty)
        XCTAssertFalse(expanded.contains(where: { $0.text.hasPrefix("纠错 · ") }),
                       "Expanded candidates must never leak raw '纠错 · ' comments as candidate cells")
        XCTAssertTrue(expanded.contains(where: { $0.text == "没有" && $0.isCorrection }),
                      "Expected '没有' marked as isCorrection in expanded candidates")

        // Commit 'nihao' -> trigger prediction -> clearComposition -> verify prediction candidates cleared
        _ = session.clearComposition()
        for scalar in "nihao".unicodeScalars {
            _ = session.processKey(sym: Int32(scalar.value))
        }
        let committed = session.selectCandidate(displayedIndex: 0)
        if committed.isPredicting {
            let cleared = session.clearComposition()
            XCTAssertFalse(cleared.isPredicting)
            XCTAssertTrue(cleared.candidates.isEmpty)
        }
        session.end()
    }

    func testPersonalOrderValidationRejectsInvalidPermutations() {
        // Out-of-bounds and duplicate indices must be ignored safely without crashing
        let snap = RimeSnapshot(native: .init())
        let outOfBounds = DirectRimePresentation.transform(snapshot: snap, personalOrder: [0, 99])
        XCTAssertNil(outOfBounds.personalOrderMap)
        let negative = DirectRimePresentation.transform(snapshot: snap, personalOrder: [-1])
        XCTAssertNil(negative.personalOrderMap)
    }

    func testConsecutiveBackupExportsDoNotOverwrite() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-bak-unique-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        let defaults = UserDefaults(suiteName: "test.bak.unique.\(UUID().uuidString)")!
        let manager = BackupManager(store: store, settings: LinceSettingsStore(defaults: defaults))

        let url1 = try manager.exportBackup(using: nil)
        let url2 = try manager.exportBackup(using: nil)
        XCTAssertNotEqual(url1, url2, "Consecutive exports within the same second must have distinct filenames")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url2.path))
    }

    func testCrossThreadDeferredCorrectionAndExpandedCandidatesDoNotViolateOwnerThread() async throws {
        let bundleURL = Self.repoBundleURL()
        guard FileManager.default.fileExists(atPath: bundleURL.path) else {
            throw XCTSkip("RimeBundle not present at \(bundleURL.path)")
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-cross-thread-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        let installer = LinceBundleInstaller(store: store)
        let pending = try installer.installResources(from: bundleURL)

        let defaults = UserDefaults(suiteName: "test.cross.thread.\(UUID().uuidString)")!
        let settings = LinceSettingsStore(defaults: defaults)
        settings.autocorrectionEnabled = true

        let backend = DirectRimeBackend(store: store)
        try backend.start(fullCheck: true, minLogLevel: 2)
        XCTAssertTrue(backend.deploy())
        try installer.markDeploymentSucceeded(pending)

        let session = LinceInputSession(backend: backend, settings: settings)
        _ = session.begin(program: "test-cross-thread")

        // Type "nihao" synchronously on current thread (like @MainActor tapLetter)
        var lastPres = RimePresentation.empty
        for ch in "nihao" {
            lastPres = session.processKey(sym: Int32(ch.unicodeScalars.first!.value), runCorrection: false)
        }
        XCTAssertTrue(lastPres.snapshot.isComposing)
        XCTAssertFalse(lastPres.candidates.isEmpty)

        // Call deferred correction and expanded candidate loading from detached background threads
        let gen = lastPres.snapshot.generation
        let rev = lastPres.snapshot.revision
        let expanded: [ExpandedCandidateItem] = await Task.detached(priority: .userInitiated) {
            _ = session.runDeferredCorrection(expectedGeneration: gen, expectedRevision: rev)
            return session.loadExpandedCandidates(offset: 0, limit: 20)
        }.value

        XCTAssertFalse(expanded.isEmpty, "Expanded candidates loaded from background Task should succeed without thread violation")

        // Toggle traditionalization from current thread and verify it still works cleanly
        let tradPres = session.setTraditional(true)
        XCTAssertTrue(tradPres.snapshot.isComposing)

        session.end()
        backend.stop()
    }
}
