import Dispatch
import Foundation

public struct SamplingUpdate: Equatable, Sendable {
    public var display: DisplaySnapshot
    public var avoidPIDs: Set<pid_t>
    public var alertSeverity: Severity

    public init(display: DisplaySnapshot, avoidPIDs: Set<pid_t>, alertSeverity: Severity) {
        self.display = display
        self.avoidPIDs = avoidPIDs
        self.alertSeverity = alertSeverity
    }
}

/// Orchestrates all native samplers on a single serial utility queue.
/// All mutable state is strictly confined to `queue`.
public final class SamplingEngine: @unchecked Sendable, SamplingTickSink {
    private let queue: DispatchQueue
    private let timer: RepeatingTimer
    private var scheduler: SamplingScheduler!

    private var config: MonitorConfig
    private let cpuSampler: CPUSampler
    private let gpuSampler: GPUSampler
    private let memorySampler: MemorySampler
    private var memoryPressureMonitor: MemoryPressureMonitor?
    private let diskSampler: DiskSampler
    private let networkSampler: NetworkSampler
    private let systemSampler: SystemSampler
    private let processTable: ProcessTable
    private let serviceMatcher: ServiceMatcher

    private var cpuTracker: SeverityTracker
    private var gpuTracker: SeverityTracker
    private var memTracker: SeverityTracker
    private var swapTracker: SeverityTracker
    private var loadTracker: SeverityTracker

    private var latestCPU: CPUReading?
    private var latestGPU: GPUReading?
    private var latestMemory: MemoryReading?
    private var latestDisk: DiskReading?
    private var latestNetwork: NetworkReading?
    private var latestSystem: SystemReading?
    private var latestServices: [ServiceReading] = []
    private var latestTCPProbes: [String: Bool] = [:]
    private var lastTCPProbeNs: UInt64 = 0

    private var cpuHistory: [Double] = []
    private var gpuHistory: [Double] = []
    private var memHistory: [Double] = []
    private var netDownHistory: [Double] = []
    private let historyLimit = 60

    private var lastPublishedDisplay: DisplaySnapshot?
    private var lastAlertSeverity: Severity = .normal
    private var currentMode: ActivityMode = .dormant
    private var userPaused = false
    private var dirtyInDormant = false

    private let onDisplayUpdate: @Sendable (SamplingUpdate) -> Void
    private let onAlertSeverityChange: @Sendable (Severity) -> Void
    private let onModeTransition: @Sendable (ActivityMode) -> Void

    public init(
        config: MonitorConfig = .default,
        onDisplayUpdate: @escaping @Sendable (SamplingUpdate) -> Void,
        onAlertSeverityChange: @escaping @Sendable (Severity) -> Void = { _ in },
        onModeTransition: @escaping @Sendable (ActivityMode) -> Void = { _ in }
    ) {
        let q = DispatchQueue(label: "com.peter.mbp-server-monitor.sampling", qos: .utility)
        self.queue = q
        self.config = config
        self.onDisplayUpdate = onDisplayUpdate
        self.onAlertSeverityChange = onAlertSeverityChange
        self.onModeTransition = onModeTransition

        self.cpuSampler = CPUSampler()
        self.gpuSampler = GPUSampler()
        self.memorySampler = MemorySampler()
        self.diskSampler = DiskSampler()
        self.networkSampler = NetworkSampler(config: config.network, queue: q)
        let gpuCores = self.gpuSampler.detectCoreCount()
        self.systemSampler = SystemSampler(gpuCoreCount: gpuCores)
        self.processTable = ProcessTable()
        self.serviceMatcher = ServiceMatcher(rules: config.services)

        self.cpuTracker = SeverityTracker(pair: config.thresholds.cpu)
        self.gpuTracker = SeverityTracker(pair: config.thresholds.gpu)
        self.memTracker = SeverityTracker(pair: config.thresholds.memoryPercent)
        self.swapTracker = SeverityTracker(pair: config.thresholds.swapGB)
        self.loadTracker = SeverityTracker(pair: config.thresholds.loadPerCore)

        self.timer = RepeatingTimer(queue: q)
        self.scheduler = SamplingScheduler(timer: self.timer, sink: self, fastSeconds: config.sampling.fastSeconds)

        self.memoryPressureMonitor = MemoryPressureMonitor(queue: q) { [weak self] _ in
            self?.handleEventDrivenSignal()
        }
    }

