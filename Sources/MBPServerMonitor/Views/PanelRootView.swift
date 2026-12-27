import MonitorCore
import SwiftUI

struct ContentSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

struct InteractiveRegionsKey: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    func interactiveRegion() -> some View {
        background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: InteractiveRegionsKey.self,
                    value: [geo.frame(in: .named("panelRoot"))]
                )
            }
        )
    }
}

struct PanelRootView: View {
    let model: MonitorViewModel

    private var targetWidth: CGFloat {
        switch model.displayMode {
        case .compact: return PlacementMath.compactSize.width
        case .expanded: return PlacementMath.expandedWidth
        case .mini: return PlacementMath.miniSize.width
        }
    }

    var body: some View {
        contentView
            .frame(width: targetWidth)
            .fixedSize(horizontal: false, vertical: true)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ContentSizeKey.self, value: geo.size)
                }
            )
            .overlay {
                if model.isEditPositionMode {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.accentColor, lineWidth: 1.5)
                }
            }
            .coordinateSpace(name: "panelRoot")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transaction { $0.disablesAnimations = true }
            .onPreferenceChange(ContentSizeKey.self) { size in
                MainActor.assumeIsolated {
                    model.onContentSizeChanged?(size)
                }
            }
            .onPreferenceChange(InteractiveRegionsKey.self) { rects in
                MainActor.assumeIsolated {
                    model.onInteractiveRegionsChanged?(rects)
                }
            }
    }

    @ViewBuilder
    private var contentView: some View {
        switch model.displayMode {
        case .compact:
            CompactView(model: model)
        case .expanded:
            ExpandedView(model: model)
        case .mini:
            MiniView(model: model)
        }
    }
}
