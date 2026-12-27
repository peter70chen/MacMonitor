import Darwin
import Foundation

public enum DiskPathSelector {
    public static let preferredDataPath = "/System/Volumes/Data"
    public static let fallbackRootPath = "/"

    public static func selectPath(exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String {
        exists(preferredDataPath) ? preferredDataPath : fallbackRootPath
    }

    public static func usageFraction(totalBlocks: UInt64, availableBlocks: UInt64) -> Double {
        guard totalBlocks > 0 else { return 0 }
        let clampedAvail = min(totalBlocks, availableBlocks)
        return max(0.0, min(1.0, 1.0 - Double(clampedAvail) / Double(totalBlocks)))
    }
}

/// Used strictly on the sampling serial queue.
/// Runs fast `statfs` every slow tick (60s) and throttles `volumeAvailableCapacityForImportantUsageKey`
/// to at most once every 5 minutes or when raw availability shifts by >= 100 MB.
public final class DiskSampler {
    public let targetPath: String
    private var lastImportantBytes: UInt64?
    private var lastQueriedRawBytes: UInt64 = 0
    private var lastImportantQueryNs: UInt64 = 0
    private let importantRefreshIntervalNs: UInt64
    private let importantDeltaThresholdBytes: UInt64

    public init(
        targetPath: String = DiskPathSelector.selectPath(),
        importantRefreshIntervalNs: UInt64 = 300_000_000_000,
        importantDeltaThresholdBytes: UInt64 = 100_000_000
    ) {
        self.targetPath = targetPath
        self.importantRefreshIntervalNs = importantRefreshIntervalNs
        self.importantDeltaThresholdBytes = importantDeltaThresholdBytes
    }

    public func sample(nowNs: UInt64 = MonotonicClock.uptimeNanoseconds()) -> DiskReading? {
        var st = statfs()
        guard statfs(targetPath, &st) == 0 else { return nil }

        let blockSize = UInt64(st.f_bsize)
        let totalBytes = UInt64(st.f_blocks) &* blockSize
        let rawAvailable = UInt64(st.f_bavail) &* blockSize
        let usedFraction = DiskPathSelector.usageFraction(
            totalBlocks: UInt64(st.f_blocks),
            availableBlocks: UInt64(st.f_bavail)
        )

        let rawDelta = rawAvailable >= lastQueriedRawBytes
            ? (rawAvailable - lastQueriedRawBytes)
            : (lastQueriedRawBytes - rawAvailable)
        let elapsed = nowNs >= lastImportantQueryNs ? (nowNs - lastImportantQueryNs) : importantRefreshIntervalNs

        let shouldQueryImportant = (lastImportantBytes == nil)
            || (rawDelta >= importantDeltaThresholdBytes)
            || (elapsed >= importantRefreshIntervalNs)

        let importantAvailable: UInt64
        if shouldQueryImportant {
            let url = URL(fileURLWithPath: targetPath)
            if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
               let imp = values.volumeAvailableCapacityForImportantUsage,
               imp >= 0 {
                let impU64 = UInt64(imp)
                lastImportantBytes = impU64
                lastQueriedRawBytes = rawAvailable
                lastImportantQueryNs = nowNs
                importantAvailable = impU64
            } else {
                importantAvailable = lastImportantBytes ?? rawAvailable
            }
        } else if let prevImportant = lastImportantBytes {
            let signedDiff = Int64(bitPattern: rawAvailable) - Int64(bitPattern: lastQueriedRawBytes)
            let adjusted = Int64(bitPattern: prevImportant) + signedDiff
            importantAvailable = adjusted > 0 ? UInt64(bitPattern: adjusted) : rawAvailable
        } else {
            importantAvailable = rawAvailable
        }

        return DiskReading(
            volumePath: targetPath,
            totalBytes: totalBytes,
            importantAvailableBytes: importantAvailable,
            rawAvailableBytes: rawAvailable,
            usedFraction: usedFraction
        )
    }
}
