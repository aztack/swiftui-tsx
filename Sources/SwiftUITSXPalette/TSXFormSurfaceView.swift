import AppKit
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore

struct TSXFormSurfaceView: View {
    let formNode: UINode
    @ObservedObject var controller: TSXSessionController

    private var isHorizontalLayout: Bool {
        (formNode.stringProp("layout") ?? "").lowercased() == "horizontal"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(controller.store.childNodes(of: formNode.id)) { field in
                    formFieldView(field)
                }
            }
            .padding(.horizontal, isHorizontalLayout ? 24 : 18)
            .padding(.vertical, 18)
        }
    }

    @ViewBuilder
    private func formFieldView(_ field: UINode) -> some View {
        let fid = field.stringProp("id") ?? "field-\(field.id)"
        let title = field.stringProp("title") ?? ""
        let placeholder = field.stringProp("placeholder") ?? ""
        let info = field.stringProp("info")
        let errMsg = field.stringProp("error")

        switch field.type {
        case "Form.Separator":
            Divider()
                .opacity(0.6)

        case "Form.Description":
            fieldShell(title: title, info: nil, error: nil) {
                Text(field.stringProp("text") ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

        case "Form.TextField":
            let iconFid = field.stringProp("iconFieldId")
            let inlineIcon = UIIconDescriptor.decode(from: field.props["icon"])
            let iconOptions = decodeIconPickerOptions(from: field.props["iconOptions"])
            if iconFid != nil || inlineIcon != nil {
                fieldShell(title: title, info: info, error: errMsg) {
                    HStack(spacing: 0) {
                        TextField(placeholder, text: stringBinding(fid: fid, nodeId: field.id))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)

                        Divider()
                            .frame(height: 18)
                            .opacity(0.5)

                        if let iconFid, !iconOptions.isEmpty {
                            let currentVal = controller.formValues[iconFid]?.stringValue ?? iconOptions.first?.value ?? ""
                            let activeOption = iconOptions.first(where: { $0.value == currentVal }) ?? iconOptions.first
                            let previewIcon = activeOption?.icon ?? inlineIcon ?? .sfSymbol(name: "link.circle.fill", tintHex: "#8B5CF6")
                            Menu {
                                ForEach(iconOptions, id: \.value) { opt in
                                    Button {
                                        controller.setFormValue(fieldId: iconFid, nodeId: field.id, value: .string(opt.value))
                                    } label: {
                                        menuOptionLabel(title: opt.title, icon: opt.icon)
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    syncMenuIconView(previewIcon, size: 18)
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .padding(.leading, 9)
                            .padding(.trailing, 22)
                            .padding(.vertical, 5)
                            .overlay(alignment: .trailing) {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.trailing, 8)
                                    .allowsHitTesting(false)
                            }
                        } else if let inlineIcon {
                            syncMenuIconView(inlineIcon, size: 18)
                                .padding(.horizontal, 9)
                        }
                    }
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
                }
            } else {
                fieldShell(title: title, info: info, error: errMsg) {
                    TextField(placeholder, text: stringBinding(fid: fid, nodeId: field.id))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
                }
            }

        case "Form.PasswordField":
            fieldShell(title: title, info: info, error: errMsg) {
                SecureField(placeholder, text: stringBinding(fid: fid, nodeId: field.id))
                    .textFieldStyle(.roundedBorder)
            }

        case "Form.TextArea":
            let explicitInsertItems = decodeInsertMenuItems(from: field.props["insertMenuItems"])
            let insertItems: [TSXInsertMenuItem] = {
                if !explicitInsertItems.isEmpty { return explicitInsertItems }
                if field.boolProp("showPlaceholderMenu", default: false) {
                    return controller.configuration.defaultTextAreaInsertMenuItems
                }
                return []
            }()
            let showInsertMenu = !insertItems.isEmpty
            let showFilePicker = field.boolProp("showFilePicker", default: false)
            let isRichText = field.boolProp("richText", default: false)
            let currentText = controller.formValues[fid]?.stringValue ?? ""
            let minH = CGFloat(field.props["minHeight"]?.intValue ?? 88)
            if isRichText {
                let htmlFid = field.stringProp("htmlFieldId") ?? "\(fid)Html"
                let currentHtml = controller.formValues[htmlFid]?.stringValue ?? ""
                fieldShell(title: title, info: info, error: errMsg) {
                    TSXRichTextAreaView(
                        plainText: currentText,
                        html: currentHtml,
                        placeholder: placeholder,
                        minHeight: max(120, minH),
                        insertItems: insertItems,
                        showFilePicker: showFilePicker,
                        onChange: { nextPlain, nextHtml in
                            controller.formValues[htmlFid] = .string(nextHtml)
                            controller.setFormValue(fieldId: fid, nodeId: field.id, value: .string(nextPlain))
                        },
                        onPickFile: { path in
                            controller.formValues[htmlFid] = .string("")
                            controller.setFormValue(fieldId: fid, nodeId: field.id, value: .string(path))
                        }
                    )
                }
            } else {
            fieldShell(title: title, info: info, error: errMsg) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: stringBinding(fid: fid, nodeId: field.id))
                        .font(field.boolProp("monospaced", default: true) ? .system(size: 13, design: .monospaced) : .system(size: 13.5))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .padding(.bottom, (showInsertMenu || showFilePicker) ? 24 : 0)
                        .frame(minHeight: minH)

                    if currentText.isEmpty && !placeholder.isEmpty {
                        Text(placeholder)
                            .font(field.boolProp("monospaced", default: true) ? .system(size: 13, design: .monospaced) : .system(size: 13.5))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }

                    if showInsertMenu || showFilePicker {
                        VStack {
                            Spacer()
                            HStack(spacing: 6) {
                                Spacer()
                                if showInsertMenu {
                                    Menu {
                                        ForEach(insertItems, id: \.token) { item in
                                            Button(item.label) {
                                                let next = currentText + item.token
                                                controller.setFormValue(fieldId: fid, nodeId: field.id, value: .string(next))
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "curlybraces")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                    }
                                    .menuStyle(.borderlessButton)
                                    .menuIndicator(.hidden)
                                    .fixedSize()
                                    .frame(width: 24, height: 22)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                                    .help("Insert Dynamic Placeholder")
                                }
                                if showFilePicker {
                                    Button {
                                        let panel = NSOpenPanel()
                                        panel.canChooseFiles = true
                                        panel.canChooseDirectories = true
                                        panel.allowsMultipleSelection = false
                                        if panel.runModal() == .OK, let url = panel.url {
                                            controller.setFormValue(fieldId: fid, nodeId: field.id, value: .string(url.path))
                                        }
                                    } label: {
                                        Image(systemName: "folder")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 24, height: 22)
                                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Select Local File or Folder")
                                }
                            }
                            .padding(.trailing, 8)
                            .padding(.bottom, 6)
                        }
                    }
                }
                .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
            }
            }

        case "Form.Checkbox":
            fieldShell(title: title, info: info, error: errMsg) {
                Toggle(field.stringProp("label") ?? title, isOn: Binding(
                    get: { controller.formValues[fid]?.boolValue ?? false },
                    set: { controller.setFormValue(fieldId: fid, nodeId: field.id, value: .bool($0)) }
                ))
            }

        case "Form.Dropdown":
            let options = controller.store.childNodes(of: field.id).filter { $0.type == "Form.Dropdown.Item" }
            let hasIcons = options.contains { $0.props["icon"] != nil }
            if hasIcons {
                let currentVal = controller.formValues[fid]?.stringValue ?? ""
                let selectedOpt = options.first(where: { ($0.stringProp("value") ?? $0.stringProp("title") ?? "") == currentVal }) ?? options.first
                let selectedTitle = selectedOpt?.stringProp("title") ?? (currentVal.isEmpty ? "Default" : currentVal)
                let selectedIcon = selectedOpt.flatMap { UIIconDescriptor.decode(from: $0.props["icon"]) }
                fieldShell(title: title, info: info, error: errMsg) {
                    Menu {
                        ForEach(options) { opt in
                            let v = opt.stringProp("value") ?? opt.stringProp("title") ?? ""
                            let t = opt.stringProp("title") ?? v
                            let ic = UIIconDescriptor.decode(from: opt.props["icon"])
                            Button {
                                controller.setFormValue(fieldId: fid, nodeId: field.id, value: .string(v))
                            } label: {
                                menuOptionLabel(title: t, icon: ic)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if let selectedIcon {
                                syncMenuIconView(selectedIcon, size: 18)
                            }
                            Text(selectedTitle)
                                .font(.system(size: 13.5))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .padding(.leading, 10)
                    .padding(.trailing, 28)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 10)
                            .allowsHitTesting(false)
                    }
                }
            } else {
                fieldShell(title: title, info: info, error: errMsg) {
                    Picker("", selection: stringBinding(fid: fid, nodeId: field.id)) {
                        ForEach(options) { opt in
                            let v = opt.stringProp("value") ?? opt.stringProp("title") ?? ""
                            Text(opt.stringProp("title") ?? v).tag(v)
                        }
                    }
                    .labelsHidden()
                }
            }

        case "Form.DatePicker":
            fieldShell(title: title, info: info, error: errMsg) {
                DatePicker("", selection: Binding(
                    get: {
                        if let iso = controller.formValues[fid]?.stringValue,
                           let d = ISO8601DateFormatter().date(from: iso) {
                            return d
                        }
                        return Date()
                    },
                    set: { d in
                        controller.setFormValue(fieldId: fid, nodeId: field.id, value: .string(ISO8601DateFormatter().string(from: d)))
                    }
                ))
                .labelsHidden()
            }

        case "Form.FilePicker":
            fieldShell(title: title, info: info, error: errMsg) {
                HStack(spacing: 8) {
                    TextField(placeholder.isEmpty ? "Select file or directory…" : placeholder, text: stringBinding(fid: fid, nodeId: field.id))
                        .textFieldStyle(.roundedBorder)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = field.boolProp("canChooseFiles", default: true)
                        panel.canChooseDirectories = field.boolProp("canChooseDirectories", default: false)
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            controller.setFormValue(fieldId: fid, nodeId: field.id, value: .string(url.path))
                        }
                    }
                    .controlSize(.small)
                }
            }

        case "Form.TagPicker":
            let options = controller.store.childNodes(of: field.id).filter { $0.type == "Form.TagPicker.Item" }
            let selectedSet: Set<String> = {
                guard case .array(let arr) = controller.formValues[fid] else { return [] }
                return Set(arr.compactMap(\.stringValue))
            }()
            fieldShell(title: title, info: info, error: errMsg) {
                HStack(spacing: 6) {
                    ForEach(options) { opt in
                        let v = opt.stringProp("value") ?? opt.stringProp("title") ?? ""
                        let on = selectedSet.contains(v)
                        Button(opt.stringProp("title") ?? v) {
                            var next = selectedSet
                            if on { next.remove(v) } else { next.insert(v) }
                            controller.setFormValue(fieldId: fid, nodeId: field.id, value: .array(Array(next).sorted().map { .string($0) }))
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                }
            }

        default:
            EmptyView()
        }
    }

    private struct IconPickerOption {
        let title: String
        let value: String
        let icon: UIIconDescriptor
    }

    private func decodeInsertMenuItems(from raw: JSONValue?) -> [TSXInsertMenuItem] {
        guard case .array(let arr) = raw else { return [] }
        return arr.compactMap { elem -> TSXInsertMenuItem? in
            switch elem {
            case .string(let s):
                return TSXInsertMenuItem(token: s, label: s)
            case .object(let obj):
                guard let tok = obj["token"]?.stringValue ?? obj["value"]?.stringValue, !tok.isEmpty else { return nil }
                let label = obj["label"]?.stringValue ?? obj["title"]?.stringValue ?? tok
                return TSXInsertMenuItem(token: tok, label: label)
            default:
                return nil
            }
        }
    }

    private func decodeIconPickerOptions(from raw: JSONValue?) -> [IconPickerOption] {
        guard case .array(let arr) = raw else { return [] }
        return arr.compactMap { item -> IconPickerOption? in
            guard case .object(let obj) = item,
                  let value = obj["value"]?.stringValue, !value.isEmpty,
                  let icon = UIIconDescriptor.decode(from: obj["icon"]) else {
                return nil
            }
            let title = obj["title"]?.stringValue ?? value
            return IconPickerOption(title: title, value: value, icon: icon)
        }
    }

    @ViewBuilder
    private func menuOptionLabel(title: String, icon: UIIconDescriptor?) -> some View {
        switch icon {
        case .appIcon(let bundleId):
            if let img = TSXImageCache.shared.menuSizedAppIcon(for: bundleId) {
                Label { Text(title) } icon: { Image(nsImage: img) }
            } else {
                Label(title, systemImage: "app.fill")
            }
        case .imagePath(let path):
            if let img = TSXImageCache.shared.menuSizedThumbnail(for: path) {
                Label { Text(title) } icon: { Image(nsImage: img) }
            } else {
                Label(title, systemImage: "globe")
            }
        case .sfSymbol(let name, _):
            Label(title, systemImage: name)
        case .fileIcon(let path):
            let img = TSXImageCache.shared.fileIcon(for: path)
            Label { Text(title) } icon: { Image(nsImage: img) }
        case .colorSwatch, .none:
            Text(title)
        }
    }

    @ViewBuilder
    private func syncMenuIconView(_ icon: UIIconDescriptor, size: CGFloat) -> some View {
        switch icon {
        case .imagePath(let path):
            if let img = TSXImageCache.shared.menuSizedThumbnail(for: path) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                Image(systemName: "globe")
                    .font(.system(size: size * 0.78))
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
            }
        case .appIcon(let bundleId):
            if let img = TSXImageCache.shared.menuSizedAppIcon(for: bundleId) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "app.fill")
                    .font(.system(size: size * 0.78))
                    .frame(width: size, height: size)
            }
        case .sfSymbol(let name, let tintHex):
            let tint = tintHex.flatMap(Color.tsxHex) ?? Color.accentColor
            Image(systemName: name)
                .font(.system(size: size * 0.78, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
        case .fileIcon(let path):
            Image(nsImage: TSXImageCache.shared.fileIcon(for: path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        case .colorSwatch(let hex):
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.tsxHex(hex) ?? Color.accentColor)
                .frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private func fieldShell<Content: View>(title: String, info: String?, error: String?, @ViewBuilder content: () -> Content) -> some View {
        if isHorizontalLayout {
            HStack(alignment: .top, spacing: 14) {
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 112, alignment: .trailing)
                    .padding(.top, 7)
                VStack(alignment: .leading, spacing: 5) {
                    content()
                    if let info, !info.isEmpty {
                        Text(info)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    if let error, !error.isEmpty {
                        Text(error).font(.caption2).foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                if !title.isEmpty {
                    Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                content()
                if let info, !info.isEmpty {
                    Text(info).font(.caption2).foregroundStyle(.secondary)
                }
                if let error, !error.isEmpty {
                    Text(error).font(.caption2).foregroundStyle(.red)
                }
            }
        }
    }

    private func stringBinding(fid: String, nodeId: Int) -> Binding<String> {
        Binding(
            get: { controller.formValues[fid]?.stringValue ?? "" },
            set: { controller.setFormValue(fieldId: fid, nodeId: nodeId, value: .string($0)) }
        )
    }
}
