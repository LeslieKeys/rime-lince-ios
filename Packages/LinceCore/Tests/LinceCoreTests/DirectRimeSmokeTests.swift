import XCTest
import CDirectRime
@testable import LinceCore

final class DirectRimeSmokeTests: XCTestCase {
    func testEngineStartDeployAndSessionLifecycle() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("lince-smoke-\(UUID().uuidString)")
        let sharedDir = tempRoot.appendingPathComponent("shared")
        let userDir = tempRoot.appendingPathComponent("user")
        try fm.createDirectory(at: sharedDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: userDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // Write a minimal default.yaml and trivial test schema to verify librime + lua + predict link cleanly.
        let defaultYaml = """
        config_version: '1.0'
        schema_list:
          - schema: smoke
        menu:
          page_size: 5
        """
        let smokeSchema = """
        schema:
          schema_id: smoke
          name: Smoke
          version: "1.0"
        engine:
          processors:
            - ascii_composer
            - speller
            - punctuator
            - selector
            - navigator
            - express_editor
          segmentors:
            - ascii_segmentor
            - abc_segmentor
            - fallback_segmentor
          translators:
            - echo_translator
        speller:
          alphabet: zyxwvutsrqponmlkjihgfedcba
        """
        try defaultYaml.write(to: sharedDir.appendingPathComponent("default.yaml"), atomically: true, encoding: .utf8)
        try smokeSchema.write(to: sharedDir.appendingPathComponent("smoke.schema.yaml"), atomically: true, encoding: .utf8)

        let queue = DispatchQueue(label: "test.rime-main")
        try queue.sync {
            let engine = DirectRimeEngine()
            try engine.start(
                withSharedDir: sharedDir.path,
                userDir: userDir.path,
                version: LinceConstants.distributionVersion,
                fullCheck: true,
                minLogLevel: 2
            )
            defer { engine.stop() }

            let deployed = engine.deploy()
            XCTAssertTrue(deployed)

            let beginSnap = engine.begin(
                withGeneration: 1,
                program: "smoke-test",
                noLearning: false,
                reuseAcrossApps: false,
                resetAscii: true
            )
            XCTAssertEqual(beginSnap.gate, .ready)
            XCTAssertEqual(beginSnap.schema, "smoke")

            // Type 'a' (ASCII 0x61)
            let keySnap = engine.key(withGeneration: 1, sym: 0x61, mask: 0, release: false, statistics: false)
            XCTAssertEqual(keySnap.gate, .ready)
            XCTAssertTrue(keySnap.handled)
            XCTAssertEqual(keySnap.preedit, "a")

            let endSnap = engine.end(withGeneration: 1)
            XCTAssertEqual(endSnap.generation, 1)
        }
    }
}
