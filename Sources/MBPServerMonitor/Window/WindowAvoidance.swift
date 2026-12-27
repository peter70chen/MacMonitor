import AppKit
import CoreGraphics
import MonitorCore

@MainActor
final class WindowAvoidance {
    /// Collects on-screen layer-0 window bounds belonging to `targetPIDs` or `ownerNames` in Cocoa coordinates.
    /// Never reads `kCGWindowName`, so no Screen Recording TCC permission is required.
    func targetWindowRects(
        targetPIDs: Set<pid_t>,
        ownerNames: Set<String>,
        primaryScreenHeight: CGFloat
    ) -> [CGRect] {
        guard !targetPIDs.isEmpty || !ownerNames.isEmpty else { return [] }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var rects: [CGRect] = []
        for entry in list {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0 else {
                continue
            }
            let pidMatch: Bool = {
                guard let pidNum = entry[kCGWindowOwnerPID as String] as? NSNumber else { return false }
                return targetPIDs.contains(pid_t(pidNum.int32Value))
            }()
            let nameMatch: Bool = {
                guard let owner = entry[kCGWindowOwnerName as String] as? String else { return false }
                return ownerNames.contains(owner)
            }()
            guard pidMatch || nameMatch else { continue }

            if let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
               let cgRect = CGRect(dictionaryRepresentation: boundsDict),
               !cgRect.isEmpty {
                rects.append(PlacementMath.cgRectToCocoa(cgRect, primaryScreenHeight: primaryScreenHeight))
            }
        }
        return rects
    }
}