    public func setActivityInputs(_ inputs: ActivityInputs) {
        queue.async { [weak self] in
            guard let self else { return }
            self.userPaused = inputs.userPaused
            let nextMode = inputs.mode
            if nextMode != self.currentMode {
                self.currentMode = nextMode
                self.onModeTransition(nextMode)
            }
            self.scheduler.transition(to: nextMode)
            if inputs.userPaused {
                self.publishIfChanged(force: true)
            }
        }
    }

    public func requestImmediateRefresh() {
        queue.async { [weak self] in
            guard let self else { return }
            if self.currentMode == .dormant {
                // Still allow on-demand status menu refresh if screen is awake
                self.performActiveTick(tickIndex: 0)
            } else {
                self.scheduler.triggerImmediateRefresh()
            }
        }
    }

    public func notifyThermalChanged() {
        queue.async { [weak self] in
            self?.handleEventDrivenSignal()
        }
    }

    public func reloadConfig(_ newConfig: MonitorConfig) {
        queue.async { [weak self] in
            guard let self else { return }
            self.config = newConfig
            self.networkSampler.updateConfig(newConfig.network)
            _ = self.serviceMatcher.reload(rules: newConfig.services)
            self.cpuTracker = SeverityTracker(pair: newConfig.thresholds.cpu)
            self.gpuTracker = SeverityTracker(pair: newConfig.thresholds.gpu)
            self.memTracker = SeverityTracker(pair: newConfig.thresholds.memoryPercent)
            self.swapTracker = SeverityTracker(pair: newConfig.thresholds.swapGB)
            self.loadTracker = SeverityTracker(pair: newConfig.thresholds.loadPerCore)
            self.scheduler.updateFastInterval(seconds: newConfig.sampling.fastSeconds)
            if self.currentMode == .active {
                self.performActiveTick(tickIndex: 0)
            } else if self.currentMode == .background {
                self.performBackgroundServiceScan()
            }
        }
    }

    // MARK: - SamplingTickSink (called strictly on `queue`)

    public func resetBaselines() {
        dispatchPrecondition(condition: .onQueue(queue))
        cpuSampler.resetBaseline()
        networkSampler.resetBaseline()
        processTable.resetUsageBaselines()
        dirtyInDormant = false
    }

