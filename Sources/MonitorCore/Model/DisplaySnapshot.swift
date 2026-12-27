import Foundation

public struct ServiceDisplayItem: Equatable, Sendable, Identifiable {
    public var id: String
    public var displayName: String
    public var shortLabel: String
    public var status: ServiceStatus
    public var detailText: String

    public init(
        id: String,
        displayName: String,
        shortLabel: String,
        status: ServiceStatus,
        detailText: String
    ) {
        self.id = id
        self.displayName = displayName
        self.shortLabel = shortLabel
        self.status = status
        self.detailText = detailText
    }
}

public struct DisplaySnapshot: Equatable, Sendable {
    public var headerTitle: String
    public var headerSubtitle: String

    // Compact & Expanded primary metrics
    public var cpuCompact: String
    public var cpuExpanded: String
    public var cpuDetail: String
    public var cpuFraction: Double
    public var cpuSeverity: Severity
    public var cpuHistory: [Double]

    public var gpuCompact: String
    public var gpuExpanded: String
    public var gpuDetail: String
    public var gpuFraction: Double
    public var gpuSeverity: Severity
    public var gpuHistory: [Double]

    public var memCompact: String
    public var memExpanded: String
    public var memDetail: String
    public var memSubDetail: String
    public var memFraction: Double
    public var memSeverity: Severity
    public var memPressureSeverity: Severity
    public var memHistory: [Double]

    public var diskCompact: String
    public var diskExpanded: String
    public var diskDetail: String
    public var diskFraction: Double
    public var diskSeverity: Severity

    public var netCompactDown: String
    public var netCompactUp: String
    public var netExpandedDown: String
    public var netExpandedDetail: String
    public var netDownHistory: [Double]

    public var tailscaleStatusText: String
    public var tailscaleDetail: String
    public var tailscaleConnected: Bool

    public var loadExpanded: String
    public var loadSeverity: Severity
    public var systemDetail: String
    public var thermalSeverity: Severity

    public var services: [ServiceDisplayItem]
    public var overallSeverity: Severity
    public var isPaused: Bool
    public var invalidRuleCount: Int

    public static let placeholder = DisplaySnapshot(
        headerTitle: "MacBook Pro",
        headerSubtitle: "採樣中…",
        cpuCompact: "—",
        cpuExpanded: "—",
        cpuDetail: "使用者 — · 系統 —",
        cpuFraction: 0,
        cpuSeverity: .unavailable,
        cpuHistory: [],
        gpuCompact: "—",
        gpuExpanded: "—",
        gpuDetail: "Render — · Tiler —",
        gpuFraction: 0,
        gpuSeverity: .unavailable,
        gpuHistory: [],
        memCompact: "—",
        memExpanded: "—",
        memDetail: "壓力 — · Swap —",
        memSubDetail: "App — · Wired — · 壓縮 —",
        memFraction: 0,
        memSeverity: .unavailable,
        memPressureSeverity: .unavailable,
        memHistory: [],
        diskCompact: "—",
        diskExpanded: "—",
        diskDetail: "—",
        diskFraction: 0,
        diskSeverity: .unavailable,
        netCompactDown: "—",
        netCompactUp: "—",
        netExpandedDown: "↓ —",
        netExpandedDetail: "↑ —",
        netDownHistory: [],
        tailscaleStatusText: "未連線",
        tailscaleDetail: "—",
        tailscaleConnected: false,
        loadExpanded: "負載 —",
        loadSeverity: .unavailable,
        systemDetail: "溫度 —",
        thermalSeverity: .unavailable,
        services: [],
        overallSeverity: .normal,
        isPaused: false,
        invalidRuleCount: 0
    )

