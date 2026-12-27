import Foundation

public enum ThermalLevel: String, Codable, Sendable, Equatable {
    case nominal
    case fair
    case serious
    case critical

    public var displayText: String {
        switch self {
        case .nominal: return "正常"
        case .fair: return "略高"
        case .serious: return "偏高"
        case .critical: return "嚴重"
        }
    }
}

public struct CPUReading: Equatable, Sendable {
    public var totalPercent: Double
    public var userPercent: Double
    public var systemPercent: Double

    public init(totalPercent: Double, userPercent: Double, systemPercent: Double) {
        self.totalPercent = totalPercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
    }
}

public struct GPUReading: Equatable, Sendable {
    public var devicePercent: Int
    public var rendererPercent: Int?
    public var tilerPercent: Int?

    public init(devicePercent: Int, rendererPercent: Int? = nil, tilerPercent: Int? = nil) {
        self.devicePercent = devicePercent
        self.rendererPercent = rendererPercent
        self.tilerPercent = tilerPercent
    }
}

public struct MemoryReading: Equatable, Sendable {
    public var totalBytes: UInt64
    public var usedBytes: UInt64
    public var appBytes: UInt64
    public var wiredBytes: UInt64
    public var compressedBytes: UInt64
    public var cachedBytes: UInt64
    public var swapUsedBytes: UInt64
    public var pressureLevel: Int

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return (Double(usedBytes) / Double(totalBytes)) * 100.0
    }

    public init(
        totalBytes: UInt64,
        usedBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        cachedBytes: UInt64,
        swapUsedBytes: UInt64 = 0,
        pressureLevel: Int = 1
    ) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.swapUsedBytes = swapUsedBytes
        self.pressureLevel = pressureLevel
    }
}

public struct DiskReading: Equatable, Sendable {
    public var volumePath: String
    public var totalBytes: UInt64
    public var importantAvailableBytes: UInt64
    public var rawAvailableBytes: UInt64
    public var usedFraction: Double

    public var purgeableBytes: UInt64 {
        importantAvailableBytes > rawAvailableBytes ? (importantAvailableBytes - rawAvailableBytes) : 0
    }

    public init(
        volumePath: String,
        totalBytes: UInt64,
        importantAvailableBytes: UInt64,
        rawAvailableBytes: UInt64,
        usedFraction: Double
    ) {
        self.volumePath = volumePath
        self.totalBytes = totalBytes
        self.importantAvailableBytes = importantAvailableBytes
        self.rawAvailableBytes = rawAvailableBytes
        self.usedFraction = usedFraction
    }
}

/// Text and severity shown for the SSD in the compact / expanded views.
public struct DiskDisplay: Equatable, Sendable {
    public var compact: String
    public var expanded: String
    public var detail: String
    public var severity: Severity

    public init(compact: String, expanded: String, detail: String, severity: Severity) {
        self.compact = compact
        self.expanded = expanded
        self.detail = detail
        self.severity = severity
    }
}

extension DiskReading {
    /// Available space shown to the user is the real `statfs` free space
    /// (`rawAvailableBytes`, same as `df` and consistent with `usedFraction`).
    /// `importantAvailableBytes` (`volumeAvailableCapacityForImportantUsage`) adds
    /// purgeable space whose CacheDelete estimate can stay stale after Time Machine
    /// local snapshots are deleted, which made the panel show ~1.9 TB free while
    /// only ~1.3 TB was actually free. It is therefore kept for diagnostics only,
    /// and the detail line does not show a "可清除" amount.
    public func display(thresholds: Thresholds = .default) -> DiskDisplay {
        let pct = Int((usedFraction * 100.0).rounded())
        return DiskDisplay(
            compact: CompactFormat.diskAvailableDecimal(rawAvailableBytes),
            expanded: ByteFormatting.diskDecimal(rawAvailableBytes, availableSuffix: true),
            detail: "共 \(ByteFormatting.diskDecimal(totalBytes)) · 已用 \(pct)%",
            severity: SeverityTracker.diskSeverity(
                availableBytes: rawAvailableBytes,
                totalBytes: totalBytes,
                thresholds: thresholds
            )
        )
    }
}

