import SwiftUI
import SwiftUITSXCore

/// Shell-free SwiftUI View that renders any TSX node tree directly inside an existing SwiftUI hierarchy
/// (window, sidebar, sheet, popover, or MenuBarExtra) without imposing a command-palette chrome.
public struct TSXCanvasView: View {
    @ObservedObject public var controller: TSXSessionController
    public let registry: ComponentRendererRegistry
    public let showBackBarWhenPushed: Bool

    public init(
        controller: TSXSessionController,
        registry: ComponentRendererRegistry = .shared,
        showBackBarWhenPushed: Bool = true
    ) {
        self.controller = controller
        self.registry = registry
        self.showBackBarWhenPushed = showBackBarWhenPushed
    }

    public var body: some View {
        let _ = controller.renderTick
        let rootNode = controller.activeRootNode

        ZStack(alignment: .bottomLeading) {
            VStack(spacing: 0) {
                if showBackBarWhenPushed && controller.store.canPop {
                    HStack(spacing: 8) {
                        Button {
                            controller.popOrClose()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                Text("Back")
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        if let navTitle = rootNode?.stringProp("navigationTitle"), !navTitle.isEmpty {
                            Text(navTitle).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    Divider().opacity(0.5)
                }

                if let rootNode {
                    registry.render(node: rootNode, controller: controller)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            if let toast = controller.toastBanner {
                HStack(spacing: 8) {
                    if toast.style == "animated" {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: toast.style == "failure" ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(toast.style == "failure" ? .red : .green)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(toast.title).font(.caption.weight(.semibold))
                        if !toast.message.isEmpty {
                            Text(toast.message).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                .padding(12)
            }
        }
    }
}