    public func performActiveTick(tickIndex: UInt64) {
        dispatchPrecondition(condition: .onQueue(queue))
        let nowNs = MonotonicClock.uptimeNanoseconds()
        let fast = max(1, config.sampling.fastSeconds)
        let medEvery = UInt64(max(1, config.sampling.mediumSeconds / fast))
        let slowEvery = UInt64(max(1, config.sampling.slowSeconds / fast))

        let runMedium = (tickIndex % medEvery == 0)
        let runSlow = (tickIndex % slowEvery == 0)

        // Fast group (2s): CPU, GPU, RAM, Network
        if let cpu = cpuSampler.sample() {
            latestCPU = cpu
            appendHistory(&cpuHistory, value: cpu.totalPercent / 100.0)
        }
        latestGPU = gpuSampler.sample(nowNs: nowNs)
        if let gpu = latestGPU {
            appendHistory(&gpuHistory, value: Double(gpu.devicePercent) / 100.0)
        }
        let pressure = memoryPressureMonitor?.currentLevel ?? 1
        if let mem = memorySampler.sample(pressureLevel: pressure, refreshSwap: runMedium) {
            latestMemory = mem
            appendHistory(&memHistory, value: mem.usedPercent / 100.0)
        }
        let net = networkSampler.sample(nowNs: nowNs)
        latestNetwork = net
        if let down = net.rxBytesPerSec {
            // Normalize sparkline softly against 10 MB/s scale or dynamic peak
            appendHistory(&netDownHistory, value: down)
        }

        // Medium group (10s): System load/thermal, Services
        if runMedium {
            latestSystem = systemSampler.sample()
            if nowNs >= lastTCPProbeNs && (lastTCPProbeNs == 0 || nowNs - lastTCPProbeNs >= 30_000_000_000) {
                latestTCPProbes = TCPProbe.evaluateProbes(for: serviceMatcher.compiledRules)
                lastTCPProbeNs = nowNs
            }
            processTable.scan(matcher: serviceMatcher, collectRusage: true, nowNs: nowNs)
            latestServices = serviceMatcher.buildReadings(
                entries: processTable.entries,
                hasTailnetInterface: networkSampler.hasTailnetInterface,
                tcpProbeResults: latestTCPProbes
            )
        }

        // Slow group (60s): Disk
        if runSlow || latestDisk == nil {
            latestDisk = diskSampler.sample(nowNs: nowNs)
        }

        publishIfChanged(force: dirtyInDormant)
        dirtyInDormant = false
    }

    public func performBackgroundServiceScan() {
        dispatchPrecondition(condition: .onQueue(queue))
        let nowNs = MonotonicClock.uptimeNanoseconds()
        processTable.scan(matcher: serviceMatcher, collectRusage: false, nowNs: nowNs)
        latestServices = serviceMatcher.buildReadings(
            entries: processTable.entries,
            hasTailnetInterface: networkSampler.hasTailnetInterface,
            tcpProbeResults: latestTCPProbes
        )
        evaluateAndEmitAlertOnly()
    }

    private func handleEventDrivenSignal() {
        dispatchPrecondition(condition: .onQueue(queue))
        if currentMode == .dormant {
            dirtyInDormant = true
            evaluateAndEmitAlertOnly()
            return
        }
        let pressure = memoryPressureMonitor?.currentLevel ?? 1
        if var mem = latestMemory {
            mem.pressureLevel = pressure
            latestMemory = mem
        }
        if var sys = latestSystem {
            sys.thermal = SystemSampler.currentThermalLevel()
            latestSystem = sys
        }
        if currentMode == .active {
            publishIfChanged(force: false)
        } else {
            evaluateAndEmitAlertOnly()
        }
    }

    private func evaluateAndEmitAlertOnly() {
        let severity = computeOverallSeverity()
        if severity != lastAlertSeverity {
            lastAlertSeverity = severity
            onAlertSeverityChange(severity)
        }
    }

    private func computeOverallSeverity() -> Severity {
        var worst: Severity = .normal
        let pressureSev = SeverityTracker.memoryPressureSeverity(level: memoryPressureMonitor?.currentLevel ?? 1)
        worst = max(worst, pressureSev)
        let thermalSev = SeverityTracker.thermalSeverity(SystemSampler.currentThermalLevel())
        worst = max(worst, thermalSev)
        worst = max(worst, cpuTracker.current)
        worst = max(worst, gpuTracker.current)
        worst = max(worst, memTracker.current)
        for svc in latestServices where svc.status == .stopped || svc.status == .degraded {
            worst = max(worst, svc.status.severity)
        }
        return worst
    }

    private func publishIfChanged(force: Bool) {
        let display = buildDisplaySnapshot()
        let alert = display.overallSeverity
        if alert != lastAlertSeverity {
            lastAlertSeverity = alert
            onAlertSeverityChange(alert)
        }
        guard force || display != lastPublishedDisplay else { return }
        lastPublishedDisplay = display
        let avoidPIDs = serviceMatcher.pidsForServices(
            ids: Set(config.avoidWindows.serviceIDs),
            in: processTable.entries
        )
        onDisplayUpdate(SamplingUpdate(display: display, avoidPIDs: avoidPIDs, alertSeverity: alert))
    }

