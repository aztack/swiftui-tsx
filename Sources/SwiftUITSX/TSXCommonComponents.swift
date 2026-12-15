import AppKit
import SwiftUI
import SwiftUITSXCore

// MARK: - Canonical Component Pack Registration Pattern

/// Built-in pack of production-proven macOS components distilled from open-btt
/// (ShortcutBadge, ShortcutRecorder, StatusBanner, WaterfallBar, CodeBlock, KeyValueList)
/// plus common desktop UI primitives (Tabs, SplitView, StatCard, SearchField, SettingRow,
/// DataTable, Disclosure, TagList).
///
/// Serves both as a ready-to-use component catalog and as the reference pattern for registering
/// custom native SwiftUI component packs into `ComponentRendererRegistry`.
public enum TSXCommonComponentKit {
    @MainActor
    public static func registerComponents(in registry: ComponentRendererRegistry = .shared) {
        // Distilled from open-btt
        registry.register("ShortcutBadge") { node, _ in AnyView(TSXShortcutBadgeView(node: node)) }
        registry.register("ShortcutRecorder") { node, ctrl in AnyView(TSXShortcutRecorderView(node: node, controller: ctrl)) }
        registry.register("StatusBanner") { node, ctrl in AnyView(TSXStatusBannerView(node: node, controller: ctrl)) }
        registry.register("WaterfallBar") { node, _ in AnyView(TSXWaterfallBarView(node: node)) }
        registry.register("CodeBlock") { node, _ in AnyView(TSXCodeBlockView(node: node)) }
        registry.register("KeyValueList") { node, _ in AnyView(TSXKeyValueListView(node: node)) }

        // Common macOS desktop components
        registry.register("Tabs") { node, ctrl in AnyView(TSXTabsView(node: node, controller: ctrl, registry: registry)) }
        registry.register("SplitView") { node, ctrl in AnyView(TSXSplitView(node: node, controller: ctrl, registry: registry)) }
        registry.register("StatCard") { node, _ in AnyView(TSXStatCardView(node: node)) }
        registry.register("SearchField") { node, ctrl in AnyView(TSXSearchFieldView(node: node, controller: ctrl)) }
        registry.register("SettingRow") { node, ctrl in AnyView(TSXSettingRowView(node: node, controller: ctrl, registry: registry)) }
        registry.register("DataTable") { node, ctrl in AnyView(TSXDataTableView(node: node, controller: ctrl)) }
        registry.register("Disclosure") { node, ctrl in AnyView(TSXDisclosureView(node: node, controller: ctrl, registry: registry)) }
        registry.register("TagList") { node, ctrl in AnyView(TSXTagListView(node: node, controller: ctrl)) }
    }
}

// MARK: - 1. ShortcutBadge (from open-btt keycap chips)

struct TSXShortcutBadgeView: View {
    let node: UINode

    private var tokens: [String] {
        let raw = (node.stringProp("shortcut") ?? node.stringProp("value") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }
        if raw.contains("+") {
            return raw.split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return raw.map { String($0) }.filter { $0 != " " }
    }

    var body: some View {
        let highlighted = node.boolProp("highlighted", default: false)
        let small = (node.stringProp("size") ?? "regular").lowercased() == "small"
        let fontSize: CGFloat = small ? 10 : 11.5
        let minDim: CGFloat = small ? 18 : 22

        HStack(spacing: 3) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, tok in
                Text(tok)
                    .font(.system(size: fontSize, weight: .medium, design: .rounded))
                    .foregroundStyle(highlighted ? Color.white : .secondary)
                    .frame(minWidth: minDim, minHeight: minDim)
                    .padding(.horizontal, 4)
                    .background(
                        highlighted ? Color.accentColor : Color.primary.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(highlighted ? Color.white.opacity(0.25) : Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
            }
        }
    }
}

// MARK: - 2. ShortcutRecorder (AppKit NSViewRepresentable distilled from open-btt)

private final class TSXRecorderNSButton: NSButton {
    private static weak var activeRecorder: TSXRecorderNSButton?

