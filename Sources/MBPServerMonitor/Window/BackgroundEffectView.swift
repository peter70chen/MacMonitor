import AppKit

@MainActor
final class BackgroundEffectView: NSVisualEffectView {
    private var appearanceMode: AppearanceMode = .auto
    private var increaseContrast: Bool = false
    private var reduceTransparency: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        material = .popover
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        updateBorderAndMaterial()
    }

    func applyStyle(
        appearanceMode: AppearanceMode,
        increaseContrast: Bool,
        reduceTransparency: Bool
    ) {
        self.appearanceMode = appearanceMode
        self.increaseContrast = increaseContrast
        self.reduceTransparency = reduceTransparency
        updateBorderAndMaterial()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorderAndMaterial()
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
    }

    private func updateBorderAndMaterial() {
        switch appearanceMode {
        case .auto:
            material = .popover
            appearance = nil
        case .darkHUD:
            material = .hudWindow
            appearance = NSAppearance(named: .darkAqua)
        }
        state = .active
        layer?.borderWidth = increaseContrast ? 1.0 : 0.5
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color: NSColor = (reduceTransparency || increaseContrast)
                ? NSColor.separatorColor
                : NSColor.separatorColor.withAlphaComponent(0.65)
            self.layer?.borderColor = color.cgColor
        }
    }
}
