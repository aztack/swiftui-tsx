import AppKit
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore

// MARK: - AppKit Rich Text View

private final class TSXRichNSTextView: NSTextView, TSXRichTextEditingView {
    var editorFontSize: CGFloat = 13.5
    var onToggleBold: (() -> Void)?
    var onToggleItalic: (() -> Void)?
    var onToggleUnderline: (() -> Void)?
    var onToggleStrikethrough: (() -> Void)?
    var onRequestLink: (() -> Void)?
    var onClearFormatting: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let ch = (event.charactersIgnoringModifiers ?? "").lowercased()
        if mods == .command {
            switch ch {
            case "b":
                onToggleBold?()
                return true
            case "i":
                onToggleItalic?()
                return true
            case "u":
                onToggleUnderline?()
                return true
            case "k", "l":
                onRequestLink?()
                return true
            case "\\":
                onClearFormatting?()
                return true
            default:
                break
            }
        } else if mods == [.command, .shift], ch == "x" {
            onToggleStrikethrough?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        let sanitized: NSAttributedString? = {
            if let htmlData = pb.data(forType: .html),
               let htmlStr = String(data: htmlData, encoding: .utf8),
               !htmlStr.isEmpty {
                let parsed = TSXRichTextCodec.attributedString(
                    fromHTML: htmlStr,
                    fontSize: editorFontSize,
                    textColor: .labelColor
                )
                if parsed.length > 0 { return parsed }
            }
            if let rtfData = pb.data(forType: .rtf),
               let rawAttr = NSAttributedString(rtf: rtfData, documentAttributes: nil),
               rawAttr.length > 0 {
                return TSXRichTextCodec.sanitizeAttributedString(
                    rawAttr,
                    fontSize: editorFontSize,
                    textColor: .labelColor
                )
            }
            return nil
        }()

        if let sanitized, let storage = textStorage {
            let range = selectedRange()
            if shouldChangeText(in: range, replacementString: sanitized.string) {
                storage.beginEditing()
                storage.replaceCharacters(in: range, with: sanitized)
                storage.endEditing()
                didChangeText()
                setSelectedRange(NSRange(location: range.location + sanitized.length, length: 0))
            }
            return
        }

        pasteAsPlainText(sender)
    }

    override func clicked(onLink link: Any, at charIndex: Int) {
        if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
            super.clicked(onLink: link, at: charIndex)
        }
    }
}

// MARK: - Rich Text Editor Bridge

@MainActor
private final class TSXRichTextEditorBridge: ObservableObject {
    weak var textView: TSXRichNSTextView?
    let fontSize: CGFloat = 13.5

    @Published var activeStyle: TSXRichTextStyle = TSXRichTextStyle()
    @Published var isLinkPopoverPresented: Bool = false
    @Published var linkURLInput: String = ""
    @Published var linkLabelInput: String = ""
    @Published var hasExistingLink: Bool = false
    @Published var pendingLinkNeedsLabel: Bool = false
    private var pendingLinkRange: NSRange = NSRange(location: 0, length: 0)

    func refreshActiveStyle() {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let range = tv.selectedRange()
        if range.length > 0, range.location < storage.length {
            let attrs = storage.attributes(at: range.location, effectiveRange: nil)
            activeStyle = TSXRichTextCodec.styleFromAttributes(attrs)
        } else {
            activeStyle = TSXRichTextCodec.styleFromAttributes(tv.typingAttributes)
        }
    }

    func toggleBold() {
        applyToggle { style in style.bold.toggle() }
    }

    func toggleItalic() {
        applyToggle { style in style.italic.toggle() }
    }

    func toggleUnderline() {
        applyToggle { style in style.underline.toggle() }
    }

    func toggleStrikethrough() {
        applyToggle { style in style.strikethrough.toggle() }
    }