    private func buildDisplaySnapshot() -> DisplaySnapshot {
        let sys = latestSystem ?? systemSampler.sample()
        let cpuSev = cpuTracker.update(value: latestCPU?.totalPercent)
        let gpuSev = gpuTracker.update(value: latestGPU.map { Double($0.devicePercent) })
        let memPctSev = memTracker.update(value: latestMemory?.usedPercent)
        let pressureSev = SeverityTracker.memoryPressureSeverity(level: latestMemory?.pressureLevel ?? 1)
        let swapGB = latestMemory.map { Double($0.swapUsedBytes) / 1_073_741_824.0 }
        let swapSev = swapTracker.update(value: swapGB)
        let combinedMemSev = max(memPctSev, max(pressureSev, swapSev))

        let diskSev: Severity = latestDisk.map {
            SeverityTracker.diskSeverity(
                availableBytes: $0.importantAvailableBytes,
                totalBytes: $0.totalBytes,
                thresholds: config.thresholds
            )
        } ?? .unavailable

        let loadPerCore = sys.load1 / Double(max(1, sys.cpuCoreCount))
        let loadSev = loadTracker.update(value: loadPerCore)
        let thermalSev = SeverityTracker.thermalSeverity(sys.thermal)

        let totalMemGB = Int((Double(memorySampler.totalBytes) / 1_073_741_824.0).rounded())
        let gpuPart = sys.gpuCoreCount.map { " · \($0)C GPU" } ?? ""
        let subtitle = "\(sys.cpuCoreCount)C CPU\(gpuPart) · \(totalMemGB) GB · 運行 \(ByteFormatting.uptime(sys.uptimeSeconds))"

        let cpuCompact = CompactFormat.percent(latestCPU?.totalPercent)
        let cpuDetail: String = latestCPU.map {
            "使用者 \(Int($0.userPercent.rounded()))% · 系統 \(Int($0.systemPercent.rounded()))%"
        } ?? "使用者 — · 系統 —"

        let gpuCompact = latestGPU.map { "\($0.devicePercent)%" } ?? "—"
        let gpuDetail: String = {
            guard let g = latestGPU else { return "Render — · Tiler —" }
            let r = g.rendererPercent.map { "\($0)%" } ?? "—"
            let t = g.tilerPercent.map { "\($0)%" } ?? "—"
            return "Render \(r) · Tiler \(t)"
        }()

        let memCompact = latestMemory.map { CompactFormat.memoryGB($0.usedBytes) } ?? "—"
        let memExpanded = latestMemory.map { ByteFormatting.memoryPair(used: $0.usedBytes, total: $0.totalBytes) } ?? "—"
        let memDetail: String = {
            guard let m = latestMemory else { return "壓力 — · Swap —" }
            let swapStr = m.swapUsedBytes == 0 ? "0.0 GB" : ByteFormatting.memoryGiB(m.swapUsedBytes)
            return "壓力 \(pressureSev.accessibilityDescription) · Swap \(swapStr)"
        }()
        let memSubDetail: String = {
            guard let m = latestMemory else { return "App — · Wired — · 壓縮 —" }
            let app = String(format: "%.1f", Double(m.appBytes) / 1_073_741_824.0)
            let wired = String(format: "%.1f", Double(m.wiredBytes) / 1_073_741_824.0)
            let comp = String(format: "%.1f", Double(m.compressedBytes) / 1_073_741_824.0)
            return "App \(app) · Wired \(wired) · 壓縮 \(comp) GB"
        }()

        let diskCompact = latestDisk.map { CompactFormat.diskAvailableDecimal($0.importantAvailableBytes) } ?? "—"
        let diskExpanded = latestDisk.map { ByteFormatting.diskDecimal($0.importantAvailableBytes, availableSuffix: true) } ?? "—"
        let diskDetail: String = {
            guard let d = latestDisk else { return "—" }
            let pct = Int((d.usedFraction * 100.0).rounded())
            var text = "共 \(ByteFormatting.diskDecimal(d.totalBytes)) · 已用 \(pct)%"
            if d.purgeableBytes > 5_000_000_000 {
                text += " · 可清除 \(ByteFormatting.diskDecimal(d.purgeableBytes))"
            }
            return text
        }()

        let netCompactDown = latestNetwork?.rxBytesPerSec.map { CompactFormat.rate($0) } ?? "—"
        let netCompactUp = latestNetwork?.txBytesPerSec.map { CompactFormat.rate($0) } ?? "—"
        let netExpandedDown = "↓ \(ByteFormatting.networkRate(latestNetwork?.rxBytesPerSec))"
        let netExpandedDetail: String = {
            let up = "↑ \(ByteFormatting.networkRate(latestNetwork?.txBytesPerSec))"
            if let iface = latestNetwork?.primaryInterface {
                return "\(up) · \(iface)"
            }
            return up
        }()

        let normalizedNetHistory: [Double] = {
            let peak = max(netDownHistory.max() ?? 0, 100_000.0)
            return netDownHistory.map { min(1.0, max(0.0, $0 / peak)) }
        }()

        let tsConnected = latestNetwork?.tailscaleInterface != nil
        let tsStatusText = tsConnected ? "已連線" : "未連線"
        let tsDetail: String = {
            guard let ip = latestNetwork?.tailscaleIPv4 else { return "—" }
            let down = ByteFormatting.networkRate(latestNetwork?.tailscaleRxBytesPerSec)
            let up = ByteFormatting.networkRate(latestNetwork?.tailscaleTxBytesPerSec)
            return "\(ip) · ↓ \(down) ↑ \(up)"
        }()

        let serviceItems: [ServiceDisplayItem] = latestServices.map { svc in
            let detail: String
            if svc.status == .running || svc.status == .degraded {
                if let cpu = svc.cpuPercent, let mem = svc.memoryBytes {
                    detail = String(format: "CPU %.1f%% · %@", cpu, ByteFormatting.memoryShort(mem))
                } else if let mem = svc.memoryBytes {
                    detail = ByteFormatting.memoryShort(mem)
                } else if let note = svc.detailNote {
                    detail = note
                } else {
                    detail = "—"
                }
            } else {
                detail = svc.status.displayText
            }
            return ServiceDisplayItem(
                id: svc.id,
                displayName: svc.displayName,
                shortLabel: svc.shortLabel,
                status: svc.status,
                detailText: detail
            )
        }

        var overall: Severity = max(cpuSev, max(gpuSev, max(combinedMemSev, max(diskSev, max(loadSev, thermalSev)))))
        for s in latestServices where s.status == .stopped || s.status == .degraded {
            overall = max(overall, s.status.severity)
        }
        if overall == .unavailable { overall = .normal }

        return DisplaySnapshot(
            headerTitle: "MacBook Pro · \(sys.chipName)",
            headerSubtitle: subtitle,
            cpuCompact: cpuCompact,
            cpuExpanded: cpuCompact,
            cpuDetail: cpuDetail,
            cpuFraction: (latestCPU?.totalPercent ?? 0) / 100.0,
            cpuSeverity: cpuSev,
            cpuHistory: cpuHistory,
            gpuCompact: gpuCompact,
            gpuExpanded: gpuCompact,
            gpuDetail: gpuDetail,
            gpuFraction: Double(latestGPU?.devicePercent ?? 0) / 100.0,
            gpuSeverity: gpuSev,
            gpuHistory: gpuHistory,
            memCompact: memCompact,
            memExpanded: memExpanded,
            memDetail: memDetail,
            memSubDetail: memSubDetail,
            memFraction: (latestMemory?.usedPercent ?? 0) / 100.0,
            memSeverity: combinedMemSev,
            memPressureSeverity: pressureSev,
            memHistory: memHistory,
            diskCompact: diskCompact,
            diskExpanded: diskExpanded,
            diskDetail: diskDetail,
            diskFraction: latestDisk?.usedFraction ?? 0,
            diskSeverity: diskSev,
            netCompactDown: netCompactDown,
            netCompactUp: netCompactUp,
            netExpandedDown: netExpandedDown,
            netExpandedDetail: netExpandedDetail,
            netDownHistory: normalizedNetHistory,
            tailscaleStatusText: tsStatusText,
            tailscaleDetail: tsDetail,
            tailscaleConnected: tsConnected,
            loadExpanded: "負載 \(ByteFormatting.loadAverage(sys.load1, sys.load5, sys.load15))",
            loadSeverity: loadSev,
            systemDetail: "溫度 \(sys.thermal.displayText) · 運行 \(ByteFormatting.uptime(sys.uptimeSeconds))",
            thermalSeverity: thermalSev,
            services: serviceItems,
            overallSeverity: overall,
            isPaused: userPaused,
            invalidRuleCount: serviceMatcher.lastReport.rejectedRules.count
        )
    }

