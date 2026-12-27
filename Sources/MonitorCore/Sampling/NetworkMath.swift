import Foundation

public enum NetworkMath {
    /// Sanity ceiling: 5 GB/s per interface delta (absorbs bogus reset spikes).
    public static let maxPlausibleBytesPerSec: Double = 5_000_000_000.0

    /// 64-bit monotonic counter delta. A decrease indicates an interface reset and returns 0.
    public static func delta64(previous: UInt64, current: UInt64, dtSeconds: Double) -> Double {
        guard dtSeconds > 0, current >= previous else { return 0 }
        let delta = Double(current - previous)
        let rate = delta / dtSeconds
        return rate > maxPlausibleBytesPerSec ? 0 : rate
    }

    /// 32-bit wrapping counter delta for fallback `getifaddrs` path.
    public static func delta32(previous: UInt32, current: UInt32, dtSeconds: Double) -> Double {
        guard dtSeconds > 0 else { return 0 }
        let diff = current &- previous
        let rate = Double(diff) / dtSeconds
        return rate > maxPlausibleBytesPerSec ? 0 : rate
    }
}
