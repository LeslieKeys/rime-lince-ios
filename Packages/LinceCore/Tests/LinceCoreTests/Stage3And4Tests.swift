import XCTest
@testable import LinceCore

final class Stage3And4Tests: XCTestCase {
    func testEncryptedBackupRoundTripAndWrongPasswordRejected() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-enc-bak-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        try store.ensureDirectories()
        let defaults = UserDefaults(suiteName: "test.enc.bak.\(UUID().uuidString)")!
        let settings = LinceSettingsStore(defaults: defaults)
        settings.autocorrectionStrength = .aggressive
        settings.numberRowEnabled = true
        settings.oneHandMode = .right

        let manager = BackupManager(store: store, settings: settings)
        let encURL = try manager.exportBackup(using: nil, password: "MySecretPassword123")
        XCTAssertTrue(BackupManager.isEncryptedBackup(at: encURL))

        // Mutate settings
        settings.autocorrectionStrength = .off
        settings.numberRowEnabled = false
        settings.oneHandMode = .off

        // Missing password fails
        XCTAssertThrowsError(try manager.importBackup(from: encURL, using: nil, password: nil))
        // Wrong password fails
        XCTAssertThrowsError(try manager.importBackup(from: encURL, using: nil, password: "WrongPassword"))

        // Correct password restores all settings cleanly
        _ = try manager.importBackup(from: encURL, using: nil, password: "MySecretPassword123")
        XCTAssertEqual(settings.autocorrectionStrength, .aggressive)
        XCTAssertTrue(settings.numberRowEnabled)
        XCTAssertEqual(settings.oneHandMode, .right)
    }

    func testSettingsVersionMigrationV1ToV2() {
        let suite = "test.migrate.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "lince.autocorrectionEnabled")
        // Version not set (v0/v1)
        let settings = LinceSettingsStore(defaults: defaults)
        XCTAssertEqual(settings.settingsVersion, LinceSettingsStore.currentSettingsVersion)
        XCTAssertEqual(settings.autocorrectionStrength, .off)
    }

    func testCustomDictConflictPreviewAndSkipDuplicates() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-conflict-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        let mgr = CustomDictionaryManager(store: store)
        try mgr.addEntry(CustomDictEntry(word: "猞猁", code: "sheli", weight: 100))
        try mgr.addEntry(CustomDictEntry(word: "拼音", code: "pinyin", weight: 50))

        let incomingURL = tmp.appendingPathComponent("incoming.txt")
        let content = """
        猞猁\tsheli\t100
        拼音\tpinyin\t200
        新词条\txincitiao\t99
        malformed_line_no_tab
        """
        try content.write(to: incomingURL, atomically: true, encoding: .utf8)

        let preview = try mgr.previewImport(from: incomingURL)
        XCTAssertEqual(preview.newCount, 1)
        XCTAssertEqual(preview.duplicateCount, 1)
        XCTAssertEqual(preview.overrideCount, 1)
        XCTAssertEqual(preview.malformedCount, 1)

        // Skip duplicates keeps original weight=50 for 拼音
        _ = try mgr.importFile(from: incomingURL, mode: .skipDuplicates)
        let entries = mgr.loadEntries()
        XCTAssertEqual(entries.first(where: { $0.word == "拼音" })?.weight, 50)
        XCTAssertNotNil(entries.first(where: { $0.word == "新词条" }))
    }

    func testDislikedCandidatesStoreAndDynamicPhrases() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-disliked-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let url = tmp.appendingPathComponent("disliked.json")
        let store1 = DislikedCandidatesStore(storageURL: url)
        store1.add("错词")
        XCTAssertTrue(store1.contains("错词"))
        store1.flush()

        let store2 = DislikedCandidatesStore(storageURL: url)
        XCTAssertTrue(store2.contains("错词"))
        store2.remove("错词")
        store2.flush()
        XCTAssertFalse(store2.contains("错词"))

        XCTAssertNotNil(DynamicPhraseExpander.expand(trigger: ";date"))
        XCTAssertNotNil(DynamicPhraseExpander.expand(trigger: ";time"))
        XCTAssertNotNil(DynamicPhraseExpander.expand(trigger: ";week"))
    }

    func testInputQueuePriorityAndMetricsReset() {
        let backend = DirectRimeBackend()
        let gate = DispatchSemaphore(value: 0)
        let done = DispatchGroup()
        var executionOrder: [String] = []
        let orderLock = NSLock()

        // Block rime-main briefly so both background and input tasks queue up
        done.enter()
        backend.enqueueAsync(kind: .input) {
            gate.wait()
            done.leave()
        }

        done.enter()
        backend.enqueueAsync(kind: .candidateRead) {
            orderLock.lock()
            executionOrder.append("bg")
            orderLock.unlock()
            done.leave()
        }

        done.enter()
        backend.enqueueAsync(kind: .input) {
            orderLock.lock()
            executionOrder.append("input")
            orderLock.unlock()
            done.leave()
        }

        gate.signal()
        done.wait()

        // Interactive input task MUST preempt background candidateRead task
        XCTAssertEqual(executionOrder, ["input", "bg"])

        backend.recordKeyMetrics(latencyMs: 2.5, queueDepth: 3, coalesced: true)
        backend.recordEndToEndLatency(ms: 4.2)
        let snap1 = backend.performanceSnapshot()
        XCTAssertEqual(snap1.sampleCount, 1)
        XCTAssertEqual(snap1.maxQueueDepth, 3)
        XCTAssertEqual(snap1.coalescedStaleCount, 1)
        XCTAssertGreaterThan(snap1.avgEndToEndMs, 0)

        backend.resetPerformanceMetrics()
        let snap2 = backend.performanceSnapshot()
        XCTAssertEqual(snap2.sampleCount, 0)
        XCTAssertEqual(snap2.maxQueueDepth, 0)
        XCTAssertEqual(snap2.coalescedStaleCount, 0)
        XCTAssertEqual(snap2.avgEndToEndMs, 0)
    }

    func testCorruptedEncryptedBackupThrows() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-corrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let corruptURL = tmp.appendingPathComponent("bad.lincebak.enc.json")
        let badJSON = #"{"magic":"LINCEENC1","saltBase64":"AAAA","combinedCiphertextBase64":"BBBB"}"#
        try badJSON.write(to: corruptURL, atomically: true, encoding: .utf8)

        let manager = BackupManager(store: AppGroupStore(rootURL: tmp))
        XCTAssertThrowsError(try manager.importBackup(from: corruptURL, using: nil, password: "pass"))
    }
}
