import XCTest
@testable import LinceCore

final class BackupTests: XCTestCase {
    func testBackupExportAndImportRoundTrip() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-bak-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        try store.ensureDirectories()
        let defaults = UserDefaults(suiteName: "test.bak.\(UUID().uuidString)")!
        let settings = LinceSettingsStore(defaults: defaults)
        settings.activeSchemaId = LinceSchemaId.flypyDoublePinyin.rawValue
        settings.doublePinyinPreedit = true
        settings.themeId = .linceForest

        let phraseURL = store.userDataURL.appendingPathComponent("custom_phrase.txt")
        try "你好\tnihao\t1\n".write(to: phraseURL, atomically: true, encoding: .utf8)

        let manager = BackupManager(store: store, settings: settings)
        let backupURL = try manager.exportBackup(using: nil)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        // Mutate settings and restore from backup
        settings.activeSchemaId = LinceSchemaId.fullPinyin.rawValue
        settings.doublePinyinPreedit = false
        settings.themeId = .systemMaterial

        _ = try manager.importBackup(from: backupURL, using: nil)
        XCTAssertEqual(settings.activeSchemaId, LinceSchemaId.flypyDoublePinyin.rawValue)
        XCTAssertTrue(settings.doublePinyinPreedit)
        XCTAssertEqual(settings.themeId, .linceForest)
    }
}
