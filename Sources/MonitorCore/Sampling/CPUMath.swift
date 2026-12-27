import Darwin
import Foundation

public enum CPUMath {
    public static func usage(previous: [UInt32], current: [UInt32], cpuCount: Int) -> CPUReading? {
        let stride = Int(CPU_STATE_MAX)
        let expected = cpuCount * stride
        guard cpuCount > 0, previous.count == expected, current.count == expected else {
            return nil
        }

        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalNice: UInt64 = 0
        var totalIdle: UInt64 = 0

        let userIdx = Int(CPU_STATE_USER)
        let sysIdx = Int(CPU_STATE_SYSTEM)
        let idleIdx = Int(CPU_STATE_IDLE)
        let niceIdx = Int(CPU_STATE_NICE)

        for cpu in 0..<cpuCount {
            let base = cpu * stride
            totalUser &+= UInt64(current[base + userIdx] &- previous[base + userIdx])
            totalSystem &+= UInt64(current[base + sysIdx] &- previous[base + sysIdx])
            totalIdle &+= UInt64(current[base + idleIdx] &- previous[base + idleIdx])
            totalNice &+= UInt64(current[base + niceIdx] &- previous[base + niceIdx])
        }

        let userAndNice = totalUser &+ totalNice
        let busy = userAndNice &+ totalSystem
        let total = busy &+ totalIdle
        guard total > 0 else { return nil }

        let totalPct = (Double(busy) / Double(total)) * 100.0
        let userPct = (Double(userAndNice) / Double(total)) * 100.0
        let sysPct = (Double(totalSystem) / Double(total)) * 100.0
        return CPUReading(
            totalPercent: min(100.0, max(0.0, totalPct)),
            userPercent: min(100.0, max(0.0, userPct)),
            systemPercent: min(100.0, max(0.0, sysPct))
        )
    }
}