public struct NetworkReading: Equatable, Sendable {
    public var rxBytesPerSec: Double?
    public var txBytesPerSec: Double?
    public var primaryInterface: String?
    public var tailscaleInterface: String?
    public var tailscaleIPv4: String?
    public var tailscaleRxBytesPerSec: Double?
    public var tailscaleTxBytesPerSec: Double?

    public init(
        rxBytesPerSec: Double? = nil,
        txBytesPerSec: Double? = nil,
        primaryInterface: String? = nil,
        tailscaleInterface: String? = nil,
        tailscaleIPv4: String? = nil,
        tailscaleRxBytesPerSec: Double? = nil,
        tailscaleTxBytesPerSec: Double? = nil
    ) {
        self.rxBytesPerSec = rxBytesPerSec
        self.txBytesPerSec = txBytesPerSec
        self.primaryInterface = primaryInterface
        self.tailscaleInterface = tailscaleInterface
        self.tailscaleIPv4 = tailscaleIPv4
        self.tailscaleRxBytesPerSec = tailscaleRxBytesPerSec
        self.tailscaleTxBytesPerSec = tailscaleTxBytesPerSec
    }
}

public struct SystemReading: Equatable, Sendable {
    public var load1: Double
    public var load5: Double
    public var load15: Double
    public var cpuCoreCount: Int
    public var gpuCoreCount: Int?
    public var chipName: String
    public var thermal: ThermalLevel
    public var uptimeSeconds: TimeInterval

    public init(
        load1: Double,
        load5: Double,
        load15: Double,
        cpuCoreCount: Int,
        gpuCoreCount: Int?,
        chipName: String,
        thermal: ThermalLevel,
        uptimeSeconds: TimeInterval
    ) {
        self.load1 = load1
        self.load5 = load5
        self.load15 = load15
        self.cpuCoreCount = cpuCoreCount
        self.gpuCoreCount = gpuCoreCount
        self.chipName = chipName
        self.thermal = thermal
        self.uptimeSeconds = uptimeSeconds
    }
}

public struct ServiceReading: Equatable, Sendable, Identifiable {
    public var id: String
    public var displayName: String
    public var shortLabel: String
    public var status: ServiceStatus
    public var pids: [pid_t]
    public var cpuPercent: Double?
    public var memoryBytes: UInt64?
    public var detailNote: String?

    public init(
        id: String,
        displayName: String,
        shortLabel: String,
        status: ServiceStatus,
        pids: [pid_t] = [],
        cpuPercent: Double? = nil,
        memoryBytes: UInt64? = nil,
        detailNote: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.shortLabel = shortLabel
        self.status = status
        self.pids = pids
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.detailNote = detailNote
    }
}

public struct MetricSnapshot: Equatable, Sendable {
    public var timestamp: Date
    public var cpu: CPUReading?
    public var gpu: GPUReading?
    public var memory: MemoryReading?
    public var disk: DiskReading?
    public var network: NetworkReading?
    public var system: SystemReading?
    public var services: [ServiceReading]
    public var invalidRuleCount: Int

    public init(
        timestamp: Date = Date(),
        cpu: CPUReading? = nil,
        gpu: GPUReading? = nil,
        memory: MemoryReading? = nil,
        disk: DiskReading? = nil,
        network: NetworkReading? = nil,
        system: SystemReading? = nil,
        services: [ServiceReading] = [],
        invalidRuleCount: Int = 0
    ) {
        self.timestamp = timestamp
        self.cpu = cpu
        self.gpu = gpu
        self.memory = memory
        self.disk = disk
        self.network = network
        self.system = system
        self.services = services
        self.invalidRuleCount = invalidRuleCount
    }
}
