import AppKit
import MonitorCore
import SwiftUI

enum Palette {
    static func resourceColor(for severity: Severity, increaseContrast: Bool = false) -> Color {
        switch severity {
        case .normal:
            if increaseContrast { return Color(nsColor: .systemTeal) }
            return Color(nsColor: dynamicColor(
                light: NSColor(srgbRed: 0x3E / 255.0, green: 0xB0 / 255.0, blue: 0xA2 / 255.0, alpha: 1),
                dark: NSColor(srgbRed: 0x6A / 255.0, green: 0xDA / 255.0, blue: 0xC5 / 255.0, alpha: 1)
            ))
        case .elevated:
            if increaseContrast { return Color(nsColor: .systemOrange) }
            return Color(nsColor: dynamicColor(
                light: NSColor(srgbRed: 0xDC / 255.0, green: 0x98 / 255.0, blue: 0x1F / 255.0, alpha: 1),
                dark: NSColor(srgbRed: 0xF5 / 255.0, green: 0xBE / 255.0, blue: 0x56 / 255.0, alpha: 1)
            ))
        case .critical:
            if increaseContrast { return Color(nsColor: .systemRed) }
            return Color(nsColor: dynamicColor(
                light: NSColor(srgbRed: 0xDC / 255.0, green: 0x52 / 255.0, blue: 0x45 / 255.0, alpha: 1),
                dark: NSColor(srgbRed: 0xFF / 255.0, green: 0x7B / 255.0, blue: 0x6F / 255.0, alpha: 1)
            ))
        case .unavailable:
            return Color(nsColor: increaseContrast ? .secondaryLabelColor : .systemGray)
        }
    }

    static func valueTextColor(for severity: Severity, isPaused: Bool, increaseContrast: Bool = false) -> Color {
        if isPaused { return .secondary }
        switch severity {
        case .normal: return .primary
        case .elevated, .critical: return resourceColor(for: severity, increaseContrast: increaseContrast)
        case .unavailable: return .secondary
        }
    }

    static func serviceDotColor(for status: ServiceStatus, increaseContrast: Bool = false) -> Color {
        switch status {
        case .running: return Color(nsColor: .systemGreen)
        case .degraded: return Color(nsColor: .systemOrange)
        case .stopped: return Color(nsColor: .systemRed)
        case .idle, .notConfigured, .unknown:
            return Color(nsColor: increaseContrast ? .secondaryLabelColor : .systemGray)
        }
    }

    static let networkDown = Color(nsColor: .systemBlue)
    static let networkUp = Color(nsColor: .systemIndigo)

    static func barTrackColor(increaseContrast: Bool = false) -> Color {
        Color(nsColor: increaseContrast ? .tertiaryLabelColor : .quaternaryLabelColor)
    }

    private static func dynamicColor(light: NSColor, dark: NSColor) -> NSColor {
        let lr = light.redComponent, lg = light.greenComponent, lb = light.blueComponent, la = light.alphaComponent
        let dr = dark.redComponent, dg = dark.greenComponent, db = dark.blueComponent, da = dark.alphaComponent
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: dr, green: dg, blue: db, alpha: da)
                : NSColor(srgbRed: lr, green: lg, blue: lb, alpha: la)
        }
    }
}
