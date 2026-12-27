import Darwin
import Foundation

public struct VMPageCounts: Equatable, Sendable {
    public var internalPages: UInt64
    public var purgeablePages: UInt64
    public var wiredPages: UInt64
    public var compressedPages: UInt64
    public var externalPages: UInt64

    public init(
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressedPages: UInt64,
        externalPages: UInt64
    ) {
        self.internalPages = internalPages
        self.purgeablePages = purgeablePages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
        self.externalPages = externalPages
    }
}

public enum MemoryMath {
    /// Activity Monitor formula:
    /// App = max(0, internal - purgeable) * pageSize
    /// Wired = wire_count * pageSize
    /// Compressed = compressor_page_count * pageSize
    /// Used = App + Wired + Compressed
    /// Cached = (external + purgeable) * pageSize
    public static func compute(
        counts: VMPageCounts,
        pageSize: UInt64,
        totalBytes: UInt64,
        swapUsedBytes: UInt64 = 0,
        pressureLevel: Int = 1
    ) -> MemoryReading {
        let appPages = counts.internalPages > counts.purgeablePages
            ? (counts.internalPages - counts.purgeablePages)
            : 0
        let appBytes = appPages &* pageSize
        let wiredBytes = counts.wiredPages &* pageSize
        let compressedBytes = counts.compressedPages &* pageSize
        let usedBytes = appBytes &+ wiredBytes &+ compressedBytes
        let cachedBytes = (counts.externalPages &+ counts.purgeablePages) &* pageSize

        return MemoryReading(
            totalBytes: totalBytes,
            usedBytes: usedBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            cachedBytes: cachedBytes,
            swapUsedBytes: swapUsedBytes,
            pressureLevel: pressureLevel
        )
    }
}
