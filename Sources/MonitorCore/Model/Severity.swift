import Foundation

public enum Severity: Int, Comparable, Codable, Sendable, Equatable {
    case unavailable = 0
    case normal = 1
    case elevated = 2
    case critical = 3

    public static func < (lhs: Severity, rhs: Severity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var accessibilityDescription: String {
        switch self {
        case .unavailable: return "不可用"
        case .normal: return "正常"
        case .elevated: return "偏高"
        case .critical: return "警戒"
        }
    }
}

public enum ServiceStatus: String, Codable, Sendable, Equatable {
    case running
    case degraded
    case stopped
    case idle
    case notConfigured
    case unknown

    public var severity: Severity {
        switch self {
        case .running: return .normal
        case .degraded: return .elevated
        case .stopped: return .critical
        case .idle, .notConfigured, .unknown: return .unavailable
        }
    }

    public var displayText: String {
        switch self {
        case .running: return "執行中"
        case .degraded: return "降級"
        case .stopped: return "已停止"
        case .idle: return "閒置"
        case .notConfigured: return "未偵測（需設定）"
        case .unknown: return "—"
        }
    }
}