    func clearFormatting() {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let sel = tv.selectedRange()
        let targetRange: NSRange = sel.length > 0 ? sel : NSRange(location: 0, length: storage.length)
        let plainAttrs = TSXRichTextCodec.attributes(for: TSXRichTextStyle(), fontSize: fontSize, textColor: .labelColor)

        if targetRange.length > 0 {
            let plainText = (storage.string as NSString).substring(with: targetRange)
            if tv.shouldChangeText(in: targetRange, replacementString: plainText) {
                storage.beginEditing()
                storage.setAttributes(plainAttrs, range: targetRange)
                storage.endEditing()
                tv.didChangeText()
            }
        }
        tv.typingAttributes = plainAttrs
        refreshActiveStyle()
        tv.window?.makeFirstResponder(tv)
    }

    func openLinkPopover() {
        guard let tv = textView, let storage = tv.textStorage else { return }
        var range = tv.selectedRange()
        var existingLink: String? = nil

        if range.length == 0 {
            let probeIndex: Int? = {
                if range.location < storage.length { return range.location }
                if range.location > 0 && range.location - 1 < storage.length { return range.location - 1 }
                return nil
            }()
            if let idx = probeIndex {
                var eff = NSRange(location: 0, length: 0)
                let attrs = storage.attributes(at: idx, effectiveRange: &eff)
                if let link = TSXRichTextCodec.styleFromAttributes(attrs).link {
                    existingLink = link
                    range = eff
                }
            }
        } else if range.location < storage.length {
            let attrs = storage.attributes(at: range.location, effectiveRange: nil)
            existingLink = TSXRichTextCodec.styleFromAttributes(attrs).link
        }

        pendingLinkRange = range
        hasExistingLink = existingLink != nil
        linkURLInput = existingLink ?? ""
        pendingLinkNeedsLabel = (range.length == 0)
        linkLabelInput = range.length > 0 ? (storage.string as NSString).substring(with: range) : ""
        isLinkPopoverPresented = true
    }

    func applyLink() {
        guard let tv = textView, let storage = tv.textStorage else {
            isLinkPopoverPresented = false
            return
        }
        guard let normalized = TSXRichTextCodec.normalizedLinkURLString(linkURLInput),
              let url = URL(string: normalized) else {
            isLinkPopoverPresented = false
            return
        }

        let clampedLoc = min(pendingLinkRange.location, storage.length)
        let clampedLen = min(pendingLinkRange.length, max(0, storage.length - clampedLoc))
        let range = NSRange(location: clampedLoc, length: clampedLen)

        if range.length > 0 {
            let existingText = (storage.string as NSString).substring(with: range)
            if tv.shouldChangeText(in: range, replacementString: existingText) {
                storage.beginEditing()
                storage.addAttribute(.link, value: url, range: range)
                storage.endEditing()
                tv.didChangeText()
            }
            tv.setSelectedRange(range)
        } else {
            let display = linkLabelInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let textToInsert = display.isEmpty ? normalized : display
            var style = TSXRichTextCodec.styleFromAttributes(tv.typingAttributes)
            style.link = normalized
            let attrs = TSXRichTextCodec.attributes(for: style, fontSize: fontSize, textColor: .labelColor)
            let insertAttr = NSAttributedString(string: textToInsert, attributes: attrs)
            if tv.shouldChangeText(in: range, replacementString: textToInsert) {
                storage.beginEditing()
                storage.replaceCharacters(in: range, with: insertAttr)
                storage.endEditing()
                tv.didChangeText()
                tv.setSelectedRange(NSRange(location: range.location + insertAttr.length, length: 0))
            }
            // Clear link from subsequent typing attributes so continuing to type doesn't extend the link
            var nextTyping = style
            nextTyping.link = nil
            tv.typingAttributes = TSXRichTextCodec.attributes(for: nextTyping, fontSize: fontSize, textColor: .labelColor)
        }

        isLinkPopoverPresented = false
        refreshActiveStyle()
        tv.window?.makeFirstResponder(tv)
    }

