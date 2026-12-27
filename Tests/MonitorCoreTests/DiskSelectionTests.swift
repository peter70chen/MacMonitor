import Testing
@testable import MonitorCore

@Suite("Disk Selection and Formatting Tests")
struct DiskSelectionTests {
    @Test("Selects /System/Volumes/Data when present, falls back to / otherwise")
    func pathSelection() {
        #expect(DiskPathSelector.selectPath(exists: { $0 == "/System/Volumes/Data" }) == "/System/Volumes/Data")
        #expect(DiskPathSelector.selectPath(exists: { _ in false }) == "/")
    }

    @Test("Container usage fraction matches mbp-facts.txt APFS ratio (~64-65%)")
    func usageFractionMatchesFacts() {
        // 1.8 TiB = 1843.2 GiB, Avail = 647 GiB -> 1 - 647/1843.2 ≈ 0.649
        let frac = DiskPathSelector.usageFraction(totalBlocks: 18_432, availableBlocks: 6_470)
        #expect(frac > 0.64 && frac < 0.66)
    }

    @Test("Decimal formatting matches Finder (647 GiB -> 695 GB, 2 TB -> 2.0 TB)")
    func decimalFormatting() {
        let availBytes: UInt64 = 647 * 1_073_741_824
        #expect(ByteFormatting.diskDecimal(availBytes) == "695 GB")
        #expect(CompactFormat.diskAvailableDecimal(availBytes) == "695G")

        let twoTB: UInt64 = 2_000_000_000_000
        #expect(ByteFormatting.diskDecimal(twoTB) == "2.0 TB")
    }
}
