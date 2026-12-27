import Darwin
import Foundation

/// Used strictly on the sampling serial queue.
public final class SystemSampler {
    public let cpuCoreCount: Int
    public let gpuCoreCount: Int?
    public let chipName: String
    private let bootTime: Date

    public init(gpuCoreCount: Int? = nil) {
        let cores = Int(Sysctl.int32("hw.ncpu") ?? Int32(ProcessInfo.processInfo.processorCount))
        self.cpuCoreCount = max(1, cores)
        self.gpuCoreCount = gpuCoreCount
        let rawBrand = Sysctl.string("machdep.cpu.brand_string") ?? "Apple Silicon"
        self.chipName = rawBrand.replacingOccurrences(of: "Apple ", with: "")
        self.bootTime = Sysctl.bootTime() ?? Date()
    }

    public static func currentThermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }

    public func sample(now: Date = Date()) -> SystemReading {
        var loads = [Double](repeating: 0.0, count: 3)
        let count = getloadavg(&loads, 3)
        let l1 = count >= 1 ? loads[0] : 0
        let l5 = count >= 2 ? loads[1] : 0
        let l15 = count >= 3 ? loads[2] : 0

        return SystemReading(
            load1: l1,
            load5: l5,
            load15: l15,
            cpuCoreCount: cpuCoreCount,
            gpuCoreCount: gpuCoreCount,
            chipName: chipName,
            thermal: Self.currentThermalLevel(),
            uptimeSeconds: max(0, now.timeIntervalSince(bootTime))
        )
    }
}
