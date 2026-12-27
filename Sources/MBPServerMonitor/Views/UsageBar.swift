import MonitorCore
import SwiftUI

struct UsageBar: View {
    let fraction: Double
    let severity: Severity
    let increaseContrast: Bool
    let width: CGFloat
    let height: CGFloat

    init(
        fraction: Double,
        severity: Severity,
        increaseContrast: Bool = false,
        width: CGFloat = 54,
        height: CGFloat = 3
    ) {
        self.fraction = min(1.0, max(0.0, fraction))
        self.severity = severity
        self.increaseContrast = increaseContrast
        self.width = width
        self.height = height
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Palette.barTrackColor(increaseContrast: increaseContrast))
                .frame(width: width, height: height)
            Capsule()
                .fill(Palette.resourceColor(for: severity, increaseContrast: increaseContrast))
                .frame(width: max(fraction > 0 ? height : 0, width * fraction), height: height)
        }
        .frame(width: width, height: height, alignment: .leading)
    }
}
