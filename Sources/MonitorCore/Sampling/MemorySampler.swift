import CShims
import Darwin
import Foundation

/// Used strictly on the sampling serial queue.
public final class MemorySampler {
    private let host: mach_port_t
    public let pageSize: UInt64
    public let totalBytes: UInt64
    private var lastSwapUsedBytes: UInt64 = 0

    public init() {
        self.host = cs_mach_host_self_cached()
        let rawPageSize = UInt64(cs_vm_kernel_page_size())
        if rawPageSize == 4096 || rawPageSize == 16384 {
            self.pageSize = rawPageSize
        } else if let fallback = Sysctl.int32("hw.pagesize"), fallback > 0 {
            self.pageSize = UInt64(fallback)
        } else {
            self.pageSize = 16384
        }
        self.totalBytes = Sysctl.uint64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory
    }

    public func sampleSwap() -> UInt64 {
        var used: UInt64 = 0
        var total: UInt64 = 0
        if cs_get_swap_usage(&used, &total) == 0 {
            lastSwapUsedBytes = used
        }
        return lastSwapUsedBytes
    }

    public func sample(pressureLevel: Int, refreshSwap: Bool = false) -> MemoryReading? {
        if refreshSwap {
            _ = sampleSwap()
        }

        var vmStat = vm_statistics64_data_t()
        var count = cs_host_vm_info64_count()
        let kr: kern_return_t = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }

        let counts = VMPageCounts(
            internalPages: UInt64(vmStat.internal_page_count),
            purgeablePages: UInt64(vmStat.purgeable_count),
            wiredPages: UInt64(vmStat.wire_count),
            compressedPages: UInt64(vmStat.compressor_page_count),
            externalPages: UInt64(vmStat.external_page_count)
        )
        return MemoryMath.compute(
            counts: counts,
            pageSize: pageSize,
            totalBytes: totalBytes,
            swapUsedBytes: lastSwapUsedBytes,
            pressureLevel: pressureLevel
        )
    }
}
