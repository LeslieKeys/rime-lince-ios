import XCTest
@testable import LinceCore

final class CorrectionAndRerankTests: XCTestCase {
    func testPinyinCorrectionGeneratesExpectedTypoVariants() {
        // Extra nearby key: mekiyou -> meiyou
        let variants = PinyinCorrection.rankedVariants(raw: "mekiyou", schema: "lince")
        XCTAssertTrue(variants.contains(where: { $0.input == "meiyou" }),
                      "Expected 'meiyou' in \(variants.prefix(10).map(\.input))")

        // Transposition: nihao -> niaho
        let trans = PinyinCorrection.rankedVariants(raw: "niaho", schema: "lince")
        XCTAssertTrue(trans.contains(where: { $0.input == "nihao" }),
                      "Expected 'nihao' in \(trans.prefix(10).map(\.input))")

        // Double pinyin preserves even-length pairs
        let dp = PinyinCorrection.rankedVariants(raw: "nihx", schema: "double_pinyin_flypy")
        XCTAssertTrue(dp.contains(where: { $0.input == "nihc" }))
        XCTAssertTrue(dp.allSatisfy { $0.input.count % 2 == 0 })
    }

    func testPersonalContextPreferenceStoreRerankingAndDecay() {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("personal-ctx-\(UUID().uuidString)/pairs.tsv")
        defer { try? FileManager.default.removeItem(at: tmp.deletingLastPathComponent()) }

        let nowMs: Int64 = 1_700_000_000_000
        let store = PersonalContextPreferenceStore(storageURL: tmp, clockMs: { nowMs }, asyncIO: false)

        // Single common function word context is ignored
        XCTAssertFalse(PersonalContextPreferenceStore.isValidContext("的"))
        XCTAssertTrue(PersonalContextPreferenceStore.isValidContext("苹果"))

        // Needs at least 2 confirmations before flipping Top-1
        store.recordSelection(context: "苹果", candidate: "手机", displayedRank: 2, competingTop1: "手记")
        XCTAssertNil(store.computeTopKPermutation(context: "苹果", candidateTexts: ["手记", "手机", "首级"]))

        // Second confirmation crosses count >= 2 and score >= 1.5
        store.recordSelection(context: "苹果", candidate: "手机", displayedRank: 2, competingTop1: "手记")
        let order = store.computeTopKPermutation(context: "苹果", candidateTexts: ["手记", "手机", "首级"])
        XCTAssertEqual(order, [1, 0, 2])

        // Different code-point length candidate is never promoted over Top-1
        store.recordSelection(context: "苹果", candidate: "手机壳", displayedRank: 2, competingTop1: "手记")
        store.recordSelection(context: "苹果", candidate: "手机壳", displayedRank: 2, competingTop1: "手记")
        let diffLen = store.computeTopKPermutation(context: "苹果", candidateTexts: ["手记", "手机壳"])
        XCTAssertNil(diffLen)

        // Persistence round-trip
        let reloaded = PersonalContextPreferenceStore(storageURL: tmp, clockMs: { nowMs }, asyncIO: false)
        XCTAssertEqual(reloaded.computeTopKPermutation(context: "苹果", candidateTexts: ["手记", "手机", "首级"]), [1, 0, 2])

        // Clear wipes memory & disk
        reloaded.clear()
        XCTAssertEqual(reloaded.entryCount(), 0)
    }

    func testHostContextCollectorExtractionAndPrivacy() {
        XCTAssertEqual(HostContextCollector.trailingHanContext(from: "hello 世界你好"), "世界你好")
        XCTAssertEqual(HostContextCollector.trailingHanContext(from: "世界你好!", isProtectedEditor: false), "")
        XCTAssertEqual(HostContextCollector.trailingHanContext(from: "世界你好", isProtectedEditor: true), "")

        let longHan = String(repeating: "汉", count: 25)
        XCTAssertEqual(HostContextCollector.trailingHanContext(from: longHan).count, 16)
    }

    func testRealEngineEndToEndAutocorrection() throws {
        let fileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = fileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bundleURL = repoRoot.appendingPathComponent("LinceApp/Resources/RimeBundle", isDirectory: true)
        guard FileManager.default.fileExists(atPath: bundleURL.path) else {
            throw XCTSkip("RimeBundle not generated")
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lince-corr-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = AppGroupStore(rootURL: tmp)
        let installer = LinceBundleInstaller(store: store)
        try installer.installResources(from: bundleURL)

        // Verify LCP1 prior binary loads cleanly
        let prior = try PinyinCorrectionPrior.load(from: store.correctionPriorURL)
        XCTAssertLessThan(prior.cost("meiyou"), prior.cost("mekiyou"))

        let backend = DirectRimeBackend(store: store)
        try backend.start(fullCheck: true, minLogLevel: 2)
        defer { backend.stop() }
        XCTAssertTrue(backend.deploy())

        let defaults = UserDefaults(suiteName: "test.corr.\(UUID().uuidString)")!
        let settings = LinceSettingsStore(defaults: defaults)
        settings.autocorrectionEnabled = true
        let session = LinceInputSession(backend: backend, settings: settings)
        _ = session.begin(program: "corr-test")

        var pres = RimePresentation.empty
        for scalar in "mekiyou".unicodeScalars {
            pres = session.processKey(sym: Int32(scalar.value))
        }
        XCTAssertTrue(pres.hasCorrection, "Expected correction to activate for 'mekiyou'")
        XCTAssertTrue(pres.candidates.contains(where: { $0.text == "没有" && $0.isCorrection }),
                      "Expected corrected candidate '没有', got \(pres.candidates.map { "\($0.text)(\($0.isCorrection))" })")
        XCTAssertFalse(pres.correctedRanges.isEmpty, "Expected italic diff range in preedit")

        // Selecting the corrected candidate commits '没有'
        if let idx = pres.candidates.firstIndex(where: { $0.text == "没有" }) {
            let committed = session.selectCandidate(displayedIndex: idx)
            XCTAssertEqual(committed.snapshot.commit, "没有")
        }
        session.end()
    }
}
