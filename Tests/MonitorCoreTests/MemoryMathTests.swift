import Testing
@testable import MonitorCore

@Suite("MemoryMath Tests")
struct MemoryMathTests {
    @Test("Activity Monitor memory formula with 16 KiB pages")
    func activityMonitorFormula() {
        let pageSize: UInt64 = 16_384
        let total64GiB: UInt64 = 68_719_476_736
        let counts = VMPageCounts(
            internalPages: 2_000_000,
            purgeablePages: 100_000,
            wiredPages: 400_000,
            compressedPages: 300_000,
            externalPages: 500_000
        )
        let reading = MemoryMath.compute(counts: counts, pageSize: pageSize, totalBytes: total64GiB)
        #expect(reading.appBytes == 1_900_000 * pageSize)
        #expect(reading.wiredBytes == 400_000 * pageSize)
        #expect(reading.compressedBytes == 300_000 * pageSize)
        #expect(reading.usedBytes == (1_900_000 + 400_000 + 300_000) * pageSize)
        #expect(reading.cachedBytes == 600_000 * pageSize)
        #expect(ByteFormatting.memoryGiB(total64GiB) == "64.0 GB")
    }

    @Test("Purgeable exceeding internal clamps App Memory to zero")
    func purgeableExceedsInternalClampsZero() {
        let counts = VMPageCounts(
            internalPages: 100,
            purgeablePages: 250,
            wiredPages: 50,
            compressedPages: 25,
            externalPages: 10
        )
        let reading = MemoryMath.compute(counts: counts, pageSize: 16_384, totalBytes: 68_719_476_736)
        #expect(reading.appBytes == 0)
        #expect(reading.usedBytes == (50 + 25) * 16_384)
    }
}
