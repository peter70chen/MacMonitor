import Testing
@testable import MonitorCore

@Suite("SeverityTracker and Thresholds Tests")
struct SeverityTrackerTests {
    @Test("CPU requires 3 consecutive samples to escalate and hysteresis + 3 samples to de-escalate")
    func cpuHysteresis() {
        var tracker = SeverityTracker(pair: Thresholds.default.cpu)
        // Two samples > 85% do not trigger critical
        #expect(tracker.update(value: 90) == .normal)
        #expect(tracker.update(value: 91) == .normal)
        // Third sample triggers critical
        #expect(tracker.update(value: 92) == .critical)

        // Values within hysteresis band (80..85) stay critical
        #expect(tracker.update(value: 82) == .critical)
        #expect(tracker.update(value: 81) == .critical)
        #expect(tracker.update(value: 80.5) == .critical)

        // Below 85 - 5 = 80 requires 3 samples to drop to elevated
        #expect(tracker.update(value: 75) == .critical)
        #expect(tracker.update(value: 75) == .critical)
        #expect(tracker.update(value: 75) == .elevated)
    }

    @Test("Memory pressure levels map directly")
    func memoryPressureMapping() {
        #expect(SeverityTracker.memoryPressureSeverity(level: 1) == .normal)
        #expect(SeverityTracker.memoryPressureSeverity(level: 2) == .elevated)
        #expect(SeverityTracker.memoryPressureSeverity(level: 4) == .critical)
    }

    @Test("Load per core on 10-core M1 Max")
    func loadPerCore() {
        var tracker = SeverityTracker(pair: Thresholds.default.loadPerCore)
        #expect(tracker.update(value: 6.9 / 10.0) == .normal)
        #expect(tracker.update(value: 7.5 / 10.0) == .normal)
        #expect(tracker.update(value: 7.5 / 10.0) == .elevated)
        #expect(tracker.update(value: 10.5 / 10.0) == .elevated)
        #expect(tracker.update(value: 10.5 / 10.0) == .critical)
    }
}
