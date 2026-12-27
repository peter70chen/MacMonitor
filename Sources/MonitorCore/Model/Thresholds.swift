import Foundation

public struct ThresholdPair: Codable, Equatable, Sendable {
    public var elevated: Double
    public var critical: Double
    public var hysteresis: Double
    public var requiredSamples: Int

    public init(elevated: Double, critical: Double, hysteresis: Double = 5.0, requiredSamples: Int = 3) {
        self.elevated = elevated
        self.critical = critical
        self.hysteresis = hysteresis
        self.requiredSamples = requiredSamples
    }
}

public struct Thresholds: Codable, Equatable, Sendable {
    public var cpu: ThresholdPair
    public var gpu: ThresholdPair
    public var memoryPercent: ThresholdPair
    public var swapGB: ThresholdPair
    public var loadPerCore: ThresholdPair
    public var diskAvailableElevatedPercent: Double
    public var diskAvailableCriticalPercent: Double
    public var diskAvailableElevatedGB: Double
    public var diskAvailableCriticalGB: Double

    public static let `default` = Thresholds(
        cpu: ThresholdPair(elevated: 60.0, critical: 85.0, hysteresis: 5.0, requiredSamples: 3),
        gpu: ThresholdPair(elevated: 70.0, critical: 90.0, hysteresis: 5.0, requiredSamples: 3),
        memoryPercent: ThresholdPair(elevated: 75.0, critical: 90.0, hysteresis: 5.0, requiredSamples: 3),
        swapGB: ThresholdPair(elevated: 1.0, critical: 8.0, hysteresis: 0.25, requiredSamples: 2),
        loadPerCore: ThresholdPair(elevated: 0.7, critical: 1.0, hysteresis: 0.05, requiredSamples: 2),
        diskAvailableElevatedPercent: 15.0,
        diskAvailableCriticalPercent: 5.0,
        diskAvailableElevatedGB: 150.0,
        diskAvailableCriticalGB: 50.0
    )

    public init(
        cpu: ThresholdPair = Thresholds.default.cpu,
        gpu: ThresholdPair = Thresholds.default.gpu,
        memoryPercent: ThresholdPair = Thresholds.default.memoryPercent,
        swapGB: ThresholdPair = Thresholds.default.swapGB,
        loadPerCore: ThresholdPair = Thresholds.default.loadPerCore,
        diskAvailableElevatedPercent: Double = 15.0,
        diskAvailableCriticalPercent: Double = 5.0,
        diskAvailableElevatedGB: Double = 150.0,
        diskAvailableCriticalGB: Double = 50.0
    ) {
        self.cpu = cpu
        self.gpu = gpu
        self.memoryPercent = memoryPercent
        self.swapGB = swapGB
        self.loadPerCore = loadPerCore
        self.diskAvailableElevatedPercent = diskAvailableElevatedPercent
        self.diskAvailableCriticalPercent = diskAvailableCriticalPercent
        self.diskAvailableElevatedGB = diskAvailableElevatedGB
        self.diskAvailableCriticalGB = diskAvailableCriticalGB
    }
}