    var onCaptured: ((String, UInt16, [String]) -> Void)?
    var placeholderText: String = "Record Shortcut"
    var displayShortcut: String = "" {
        didSet {
            if !isRecording {
                title = displayShortcut.isEmpty ? placeholderText : displayShortcut
            }
        }
    }

    private var isRecording = false
    private var localMonitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.bezelStyle = .rounded
        self.target = self
        self.action = #selector(toggleRecording)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            stopRecording()
        }
    }

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        if let prev = Self.activeRecorder, prev !== self {
            prev.stopRecording()
        }
        Self.activeRecorder = self
        isRecording = true
        title = "Press shortcut… (Esc to cancel)"

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.isARepeat { return nil }
            if event.keyCode == 53 { // Esc cancels
                self.stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
            var mods: [String] = []
            var symbols = ""
            if flags.contains(.control) { mods.append("ctrl"); symbols += "⌃" }
            if flags.contains(.option) { mods.append("opt"); symbols += "⌥" }
            if flags.contains(.shift) { mods.append("shift"); symbols += "⇧" }
            if flags.contains(.command) { mods.append("cmd"); symbols += "⌘" }

            let keyLabel = Self.keyLabel(for: event)
            let formatted = symbols + keyLabel
            self.displayShortcut = formatted
            self.stopRecording()
            self.onCaptured?(formatted, event.keyCode, mods)
            return nil
        }
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        if Self.activeRecorder === self {
            Self.activeRecorder = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        title = displayShortcut.isEmpty ? placeholderText : displayShortcut
    }

    private static func keyLabel(for event: NSEvent) -> String {
        switch event.keyCode {
        case 36, 76: return "↩"
        case 48: return "⇥"
        case 49: return "Space"
        case 51: return "⌫"
        case 117: return "⌦"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            let ch = (event.charactersIgnoringModifiers ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return ch.isEmpty ? "Key\(event.keyCode)" : ch.uppercased()
        }
    }
}

private struct TSXRecorderRepresentable: NSViewRepresentable {
    let shortcut: String
    let placeholder: String
    let onCaptured: (String, UInt16, [String]) -> Void

    func makeNSView(context: Context) -> TSXRecorderNSButton {
        let btn = TSXRecorderNSButton()
        btn.placeholderText = placeholder
        btn.displayShortcut = shortcut
        btn.onCaptured = onCaptured
        return btn
    }

    func updateNSView(_ nsView: TSXRecorderNSButton, context: Context) {
        nsView.placeholderText = placeholder
        nsView.displayShortcut = shortcut
        nsView.onCaptured = onCaptured
    }
}

struct TSXShortcutRecorderView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    var body: some View {
        let key = "canvas-\(node.id)"
        let current = controller.formValues[key]?.stringValue
            ?? node.stringProp("value")
            ?? node.stringProp("defaultValue")
            ?? ""
        let placeholder = node.stringProp("placeholder") ?? "Record Shortcut"

        HStack(spacing: 8) {
            if let label = node.stringProp("label"), !label.isEmpty {
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
            }
            TSXRecorderRepresentable(shortcut: current, placeholder: placeholder) { formatted, keyCode, mods in
                controller.formValues[key] = .string(formatted)
                if node.hasHandler("onChange") {
                    controller.sendEvent(nodeId: node.id, event: "onChange", payload: [
                        "value": .string(formatted)
                    ])
                }
                if node.hasHandler("onCapture") {
                    controller.sendEvent(nodeId: node.id, event: "onCapture", payload: [
                        "shortcut": .string(formatted),
                        "keyCode": .int(Int(keyCode)),
                        "modifiers": .array(mods.map { .string($0) })
                    ])
                }
            }
            .frame(minWidth: 160, idealWidth: 190, maxWidth: 230)
            .frame(height: 26)

            if !current.isEmpty && node.boolProp("clearable", default: true) {
                Button {
                    controller.formValues[key] = .string("")
                    if node.hasHandler("onChange") {
                        controller.sendEvent(nodeId: node.id, event: "onChange", payload: ["value": .string("")])
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear Shortcut")
            }
        }
    }
}

// MARK: - 3. StatusBanner (from open-btt PermissionBanner & diagnostic callouts)

struct TSXStatusBannerView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    private var palette: (icon: String, color: Color) {
        switch (node.stringProp("kind") ?? "info").lowercased() {
        case "success": return ("checkmark.circle.fill", .green)
        case "warning": return ("exclamationmark.triangle.fill", .orange)
        case "error", "failure": return ("xmark.octagon.fill", .red)
        default: return ("info.circle.fill", .blue)
        }
    }

