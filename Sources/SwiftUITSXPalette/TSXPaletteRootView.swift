import AppKit
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore

// MARK: - Window Drag Helper

private final class TSXDragNSView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

struct TSXWindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { TSXDragNSView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Shared Command-Palette Root View

public struct TSXPaletteRootView: View {
    @ObservedObject public var controller: TSXSessionController
    public let registry: ComponentRendererRegistry

    public init(
        controller: TSXSessionController,
        registry: ComponentRendererRegistry = .shared
    ) {
        self.controller = controller
        self.registry = registry
        TSXPaletteKit.registerComponents(in: registry)
    }

    public var body: some View {
        let _ = controller.renderTick
        let rootNode = controller.activeRootNode

        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                topHeaderBar(rootNode: rootNode)
                Divider().opacity(0.6)

                if let rootNode {
                    registry.render(node: rootNode, controller: controller)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Divider().opacity(0.6)
                bottomActionBar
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
                .padding(.leading, 14)
                .padding(.bottom, 50)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if controller.showActionsPopover {
                actionsPopover
                    .padding(.trailing, 14)
                    .padding(.bottom, 50)
            }
        }
    }

    private func topHeaderBar(rootNode: UINode?) -> some View {
        HStack(spacing: 10) {
            if controller.store.canPop || controller.embeddedInHost {
                Button {
                    controller.popOrClose()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }

            if let rootNode, rootNode.type == "List" {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                TSXPaletteSearchField(
                    role: .search,
                    placeholder: rootNode.stringProp("searchBarPlaceholder") ?? "Search…",
                    text: $controller.searchText,
                    fontSize: 16,
                    isFocused: !controller.showActionsPopover,
                    focusTrigger: controller.focusTick,
                    autoFocusOnAttach: true,
                    onMoveSelection: { delta, extend in
                        controller.moveSelection(delta, extendSelection: extend)
                    },
                    onSubmit: {
                        controller.executePrimaryOrSelectedAction()
                    },
                    onCancel: {
                        controller.popOrClose()
                    }
                )

                if rootNode.boolProp("isLoading", default: false) {
                    ProgressView().controlSize(.small)
                }

                if let dropdown = controller.store.slotNode("searchBarAccessory", of: rootNode.id) {
                    let options = dropdownItems(for: dropdown)
                    HStack(spacing: 5) {
                        if let ic = UIIconDescriptor.decode(from: dropdown.props["icon"]) {
                            TSXIconView(descriptor: ic, size: 13)
                        }
                        Picker("", selection: Binding(
                            get: { controller.dropdownSelection },
                            set: { nextVal in
                                controller.dropdownSelection = nextVal
                                controller.sendEvent(nodeId: dropdown.id, event: "onChange", payload: ["value": .string(nextVal)])
                            }
                        )) {
                            ForEach(options, id: \.value) { opt in
                                Text(opt.title).tag(opt.value)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 170)
                    }
                }
            } else {
                Text(rootNode?.stringProp("navigationTitle") ?? controller.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                if rootNode?.boolProp("isLoading", default: false) == true {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            if !controller.embeddedInHost {
                TSXWindowDragArea()
            }
        }
    }

    private func dropdownItems(for node: UINode) -> [(title: String, value: String)] {
        var out: [(String, String)] = []
        for child in controller.store.childNodes(of: node.id) {
            if child.type == "List.Dropdown.Item" {
                let v = child.stringProp("value") ?? child.stringProp("title") ?? ""
                let t = child.stringProp("title") ?? v
                out.append((t, v))
            } else if child.type == "List.Dropdown.Section" {
                for sub in controller.store.childNodes(of: child.id) where sub.type == "List.Dropdown.Item" {
                    let v = sub.stringProp("value") ?? sub.stringProp("title") ?? ""
                    let t = sub.stringProp("title") ?? v
                    out.append((t, v))
                }
            }
        }
        return out
    }

    private var bottomActionBar: some View {
        let actions = controller.resolvedActions()
        let multiCount = controller.selectedItemIds.count
        let navIcon = controller.activeRootNode.flatMap { UIIconDescriptor.decode(from: $0.props["navigationIcon"]) }
        return HStack(spacing: 10) {
            if let navIcon {
                TSXIconView(descriptor: navIcon, size: 18)
            }
            Text(controller.activeRootNode?.stringProp("navigationTitle") ?? controller.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if controller.isMultiSelectEnabled && multiCount > 1 {
                Text("\(multiCount) selected")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
            }

            if controller.configuration.showPerfOverlay, let perfText = controller.perfBadgeText, !perfText.isEmpty {
                Text(perfText)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                    .lineLimit(1)
            }

            Spacer()

            if let primary = actions.first {
                HStack(spacing: 10) {
                    Button {
                        controller.executeAction(primary)
                    } label: {
                        HStack(spacing: 5) {
                            Text(primary.title).font(.system(size: 12.5, weight: .medium))
                            Text(primary.shortcut ?? "↩")
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .buttonStyle(.plain)

                    if actions.count > 1 {
                        Divider().frame(height: 14)
                        Button {
                            controller.showActionsPopover.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Text("Actions").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                                Text("⌘K")
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background {
            if !controller.embeddedInHost {
                TSXWindowDragArea()
            }
        }
    }

    private var actionsPopover: some View {
        let acts = controller.filteredActions()
        let headerTitle = controller.selectedListItemNode()?.stringProp("title")
            ?? controller.activeRootNode?.stringProp("navigationTitle")
            ?? controller.title
        return VStack(spacing: 0) {
            if !headerTitle.isEmpty {
                HStack {
                    Text(headerTitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 9)
                .padding(.bottom, 6)
                Divider().opacity(0.45)
            }

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(acts.enumerated()), id: \.element.id) { idx, act in
                        if idx > 0 && acts[idx - 1].section != act.section {
                            Divider()
                                .opacity(0.45)
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                        }
                        let isSel = idx == controller.selectedActionIndex
                        let effectiveShortcut = act.shortcut ?? (idx == 0 ? "↩" : nil)
                        HStack(spacing: 8) {
                            if let icon = act.icon {
                                TSXIconView(descriptor: icon, size: 14)
                            }
                            Text(act.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(isSel ? .white : (act.destructive ? .red : .primary))
                                .lineLimit(1)
                            Spacer()
                            if let sc = effectiveShortcut {
                                TSXShortcutKeycapsView(shortcut: sc, isSelected: isSel)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(isSel ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onTapGesture { controller.executeAction(act) }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 300)

            Divider().opacity(0.6)

            TSXPaletteSearchField(
                role: .actionsSearch,
                placeholder: "Search for actions…",
                text: $controller.actionSearchQuery,
                fontSize: 12.5,
                isFocused: controller.showActionsPopover,
                focusTrigger: controller.focusTick,
                autoFocusOnAttach: true,
                onMoveSelection: { delta, _ in
                    controller.moveSelection(delta)
                },
                onSubmit: {
                    controller.executePrimaryOrSelectedAction()
                },
                onCancel: {
                    controller.popOrClose()
                }
            )
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .frame(width: 310)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.24), radius: 16, y: 6)
    }
}

struct TSXShortcutKeycapsView: View {
    let shortcut: String
    let isSelected: Bool

    private var tokens: [String] {
        let trimmed = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return trimmed.map { String($0) }.filter { $0 != " " }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, tok in
                Text(tok)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.95) : .secondary)
                    .frame(minWidth: 18, minHeight: 18)
                    .padding(.horizontal, 3)
                    .background(
                        isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(isSelected ? Color.white.opacity(0.25) : Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
            }
        }
    }
}
