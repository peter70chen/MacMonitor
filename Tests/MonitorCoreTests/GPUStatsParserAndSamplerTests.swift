import Foundation
import IOKit
import Testing
@testable import MonitorCore

final class FakeAcceleratorRegistry: AcceleratorRegistry {
    var findCount = 0
    var releaseCount = 0
    var nextEntryToReturn: io_registry_entry_t = 42
    var readingsQueue: [GPUReading?] = []
    var defaultReading: GPUReading? = GPUReading(devicePercent: 18, rendererPercent: 10, tilerPercent: 4)

    func findAccelerator() -> io_registry_entry_t {
        findCount += 1
        return nextEntryToReturn
    }

    func release(_ entry: io_registry_entry_t) {
        releaseCount += 1
    }

    func readPerformanceStats(from entry: io_registry_entry_t) -> GPUReading? {
        if !readingsQueue.isEmpty {
            return readingsQueue.removeFirst()
        }
        return defaultReading
    }

    func readGPUCoreCount(from entry: io_registry_entry_t) -> Int? {
        24
    }
}

@Suite("GPUStatsParser and GPUSampler Tests")
struct GPUStatsParserAndSamplerTests {
    @Test("Valid dictionary parses all three keys")
    func validDict() throws {
        let dict: [String: Any] = [
            "Device Utilization %": NSNumber(value: 27),
            "Renderer Utilization %": Int64(19),
            "Tiler Utilization %": 8
        ]
        let r = try #require(GPUStatsParser.parse(dict))
        #expect(r.devicePercent == 27)
        #expect(r.rendererPercent == 19)
        #expect(r.tilerPercent == 8)
    }

    @Test("Missing Renderer and Tiler still returns Device")
    func partialKeys() throws {
        let dict: [String: Any] = ["Device Utilization %": 42]
        let r = try #require(GPUStatsParser.parse(dict))
        #expect(r.devicePercent == 42)
        #expect(r.rendererPercent == nil)
        #expect(r.tilerPercent == nil)
    }

    @Test("Out-of-range or wrong type returns nil")
    func invalidValuesReturnNil() {
        #expect(GPUStatsParser.parse(["Device Utilization %": 105]) == nil)
        #expect(GPUStatsParser.parse(["Device Utilization %": -1]) == nil)
        #expect(GPUStatsParser.parse(["Device Utilization %": "12%"]) == nil)
        #expect(GPUStatsParser.parse([:]) == nil)
    }

    @Test("5 consecutive failures release handle and enforce 60s rediscovery cooldown")
    func failureReleaseAndCooldown() {
        let fake = FakeAcceleratorRegistry()
        fake.defaultReading = nil
        let sampler = GPUSampler(registry: fake, maxConsecutiveFailures: 5, rediscoveryCooldownNs: 60_000_000_000)

        var now: UInt64 = 1_000_000_000
        for _ in 0..<4 {
            #expect(sampler.sample(nowNs: now) == nil)
            now += 2_000_000_000
        }
        #expect(fake.findCount == 1)
        #expect(fake.releaseCount == 0)

        // 5th consecutive failure triggers release and 60s cooldown
        #expect(sampler.sample(nowNs: now) == nil)
        #expect(fake.releaseCount == 1)

        // Within 60s: must not rediscover
        #expect(sampler.sample(nowNs: now + 30_000_000_000) == nil)
        #expect(fake.findCount == 1)

        // After 60s: rediscovers once
        fake.defaultReading = GPUReading(devicePercent: 15, rendererPercent: nil, tilerPercent: nil)
        let recovered = sampler.sample(nowNs: now + 60_000_000_000)
        #expect(fake.findCount == 2)
        #expect(recovered?.devicePercent == 15)
    }

    @Test("Successful read resets consecutive failure counter")
    func successResetsFailureCounter() {
        let fake = FakeAcceleratorRegistry()
        fake.readingsQueue = [nil, nil, nil, nil, GPUReading(devicePercent: 10), nil, nil, nil, nil]
        fake.defaultReading = nil
        let sampler = GPUSampler(registry: fake, maxConsecutiveFailures: 5, rediscoveryCooldownNs: 60_000_000_000)

        for i in 0..<9 {
            _ = sampler.sample(nowNs: UInt64(i + 1) * 2_000_000_000)
        }
        #expect(fake.releaseCount == 0)
    }
}
