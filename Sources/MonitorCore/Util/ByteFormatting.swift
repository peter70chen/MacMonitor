import Foundation

public enum CompactFormat {
    /// Returns at most 4 characters (excluding arrow), e.g., `0B`, `999B`, `1.2K`, `845K`, `1.2M`, `999M`, `1.2G`.
    public static func rate(_ bytesPerSec: Double) -> String {
        let v = max(0.0, bytesPerSec)
        switch v {
        case ..<999.5:
            return "\(Int(v.rounded()))B"
        case ..<9_950:
            return String(format: "%.1fK", v / 1e3)
        case ..<999_500:
            return "\(Int((v / 1e3).rounded()))K"
        case ..<9_950_000:
            return String(format: "%.1fM", v / 1e6)
        case ..<999_500_000:
            return "\(Int((v / 1e6).rounded()))M"
        case ..<9_950_000_000:
            return String(format: "%.1fG", v / 1e9)
        case ..<999_500_000_000:
            return "\(Int((v / 1e9).rounded()))G"
        default:
            return ">99G"
        }
    }

    public static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        let clamped = max(0, min(100, Int(value.rounded())))
        return "\(clamped)%"
    }

    public static func memoryGB(_ bytes: UInt64) -> String {
        let gib = Double(bytes) / 1_073_741_824.0
        if gib >= 99.95 {
            return String(format: "%.0fG", gib)
        }
        return String(format: "%.1fG", gib)
    }

    public static func diskAvailableDecimal(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_000_000_000.0
        if gb >= 999.5 {
            let tb = gb / 1_000.0
            if tb >= 9.95 {
                return String(format: "%.0fT", tb)
            }
            return String(format: "%.1fT", tb)
        }
        return "\(Int(gb.rounded()))G"
    }
}

public enum ByteFormatting {
    public static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        let clamped = max(0, min(100, Int(value.rounded())))
        return "\(clamped)%"
    }

    public static func memoryGiB(_ bytes: UInt64) -> String {
        let gib = Double(bytes) / 1_073_741_824.0
        return String(format: "%.1f GB", gib)
    }

    public static func memoryPair(used: UInt64, total: UInt64) -> String {
        let u = Double(used) / 1_073_741_824.0
        let t = Double(total) / 1_073_741_824.0
        return String(format: "%.1f / %.1f GB", u, t)
    }

    public static func memoryShort(_ bytes: UInt64) -> String {
        let mib = Double(bytes) / 1_048_576.0
        if mib < 1024.0 {
            return String(format: "%.0f MB", mib)
        }
        return String(format: "%.1f GB", mib / 1024.0)
    }

    public static func diskDecimal(_ bytes: UInt64, availableSuffix: Bool = false) -> String {
        let gb = Double(bytes) / 1_000_000_000.0
        let base: String
        if gb >= 1_000.0 {
            let tb = gb / 1_000.0
            base = availableSuffix ? String(format: "%.2f TB", tb) : String(format: "%.1f TB", tb)
        } else {
            base = String(format: "%.0f GB", gb)
        }
        return availableSuffix ? "\(base) 可用" : base
    }

    public static func networkRate(_ bytesPerSec: Double?) -> String {
        guard let bytesPerSec else { return "—" }
        let v = max(0.0, bytesPerSec)
        if v < 1_000.0 {
            return "\(Int(v.rounded())) B/s"
        } else if v < 1_000_000.0 {
            let kb = v / 1_000.0
            if kb < 10.0 { return String(format: "%.2f KB/s", kb) }
            if kb < 100.0 { return String(format: "%.1f KB/s", kb) }
            return String(format: "%.0f KB/s", kb)
        } else if v < 1_000_000_000.0 {
            let mb = v / 1_000_000.0
            if mb < 10.0 { return String(format: "%.2f MB/s", mb) }
            if mb < 100.0 { return String(format: "%.1f MB/s", mb) }
            return String(format: "%.0f MB/s", mb)
        } else {
            let gb = v / 1_000_000_000.0
            if gb < 10.0 { return String(format: "%.2f GB/s", gb) }
            return String(format: "%.1f GB/s", gb)
        }
    }

    public static func loadAverage(_ load1: Double, _ load5: Double, _ load15: Double) -> String {
        String(format: "%.2f %.2f %.2f", load1, load5, load15)
    }

    public static func uptime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 {
            return "\(days) 天 \(hours) 小時"
        }
        if hours > 0 {
            return "\(hours) 小時 \(minutes) 分"
        }
        return "\(minutes) 分鐘"
    }
}