    public static let worstCaseDebug = DisplaySnapshot(
        headerTitle: "MacBook Pro · M1 Max",
        headerSubtitle: "10C CPU · 24C GPU · 64 GB · 運行 128 天 23 小時",
        cpuCompact: "100%",
        cpuExpanded: "100%",
        cpuDetail: "使用者 72% · 系統 28%",
        cpuFraction: 1.0,
        cpuSeverity: .critical,
        cpuHistory: (0..<60).map { Double($0 % 10) / 10.0 },
        gpuCompact: "100%",
        gpuExpanded: "100%",
        gpuDetail: "Render 88% · Tiler 45%",
        gpuFraction: 1.0,
        gpuSeverity: .critical,
        gpuHistory: (0..<60).map { Double(($0 * 3) % 10) / 10.0 },
        memCompact: "64.0G",
        memExpanded: "64.0 / 64.0 GB",
        memDetail: "壓力 警戒 · Swap 12.4 GB",
        memSubDetail: "App 42.1 · Wired 10.3 · 壓縮 11.6 GB",
        memFraction: 1.0,
        memSeverity: .critical,
        memPressureSeverity: .critical,
        memHistory: (0..<60).map { 0.7 + Double($0 % 4) * 0.08 },
        diskCompact: "1.2T",
        diskExpanded: "1.20 TB 可用",
        diskDetail: "共 2.0 TB · 已用 96%",
        diskFraction: 0.96,
        diskSeverity: .critical,
        netCompactDown: "999M",
        netCompactUp: "999M",
        netExpandedDown: "↓ 999 MB/s",
        netExpandedDetail: "↑ 999 MB/s · en0",
        netDownHistory: (0..<60).map { Double($0) / 60.0 },
        tailscaleStatusText: "已連線",
        tailscaleDetail: "100.101.102.103 · ↓ 12.4 MB/s ↑ 3.2 MB/s",
        tailscaleConnected: true,
        loadExpanded: "負載 12.84 11.50 10.22",
        loadSeverity: .critical,
        systemDetail: "溫度 嚴重 · 運行 128 天 23 小時",
        thermalSeverity: .critical,
        services: [
            ServiceDisplayItem(id: "tailscale", displayName: "Tailscale", shortLabel: "TS", status: .running, detailText: "CPU 0.8% · 48 MB"),
            ServiceDisplayItem(id: "android-emulator", displayName: "Android Emulator", shortLabel: "EMU", status: .running, detailText: "CPU 24.5% · 4.2 GB"),
            ServiceDisplayItem(id: "tart-mac-v", displayName: "Tart Mac-V", shortLabel: "VM", status: .running, detailText: "CPU 12.3% · 8.1 GB"),
            ServiceDisplayItem(id: "livedub", displayName: "LiveDub", shortLabel: "LD", status: .notConfigured, detailText: "未偵測（需設定）"),
            ServiceDisplayItem(id: "line-aidiary", displayName: "LINE AI Diary", shortLabel: "AD", status: .idle, detailText: "閒置")
        ],
        overallSeverity: .critical,
        isPaused: false,
        invalidRuleCount: 0
    )

    public init(
        headerTitle: String,
        headerSubtitle: String,
        cpuCompact: String,
        cpuExpanded: String,
        cpuDetail: String,
        cpuFraction: Double,
        cpuSeverity: Severity,
        cpuHistory: [Double],
        gpuCompact: String,
        gpuExpanded: String,
        gpuDetail: String,
        gpuFraction: Double,
        gpuSeverity: Severity,
        gpuHistory: [Double],
        memCompact: String,
        memExpanded: String,
        memDetail: String,
        memSubDetail: String,
        memFraction: Double,
        memSeverity: Severity,
        memPressureSeverity: Severity,
        memHistory: [Double],
        diskCompact: String,
        diskExpanded: String,
        diskDetail: String,
        diskFraction: Double,
        diskSeverity: Severity,
        netCompactDown: String,
        netCompactUp: String,
        netExpandedDown: String,
        netExpandedDetail: String,
        netDownHistory: [Double],
        tailscaleStatusText: String,
        tailscaleDetail: String,
        tailscaleConnected: Bool,
        loadExpanded: String,
        loadSeverity: Severity,
        systemDetail: String,
        thermalSeverity: Severity,
        services: [ServiceDisplayItem],
        overallSeverity: Severity,
        isPaused: Bool,
        invalidRuleCount: Int
    ) {
        self.headerTitle = headerTitle
        self.headerSubtitle = headerSubtitle
        self.cpuCompact = cpuCompact
        self.cpuExpanded = cpuExpanded
        self.cpuDetail = cpuDetail
        self.cpuFraction = cpuFraction
        self.cpuSeverity = cpuSeverity
        self.cpuHistory = cpuHistory
        self.gpuCompact = gpuCompact
        self.gpuExpanded = gpuExpanded
        self.gpuDetail = gpuDetail
        self.gpuFraction = gpuFraction
        self.gpuSeverity = gpuSeverity
        self.gpuHistory = gpuHistory
        self.memCompact = memCompact
        self.memExpanded = memExpanded
        self.memDetail = memDetail
        self.memSubDetail = memSubDetail
        self.memFraction = memFraction
        self.memSeverity = memSeverity
        self.memPressureSeverity = memPressureSeverity
        self.memHistory = memHistory
        self.diskCompact = diskCompact
        self.diskExpanded = diskExpanded
        self.diskDetail = diskDetail
        self.diskFraction = diskFraction
        self.diskSeverity = diskSeverity
        self.netCompactDown = netCompactDown
        self.netCompactUp = netCompactUp
        self.netExpandedDown = netExpandedDown
        self.netExpandedDetail = netExpandedDetail
        self.netDownHistory = netDownHistory
        self.tailscaleStatusText = tailscaleStatusText
        self.tailscaleDetail = tailscaleDetail
        self.tailscaleConnected = tailscaleConnected
        self.loadExpanded = loadExpanded
        self.loadSeverity = loadSeverity
        self.systemDetail = systemDetail
        self.thermalSeverity = thermalSeverity
        self.services = services
        self.overallSeverity = overallSeverity
        self.isPaused = isPaused
        self.invalidRuleCount = invalidRuleCount
    }
}
