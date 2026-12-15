import AppKit
import SwiftUI
import SwiftUITSXCore

// MARK: - Restrained Declarative Layout Modifier

private struct TSXLayoutStyleModifier: ViewModifier {
    let node: UINode

    private func dimension(_ key: String) -> CGFloat? {
        if let s = node.stringProp(key), s.lowercased() == "infinity" {
            return .infinity
        }
        return node.doubleProp(key).map { CGFloat($0) }
    }

    func body(content: Content) -> some View {
        let pad = node.doubleProp("padding").map { CGFloat($0) }
        let padH = node.doubleProp("paddingHorizontal").map { CGFloat($0) }
        let padV = node.doubleProp("paddingVertical").map { CGFloat($0) }
        let w = node.doubleProp("width").map { CGFloat($0) }
        let h = node.doubleProp("height").map { CGFloat($0) }
        let minW = node.doubleProp("minWidth").map { CGFloat($0) }
        let maxW = dimension("maxWidth")
        let minH = node.doubleProp("minHeight").map { CGFloat($0) }
        let maxH = dimension("maxHeight")
        let radius = CGFloat(node.doubleProp("cornerRadius") ?? 0)
        let bgRaw = node.stringProp("background")
        let borderRaw = node.stringProp("borderColor")
        let opacity = node.doubleProp("opacity")

        content
            .padding(pad ?? 0)
            .padding(.horizontal, padH ?? 0)
            .padding(.vertical, padV ?? 0)
            .frame(width: w, height: h)
            .frame(minWidth: minW, maxWidth: maxW, minHeight: minH, maxHeight: maxH)
            .background {
                if let bgRaw {
                    backgroundShape(bgRaw: bgRaw, radius: radius)
                }
            }
            .overlay {
                if let borderRaw, let borderColor = Color.tsxHex(borderRaw) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                }
            }
            .opacity(opacity ?? 1.0)
    }

    @ViewBuilder
    private func backgroundShape(bgRaw: String, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        switch bgRaw.lowercased() {
        case "material", "ultraThinMaterial", "thinMaterial", "regularMaterial":
            shape.fill(.regularMaterial)
        case "card", "surface":
            shape.fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        case "subtle":
            shape.fill(Color.primary.opacity(0.05))
        default:
            if let c = Color.tsxHex(bgRaw) {
                shape.fill(c)
            }
        }
    }
}

public extension View {
    func tsxStyled(_ node: UINode) -> some View {
        modifier(TSXLayoutStyleModifier(node: node))
    }
}

// MARK: - Layout Containers

