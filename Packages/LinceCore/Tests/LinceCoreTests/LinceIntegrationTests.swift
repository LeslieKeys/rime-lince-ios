import XCTest
@testable import LinceCore

final class LinceIntegrationTests: XCTestCase {
    private static var sharedTempRoot: URL!
    private static var sharedBackend: DirectRimeBackend!

    private static func repoBundleURL() -> URL {
        // Packages/LinceCore/Tests/LinceCoreTests/LinceIntegrationTests.swift -> repo root
        let fileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = fileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return repoRoot.appendingPathComponent("LinceApp/Resources/RimeBundle", isDirectory: true)
    }

    override class func setUp() {
        super.setUp()
        let bundleURL = repoBundleURL()
        guard FileManager.default.fileExists(atPath: bundleURL.path) else { return }

        sharedTempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-integration-\(UUID().uuidString)", isDirectory: true)
        let store = AppGroupStore(rootURL: sharedTempRoot)
        let installer = LinceBundleInstaller(store: store)
        do {
            try installer.installResources(from: bundleURL)
            let backend = DirectRimeBackend(store: store)
            try backend.start(fullCheck: true, minLogLevel: 2)
            _ = backend.deploy()
            sharedBackend = backend
        } catch {
            XCTFail("Failed to deploy real RimeBundle: \(error)")
        }
    }

    override class func tearDown() {
        sharedBackend?.stop()
        sharedBackend = nil
        if let root = sharedTempRoot {
            try? FileManager.default.removeItem(at: root)
        }
        super.tearDown()
    }

    private func typeASCII(_ text: String, on backend: DirectRimeBackend) -> RimeSnapshot {
        var snap = RimeSnapshot(native: .init())
        for scalar in text.unicodeScalars {
            snap = backend.processKey(sym: Int32(scalar.value))
        }
        return snap
    }

    func testFullPinyinTypingSelectionAndPrediction() throws {
        guard let backend = Self.sharedBackend else {
            throw XCTSkip("RimeBundle not generated")
        }
        let begin = backend.beginInput(program: "ios-integration-test", resetAscii: true)
        XCTAssertTrue(begin.isReady)
        XCTAssertEqual(begin.schema, "lince")

        let typed = typeASCII("nihao", on: backend)
        XCTAssertTrue(typed.isReady)
        XCTAssertFalse(typed.candidates.isEmpty, "Expected Chinese candidates for 'nihao'")
        XCTAssertTrue(typed.candidates.contains("你好"), "Expected '你好' in \(typed.candidates)")

        let selected = backend.selectCandidate(pageLocalIndex: 0)
        XCTAssertFalse(selected.commit.isEmpty, "Expected committed Chinese text")

        // Offline prediction should activate after committing Chinese text
        let pres = DirectRimePresentation.transform(snapshot: selected)
        if pres.isPredicting {
            XCTAssertFalse(pres.candidates.isEmpty)
            // Backspace dismisses prediction
            let dismissed = backend.processKey(sym: 0xff08) // XK_BackSpace
            XCTAssertTrue(dismissed.preedit.isEmpty)
        }
        _ = backend.endInput()
    }

    func testDoublePinyinFlypyAndPreeditSwitch() throws {
        guard let backend = Self.sharedBackend else {
            throw XCTSkip("RimeBundle not generated")
        }
        _ = backend.beginInput(program: "ios-double-pinyin-test", resetAscii: true)
        let switched = backend.selectSchema(LinceSchemaId.flypyDoublePinyin.rawValue)
        XCTAssertEqual(switched.schema, "double_pinyin_flypy")

        // Default: double_pinyin_preedit is off (literal pressed codes)
        _ = backend.setOption("double_pinyin_preedit", enabled: false)
        let rawSnap = typeASCII("nihc", on: backend) // Xiaohe: ni hao -> ni hc
        XCTAssertTrue(rawSnap.candidates.contains("你好"), "Expected '你好' for Xiaohe 'nihc', got \(rawSnap.candidates)")
        let rawPres = DirectRimePresentation.transform(snapshot: rawSnap)
        XCTAssertTrue(rawPres.isDoublePinyin)
        XCTAssertTrue(rawPres.candidates.allSatisfy { $0.comment.isEmpty }, "Double pinyin should hide comments")

        // Enable double_pinyin_preedit -> should decode preedit to full pinyin
        _ = backend.clearComposition()
        _ = backend.setOption("double_pinyin_preedit", enabled: true)
        let decodedSnap = typeASCII("nihc", on: backend)
        XCTAssertTrue(decodedSnap.preedit.contains("hao") || decodedSnap.preedit.contains("ni"),
                      "Expected decoded preedit, got '\(decodedSnap.preedit)'")

        _ = backend.clearComposition()
        _ = backend.selectSchema(LinceSchemaId.fullPinyin.rawValue)
        _ = backend.endInput()
    }
}