    func removeLink() {
        guard let tv = textView, let storage = tv.textStorage else {
            isLinkPopoverPresented = false
            return
        }
        let clampedLoc = min(pendingLinkRange.location, storage.length)
        let clampedLen = min(pendingLinkRange.length, max(0, storage.length - clampedLoc))
        let range = NSRange(location: clampedLoc, length: clampedLen)
        if range.length > 0 {
            let existingText = (storage.string as NSString).substring(with: range)
            if tv.shouldChangeText(in: range, replacementString: existingText) {
                storage.beginEditing()
                storage.removeAttribute(.link, range: range)
                storage.endEditing()
                tv.didChangeText()
            }
        }
        var nextStyle = TSXRichTextCodec.styleFromAttributes(tv.typingAttributes)
        nextStyle.link = nil
        tv.typingAttributes = TSXRichTextCodec.attributes(for: nextStyle, fontSize: fontSize, textColor: .labelColor)
        isLinkPopoverPresented = false
        refreshActiveStyle()
        tv.window?.makeFirstResponder(tv)
    }

    func insertToken(_ token: String) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let range = tv.selectedRange()
        let attrs = tv.typingAttributes.isEmpty
            ? TSXRichTextCodec.attributes(for: TSXRichTextStyle(), fontSize: fontSize, textColor: .labelColor)
            : tv.typingAttributes
        let inserted = NSAttributedString(string: token, attributes: attrs)
        if tv.shouldChangeText(in: range, replacementString: token) {
            storage.beginEditing()
            storage.replaceCharacters(in: range, with: inserted)
            storage.endEditing()
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: range.location + inserted.length, length: 0))
        }
        tv.window?.makeFirstResponder(tv)
    }

    private func applyToggle(_ mutate: (inout TSXRichTextStyle) -> Void) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let range = tv.selectedRange()

        if range.length > 0, range.location < storage.length {
            let firstAttrs = storage.attributes(at: range.location, effectiveRange: nil)
            let baseline = TSXRichTextCodec.styleFromAttributes(firstAttrs)
            var targetToggle = baseline
            mutate(&targetToggle)

            let toggleBold = (targetToggle.bold != baseline.bold) ? targetToggle.bold : nil
            let toggleItalic = (targetToggle.italic != baseline.italic) ? targetToggle.italic : nil
            let toggleUnderline = (targetToggle.underline != baseline.underline) ? targetToggle.underline : nil
            let toggleStrike = (targetToggle.strikethrough != baseline.strikethrough) ? targetToggle.strikethrough : nil

            let existingText = (storage.string as NSString).substring(with: range)
            if tv.shouldChangeText(in: range, replacementString: existingText) {
                storage.beginEditing()
                storage.enumerateAttributes(in: range, options: []) { attrs, subRange, _ in
                    var style = TSXRichTextCodec.styleFromAttributes(attrs)
                    if let b = toggleBold { style.bold = b }
                    if let i = toggleItalic { style.italic = i }
                    if let u = toggleUnderline { style.underline = u }
                    if let s = toggleStrike { style.strikethrough = s }
                    storage.setAttributes(
                        TSXRichTextCodec.attributes(for: style, fontSize: fontSize, textColor: .labelColor),
                        range: subRange
                    )
                }
                storage.endEditing()
                tv.didChangeText()
            }
            tv.typingAttributes = TSXRichTextCodec.attributes(for: targetToggle, fontSize: fontSize, textColor: .labelColor)
        } else {
            var style = TSXRichTextCodec.styleFromAttributes(tv.typingAttributes)
            mutate(&style)
            tv.typingAttributes = TSXRichTextCodec.attributes(for: style, fontSize: fontSize, textColor: .labelColor)
        }

        refreshActiveStyle()
        tv.window?.makeFirstResponder(tv)
    }
}

// MARK: - NSViewRepresentable Wrapper