struct TSXVStackView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    private var alignment: HorizontalAlignment {
        switch (node.stringProp("alignment") ?? "leading").lowercased() {
        case "center": return .center
        case "trailing": return .trailing
        default: return .leading
        }
    }

    var body: some View {
        let spacing = CGFloat(node.doubleProp("spacing") ?? 8)
        VStack(alignment: alignment, spacing: spacing) {
            ForEach(controller.store.childNodes(of: node.id)) { child in
                registry.render(node: child, controller: controller)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXHStackView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    private var alignment: VerticalAlignment {
        switch (node.stringProp("alignment") ?? "center").lowercased() {
        case "top": return .top
        case "bottom": return .bottom
        default: return .center
        }
    }

    var body: some View {
        let spacing = CGFloat(node.doubleProp("spacing") ?? 8)
        HStack(alignment: alignment, spacing: spacing) {
            ForEach(controller.store.childNodes(of: node.id)) { child in
                registry.render(node: child, controller: controller)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXZStackView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    private var alignment: Alignment {
        switch (node.stringProp("alignment") ?? "center").lowercased() {
        case "top": return .top
        case "bottom": return .bottom
        case "leading": return .leading
        case "trailing": return .trailing
        default: return .center
        }
    }

    var body: some View {
        ZStack(alignment: alignment) {
            ForEach(controller.store.childNodes(of: node.id)) { child in
                registry.render(node: child, controller: controller)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXScrollView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let horizontal = (node.stringProp("axis") ?? "vertical").lowercased() == "horizontal"
        ScrollView(horizontal ? .horizontal : .vertical) {
            if horizontal {
                HStack(spacing: CGFloat(node.doubleProp("spacing") ?? 8)) {
                    ForEach(controller.store.childNodes(of: node.id)) { child in
                        registry.render(node: child, controller: controller)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: CGFloat(node.doubleProp("spacing") ?? 8)) {
                    ForEach(controller.store.childNodes(of: node.id)) { child in
                        registry.render(node: child, controller: controller)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXGridView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let colCount = max(1, node.intProp("columns") ?? 2)
        let spacing = CGFloat(node.doubleProp("spacing") ?? 10)
        let cols = Array(repeating: GridItem(.flexible(), spacing: spacing), count: colCount)
        LazyVGrid(columns: cols, alignment: .leading, spacing: spacing) {
            ForEach(controller.store.childNodes(of: node.id)) { child in
                registry.render(node: child, controller: controller)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXCardView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let title = node.stringProp("title")
        let subtitle = node.stringProp("subtitle")
        let icon = UIIconDescriptor.decode(from: node.props["icon"])
        let headerSlot = controller.store.slotNode("header", of: node.id)
        let footerSlot = controller.store.slotNode("footer", of: node.id)
        let children = controller.store.childNodes(of: node.id)

        VStack(alignment: .leading, spacing: 8) {
            if let headerSlot {
                registry.render(node: headerSlot, controller: controller)
            } else if title != nil || subtitle != nil || icon != nil {
                HStack(spacing: 8) {
                    if let icon {
                        TSXIconView(descriptor: icon, size: 18)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if let title, !title.isEmpty {
                            Text(title).font(.headline)
                        }
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            ForEach(children) { child in
                registry.render(node: child, controller: controller)
            }

            if let footerSlot {
                Divider().opacity(0.5)
                registry.render(node: footerSlot, controller: controller)
            }
        }
        .padding(CGFloat(node.doubleProp("padding") ?? 12))
        .background(
            Color(nsColor: .controlBackgroundColor).opacity(0.75),
            in: RoundedRectangle(cornerRadius: CGFloat(node.doubleProp("cornerRadius") ?? 10), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CGFloat(node.doubleProp("cornerRadius") ?? 10), style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
    }
}

struct TSXSectionView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(node.doubleProp("spacing") ?? 8)) {
            if let title = node.stringProp("title"), !title.isEmpty {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if let sub = node.stringProp("subtitle"), !sub.isEmpty {
                        Text(sub)
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            ForEach(controller.store.childNodes(of: node.id)) { child in
                registry.render(node: child, controller: controller)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXSpacerView: View {
    let node: UINode

    var body: some View {
        Spacer(minLength: node.doubleProp("minLength").map { CGFloat($0) })
    }
}

struct TSXDividerView: View {
    let node: UINode

    var body: some View {
        Divider().opacity(node.doubleProp("opacity") ?? 0.6)
    }
}

// MARK: - Display & Interactive Primitives

struct TSXTextView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    private var font: Font {
        let isMono = node.boolProp("monospaced", default: false)
        switch (node.stringProp("font") ?? "body").lowercased() {
        case "largetitle": return isMono ? .system(.largeTitle, design: .monospaced) : .largeTitle
        case "title": return isMono ? .system(.title, design: .monospaced) : .title
        case "title2": return isMono ? .system(.title2, design: .monospaced) : .title2
        case "title3": return isMono ? .system(.title3, design: .monospaced) : .title3
        case "headline": return isMono ? .system(.headline, design: .monospaced) : .headline
        case "subheadline": return isMono ? .system(.subheadline, design: .monospaced) : .subheadline
        case "callout": return isMono ? .system(.callout, design: .monospaced) : .callout
        case "caption": return isMono ? .system(.caption, design: .monospaced) : .caption
        case "caption2": return isMono ? .system(.caption2, design: .monospaced) : .caption2
        default: return isMono ? .system(.body, design: .monospaced) : .body
        }
    }

    private var weight: Font.Weight? {
        switch (node.stringProp("weight") ?? "").lowercased() {
        case "regular": return .regular
        case "medium": return .medium
        case "semibold": return .semibold
        case "bold": return .bold
        default: return nil
        }
    }

    private var multilineAlignment: TextAlignment {
        switch (node.stringProp("alignment") ?? "leading").lowercased() {
        case "center": return .center
        case "trailing": return .trailing
        default: return .leading
        }
    }

    var body: some View {
        let content = controller.store.resolvedText(for: node.id)
        let color = node.stringProp("color").flatMap(Color.tsxHex) ?? .primary
        let base = Text(content)
            .font(weight.map { font.weight($0) } ?? font)
            .foregroundStyle(color)
            .multilineTextAlignment(multilineAlignment)
            .lineLimit(node.intProp("lineLimit"))

        if node.boolProp("selectable", default: false) {
            base.textSelection(.enabled).tsxStyled(node)
        } else {
            base.tsxStyled(node)
        }
    }
}

struct TSXButtonView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let variant = (node.stringProp("variant") ?? "bordered").lowercased()
        let disabled = node.boolProp("disabled", default: false)
        let role: ButtonRole? = (variant == "destructive") ? .destructive : nil

        let btn = Button(role: role) {
            controller.sendEvent(nodeId: node.id, event: "onClick")
        } label: {
            buttonLabel
        }
        .disabled(disabled)

        switch variant {
        case "prominent":
            btn.buttonStyle(.borderedProminent).tsxStyled(node)
        case "plain":
            btn.buttonStyle(.plain).tsxStyled(node)
        case "link":
            btn.buttonStyle(.link).tsxStyled(node)
        default:
            btn.buttonStyle(.bordered).tsxStyled(node)
        }
    }

    @ViewBuilder
    private var buttonLabel: some View {
        let icon = UIIconDescriptor.decode(from: node.props["icon"])
        let title = node.stringProp("title")
        let children = controller.store.childNodes(of: node.id)

        HStack(spacing: 6) {
            if let icon {
                TSXIconView(descriptor: icon, size: 14)
            }
            if let title, !title.isEmpty {
                Text(title)
            } else if !children.isEmpty {
                ForEach(children) { child in
                    registry.render(node: child, controller: controller)
                }
            }
        }
    }
}

struct TSXTextFieldView: View {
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
        VStack(alignment: .leading, spacing: 4) {
            if let label = node.stringProp("label"), !label.isEmpty {
                Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            TextField(node.stringProp("placeholder") ?? "", text: binding)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    if node.hasHandler("onSubmit") {
                        controller.sendEvent(nodeId: node.id, event: "onSubmit", payload: ["value": .string(binding.wrappedValue)])
                    }
                }
        }
        .tsxStyled(node)
    }
}

struct TSXTextAreaView: View {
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
        let isMono = node.boolProp("monospaced", default: false)
        let minH = CGFloat(node.doubleProp("minHeight") ?? 80)
        VStack(alignment: .leading, spacing: 4) {
            if let label = node.stringProp("label"), !label.isEmpty {
                Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: binding)
                    .font(isMono ? .system(size: 12.5, design: .monospaced) : .system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: minH)
                if binding.wrappedValue.isEmpty, let ph = node.stringProp("placeholder"), !ph.isEmpty {
                    Text(ph)
                        .font(isMono ? .system(size: 12.5, design: .monospaced) : .system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
        }
        .tsxStyled(node)
    }
}

struct TSXToggleView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    var body: some View {
        let key = "canvas-\(node.id)"
        let binding = Binding<Bool>(
            get: { controller.formValues[key]?.boolValue ?? node.boolProp("value", default: node.boolProp("defaultValue", default: false)) },
            set: { next in
                controller.formValues[key] = .bool(next)
                if node.hasHandler("onChange") {
                    controller.sendEvent(nodeId: node.id, event: "onChange", payload: ["value": .bool(next)])
                }
            }
        )
        let label = node.stringProp("label") ?? ""
        let style = (node.stringProp("style") ?? (label.isEmpty ? "switch" : "checkbox")).lowercased()
        Group {
            if style == "switch" {
                if label.isEmpty {
                    Toggle("", isOn: binding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                } else {
                    Toggle(label, isOn: binding)
                        .toggleStyle(.switch)
                }
            } else {
                Toggle(label, isOn: binding)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXPickerView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    var body: some View {
        let key = "canvas-\(node.id)"
        let options = controller.store.childNodes(of: node.id).filter { $0.type == "Picker.Item" }
        let fallback = options.first?.stringProp("value") ?? ""
        let binding = Binding<String>(
            get: { controller.formValues[key]?.stringValue ?? node.stringProp("value") ?? node.stringProp("defaultValue") ?? fallback },
            set: { next in
                controller.formValues[key] = .string(next)
                if node.hasHandler("onChange") {
                    controller.sendEvent(nodeId: node.id, event: "onChange", payload: ["value": .string(next)])
                }
            }
        )
        let style = (node.stringProp("style") ?? "menu").lowercased()
        let picker = Picker(node.stringProp("label") ?? "", selection: binding) {
            ForEach(options) { opt in
                let val = opt.stringProp("value") ?? opt.stringProp("title") ?? ""
                Text(opt.stringProp("title") ?? val).tag(val)
            }
        }
        Group {
            if style == "segmented" {
                picker
                    .pickerStyle(.segmented)
                    .fixedSize()
            } else {
                picker
                    .pickerStyle(.menu)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXSliderView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    var body: some View {
        let key = "canvas-\(node.id)"
        let minVal = node.doubleProp("min") ?? 0
        let maxVal = max(minVal + 0.0001, node.doubleProp("max") ?? 100)
        let step = node.doubleProp("step")
        let binding = Binding<Double>(
            get: { controller.formValues[key]?.doubleValue ?? node.doubleProp("value") ?? minVal },
            set: { next in
                controller.formValues[key] = .double(next)
                if node.hasHandler("onChange") {
                    controller.sendEvent(nodeId: node.id, event: "onChange", payload: ["value": .double(next)])
                }
            }
        )
        VStack(alignment: .leading, spacing: 4) {
            if let label = node.stringProp("label"), !label.isEmpty {
                HStack {
                    Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f", binding.wrappedValue))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if let step, step > 0 {
                Slider(value: binding, in: minVal...maxVal, step: step)
            } else {
                Slider(value: binding, in: minVal...maxVal)
            }
        }
        .tsxStyled(node)
    }
}

struct TSXImageNodeView: View {
    let node: UINode

    var body: some View {
        let size = CGFloat(node.doubleProp("size") ?? 24)
        if let iconVal = node.props["icon"], let desc = UIIconDescriptor.decode(from: iconVal) {
            TSXIconView(descriptor: desc, size: size).tsxStyled(node)
        } else if let path = node.stringProp("imagePath") ?? node.stringProp("source"), !path.isEmpty {
            let maxH = CGFloat(node.doubleProp("height") ?? node.doubleProp("maxHeight") ?? 220)
            TSXAsyncImageView(path: path, maxPixel: Int(maxH * 2), maxHeight: maxH).tsxStyled(node)
        } else {
            Image(systemName: "photo")
                .font(.system(size: size))
                .foregroundStyle(.secondary)
                .tsxStyled(node)
        }
    }
}

struct TSXBadgeView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController

    var body: some View {
        let label = node.stringProp("text") ?? controller.store.resolvedText(for: node.id)
        let tint = node.stringProp("color").flatMap(Color.tsxHex) ?? Color.accentColor
        let icon = UIIconDescriptor.decode(from: node.props["icon"])
        HStack(spacing: 4) {
            if let icon {
                TSXIconView(descriptor: icon, size: 11)
            }
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

struct TSXProgressView: View {
    let node: UINode

    var body: some View {
        let label = node.stringProp("label")
        Group {
            if let val = node.doubleProp("value") {
                let total = max(0.0001, node.doubleProp("total") ?? 1.0)
                if let label, !label.isEmpty {
                    ProgressView(label, value: min(val, total), total: total)
                } else {
                    ProgressView(value: min(val, total), total: total)
                }
            } else {
                if let label, !label.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(label).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .tsxStyled(node)
    }
}

struct TSXEmptyStateView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let icon = UIIconDescriptor.decode(from: node.props["icon"])
        let children = controller.store.childNodes(of: node.id)
        VStack(spacing: 10) {
            if let icon {
                TSXIconView(descriptor: icon, size: 32)
            }
            Text(node.stringProp("title") ?? "Nothing Here")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
            if let desc = node.stringProp("description"), !desc.isEmpty {
                Text(desc)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
            ForEach(children) { child in
                registry.render(node: child, controller: controller)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tsxStyled(node)
    }
}