    private func appendHistory(_ array: inout [Double], value: Double) {
        array.append(value)
        if array.count > historyLimit {
            array.removeFirst(array.count - historyLimit)
        }
    }

    // MARK: - Headless `--once` diagnostic sampling (no UI, no window)

    public static func runOnceDiagnostic(config: MonitorConfig, intervalSeconds: TimeInterval = 1.0) -> String {
        let cpuSampler = CPUSampler(emaAlpha: 1.0)
        let gpuSampler = GPUSampler()
        let memSampler = MemorySampler()
        let diskSampler = DiskSampler()
        let netSampler = NetworkSampler(config: config.network, queue: nil)
        let gpuCores = gpuSampler.detectCoreCount()
        let sysSampler = SystemSampler(gpuCoreCount: gpuCores)
        let processTable = ProcessTable()
        let matcher = ServiceMatcher(rules: config.services, missThresholdForStopped: 1)

        // First sample: establish delta baselines
        let t0 = MonotonicClock.uptimeNanoseconds()
        _ = cpuSampler.sample()
        _ = netSampler.sample(nowNs: t0)
        processTable.scan(matcher: matcher, collectRusage: true, nowNs: t0)

        Thread.sleep(forTimeInterval: max(0.2, intervalSeconds))

        // Second sample: collect all readings with deltas
        let t1 = MonotonicClock.uptimeNanoseconds()
        let cpu = cpuSampler.sample()
        let gpu = gpuSampler.sample(nowNs: t1)
        let pressure = Int(Sysctl.int32("kern.memorystatus_vm_pressure_level") ?? 1)
        let mem = memSampler.sample(pressureLevel: pressure, refreshSwap: true)
        let disk = diskSampler.sample(nowNs: t1)
        let net = netSampler.sample(nowNs: t1)
        let sys = sysSampler.sample()
        let probes = TCPProbe.evaluateProbes(for: matcher.compiledRules)
        processTable.scan(matcher: matcher, collectRusage: true, nowNs: t1)
        let services = matcher.buildReadings(
            entries: processTable.entries,
            hasTailnetInterface: netSampler.hasTailnetInterface,
            tcpProbeResults: probes
        )

        var lines: [String] = []
        let gpuCoreText = sys.gpuCoreCount.map { " · \($0)C GPU" } ?? ""
        lines.append("=== MacBook Pro Server Monitor (--once) ===")
        lines.append("System:    \(sys.chipName) · \(sys.cpuCoreCount)C CPU\(gpuCoreText) · Uptime \(ByteFormatting.uptime(sys.uptimeSeconds))")
        if let cpu {
            lines.append(String(format: "CPU:       %.1f%% (user %.1f%%, sys %.1f%%)", cpu.totalPercent, cpu.userPercent, cpu.systemPercent))
        } else {
            lines.append("CPU:       —")
        }
        if let gpu {
            let r = gpu.rendererPercent.map { "\($0)%" } ?? "—"
            let t = gpu.tilerPercent.map { "\($0)%" } ?? "—"
            lines.append("GPU:       \(gpu.devicePercent)% (Renderer \(r), Tiler \(t))")
        } else {
            lines.append("GPU:       — (IOAccelerator PerformanceStatistics unavailable)")
        }
        if let mem {
            let pSev = SeverityTracker.memoryPressureSeverity(level: mem.pressureLevel)
            lines.append(
                "Memory:    \(ByteFormatting.memoryPair(used: mem.usedBytes, total: mem.totalBytes)) " +
                "(App \(ByteFormatting.memoryGiB(mem.appBytes)), Wired \(ByteFormatting.memoryGiB(mem.wiredBytes)), " +
                "Compressed \(ByteFormatting.memoryGiB(mem.compressedBytes)), Cached \(ByteFormatting.memoryGiB(mem.cachedBytes))) " +
                "| Swap \(ByteFormatting.memoryGiB(mem.swapUsedBytes)) | Pressure \(pSev.accessibilityDescription) (level \(mem.pressureLevel))"
            )
        } else {
            lines.append("Memory:    —")
        }
        if let disk {
            let pct = Int((disk.usedFraction * 100.0).rounded())
            lines.append(
                "Disk:      \(disk.volumePath) — Important Avail \(ByteFormatting.diskDecimal(disk.importantAvailableBytes)), " +
                "Raw Avail \(ByteFormatting.diskDecimal(disk.rawAvailableBytes)), Total \(ByteFormatting.diskDecimal(disk.totalBytes)) (\(pct)% used)"
            )
        } else {
            lines.append("Disk:      —")
        }
        let primaryIf = net.primaryInterface ?? "—"
        lines.append("Network:   ↓ \(ByteFormatting.networkRate(net.rxBytesPerSec))  ↑ \(ByteFormatting.networkRate(net.txBytesPerSec)) (primary: \(primaryIf))")
        if let tsIf = net.tailscaleInterface, let tsIP = net.tailscaleIPv4 {
            lines.append("Tailscale: \(tsIf) (\(tsIP)) ↓ \(ByteFormatting.networkRate(net.tailscaleRxBytesPerSec))  ↑ \(ByteFormatting.networkRate(net.tailscaleTxBytesPerSec))")
        } else {
            lines.append("Tailscale: no tailnet utun interface")
        }
        lines.append("Load Avg:  \(ByteFormatting.loadAverage(sys.load1, sys.load5, sys.load15)) (/\(sys.cpuCoreCount)C)")
        lines.append("Thermal:   \(sys.thermal.rawValue) (\(sys.thermal.displayText))")
        lines.append("Services (\(services.count) enabled, \(matcher.lastReport.rejectedRules.count) rejected):")
        for svc in services {
            let pidStr = svc.pids.isEmpty ? "none" : svc.pids.map(String.init).joined(separator: ",")
            let cpuStr = svc.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "—"
            let memStr = svc.memoryBytes.map { ByteFormatting.memoryShort($0) } ?? "—"
            let noteStr = svc.detailNote.map { " [\($0)]" } ?? ""
            lines.append("  - [\(svc.shortLabel)] \(svc.displayName): \(svc.status.rawValue) (\(svc.status.displayText)) | PIDs: \(pidStr) | CPU: \(cpuStr) | RAM: \(memStr)\(noteStr)")
        }
        return lines.joined(separator: "\n")
    }
}
