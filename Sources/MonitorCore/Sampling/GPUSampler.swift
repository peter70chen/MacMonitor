import CoreFoundation
import Foundation
import IOKit

public protocol AcceleratorRegistry: AnyObject {
    func findAccelerator() -> io_registry_entry_t
    func release(_ entry: io_registry_entry_t)
    func readPerformanceStats(from entry: io_registry_entry_t) -> GPUReading?
    func readGPUCoreCount(from entry: io_registry_entry_t) -> Int?
}

public final class IOKitAcceleratorRegistry: AcceleratorRegistry {
    private let kPerf = "PerformanceStatistics" as CFString
    private let kDevice = "Device Utilization %" as CFString
    private let kRenderer = "Renderer Utilization %" as CFString
    private let kTiler = "Tiler Utilization %" as CFString
    private let kCoreCount = "gpu-core-count" as CFString

    public init() {}

    public func findAccelerator() -> io_registry_entry_t {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else {
            return IO_OBJECT_NULL
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            if let prop = IORegistryEntryCreateCFProperty(service, kPerf, kCFAllocatorDefault, 0) {
                prop.release()
                return service
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return IO_OBJECT_NULL
    }

    public func release(_ entry: io_registry_entry_t) {
        if entry != IO_OBJECT_NULL {
            IOObjectRelease(entry)
        }
    }

    public func readPerformanceStats(from entry: io_registry_entry_t) -> GPUReading? {
        guard entry != IO_OBJECT_NULL,
              let unmanaged = IORegistryEntryCreateCFProperty(entry, kPerf, kCFAllocatorDefault, 0) else {
            return nil
        }
        let obj = unmanaged.takeRetainedValue()
        guard CFGetTypeID(obj) == CFDictionaryGetTypeID() else { return nil }
        let dict = obj as! CFDictionary

        func intValue(for key: CFString) -> Int? {
            guard let raw = CFDictionaryGetValue(dict, Unmanaged.passUnretained(key).toOpaque()) else {
                return nil
            }
            let val = Unmanaged<CFTypeRef>.fromOpaque(raw).takeUnretainedValue()
            guard CFGetTypeID(val) == CFNumberGetTypeID() else { return nil }
            let num = val as! CFNumber
            var out: Int64 = 0
            return CFNumberGetValue(num, .sInt64Type, &out) ? Int(out) : nil
        }

        return GPUStatsParser.validate(
            device: intValue(for: kDevice),
            renderer: intValue(for: kRenderer),
            tiler: intValue(for: kTiler)
        )
    }

    public func readGPUCoreCount(from entry: io_registry_entry_t) -> Int? {
        guard entry != IO_OBJECT_NULL,
              let unmanaged = IORegistryEntryCreateCFProperty(entry, kCoreCount, kCFAllocatorDefault, 0) else {
            return nil
        }
        let obj = unmanaged.takeRetainedValue()
        guard CFGetTypeID(obj) == CFNumberGetTypeID() else { return nil }
        let num = obj as! CFNumber
        var out: Int64 = 0
        guard CFNumberGetValue(num, .sInt64Type, &out), out > 0 else { return nil }
        return Int(out)
    }
}

/// Used strictly on the sampling serial queue.
public final class GPUSampler {
    private let registry: AcceleratorRegistry
    private var entry: io_registry_entry_t = IO_OBJECT_NULL
    private var consecutiveFailures = 0
    private var nextRediscoveryNs: UInt64 = 0
    private let rediscoveryCooldownNs: UInt64
    private let maxConsecutiveFailures: Int

    public init(
        registry: AcceleratorRegistry = IOKitAcceleratorRegistry(),
        maxConsecutiveFailures: Int = 5,
        rediscoveryCooldownNs: UInt64 = 60_000_000_000
    ) {
        self.registry = registry
        self.maxConsecutiveFailures = maxConsecutiveFailures
        self.rediscoveryCooldownNs = rediscoveryCooldownNs
    }

    deinit {
        if entry != IO_OBJECT_NULL {
            registry.release(entry)
            entry = IO_OBJECT_NULL
        }
    }

    public func detectCoreCount() -> Int? {
        if entry == IO_OBJECT_NULL {
            entry = registry.findAccelerator()
        }
        guard entry != IO_OBJECT_NULL else { return nil }
        return registry.readGPUCoreCount(from: entry)
    }

    public func sample(nowNs: UInt64 = DispatchTime.now().uptimeNanoseconds) -> GPUReading? {
        if entry == IO_OBJECT_NULL {
            guard nowNs >= nextRediscoveryNs else { return nil }
            entry = registry.findAccelerator()
            if entry == IO_OBJECT_NULL {
                nextRediscoveryNs = nowNs &+ rediscoveryCooldownNs
                return nil
            }
        }

        if let reading = registry.readPerformanceStats(from: entry) {
            consecutiveFailures = 0
            return reading
        }

        consecutiveFailures += 1
        if consecutiveFailures >= maxConsecutiveFailures {
            registry.release(entry)
            entry = IO_OBJECT_NULL
            consecutiveFailures = 0
            nextRediscoveryNs = nowNs &+ rediscoveryCooldownNs
        }
        return nil
    }
}
