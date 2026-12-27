import Foundation

public enum DisplayKey {
    /// Generates a stable display key across reboots, screen sharing, and virtual displays.
    /// Priority: UUID -> hardware vendor/model/serial/builtin attributes -> localizedName + dimensions.
    public static func make(
        uuidString: String?,
        vendorNumber: UInt32,
        modelNumber: UInt32,
        serialNumber: UInt32,
        isBuiltin: Bool,
        localizedName: String,
        pixelWidth: Int,
        pixelHeight: Int
    ) -> String {
        if let uuidString, !uuidString.isEmpty {
            return "uuid:\(uuidString)"
        }
        if vendorNumber != 0 || modelNumber != 0 {
            return "attr:\(vendorNumber)-\(modelNumber)-\(serialNumber)-\(isBuiltin ? "b" : "e")"
        }
        return "name:\(localizedName)@\(pixelWidth)x\(pixelHeight)"
    }
}