    var body: some View {
        let p = palette
        let customIcon = UIIconDescriptor.decode(from: node.props["icon"])
        let title = node.stringProp("title") ?? ""
        let message = node.stringProp("message") ?? ""
        let actionTitle = node.stringProp("actionTitle")

        HStack(alignment: .center, spacing: 10) {
            if let customIcon {
                TSXIconView(descriptor: customIcon, size: 18)
            } else {
                Image(systemName: p.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(p.color)
            }

            VStack(alignment: .leading, spacing: 2) {
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                }
                if !message.isEmpty {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Spacer(minLength: 8)

            if let actionTitle, !actionTitle.isEmpty {
                Button(actionTitle) {
                    controller.sendEvent(nodeId: node.id, event: "onAction")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            }

            if node.hasHandler("onDismiss") {
                Button {
                    controller.sendEvent(nodeId: node.id, event: "onDismiss")
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(p.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(p.color.opacity(0.28), lineWidth: 1)
        )
    }
}

// MARK: - 4. WaterfallBar (from open-btt Plugin Profiler)

struct TSXWaterfallBarView: View {
    let node: UINode

    private struct Segment: Identifiable {
        let id: Int
        let label: String
        let durationMs: Double
        let offsetMs: Double
        let color: Color
        let detail: String?
    }

    private var segments: [Segment] {
        guard case .array(let arr) = node.props["items"] else { return [] }
        let defaultColors: [Color] = [.blue, .purple, .orange, .green, .teal, .pink]
        var cursor: Double = 0
        var out: [Segment] = []
        for (idx, item) in arr.enumerated() {
            guard case .object(let obj) = item else { continue }
            let label = obj["label"]?.stringValue ?? "Stage \(idx + 1)"
            let dur = max(0, obj["durationMs"]?.doubleValue ?? 0)
            let off = obj["offsetMs"]?.doubleValue ?? cursor
            let col = obj["color"]?.stringValue.flatMap(Color.tsxHex) ?? defaultColors[idx % defaultColors.count]
            let detail = obj["detail"]?.stringValue
            out.append(Segment(id: idx, label: label, durationMs: dur, offsetMs: off, color: col, detail: detail))
            cursor = max(cursor, off + dur)
        }
        return out
    }

    var body: some View {
        let items = segments
        let computedTotal = items.map { $0.offsetMs + $0.durationMs }.max() ?? 1
        let total = max(1, node.doubleProp("totalMs") ?? computedTotal)
        let title = node.stringProp("title")

        VStack(alignment: .leading, spacing: 8) {
            if let title, !title.isEmpty {
                HStack {
                    Text(title).font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.1f ms total", total))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(items) { seg in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(seg.label)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        if let detail = seg.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .frame(width: 120, alignment: .leading)

                    GeometryReader { geo in
                        let w = max(1, geo.size.width)
                        let startX = CGFloat(seg.offsetMs / total) * w
                        let barW = max(4, CGFloat(seg.durationMs / total) * w)
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.primary.opacity(0.06))
                                .frame(height: 14)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(seg.color.opacity(0.85))
                                .frame(width: min(barW, max(4, w - startX)), height: 14)
                                .offset(x: min(startX, max(0, w - 4)))
                        }
                    }
                    .frame(height: 14)

                    Text(String(format: "%.1f ms", seg.durationMs))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .trailing)
                }
            }
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
    }
}

// MARK: - 5. CodeBlock (Copyable selectable monospaced diagnostics/code panel)

struct TSXCodeBlockView: View {
    let node: UINode
    @State private var copied = false

    var body: some View {
        let code = node.stringProp("code") ?? node.stringProp("value") ?? ""
        let language = node.stringProp("language") ?? ""
        let title = node.stringProp("title") ?? ""
        let copyable = node.boolProp("copyable", default: true)
        let maxHeight = CGFloat(node.doubleProp("maxHeight") ?? 240)

        VStack(spacing: 0) {
            if !title.isEmpty || !language.isEmpty || copyable {
                HStack(spacing: 8) {
                    if !title.isEmpty {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    if !language.isEmpty {
                        Text(language)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    Spacer()
                    if copyable {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(code, forType: .string)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                copied = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                Text(copied ? "Copied" : "Copy")
                            }
                            .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(copied ? .green : .secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.03))
                Divider().opacity(0.5)
            }

            ScrollView([.vertical, .horizontal]) {
                Text(code)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(maxHeight: maxHeight)
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

// MARK: - 6. KeyValueList (from open-btt Metadata & Inspector rows)

struct TSXKeyValueListView: View {
    let node: UINode
    @State private var copiedIndex: Int?

    private struct KVRow: Identifiable {
        let id: Int
        let label: String
        let value: String
        let icon: UIIconDescriptor?
        let copyable: Bool
        let color: Color?
    }

    private var rows: [KVRow] {
        guard case .array(let arr) = node.props["items"] else { return [] }
        return arr.enumerated().compactMap { idx, elem in
            guard case .object(let obj) = elem else { return nil }
            let label = obj["label"]?.stringValue ?? obj["key"]?.stringValue ?? ""
            let val: String = {
                if let s = obj["value"]?.stringValue { return s }
                if let i = obj["value"]?.intValue { return String(i) }
                if let d = obj["value"]?.doubleValue { return String(d) }
                if let b = obj["value"]?.boolValue { return b ? "true" : "false" }
                return ""
            }()
            let icon = UIIconDescriptor.decode(from: obj["icon"])
            let copyable = obj["copyable"]?.boolValue ?? false
            let color = obj["color"]?.stringValue.flatMap(Color.tsxHex)
            return KVRow(id: idx, label: label, value: val, icon: icon, copyable: copyable, color: color)
        }
    }

    var body: some View {
        let striped = node.boolProp("striped", default: true)
        let title = node.stringProp("title")

        VStack(alignment: .leading, spacing: 4) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 2)
            }
            ForEach(rows) { row in
                HStack(spacing: 10) {
                    Text(row.label)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    HStack(spacing: 6) {
                        if let icon = row.icon {
                            TSXIconView(descriptor: icon, size: 13)
                        }
                        Text(row.value)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(row.color ?? .primary)
                            .textSelection(.enabled)
                        if row.copyable {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(row.value, forType: .string)
                                copiedIndex = row.id
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                    if copiedIndex == row.id { copiedIndex = nil }
                                }
                            } label: {
                                Image(systemName: copiedIndex == row.id ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11))
                                    .foregroundStyle(copiedIndex == row.id ? .green : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    (striped && row.id.isMultiple(of: 2)) ? Color.primary.opacity(0.04) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
            }
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
    }
}

// MARK: - 7. Tabs + Tabs.Item (Common macOS segmented / underline tab container)

struct TSXTabsView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let items = controller.store.childNodes(of: node.id).filter { $0.type == "Tabs.Item" }
        let key = "canvas-\(node.id)"
        let fallbackId = items.first?.stringProp("id") ?? items.first?.stringProp("title") ?? ""
        let activeId = controller.formValues[key]?.stringValue
            ?? node.stringProp("value")
            ?? node.stringProp("defaultValue")
            ?? fallbackId
        let style = (node.stringProp("style") ?? "segmented").lowercased()

        let selectionBinding = Binding<String>(
            get: { activeId },
            set: { next in
                controller.formValues[key] = .string(next)
                if node.hasHandler("onChange") {
                    controller.sendEvent(nodeId: node.id, event: "onChange", payload: ["value": .string(next)])
                }
            }
        )

        VStack(alignment: .leading, spacing: 10) {
            if style == "underline" {
                HStack(spacing: 4) {
                    ForEach(items) { item in
                        let tabId = item.stringProp("id") ?? item.stringProp("title") ?? String(item.id)
                        let isSelected = tabId == activeId
                        Button {
                            selectionBinding.wrappedValue = tabId
                        } label: {
                            VStack(spacing: 6) {
                                HStack(spacing: 5) {
                                    if let ic = UIIconDescriptor.decode(from: item.props["icon"]) {
                                        TSXIconView(descriptor: ic, size: 13)
                                    }
                                    Text(item.stringProp("title") ?? tabId)
                                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                    if let badge = item.stringProp("badge"), !badge.isEmpty {
                                        Text(badge)
                                            .font(.system(size: 10, weight: .semibold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.primary.opacity(0.08), in: Capsule())
                                    }
                                }
                                Rectangle()
                                    .fill(isSelected ? Color.accentColor : Color.clear)
                                    .frame(height: 2)
                            }
                            .padding(.horizontal, 10)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                Divider().opacity(0.5)
            } else {
                Picker("", selection: selectionBinding) {
                    ForEach(items) { item in
                        let tabId = item.stringProp("id") ?? item.stringProp("title") ?? String(item.id)
                        Text(item.stringProp("title") ?? tabId).tag(tabId)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            if let selectedNode = items.first(where: { ($0.stringProp("id") ?? $0.stringProp("title") ?? String($0.id)) == activeId }) ?? items.first {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(controller.store.childNodes(of: selectedNode.id)) { child in
                        registry.render(node: child, controller: controller)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 8. SplitView (Horizontal / Vertical master-detail split)

struct TSXSplitView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let children = controller.store.childNodes(of: node.id)
        let vertical = (node.stringProp("direction") ?? "horizontal").lowercased() == "vertical"
        let minLead = CGFloat(node.doubleProp("minLeading") ?? 180)
        let idealLead = CGFloat(node.doubleProp("idealLeading") ?? 240)
        let maxLead = node.doubleProp("maxLeading").map { CGFloat($0) }
        let explicitHeight = node.doubleProp("height").map { CGFloat($0) }
        let minHeight = CGFloat(node.doubleProp("minHeight") ?? 200)

        Group {
            if vertical {
                VSplitView {
                    if let first = children.first {
                        registry.render(node: first, controller: controller)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .frame(minHeight: minLead, idealHeight: idealLead, maxHeight: maxLead, alignment: .topLeading)
                    }
                    if children.count > 1 {
                        registry.render(node: children[1], controller: controller)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            } else {
                HSplitView {
                    if let first = children.first {
                        registry.render(node: first, controller: controller)
                            .frame(minWidth: minLead, idealWidth: idealLead, maxWidth: maxLead, maxHeight: .infinity, alignment: .topLeading)
                    }
                    if children.count > 1 {
                        registry.render(node: children[1], controller: controller)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
        }
        // AppKit NSSplitView reports zero intrinsic height inside a ScrollView unless bounded and clipped.
        .frame(height: explicitHeight)
        .frame(minHeight: explicitHeight == nil ? minHeight : nil)
        .clipped()
    }
}

// MARK: - 9. StatCard (KPI metric card for dashboards)

struct TSXStatCardView: View {
    let node: UINode

    private var trendInfo: (icon: String, color: Color)? {
        switch (node.stringProp("trend") ?? "").lowercased() {
        case "up": return ("arrow.up.right", .green)
        case "down": return ("arrow.down.right", .red)
        case "neutral": return ("minus", .secondary)
        default: return nil
        }
    }

    var body: some View {
        let title = node.stringProp("title") ?? ""
        let value = node.stringProp("value") ?? ""
        let delta = node.stringProp("delta")
        let subtitle = node.stringProp("subtitle")
        let icon = UIIconDescriptor.decode(from: node.props["icon"])
        let accent = node.stringProp("color").flatMap(Color.tsxHex) ?? .accentColor

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let icon {
                    TSXIconView(descriptor: icon, size: 16)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let delta, !delta.isEmpty {
                    let t = trendInfo ?? ("circle.fill", accent)
                    HStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 10, weight: .bold))
                        Text(delta).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(t.color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(t.color.opacity(0.14), in: Capsule())
                }
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
    }
}

// MARK: - 10. SearchField (Standalone macOS search bar with clear button)

struct TSXSearchFieldView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    var body: some View {
        let key = "canvas-\(node.id)"
        let binding = Binding<String>(
            get: { controller.formValues[key]?.stringValue ?? node.stringProp("value") ?? node.stringProp("defaultValue") ?? "" },
            set: { next in
                controller.formValues[key] = .string(next)
                if node.hasHandler("onChange") {
                    controller.sendEvent(nodeId: node.id, event: "onChange", payload: ["value": .string(next)])
                }
            }
        )

        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            TextField(node.stringProp("placeholder") ?? "Search…", text: binding)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .onSubmit {
                    if node.hasHandler("onSubmit") {
                        controller.sendEvent(nodeId: node.id, event: "onSubmit", payload: ["value": .string(binding.wrappedValue)])
                    }
                }
            if !binding.wrappedValue.isEmpty {
                Button {
                    binding.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
    }
}

// MARK: - 11. SettingRow (macOS System Settings preference row)

struct TSXSettingRowView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let icon = UIIconDescriptor.decode(from: node.props["icon"])
        let title = node.stringProp("title") ?? ""
        let subtitle = node.stringProp("subtitle") ?? ""
        let accessory = controller.store.slotNode("accessory", of: node.id)
        let children = controller.store.childNodes(of: node.id)

        HStack(alignment: .center, spacing: 12) {
            if let icon {
                TSXIconView(descriptor: icon, size: 18)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            if let accessory {
                registry.render(node: accessory, controller: controller)
            } else {
                ForEach(children) { child in
                    registry.render(node: child, controller: controller)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - 12. DataTable (Compact macOS multi-column table)

struct TSXDataTableView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    private struct ColumnDef: Identifiable {
        let id: String
        let title: String
        let width: CGFloat?
        let alignment: Alignment
    }

    private struct RowData: Identifiable {
        let id: String
        let cells: [String: String]
        let raw: [String: JSONValue]
    }

    private var columns: [ColumnDef] {
        guard case .array(let arr) = node.props["columns"] else { return [] }
        return arr.compactMap { elem in
            guard case .object(let obj) = elem,
                  let key = obj["key"]?.stringValue, !key.isEmpty else { return nil }
            let title = obj["title"]?.stringValue ?? key
            let width = obj["width"]?.doubleValue.map { CGFloat($0) }
            let align: Alignment = {
                switch (obj["align"]?.stringValue ?? "leading").lowercased() {
                case "trailing", "right": return .trailing
                case "center": return .center
                default: return .leading
                }
            }()
            return ColumnDef(id: key, title: title, width: width, alignment: align)
        }
    }

    private var rows: [RowData] {
        guard case .array(let arr) = node.props["rows"] else { return [] }
        return arr.enumerated().compactMap { idx, elem in
            guard case .object(let obj) = elem else { return nil }
            let rid = obj["id"]?.stringValue ?? String(idx)
            var cells: [String: String] = [:]
            for (k, v) in obj {
                switch v {
                case .string(let s): cells[k] = s
                case .int(let i): cells[k] = String(i)
                case .double(let d): cells[k] = String(d)
                case .bool(let b): cells[k] = b ? "true" : "false"
                default: break
                }
            }
            return RowData(id: rid, cells: cells, raw: obj)
        }
    }

    var body: some View {
        let cols = columns
        let rowList = rows
        let selectedId = node.stringProp("selectedRowId")
        let maxHeight = CGFloat(node.doubleProp("maxHeight") ?? 280)

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(cols) { col in
                    Text(col.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: col.width, alignment: col.alignment)
                        .frame(maxWidth: col.width == nil ? .infinity : nil, alignment: col.alignment)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.04))

            Divider().opacity(0.6)

            if rowList.isEmpty {
                Text(node.stringProp("emptyText") ?? "No rows")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 72)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rowList.enumerated()), id: \.element.id) { idx, row in
                            let isSelected = (selectedId == row.id)
                            HStack(spacing: 8) {
                                ForEach(cols) { col in
                                    Text(row.cells[col.id] ?? "")
                                        .font(.system(size: 12.5))
                                        .lineLimit(1)
                                        .frame(width: col.width, alignment: col.alignment)
                                        .frame(maxWidth: col.width == nil ? .infinity : nil, alignment: col.alignment)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                isSelected
                                    ? Color.accentColor.opacity(0.18)
                                    : (idx.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.025))
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if node.hasHandler("onRowClick") {
                                    controller.sendEvent(nodeId: node.id, event: "onRowClick", payload: [
                                        "id": .string(row.id),
                                        "row": .object(row.raw)
                                    ])
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: maxHeight)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

// MARK: - 13. Disclosure (Collapsible native DisclosureGroup)

struct TSXDisclosureView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry
    @State private var expanded: Bool = false
    @State private var initialized: Bool = false

    var body: some View {
        let title = node.stringProp("title") ?? "Details"
        let subtitle = node.stringProp("subtitle")

        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(controller.store.childNodes(of: node.id)) { child in
                    registry.render(node: child, controller: controller)
                }
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 13, weight: .semibold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .onAppear {
            if !initialized {
                expanded = node.boolProp("defaultExpanded", default: false)
                initialized = true
            }
        }
    }
}

// MARK: - 14. TagList (Read-only or interactive selectable filter chips)

struct TSXTagListView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    private struct TagItem: Identifiable {
        let id: String
        let label: String
        let color: Color
    }

    private var tags: [TagItem] {
        guard case .array(let arr) = node.props["tags"] else { return [] }
        return arr.enumerated().compactMap { idx, elem in
            switch elem {
            case .string(let s):
                return TagItem(id: s, label: s, color: .accentColor)
            case .object(let obj):
                let label = obj["label"]?.stringValue ?? obj["text"]?.stringValue ?? ""
                guard !label.isEmpty else { return nil }
                let id = obj["id"]?.stringValue ?? obj["value"]?.stringValue ?? "\(label)-\(idx)"
                let col = obj["color"]?.stringValue.flatMap(Color.tsxHex) ?? .accentColor
                return TagItem(id: id, label: label, color: col)
            default:
                return nil
            }
        }
    }

    private var selectedSet: Set<String> {
        guard case .array(let arr) = node.props["selected"] else { return [] }
        return Set(arr.compactMap(\.stringValue))
    }

    var body: some View {
        let selectable = node.boolProp("selectable", default: node.hasHandler("onChange"))
        let scrollable = node.boolProp("scrollable", default: false)
        let currentSelected = selectedSet

        let chipRow = HStack(spacing: 6) {
                ForEach(tags) { tag in
                    let isOn = currentSelected.contains(tag.id)
                    let chip = Text(tag.label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(selectable && isOn ? Color.white : tag.color)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            selectable && isOn ? tag.color : tag.color.opacity(0.14),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(tag.color.opacity(isOn ? 0.0 : 0.25), lineWidth: 0.5)
                        )

                    if selectable {
                        Button {
                            var next = currentSelected
                            if isOn { next.remove(tag.id) } else { next.insert(tag.id) }
                            let ordered = tags.map(\.id).filter { next.contains($0) }
                            controller.sendEvent(nodeId: node.id, event: "onChange", payload: [
                                "value": .array(ordered.map { .string($0) })
                            ])
                        } label: {
                            chip
                        }
                        .buttonStyle(.plain)
                    } else {
                        chip
                    }
                }
            }

        if scrollable {
            ScrollView(.horizontal, showsIndicators: false) {
                chipRow
            }
        } else {
            chipRow.fixedSize(horizontal: true, vertical: false)
        }
    }
}
