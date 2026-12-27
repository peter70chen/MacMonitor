import Foundation

public struct SeverityTracker: Equatable, Sendable {
    public let pair: ThresholdPair
    public private(set) var current: Severity = .normal
    private var pendingTarget: Severity?
    private var pendingCount: Int = 0

    public init(pair: ThresholdPair, initial: Severity = .normal) {
        self.pair = pair
        self.current = initial
    }

    public mutating func reset(to severity: Severity = .normal) {
        current = severity
        pendingTarget = nil
        pendingCount = 0
    }

    @discardableResult
    public mutating func update(value: Double?) -> Severity {
        guard let value else {
            pendingTarget = nil
            pendingCount = 0
            current = .unavailable
            return current
        }

        if current == .unavailable {
            current = .normal
        }

        let desired = desiredSeverity(for: value, current: current)
        if desired == current {
            pendingTarget = nil
            pendingCount = 0
            return current
        }

        if pendingTarget == desired {
            pendingCount += 1
        } else {
            pendingTarget = desired
            pendingCount = 1
        }

        let needed = max(1, pair.requiredSamples)
        if pendingCount >= needed {
            current = desired
            pendingTarget = nil
            pendingCount = 0
        }
        return current
    }

    private func desiredSeverity(for value: Double, current: Severity) -> Severity {
        switch current {
        case .unavailable, .normal:
            if value > pair.critical { return .critical }
            if value >= pair.elevated { return .elevated }
            return .normal
        case .elevated:
            if value > pair.critical { return .critical }
            if value < (pair.elevated - pair.hysteresis) { return .normal }
            return .elevated
        case .critical:
            if value < (pair.elevated - pair.hysteresis) { return .normal }
            if value < (pair.critical - pair.hysteresis) { return .elevated }
            return .critical
        }
    }

    public static func memoryPressureSeverity(level: Int) -> Severity {
        switch level {
        case 4...: return .critical
        case 2...3: return .elevated
        case 1: return .normal
        default: return .unavailable
        }
    }

    public static func thermalSeverity(_ state: ThermalLevel) -> Severity {
        switch state {
        case .nominal, .fair: return .normal
        case .serious: return .elevated
        case .critical: return .critical
        }
    }

    public static func diskSeverity(
        availableBytes: UInt64,
        totalBytes: UInt64,
        thresholds: Thresholds = .default
    ) -> Severity {
        guard totalBytes > 0 else { return .unavailable }
        let availPercent = (Double(availableBytes) / Double(totalBytes)) * 100.0
        let availGB = Double(availableBytes) / 1_000_000_000.0
        if availPercent < thresholds.diskAvailableCriticalPercent || availGB < thresholds.diskAvailableCriticalGB {
            return .critical
        }
        if availPercent < thresholds.diskAvailableElevatedPercent || availGB < thresholds.diskAvailableElevatedGB {
            return .elevated
        }
        return .normal
    }
}
