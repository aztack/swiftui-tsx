import AppKit
import Foundation
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore
import SwiftUITSXPalette
import SwiftUITSXRuntime
import Testing

@Suite("SwiftUITSX & Palette UI Controller Tests")
@MainActor
struct SwiftUITSXUITests {
    private final class CaptureBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var _value: T
        init(_ initial: T) { _value = initial }
        var value: T { lock.withLock { _value } }
        func mutate(_ body: (inout T) -> Void) { lock.withLock { body(&_value) } }
    }

    @Test("ComponentRendererRegistry registers Canvas defaults, Palette kit, and custom components")
    func registryRegistration() {
        let registry = ComponentRendererRegistry()
        #expect(registry.hasRenderer(for: "VStack"))
        #expect(registry.hasRenderer(for: "Card"))
        #expect(registry.hasRenderer(for: "Button"))
        #expect(registry.hasRenderer(for: "WebView"))
        for name in ["ShortcutBadge", "ShortcutRecorder", "StatusBanner", "WaterfallBar", "CodeBlock", "KeyValueList", "Tabs", "SplitView", "StatCard", "SearchField", "SettingRow", "DataTable", "Disclosure", "TagList"] {
            #expect(registry.hasRenderer(for: name))
        }
        #expect(!registry.hasRenderer(for: "List"))

        TSXPaletteKit.registerComponents(in: registry)
        #expect(registry.hasRenderer(for: "List"))
        #expect(registry.hasRenderer(for: "Detail"))
        #expect(registry.hasRenderer(for: "Form"))

        registry.register("CustomGauge") { node, _ in
            AnyView(Text(node.stringProp("label") ?? "gauge"))
        }
        #expect(registry.hasRenderer(for: "CustomGauge"))
    }

    @Test("TSXSessionController handles Pinyin List filtering, multi-select, actions, and custom shortcuts")
    func paletteListFilteringMultiSelectAndActions() {
        let dispatchedEvents = CaptureBox<[UISessionEvent]>([])
        var nativeActions: [String] = []
        var customKeyTriggered = false

        let ops: [UIOp] = [
            .create(UINode(id: 10, type: "Action.CopyToClipboard", props: ["title": .string("Copy Alpha"), "content": .string("alpha-val"), "shortcut": .string("⌘C")])),
            .create(UINode(id: 11, type: "Action", props: ["title": .string("Pin Item"), "shortcut": .string("⌘P"), "__has_onAction": .bool(true)])),
            .create(UINode(id: 12, type: "ActionPanel", children: [10, 11])),
            .create(UINode(id: 2, type: "List.Item", props: ["id": .string("a"), "title": .string("剪贴板历史"), "subtitle": .string("Clipboard")], slots: ["actions": 12])),
            .create(UINode(id: 3, type: "List.Item", props: ["id": .string("b"), "title": .string("快速链接"), "subtitle": .string("Quicklinks")])),
            .create(UINode(id: 4, type: "List.Item", props: ["id": .string("c"), "title": .string("代码片段"), "subtitle": .string("Snippets")])),
            .create(UINode(id: 5, type: "List.Section", props: ["title": .string("Tools"), "subtitle": .string("3")], children: [2, 3, 4])),
            .create(UINode(id: 1, type: "List", props: ["multiSelect": .bool(true), "filtering": .bool(true), "__has_onSelectionChange": .bool(true)], children: [5])),
            .pushRoot(rootId: 1)
        ]

        let cfg = TSXSessionConfiguration(
            customKeyHandler: { event, _ in
                if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "," {
                    customKeyTriggered = true
                    return true
                }
                return false
            }
        )

        let controller = TSXSessionController(
            sessionId: "sess-1",
            title: "Tools",
            initialOps: ops,
            configuration: cfg,
            dispatchToJS: { evt in dispatchedEvents.mutate { $0.append(evt) } },
            performNativeAction: { act in
                if case .copyToClipboard(let txt, _) = act {
                    nativeActions.append("copy:" + txt)
                }
            }
        )

        #expect(controller.selectedItemId == "a")
        #expect(controller.flatVisibleListItems().count == 3)

        // Execute zero-JS CopyToClipboard and JS Action while item "a" (with ActionPanel) is focused
        let actions = controller.resolvedActions()
        #expect(actions.count == 2)
        controller.actionSearchQuery = "pin"
        #expect(controller.filteredActions().count == 1)
        controller.actionSearchQuery = ""
        controller.executeAction(actions[0])
        #expect(nativeActions == ["copy:alpha-val"])

        controller.executeAction(actions[1])
        #expect(dispatchedEvents.value.contains(where: { $0.nodeId == 11 && $0.event == "onAction" }))

        // Multi-select Cmd-click, Shift-click, Select All, and moveSelection
        controller.selectListItem(controller.store.node(3)!, modifiers: .command)
        #expect(controller.orderedSelectedItemIds() == ["a", "b"])
        controller.selectAllVisibleItems()
        #expect(controller.orderedSelectedItemIds() == ["a", "b", "c"])
        controller.moveSelection(1)
        #expect(controller.selectedItemId == "c")

        // Deleting focused item "c" falls back to surviving neighbor "b"
        controller.applyOps([.setChildren(id: 5, children: [2, 3]), .remove(id: 4)])
        #expect(controller.selectedItemId == "b")

        // Pinyin local filtering updates visible items and numeric section subtitle
        controller.searchText = "kslj"
        let filtered = controller.filteredListSections(for: controller.store.node(1)!)
        #expect(filtered.count == 1)
        #expect(filtered[0].items.count == 1)
        #expect(filtered[0].items[0].stringProp("id") == "b")
        #expect(filtered[0].subtitle == "1")

        // Custom Cmd+, key handler
        if let evt = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: ",",
            charactersIgnoringModifiers: ",",
            isARepeat: false,
            keyCode: 43
        ) {
            #expect(controller.handleKeyEvent(evt) == true)
            #expect(customKeyTriggered == true)
        }
    }

    @Test("TSXSessionController validates and submits Form values cleanly")
    func paletteFormValidationAndSubmission() {
        let submitted = CaptureBox<[String: JSONValue]?>(nil)
        let ops: [UIOp] = [
            .create(UINode(id: 2, type: "Form.TextField", props: ["id": .string("name"), "defaultValue": .string("Alice"), "error": .string("Required")])),
            .create(UINode(id: 3, type: "Action.SubmitForm", props: ["title": .string("Save"), "__has_onSubmit": .bool(true)])),
            .create(UINode(id: 4, type: "ActionPanel", children: [3])),
            .create(UINode(id: 1, type: "Form", slots: ["actions": 4], children: [2])),
            .pushRoot(rootId: 1)
        ]

        let controller = TSXSessionController(
            sessionId: "form-1",
            title: "Edit",
            initialOps: ops,
            dispatchToJS: { evt in
                if evt.event == "onSubmit" {
                    let vals = evt.payload["values"]?.objectValue
                    submitted.mutate { $0 = vals }
                }
            }
        )

        // Validation blocks submit when field has error
        controller.submitActiveForm()
        #expect(submitted.value == nil)
        #expect(controller.toastBanner?.style == "failure")

        // Clear error and mutate field value -> submits cleanly
        controller.applyOps([.updateProps(id: 2, props: ["error": .null])])
        controller.setFormValue(fieldId: "name", nodeId: 2, value: .string("Bob"))
        controller.submitActiveForm()
        #expect(submitted.value?["name"]?.stringValue == "Bob")
    }

    @Test("TSXSessionController supports remote search debounce, shortcut matching, and Canvas control state sync")
    func remoteSearchShortcutsAndCanvasSync() async throws {
        let events = CaptureBox<[UISessionEvent]>([])
        let ops: [UIOp] = [
            .create(UINode(id: 1, type: "List", props: ["filtering": .bool(false), "__has_onSearchTextChange": .bool(true)])),
            .pushRoot(rootId: 1)
        ]
        let controller = TSXSessionController(
            sessionId: "remote-1",
            title: "Remote",
            initialOps: ops,
            dispatchToJS: { evt in events.mutate { $0.append(evt) } }
        )
        controller.searchText = "hello"
        try? await Task.sleep(for: .milliseconds(220))
        #expect(events.value.contains(where: { $0.event == "onSearchTextChange" && $0.payload["text"]?.stringValue == "hello" }))

        // Verify shortcut specs (⌘↩, ⌘., ⌘⌫, ⇧↩)
        if let cmdRet = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
            #expect(TSXSessionController.matchesShortcut("⌘↩", event: cmdRet))
            #expect(!TSXSessionController.matchesShortcut("⇧↩", event: cmdRet))
        }
        if let cmdDot = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0, context: nil, characters: ".", charactersIgnoringModifiers: ".", isARepeat: false, keyCode: 47) {
            #expect(TSXSessionController.matchesShortcut("⌘.", event: cmdDot))
        }
        if let cmdDel = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51) {
            #expect(TSXSessionController.matchesShortcut("⌘⌫", event: cmdDel))
        }

        // Canvas root syncs TextField/Toggle/Slider defaults into formValues
        let canvasCtrl = TSXSessionController(
            sessionId: "canvas-1",
            title: "Canvas",
            initialOps: [
                .create(UINode(id: 2, type: "TextField", props: ["defaultValue": .string("init")])),
                .create(UINode(id: 3, type: "Toggle", props: ["defaultValue": .bool(true)])),
                .create(UINode(id: 4, type: "Slider", props: ["value": .double(42.5)])),
                .create(UINode(id: 1, type: "VStack", children: [2, 3, 4])),
                .pushRoot(rootId: 1)
            ],
            dispatchToJS: { _ in }
        )
        #expect(canvasCtrl.formValues["canvas-2"]?.stringValue == "init")
        #expect(canvasCtrl.formValues["canvas-3"]?.boolValue == true)
        #expect(canvasCtrl.formValues["canvas-4"]?.doubleValue == 42.5)
    }
}
