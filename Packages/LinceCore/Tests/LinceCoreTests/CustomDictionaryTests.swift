import XCTest
@testable import LinceCore

final class CustomDictionaryTests: XCTestCase {
    func testParseAndImportTxtAndDictYamlTemplates() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-custom-dict-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        let manager = CustomDictionaryManager(store: store)

        // Test TSV template round-trip
        let txtURL = try manager.writeTemplateFile(format: .customPhraseTxt)
        let txtResult = try manager.importFile(from: txtURL, mode: .replace)
        XCTAssertEqual(txtResult.importedCount, 4)
        XCTAssertEqual(txtResult.skippedLines, 0)
        XCTAssertEqual(manager.loadEntries().count, 4)

        // Test Rime .dict.yaml template merge (deduplicates overlapping "猞猁拼音\tshelipinyin")
        let yamlURL = try manager.writeTemplateFile(format: .rimeDictYaml)
        let yamlResult = try manager.importFile(from: yamlURL, mode: .merge)
        XCTAssertEqual(yamlResult.importedCount, 3)
        XCTAssertEqual(yamlResult.totalCount, 6) // 4 + 3 - 1 duplicate

        let entries = manager.loadEntries()
        XCTAssertTrue(entries.contains(where: { $0.word == "人工智能" && $0.code == "rengongzhineng" && $0.weight == 80 }))

        // Test inline add & remove
        try manager.addEntry(CustomDictEntry(word: "测试词条", code: "csct", weight: 200))
        XCTAssertEqual(manager.loadEntries().first?.word, "测试词条")
        try manager.removeEntry(CustomDictEntry(word: "测试词条", code: "csct", weight: 200))
        XCTAssertFalse(manager.loadEntries().contains(where: { $0.word == "测试词条" }))
    }
}
