import MonitorCore
import SwiftUI

struct ServiceDot: View {
    let status: ServiceStatus
    let increaseContrast: Bool
    let size: CGFloat

    init(status: ServiceStatus, increaseContrast: Bool = false, size: CGFloat = 6) {
        self.status = status
        self.increaseContrast = increaseContrast
        self.size = size
    }

    var body: some View {
        let color = Palette.serviceDotColor(for: status, increaseContrast: increaseContrast)
        Group {
            switch status {
            case .running, .degraded, .stopped:
                Circle()
                    .fill(color)
                    .overlay {
                        if increaseContrast {
                            Circle().stroke(Color.primary.opacity(0.45), lineWidth: 0.5)
                        }
                    }
            case .idle:
                Circle()
                    .stroke(color, lineWidth: 1.1)
            case .notConfigured:
                Circle()
                    .stroke(color, style: StrokeStyle(lineWidth: 1.0, dash: [2, 1.5]))
            case .unknown:
                Circle()
                    .fill(color.opacity(0.4))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
