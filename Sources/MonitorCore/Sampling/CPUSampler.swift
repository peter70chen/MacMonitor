import CShims
import Darwin
import Foundation

/// Used strictly on the sampling serial queue.
public final class CPUSampler {
    private let host: mach_port_t
    private var previous: [UInt32] = []
    private var smoothedTotal: Double?
    private let emaAlpha: Double

    public init(emaAlpha: Double = 0.5) {
        self.host = cs_mach_host_self_cached()
        self.emaAlpha = emaAlpha
    }

    public func resetBaseline() {
        previous.removeAll(keepingCapacity: true)
        smoothedTotal = nil
    }

    public func sample() -> CPUReading? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            host,
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &info,
            &infoCount
        )
        guard kr == KERN_SUCCESS, let info else { return nil }

        defer {
            vm_deallocate(
                cs_mach_task_self(),
                vm_address_t(UInt(bitPattern: info)),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            )
        }

        let count = Int(cpuCount) * Int(CPU_STATE_MAX)
        var current = [UInt32]()
        current.reserveCapacity(count)
        for i in 0..<count {
            current.append(UInt32(bitPattern: info[i]))
        }

        defer { previous = current }

        guard previous.count == current.count,
              var reading = CPUMath.usage(previous: previous, current: current, cpuCount: Int(cpuCount)) else {
            return nil
        }

        if let prevSmooth = smoothedTotal {
            let next = emaAlpha * reading.totalPercent + (1.0 - emaAlpha) * prevSmooth
            smoothedTotal = next
            reading.totalPercent = next
        } else {
            smoothedTotal = reading.totalPercent
        }
        return reading
    }
}
