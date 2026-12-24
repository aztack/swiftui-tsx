import AppKit
import SwiftUI
import SwiftUITSX

public enum TSXPaletteSearchFieldRole: Equatable, Sendable {
    case search
    case actionsSearch
}

@MainActor
final class TSXPaletteCommandTextField: NSTextField, TSXIMECommandTextField {
    var fieldRole: TSXPaletteSearchFieldRole = .search
    var autoFocusOnAttach: Bool = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard autoFocusOnAttach, let window else { return }
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.window === window, window.isVisible, window.isKeyWindow else { return }
            if let editor = self.currentEditor() as? NSTextView, window.firstResponder === editor {
                return
            }
            window.makeFirstResponder(self)
            if let editor = window.fieldEditor(false, for: self) as? NSTextView, !editor.hasMarkedText() {
                let end = (self.stringValue as NSString).length
                editor.selectedRange = NSRange(location: end, length: 0)
            }
        }
    }
}

/// Native AppKit NSTextField bridge for Command-Palette search bars.
/// Routing Return / Up / Down / Shift+Up / Shift+Down / Ctrl+N / Ctrl+P / Escape through
/// NSTextFieldDelegate.control(_:textView:doCommandBy:) ensures macOS NSTextInputContext / IMEs
/// (both inline and non-inline preedit, including English-in-Chinese-IME candidate bars) always
/// get first chance to consume keystrokes before the palette acts on them.
@MainActor
struct TSXPaletteSearchField: NSViewRepresentable {
    let role: TSXPaletteSearchFieldRole
    let placeholder: String
    @Binding var text: String
    var fontSize: CGFloat = 16
    var isFocused: Bool = false
    var focusTrigger: UInt64 = 0
    var autoFocusOnAttach: Bool = false
    var onMoveSelection: ((Int, Bool) -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> TSXPaletteCommandTextField {
        let tf = TSXPaletteCommandTextField()
        tf.fieldRole = role
        tf.autoFocusOnAttach = autoFocusOnAttach
        tf.delegate = context.coordinator
        tf.target = nil
        tf.action = nil
        tf.isEditable = true
        tf.isSelectable = true
        tf.isEnabled = true
        tf.font = .systemFont(ofSize: fontSize, weight: .regular)
        tf.textColor = .labelColor
        tf.placeholderString = placeholder
        tf.usesSingleLineMode = true
        tf.lineBreakMode = .byClipping
        tf.cell?.isScrollable = true
        tf.cell?.wraps = false
        tf.isBordered = false
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tf.setContentHuggingPriority(.required, for: .vertical)
        tf.stringValue = text
        context.coordinator.lastSyncedText = text
        context.coordinator.lastFocusTrigger = focusTrigger
        context.coordinator.wasFocused = isFocused
        return tf
    }

    func updateNSView(_ nsView: TSXPaletteCommandTextField, context: Context) {
        context.coordinator.parent = self
        nsView.fieldRole = role
        nsView.autoFocusOnAttach = autoFocusOnAttach
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
        let editor = nsView.currentEditor() as? NSTextView
        let isComposing = editor?.hasMarkedText() ?? false

        if text != context.coordinator.lastSyncedText {
            if isComposing, let editor {
                editor.inputContext?.discardMarkedText()
                if editor.hasMarkedText() {
                    editor.setMarkedText(
                        "",
                        selectedRange: NSRange(location: 0, length: 0),
                        replacementRange: NSRange(location: NSNotFound, length: 0)
                    )
                }
            }
            if nsView.stringValue != text {
                nsView.stringValue = text
                if let editor = nsView.currentEditor() {
                    let end = (text as NSString).length
                    editor.selectedRange = NSRange(location: end, length: 0)
                }
            }
            context.coordinator.lastSyncedText = text
        } else if !isComposing && nsView.stringValue != text {
            nsView.stringValue = text
        }

        let shouldRequestFocus = isFocused && (!context.coordinator.wasFocused || context.coordinator.lastFocusTrigger != focusTrigger)
        context.coordinator.wasFocused = isFocused
        context.coordinator.lastFocusTrigger = focusTrigger
        if shouldRequestFocus {
            DispatchQueue.main.async { [weak nsView] in
                guard let nsView, let window = nsView.window, window.isVisible else { return }
                if let existingEditor = nsView.currentEditor() as? NSTextView, window.firstResponder === existingEditor {
                    return
                }
                window.makeFirstResponder(nsView)
                if let editor = window.fieldEditor(false, for: nsView) as? NSTextView, !editor.hasMarkedText() {
                    let end = (nsView.stringValue as NSString).length
                    editor.selectedRange = NSRange(location: end, length: 0)
                }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TSXPaletteCommandTextField, context: Context) -> CGSize? {
        let intrinsic = nsView.intrinsicContentSize
        let width = proposal.width ?? (intrinsic.width > 0 ? intrinsic.width : 200)
        let height = intrinsic.height > 0 ? intrinsic.height : ceil(fontSize * 1.25)
        return CGSize(width: max(0, width), height: height)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TSXPaletteSearchField
        var lastSyncedText: String
        var lastFocusTrigger: UInt64 = 0
        var wasFocused: Bool = false
        var lastTextDidChangeTimestamp: TimeInterval = -1

        init(parent: TSXPaletteSearchField) {
            self.parent = parent
            self.lastSyncedText = parent.text
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let tf = obj.object as? NSTextField else { return }
            if let editor = tf.currentEditor() as? NSTextView, editor.hasMarkedText() {
                return
            }
            if let ts = NSApp?.currentEvent?.timestamp {
                lastTextDidChangeTimestamp = ts
            }
            let next = tf.stringValue
            lastSyncedText = next
            if parent.text != next {
                parent.text = next
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }

            let activeEvent = NSApp?.currentEvent
            let mods = (activeEvent?.modifierFlags ?? []).intersection([.command, .control, .option, .shift])

            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                // Guard against IMEs that both commit text via insertText and still forward insertNewline: on the same keyDown.
                if let ts = activeEvent?.timestamp, ts == lastTextDidChangeTimestamp {
                    return true
                }
                guard mods.isEmpty, let onSubmit = parent.onSubmit else {
                    return false
                }
                onSubmit()
                return true

            case #selector(NSResponder.moveDown(_:)):
                guard let onMoveSelection = parent.onMoveSelection else { return false }
                onMoveSelection(1, false)
                return true

            case #selector(NSResponder.moveDownAndModifySelection(_:)):
                guard let onMoveSelection = parent.onMoveSelection else { return false }
                onMoveSelection(1, true)
                return true

            case #selector(NSResponder.moveUp(_:)):
                guard let onMoveSelection = parent.onMoveSelection else { return false }
                onMoveSelection(-1, false)
                return true

            case #selector(NSResponder.moveUpAndModifySelection(_:)):
                guard let onMoveSelection = parent.onMoveSelection else { return false }
                onMoveSelection(-1, true)
                return true

            case #selector(NSResponder.cancelOperation(_:)):
                guard let onCancel = parent.onCancel else { return false }
                onCancel()
                return true

            default:
                return false
            }
        }
    }
}