private struct TSXRichTextViewRepresentable: NSViewRepresentable {
    let plainText: String
    let html: String
    let bridge: TSXRichTextEditorBridge
    let onChange: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(bridge: bridge, onChange: onChange)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let textView = TSXRichNSTextView()
        textView.editorFontSize = bridge.fontSize
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.importsGraphics = false
        textView.usesFontPanel = false
        textView.usesRuler = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.typingAttributes = TSXRichTextCodec.attributes(
            for: TSXRichTextStyle(),
            fontSize: bridge.fontSize,
            textColor: .labelColor
        )
        textView.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]

        textView.onToggleBold = { [weak bridge] in bridge?.toggleBold() }
        textView.onToggleItalic = { [weak bridge] in bridge?.toggleItalic() }
        textView.onToggleUnderline = { [weak bridge] in bridge?.toggleUnderline() }
        textView.onToggleStrikethrough = { [weak bridge] in bridge?.toggleStrikethrough() }
        textView.onRequestLink = { [weak bridge] in bridge?.openLinkPopover() }
        textView.onClearFormatting = { [weak bridge] in bridge?.clearFormatting() }

        scrollView.documentView = textView
        bridge.textView = textView

        context.coordinator.loadInitialContent(into: textView, plainText: plainText, html: html)
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.onChange = onChange
        guard let textView = nsView.documentView as? TSXRichNSTextView else { return }
        bridge.textView = textView
        context.coordinator.syncFromSwiftUI(into: textView, plainText: plainText, html: html)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let bridge: TSXRichTextEditorBridge
        var onChange: (String, String) -> Void
        private var lastSyncedPlainText: String = ""
        private var lastSyncedHTML: String = ""
        private var isSyncingProgrammatically: Bool = false

        init(bridge: TSXRichTextEditorBridge, onChange: @escaping (String, String) -> Void) {
            self.bridge = bridge
            self.onChange = onChange
        }

        func loadInitialContent(into textView: TSXRichNSTextView, plainText: String, html: String) {
            isSyncingProgrammatically = true
            defer { isSyncingProgrammatically = false }

            let attr: NSAttributedString
            if !html.isEmpty {
                attr = TSXRichTextCodec.attributedString(
                    fromHTML: html,
                    fontSize: bridge.fontSize,
                    textColor: .labelColor
                )
            } else {
                attr = NSAttributedString(
                    string: plainText,
                    attributes: TSXRichTextCodec.attributes(
                        for: TSXRichTextStyle(),
                        fontSize: bridge.fontSize,
                        textColor: .labelColor
                    )
                )
            }
            textView.textStorage?.setAttributedString(attr)
            lastSyncedPlainText = textView.string
            lastSyncedHTML = html
            bridge.refreshActiveStyle()
        }

        func syncFromSwiftUI(into textView: TSXRichNSTextView, plainText: String, html: String) {
            guard !textView.hasMarkedText() else { return }
            if plainText == lastSyncedPlainText && html == lastSyncedHTML {
                return
            }
            loadInitialContent(into: textView, plainText: plainText, html: html)
        }

        func textDidChange(_ notification: Notification) {
            guard !isSyncingProgrammatically,
                  let tv = notification.object as? TSXRichNSTextView,
                  let storage = tv.textStorage else { return }
            let encoded = TSXRichTextCodec.encode(storage)
            let nextHTML = encoded.html ?? ""
            lastSyncedPlainText = encoded.plainText
            lastSyncedHTML = nextHTML
            bridge.refreshActiveStyle()
            onChange(encoded.plainText, nextHTML)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isSyncingProgrammatically else { return }
            bridge.refreshActiveStyle()
        }
    }
}

// MARK: - Complete Rich Text Area Field View

struct TSXRichTextAreaView: View {
    let plainText: String
    let html: String
    let placeholder: String
    let minHeight: CGFloat
    let insertItems: [TSXInsertMenuItem]
    let showFilePicker: Bool
    let onChange: (String, String) -> Void
    let onPickFile: (String) -> Void

