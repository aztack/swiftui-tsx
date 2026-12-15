import SwiftUI
import SwiftUITSXCore

/// Extensible SwiftUI renderer registry mapping UINode.type to native macOS views.
/// Ships with all general Canvas primitives + WebView; Palette components (List/Detail/Form)
/// register via TSXPaletteKit.registerComponents(), and host apps can register arbitrary custom views.
@MainActor
public final class ComponentRendererRegistry {
    public static let shared = ComponentRendererRegistry()
    public typealias Builder = @MainActor (UINode, TSXSessionController) -> AnyView

    private var renderers: [String: Builder] = [:]

    public init(registerBuiltins: Bool = true) {
        if registerBuiltins {
            registerCanvasPrimitives()
            TSXCommonComponentKit.registerComponents(in: self)
        }
    }

    public func registerCanvasPrimitives() {
        register("VStack") { node, ctrl in AnyView(TSXVStackView(node: node, controller: ctrl, registry: self)) }
        register("HStack") { node, ctrl in AnyView(TSXHStackView(node: node, controller: ctrl, registry: self)) }
        register("ZStack") { node, ctrl in AnyView(TSXZStackView(node: node, controller: ctrl, registry: self)) }
        register("ScrollView") { node, ctrl in AnyView(TSXScrollView(node: node, controller: ctrl, registry: self)) }
        register("Grid") { node, ctrl in AnyView(TSXGridView(node: node, controller: ctrl, registry: self)) }
        register("Card") { node, ctrl in AnyView(TSXCardView(node: node, controller: ctrl, registry: self)) }
        register("Section") { node, ctrl in AnyView(TSXSectionView(node: node, controller: ctrl, registry: self)) }
        register("Spacer") { node, _ in AnyView(TSXSpacerView(node: node)) }
        register("Divider") { node, _ in AnyView(TSXDividerView(node: node)) }
        register("Text") { node, ctrl in AnyView(TSXTextView(node: node, controller: ctrl)) }
        register("Button") { node, ctrl in AnyView(TSXButtonView(node: node, controller: ctrl, registry: self)) }
        register("TextField") { node, ctrl in AnyView(TSXTextFieldView(node: node, controller: ctrl)) }
        register("TextArea") { node, ctrl in AnyView(TSXTextAreaView(node: node, controller: ctrl)) }
        register("Toggle") { node, ctrl in AnyView(TSXToggleView(node: node, controller: ctrl)) }
        register("Picker") { node, ctrl in AnyView(TSXPickerView(node: node, controller: ctrl)) }
        register("Slider") { node, ctrl in AnyView(TSXSliderView(node: node, controller: ctrl)) }
        register("Image") { node, _ in AnyView(TSXImageNodeView(node: node)) }
        register("Badge") { node, ctrl in AnyView(TSXBadgeView(node: node, controller: ctrl)) }
        register("Progress") { node, _ in AnyView(TSXProgressView(node: node)) }
        register("EmptyState") { node, ctrl in AnyView(TSXEmptyStateView(node: node, controller: ctrl, registry: self)) }
        register("WebView") { node, ctrl in AnyView(TSXWebViewSurfaceView(webNode: node, controller: ctrl)) }
    }

    public func register(_ nodeType: String, builder: @escaping Builder) {
        renderers[nodeType] = builder
    }

    public func hasRenderer(for nodeType: String) -> Bool {
        renderers[nodeType] != nil
    }

    public var registeredTypes: [String] {
        Array(renderers.keys).sorted()
    }

    public func render(node: UINode, controller: TSXSessionController) -> AnyView {
        if let builder = renderers[node.type] {
            return builder(node, controller)
        }
        return AnyView(UnknownTSXComponentView(nodeType: node.type))
    }
}

public struct UnknownTSXComponentView: View {
    public let nodeType: String

    public init(nodeType: String) {
        self.nodeType = nodeType
    }

    public var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "puzzlepiece.extension")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("Unsupported TSX component: \(nodeType)")
                .font(.callout.weight(.medium))
            Text("Register a renderer for '\(nodeType)' in ComponentRendererRegistry.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
