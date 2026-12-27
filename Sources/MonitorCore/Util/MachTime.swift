import Darwin
import Foundation

public struct MachTimebase: Equatable, Sendable {
    public let numer: UInt32
    public let denom: UInt32

    public init(numer: UInt32, denom: UInt32) {
        self.numer = numer
        self.denom = denom == 0 ? 1 : denom
    }

    public static func current() -> MachTimebase {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return MachTimebase(numer: info.numer, denom: info.denom)
    }

    public func ticksToNanoseconds(_ ticks: UInt64) -> UInt64 {
        let (hi, lo) = ticks.multipliedFullWidth(by: UInt64(numer))
        if hi == 0 {
            return lo / UInt64(denom)
        }
        return (Double(ticks) * Double(numer) / Double(denom)).rounded() >= Double(UInt64.max)
            ? UInt64.max
            : UInt64((Double(ticks) * Double(numer) / Double(denom)).rounded())
    }

    public func ticksToSeconds(_ ticks: UInt64) -> Double {
        Double(ticks) * Double(numer) / Double(denom) / 1_000_000_000.0
    }
}

public enum MonotonicClock {
    public static func uptimeNanoseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }
}
