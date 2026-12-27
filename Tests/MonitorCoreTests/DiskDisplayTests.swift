import Testing
@testable import MonitorCore

@Suite("Disk Display Uses Real statfs Free Space")
struct DiskDisplayTests {
    // MBP after deleting Time Machine local snapshots:
    // real free ≈ 1.28 TB, but volumeAvailableCapacityForImportantUsage still
    // reported ≈ 1.94 TB because the purgeable estimate was stale.
    private let total: UInt64 = 1_995_218_165_760
    private let rawFree: UInt64 = 1_282_311_942_144
    private let inflatedImportant: UInt64 = 1_937_000_000_000

    private func reading(raw: UInt64, important: UInt64, usedFraction: Double) -> DiskReading {
        DiskReading(
            volumePath: "/System/Volumes/Data",
            totalBytes: total,
            importantAvailableBytes: important,
            rawAvailableBytes: raw,
            usedFraction: usedFraction
        )
    }

    @Test("Compact, expanded and detail use rawAvailableBytes even when importantAvailableBytes is inflated")
    func displayUsesRawAvailable() {
        let d = reading(raw: rawFree, important: inflatedImportant, usedFraction: 1.0 - Double(rawFree) / Double(total))
        #expect(d.purgeableBytes > 600_000_000_000)

        let shown = d.display()
        #expect(shown.compact == CompactFormat.diskAvailableDecimal(rawFree))
        #expect(shown.compact != CompactFormat.diskAvailableDecimal(inflatedImportant))
        #expect(shown.compact == "1.3T")

        #expect(shown.expanded == ByteFormatting.diskDecimal(rawFree, availableSuffix: true))
        #expect(shown.expanded != ByteFormatting.diskDecimal(inflatedImportant, availableSuffix: true))
        #expect(shown.expanded == "1.28 TB 可用")

        #expect(shown.detail == "共 2.0 TB · 已用 36%")
        #expect(!shown.detail.contains("可清除"))
    }

    @Test("Display is identical whether or not importantAvailableBytes is inflated")
    func displayIgnoresImportantAvailable() {
        let used = 1.0 - Double(rawFree) / Double(total)
        let inflated = reading(raw: rawFree, important: inflatedImportant, usedFraction: used).display()
        let plain = reading(raw: rawFree, important: rawFree, usedFraction: used).display()
        #expect(inflated == plain)
    }

    @Test("Severity follows rawAvailableBytes, so inflated importantAvailableBytes cannot hide a low disk")
    func severityUsesRawAvailable() {
        // Real free 40 GB (< 50 GB critical); inflated "important" free 1.9 TB would look normal.
        let low: UInt64 = 40_000_000_000
        let d = reading(raw: low, important: inflatedImportant, usedFraction: 0.98)
        #expect(SeverityTracker.diskSeverity(availableBytes: inflatedImportant, totalBytes: total) == .normal)
        #expect(d.display().severity == .critical)

        // Real free 120 GB (< 150 GB elevated).
        let mid: UInt64 = 120_000_000_000
        let e = reading(raw: mid, important: inflatedImportant, usedFraction: 0.94)
        #expect(e.display().severity == .elevated)

        // Healthy real free space stays normal.
        #expect(reading(raw: rawFree, important: inflatedImportant, usedFraction: 0.36).display().severity == .normal)
    }
}