    @StateObject private var bridge = TSXRichTextEditorBridge()

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                TSXRichTextViewRepresentable(
                    plainText: plainText,
                    html: html,
                    bridge: bridge,
                    onChange: onChange
                )
                .frame(minHeight: max(92, minHeight))

                if plainText.isEmpty && !placeholder.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }

            Divider()
                .opacity(0.45)

            HStack(spacing: 4) {
                toolbarToggleButton(
                    systemName: "bold",
                    active: bridge.activeStyle.bold,
                    help: "Bold (⌘B)"
                ) {
                    bridge.toggleBold()
                }

                toolbarToggleButton(
                    systemName: "italic",
                    active: bridge.activeStyle.italic,
                    help: "Italic (⌘I)"
                ) {
                    bridge.toggleItalic()
                }

                toolbarToggleButton(
                    systemName: "underline",
                    active: bridge.activeStyle.underline,
                    help: "Underline (⌘U)"
                ) {
                    bridge.toggleUnderline()
                }

                toolbarToggleButton(
                    systemName: "strikethrough",
                    active: bridge.activeStyle.strikethrough,
                    help: "Strikethrough (⌘⇧X)"
                ) {
                    bridge.toggleStrikethrough()
                }

                toolbarToggleButton(
                    systemName: "link",
                    active: bridge.activeStyle.link != nil,
                    help: "Insert or Edit Link (⌘K)"
                ) {
                    bridge.openLinkPopover()
                }
                .popover(isPresented: $bridge.isLinkPopoverPresented, arrowEdge: .top) {
                    linkPopoverContent
                }

                Divider()
                    .frame(height: 14)
                    .opacity(0.55)
                    .padding(.horizontal, 4)

                Button {
                    bridge.clearFormatting()
                } label: {
                    ClearFormattingIcon()
                        .frame(width: 26, height: 24)
                        .foregroundStyle(.secondary)
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Clear Formatting (⌘\\)")

                Spacer(minLength: 8)

                if !insertItems.isEmpty {
                    Menu {
                        ForEach(insertItems, id: \.token) { item in
                            Button(item.label) {
                                bridge.insertToken(item.token)
                            }
                        }
                    } label: {
                        Image(systemName: "curlybraces")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .frame(width: 26, height: 24)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .help("Insert Dynamic Placeholder")
                }

                if showFilePicker {
                    Button {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = true
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            onPickFile(url.path)
                        }
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 24)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Select Local File or Folder")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.025))
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 1))
    }

    private func toolbarToggleButton(
        systemName: String,
        active: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.primary : Color.secondary)
                .frame(width: 26, height: 24)
                .background(
                    active ? Color.primary.opacity(0.13) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var linkPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(bridge.hasExistingLink ? "Edit Link" : "Insert Link")
                .font(.system(size: 12.5, weight: .semibold))

            if bridge.pendingLinkNeedsLabel {
                TextField("Display text (optional)", text: $bridge.linkLabelInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
            }

            TextField("https://example.com", text: $bridge.linkURLInput)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
                .onSubmit {
                    bridge.applyLink()
                }

            HStack(spacing: 8) {
                if bridge.hasExistingLink {
                    Button("Remove", role: .destructive) {
                        bridge.removeLink()
                    }
                    .controlSize(.small)
                }
                Spacer()
                Button("Cancel") {
                    bridge.isLinkPopoverPresented = false
                }
                .controlSize(.small)
                Button("Apply") {
                    bridge.applyLink()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .disabled(TSXRichTextCodec.normalizedLinkURLString(bridge.linkURLInput) == nil)
            }
        }
        .padding(12)
        .frame(width: 270)
    }
}

/// Compact "T/" clear-formatting glyph matching standard rich-text editors.
private struct ClearFormattingIcon: View {
    var body: some View {
        ZStack {
            Text("T")
                .font(.system(size: 13, weight: .medium, design: .serif))
            Rectangle()
                .frame(width: 14, height: 1.35)
                .rotationEffect(.degrees(45))
        }
    }
}

