import Foundation

public enum GPUStatsParser {
    public static func parse(_ dict: [String: Any]) -> GPUReading? {
        guard let device = extractPercent(dict["Device Utilization %"]) else {
            return nil
        }
        let renderer = extractPercent(dict["Renderer Utilization %"])
        let tiler = extractPercent(dict["Tiler Utilization %"])
        return GPUReading(devicePercent: device, rendererPercent: renderer, tilerPercent: tiler)
    }

    public static func validate(device: Int?, renderer: Int?, tiler: Int?) -> GPUReading? {
        guard let device, (0...100).contains(device) else { return nil }
        let r = renderer.flatMap { (0...100).contains($0) ? $0 : nil }
        let t = tiler.flatMap { (0...100).contains($0) ? $0 : nil }
        return GPUReading(devicePercent: device, rendererPercent: r, tilerPercent: t)
    }

    private static func extractPercent(_ raw: Any?) -> Int? {
        guard let raw else { return nil }
        let value: Int
        if let i = raw as? Int {
            value = i
        } else if let i64 = raw as? Int64 {
            value = Int(i64)
        } else if let u64 = raw as? UInt64 {
            guard u64 <= 100 else { return nil }
            value = Int(u64)
        } else if let num = raw as? NSNumber {
            // Reject booleans bridged as NSNumber
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
            value = num.intValue
        } else {
            return nil
        }
        guard (0...100).contains(value) else { return nil }
        return value
    }
}
