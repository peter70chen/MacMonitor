import Foundation
import Testing
@testable import MonitorCore

@Suite("ConfigStore Tests")
struct ConfigStoreTests {
    @Test("Default config encodes and decodes cleanly; missing and unknown fields are tolerated")
    func encodeDecodeAndForwardCompat() throws {
        let data = try JSONEncoder().encode(MonitorConfig.default)
        let decoded = try JSONDecoder().decode(MonitorConfig.self, from: data)
        #expect(decoded == MonitorConfig.default)

        let minimalWithUnknown = #"{"version": 2, "futureKey": true}"#
        let partial = try JSONDecoder().decode(MonitorConfig.self, from: Data(minimalWithUnknown.utf8))
        #expect(partial.sampling == .default)
        #expect(partial.network == .default)
    }

    @Test("Corrupted JSON falls back to default without overwriting user file")
    func corruptedConfigDoesNotOverwrite() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("mbpmon-cfg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let fileURL = tmpDir.appendingPathComponent("config.json")
        let broken = "{ not valid json !!!"
        try broken.write(to: fileURL, atomically: true, encoding: .utf8)

        let store = ConfigStore(configURL: fileURL)
        let result = store.load()
        #expect(result.usedFallback)
        #expect(result.errorDescription != nil)
        #expect(result.config == .default)

        let diskContent = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(diskContent == broken)
    }
}
