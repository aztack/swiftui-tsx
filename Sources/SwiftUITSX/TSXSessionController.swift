import AppKit
import SwiftUI
import SwiftUITSXCore

/// Marker protocol conformed to by AppKit NSTextField search inputs that route post-IME
/// Return / navigation / Escape commands via NSTextFieldDelegate.control(_:textView:doCommandBy:).
public protocol TSXIMECommandTextField: AnyObject {}

/// Marker protocol conformed to by AppKit NSTextView rich-text editors so Form keyboard shortcuts (e.g. Cmd+K for links)
/// pass through cleanly when no multi-action popover is needed.
public protocol TSXRichTextEditingView: AnyObject {}

// MARK: - Native Action & Host Bridge Contracts

public enum TSXNativeAction: Sendable {
    case copyToClipboard(String, internalWrite: Bool)
    case copyRichTextToClipboard(text: String, html: String, internalWrite: Bool)
    case copyImageToClipboard(String, internalWrite: Bool)
    case pasteToExternal(String)
    case pasteRichTextToExternal(text: String, html: String)
    case pasteImageToExternal(String)
    case openInBrowser(String)
    case showInFinder(String)
    case openInEditor(String)
    case custom(name: String, payload: JSONValue)
}

/// Generic permission-checked WebView JS-to-Swift bridge configuration.
public struct TSXWebViewBridgeConfiguration: Sendable {
    public let globalObjectName: String
    public let messageHandlerName: String
    public let handleMessage: @Sendable (TSXWebViewBridgeRequest) async -> TSXWebViewBridgeResponse

    public init(
        globalObjectName: String = "tsxHost",
        messageHandlerName: String = "swiftui_tsx",
        handleMessage: @escaping @Sendable (TSXWebViewBridgeRequest) async -> TSXWebViewBridgeResponse
    ) {
        self.globalObjectName = globalObjectName
        self.messageHandlerName = messageHandlerName
        self.handleMessage = handleMessage
    }
}

/// Optional token insertion item for Form.TextArea's placeholder/variable menu.
public struct TSXInsertMenuItem: Equatable, Hashable, Sendable {
    public let token: String
    public let label: String

    public init(token: String, label: String) {
        self.token = token
        self.label = label
    }
}

/// Host-customizable behavior knobs for a TSX UI session.
public struct TSXSessionConfiguration: @unchecked Sendable {
    public var showPerfOverlay: Bool
    public var defaultTextAreaInsertMenuItems: [TSXInsertMenuItem]
    public var customKeyHandler: (@MainActor @Sendable (NSEvent, TSXSessionController) -> Bool)?

    public init(
        showPerfOverlay: Bool = false,
        defaultTextAreaInsertMenuItems: [TSXInsertMenuItem] = [],
        customKeyHandler: (@MainActor @Sendable (NSEvent, TSXSessionController) -> Bool)? = nil
    ) {
        self.showPerfOverlay = showPerfOverlay
        self.defaultTextAreaInsertMenuItems = defaultTextAreaInsertMenuItems
        self.customKeyHandler = customKeyHandler
    }
}

/// Resolved Action item for ActionPanel / Command-Palette action bars.
public struct ResolvedTSXAction: Identifiable, Equatable {
    public let id: String
    public let nodeId: Int
    public let nodeType: String
    public let title: String
    public let icon: UIIconDescriptor?
    public let shortcut: String?
    public let destructive: Bool
    public let section: String
    public let props: [String: JSONValue]

    public init(
        id: String,
        nodeId: Int,
        nodeType: String,
        title: String,
        icon: UIIconDescriptor?,
        shortcut: String?,
        destructive: Bool,
        section: String,
        props: [String: JSONValue]
    ) {
        self.id = id
        self.nodeId = nodeId
        self.nodeType = nodeType
        self.title = title
        self.icon = icon
        self.shortcut = shortcut
        self.destructive = destructive
        self.section = section
        self.props = props
    }
}

// MARK: - TSX Session Controller

@MainActor
public final class TSXSessionController: ObservableObject, Identifiable {
    public let sessionId: String
    public nonisolated var id: String { sessionId }
    public let title: String
    public let metadata: [String: String]
    public let embeddedInHost: Bool
    public let store: ReactiveUISessionStore
    public let webViewBridge: TSXWebViewBridgeConfiguration?
    public let configuration: TSXSessionConfiguration

    @Published public var renderTick: UInt64 = 1
    @Published public var searchText: String = "" {
        didSet {
            guard searchText != oldValue else { return }
            handleSearchTextChanged()
        }
    }
    @Published public var dropdownSelection: String = ""
    @Published public var selectedItemId: String?
    @Published public var selectedItemIds: Set<String> = []
    @Published public var showActionsPopover: Bool = false {
        didSet {
            if showActionsPopover {
                actionSearchQuery = ""
                selectedActionIndex = 0
            }
            focusTick &+= 1
        }
    }
    @Published public var actionSearchQuery: String = "" {
        didSet { selectedActionIndex = 0 }
    }
    @Published public var selectedActionIndex: Int = 0
    @Published public var formValues: [String: JSONValue] = [:]
    @Published public var toastBanner: (style: String, title: String, message: String)?
    @Published public var focusTick: UInt64 = 0
    @Published public var perfBadgeText: String?

    private var preparedSearchCache: [Int: TextSearchMatcher.PreparedText] = [:]
    private var preparedSearchRevision: UInt64 = 0
    private var cachedFilteredSections: (revision: UInt64, query: String, sections: [ListSectionViewData])?
    private var selectionAnchorId: String?
    private var formSyncVersions: [String: Int] = [:]
    private var searchDebounce: DispatchWorkItem?
    private var toastDismissWork: DispatchWorkItem?
    private var closed = false

    private let dispatchToJS: @Sendable (UISessionEvent) -> Void
    private let performNativeActionCallback: @MainActor (TSXNativeAction) -> Void
    private let onFinish: @MainActor (JSONValue?) -> Void

    public init(
        sessionId: String,
        title: String,
        metadata: [String: String] = [:],
        embeddedInHost: Bool = false,
        initialOps: [UIOp] = [],
        webViewBridge: TSXWebViewBridgeConfiguration? = nil,
        configuration: TSXSessionConfiguration = TSXSessionConfiguration(),
        initialPerfBadge: String? = nil,
        dispatchToJS: @escaping @Sendable (UISessionEvent) -> Void,
        performNativeAction: @escaping @MainActor (TSXNativeAction) -> Void = TSXSessionController.defaultNativeActionHandler,
        onFinish: @escaping @MainActor (JSONValue?) -> Void = { _ in }
    ) {
        self.sessionId = sessionId
        self.title = title
        self.metadata = metadata
        self.embeddedInHost = embeddedInHost
        self.store = ReactiveUISessionStore()
        self.webViewBridge = webViewBridge
        self.configuration = configuration
        self.perfBadgeText = initialPerfBadge
        self.dispatchToJS = dispatchToJS
        self.performNativeActionCallback = performNativeAction
        self.onFinish = onFinish
        self.store.apply(ops: initialOps)
        syncDefaultsAfterStoreChange()
    }

    public static func defaultNativeActionHandler(_ action: TSXNativeAction) {
        switch action {
        case .copyToClipboard(let text, _):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .copyRichTextToClipboard(let text, let html, _):
            let pb = NSPasteboard.general
            pb.clearContents()
            let item = NSPasteboardItem()
            if let htmlData = TSXRichTextCodec.clipboardHTMLDocument(fromFragment: html).data(using: .utf8) {
                item.setData(htmlData, forType: .html)
            }
            if let rtfData = TSXRichTextCodec.rtfData(fromHTML: html) {
                item.setData(rtfData, forType: .rtf)
            }
            item.setString(text, forType: .string)
            pb.writeObjects([item])
        case .copyImageToClipboard(let path, _):
            let expanded = (path as NSString).expandingTildeInPath
            if let img = NSImage(contentsOfFile: expanded) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([img])
            }
        case .openInBrowser(let urlStr):
            if let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
            }
        case .showInFinder(let path):
            let expanded = (path as NSString).expandingTildeInPath
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: expanded)])
        case .openInEditor(let path):
            let expanded = (path as NSString).expandingTildeInPath
            NSWorkspace.shared.open(URL(fileURLWithPath: expanded))
        case .pasteToExternal, .pasteRichTextToExternal, .pasteImageToExternal, .custom:
            break
        }
    }

    public var activeRootNode: UINode? {
        guard let rid = store.activeRootId else { return nil }
        return store.node(rid)
    }

    public func performNativeAction(_ action: TSXNativeAction) {
        performNativeActionCallback(action)
    }

    public func applyOps(_ ops: [UIOp]) {
        guard !ops.isEmpty else { return }
        let prevRoot = store.activeRootId
        let prevVisibleKeys: [String] = (activeRootNode?.type == "List") ? flatVisibleListItems().map(itemKey) : []
        let prevFocusedIdx = selectedItemId.flatMap { prevVisibleKeys.firstIndex(of: $0) }
        store.apply(ops: ops)
        let rootChanged = store.activeRootId != prevRoot
        if rootChanged {
            showActionsPopover = false
            searchText = ""
            selectedItemId = nil
            selectedItemIds.removeAll()
            selectionAnchorId = nil
            formValues.removeAll()
            formSyncVersions.removeAll()
            focusTick &+= 1
        }
        syncDefaultsAfterStoreChange(
            previousVisibleKeys: rootChanged ? [] : prevVisibleKeys,
            previousFocusedIndex: rootChanged ? nil : prevFocusedIdx
        )
        if configuration.showPerfOverlay {
            let base = (perfBadgeText?.components(separatedBy: " | ").first) ?? "⚡"
            perfBadgeText = "\(base) | Δ \(ops.count) ops"
        }
        renderTick &+= 1
    }

    public func showToast(style: String, title: String, message: String) {
        toastBanner = (style, title, message)
        toastDismissWork?.cancel()
        if style != "animated" {
            let work = DispatchWorkItem { [weak self] in
                self?.toastBanner = nil
            }
            toastDismissWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
        }
    }

    public func closeSession(result: JSONValue? = nil) {
        guard !closed else { return }
        closed = true
        searchDebounce?.cancel()
        toastDismissWork?.cancel()
        dispatchToJS(UISessionEvent(sessionId: sessionId, nodeId: 0, event: "onUnmount"))
        onFinish(result)
    }

    public func popOrClose() {
        if showActionsPopover {
            showActionsPopover = false
            return
        }
        if store.canPop {
            store.apply(ops: [.popRoot])
            dispatchToJS(UISessionEvent(sessionId: sessionId, nodeId: 0, event: "onPop"))
            searchText = ""
            selectedItemId = nil
            selectedItemIds.removeAll()
            selectionAnchorId = nil
            focusTick &+= 1
            syncDefaultsAfterStoreChange()
            renderTick &+= 1
            return
        }
        closeSession(result: .object(["cancelled": .bool(true)]))
    }

    public func sendEvent(nodeId: Int, event: String, payload: [String: JSONValue] = [:]) {
        dispatchToJS(UISessionEvent(sessionId: sessionId, nodeId: nodeId, event: event, payload: payload))
    }

    // MARK: - List Filtering (Native Swift Pinyin by Default)

    public struct ListSectionViewData: Identifiable {
        public let id: String
        public let title: String
        public let subtitle: String?
        public let items: [UINode]

        public init(id: String, title: String, subtitle: String?, items: [UINode]) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.items = items
        }
    }

    public func filteredListSections(for listNode: UINode) -> [ListSectionViewData] {
        let nativeFiltering = listNode.boolProp("filtering", default: !listNode.hasHandler("onSearchTextChange"))
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cached = cachedFilteredSections, cached.revision == store.revision && cached.query == q {
            return cached.sections
        }

        if preparedSearchRevision != store.revision {
            preparedSearchCache.removeAll(keepingCapacity: true)
            preparedSearchRevision = store.revision
        }

        func matchesItem(_ item: UINode) -> Bool {
            guard nativeFiltering && !q.isEmpty else { return true }
            let prepared: TextSearchMatcher.PreparedText
            if let hit = preparedSearchCache[item.id] {
                prepared = hit
            } else {
                var parts: [String] = []
                if let t = item.stringProp("title") { parts.append(t) }
                if let s = item.stringProp("subtitle") { parts.append(s) }
                if case .array(let kw) = item.props["keywords"] {
                    parts.append(contentsOf: kw.compactMap(\.stringValue))
                }
                prepared = TextSearchMatcher.PreparedText(parts.joined(separator: " "))
                preparedSearchCache[item.id] = prepared
            }
            return TextSearchMatcher.score(query: q, in: prepared, allowSubsequence: false) > 0
        }

        var sections: [ListSectionViewData] = []
        var looseItems: [UINode] = []

        for child in store.childNodes(of: listNode.id) {
            if child.type == "List.Section" {
                if !looseItems.isEmpty {
                    sections.append(ListSectionViewData(id: "sec-loose-\(sections.count)", title: "", subtitle: nil, items: looseItems))
                    looseItems.removeAll()
                }
                let secItems = store.childNodes(of: child.id).filter { $0.type == "List.Item" && matchesItem($0) }
                if !secItems.isEmpty {
                    let rawSub = child.stringProp("subtitle")
                    let effectiveSub: String? = {
                        guard nativeFiltering && !q.isEmpty,
                              let rawSub,
                              Int(rawSub) != nil else {
                            return rawSub
                        }
                        return String(secItems.count)
                    }()
                    sections.append(ListSectionViewData(
                        id: "sec-\(child.id)",
                        title: child.stringProp("title") ?? "",
                        subtitle: effectiveSub,
                        items: secItems
                    ))
                }
            } else if child.type == "List.Item" {
                if matchesItem(child) {
                    looseItems.append(child)
                }
            }
        }
        if !looseItems.isEmpty {
            sections.append(ListSectionViewData(id: "sec-loose-end", title: "", subtitle: nil, items: looseItems))
        }
        cachedFilteredSections = (store.revision, q, sections)
        return sections
    }

    public func flatVisibleListItems() -> [UINode] {
        guard let root = activeRootNode, root.type == "List" else { return [] }
        return filteredListSections(for: root).flatMap(\.items)
    }

    public func selectedListItemNode() -> UINode? {
        let items = flatVisibleListItems()
        guard !items.isEmpty else { return nil }
        if let sel = selectedItemId, let hit = items.first(where: { itemKey($0) == sel }) {
            return hit
        }
        return items.first
    }

    public func itemKey(_ node: UINode) -> String {
        node.stringProp("id") ?? String(node.id)
    }

    public var isMultiSelectEnabled: Bool {
        activeRootNode?.boolProp("multiSelect", default: false) ?? false
    }

    public func orderedSelectedItemIds() -> [String] {
        let visible = flatVisibleListItems().map(itemKey)
        let ordered = visible.filter { selectedItemIds.contains($0) }
        if !ordered.isEmpty { return ordered }
        if let sel = selectedItemId { return [sel] }
        return visible.first.map { [$0] } ?? []
    }

    private func emitSelectionChangeIfNeeded() {
        guard let root = activeRootNode, root.type == "List", root.hasHandler("onSelectionChange") else { return }
        let ordered = orderedSelectedItemIds()
        let activeId = selectedItemId ?? ordered.first ?? ""
        sendEvent(nodeId: root.id, event: "onSelectionChange", payload: [
            "id": .string(activeId),
            "selectedIds": .array(ordered.map { .string($0) })
        ])
    }

    public func selectListItem(_ node: UINode, modifiers: NSEvent.ModifierFlags = []) {
        let key = itemKey(node)
        let multi = isMultiSelectEnabled

        if multi && modifiers.contains(.command) {
            var next = selectedItemIds
            if next.isEmpty, let cur = selectedItemId { next.insert(cur) }
            if next.contains(key) {
                if next.count > 1 {
                    next.remove(key)
                }
            } else {
                next.insert(key)
            }
            selectedItemIds = next
            selectedItemId = next.contains(key) ? key : (orderedSelectedItemIds().first ?? key)
            selectionAnchorId = selectedItemId
            emitSelectionChangeIfNeeded()
            return
        }

        if multi && modifiers.contains(.shift) {
            let items = flatVisibleListItems()
            let keys = items.map(itemKey)
            let anchor = selectionAnchorId ?? selectedItemId ?? key
            if let aIdx = keys.firstIndex(of: anchor), let bIdx = keys.firstIndex(of: key) {
                let lo = min(aIdx, bIdx)
                let hi = max(aIdx, bIdx)
                selectedItemIds = Set(keys[lo...hi])
                selectedItemId = key
                emitSelectionChangeIfNeeded()
                return
            }
        }

        let changed = (selectedItemId != key) || (selectedItemIds != [key])
        guard changed else { return }
        selectedItemId = key
        selectedItemIds = [key]
        selectionAnchorId = key
        emitSelectionChangeIfNeeded()
    }

    public func selectAllVisibleItems() {
        guard isMultiSelectEnabled else { return }
        let keys = flatVisibleListItems().map(itemKey)
        guard !keys.isEmpty else { return }
        selectedItemIds = Set(keys)
        if selectedItemId == nil || !selectedItemIds.contains(selectedItemId ?? "") {
            selectedItemId = keys.first
        }
        selectionAnchorId = keys.first
        emitSelectionChangeIfNeeded()
    }

    public func moveSelection(_ delta: Int, extendSelection: Bool = false) {
        if showActionsPopover {
            let acts = filteredActions()
            guard !acts.isEmpty else { return }
            selectedActionIndex = (selectedActionIndex + delta + acts.count) % acts.count
            return
        }
        let items = flatVisibleListItems()
        guard !items.isEmpty else { return }
        let curIdx = items.firstIndex(where: { itemKey($0) == selectedItemId }) ?? 0
        if extendSelection && isMultiSelectEnabled {
            let nextIdx = max(0, min(items.count - 1, curIdx + delta))
            selectListItem(items[nextIdx], modifiers: .shift)
        } else {
            let nextIdx = (curIdx + delta + items.count) % items.count
            selectListItem(items[nextIdx])
        }
    }

    // MARK: - Actions Resolution & Standard Action Execution

    public func resolvedActions() -> [ResolvedTSXAction] {
        guard let root = activeRootNode else { return [] }
        let panelNode: UINode?
        if root.type == "List", let item = selectedListItemNode(),
           let itemPanel = store.slotNode("actions", of: item.id) {
            panelNode = itemPanel
        } else {
            panelNode = store.slotNode("actions", of: root.id)
        }
        guard let panelNode else { return [] }

        var out: [ResolvedTSXAction] = []
        func collect(_ parent: UINode, section: String) {
            for child in store.childNodes(of: parent.id) {
                if child.type == "ActionPanel.Section" || child.type == "ActionPanel.Submenu" {
                    let secTitle = child.stringProp("title") ?? "section-\(child.id)"
                    collect(child, section: secTitle)
                } else if child.type == "Action" || child.type.hasPrefix("Action.") {
                    let defaultTitle: String = {
                        switch child.type {
                        case "Action.CopyToClipboard": return "Copy to Clipboard"
                        case "Action.Paste": return "Paste to Active App"
                        case "Action.OpenInBrowser": return "Open in Browser"
                        case "Action.ShowInFinder": return "Show in Finder"
                        case "Action.OpenInEditor": return "Open in Preferred Editor"
                        case "Action.Push": return "Open"
                        case "Action.SubmitForm": return "Submit Form"
                        default: return "Run"
                        }
                    }()
                    let defaultIcon: UIIconDescriptor? = {
                        switch child.type {
                        case "Action.CopyToClipboard": return .sfSymbol(name: "doc.on.doc", tintHex: nil)
                        case "Action.Paste": return .sfSymbol(name: "doc.on.clipboard", tintHex: nil)
                        case "Action.OpenInBrowser": return .sfSymbol(name: "globe", tintHex: nil)
                        case "Action.ShowInFinder": return .sfSymbol(name: "folder", tintHex: nil)
                        case "Action.OpenInEditor": return .sfSymbol(name: "curlybraces", tintHex: nil)
                        case "Action.Push": return .sfSymbol(name: "arrow.right.circle", tintHex: nil)
                        case "Action.SubmitForm": return .sfSymbol(name: "checkmark.circle", tintHex: nil)
                        default: return .sfSymbol(name: "bolt", tintHex: nil)
                        }
                    }()
                    let defaultShortcut: String? = {
                        if let raw = child.stringProp("shortcut"), !raw.isEmpty { return raw }
                        switch child.type {
                        case "Action.ShowInFinder": return "⌘↩"
                        case "Action.SubmitForm": return "⌘↩"
                        case "Action.OpenInEditor": return "⌘E"
                        default: return nil
                        }
                    }()
                    let style = (child.stringProp("style") ?? "").lowercased()
                    out.append(ResolvedTSXAction(
                        id: "act-\(child.id)",
                        nodeId: child.id,
                        nodeType: child.type,
                        title: child.stringProp("title") ?? defaultTitle,
                        icon: UIIconDescriptor.decode(from: child.props["icon"]) ?? defaultIcon,
                        shortcut: defaultShortcut,
                        destructive: style == "destructive",
                        section: section,
                        props: child.props
                    ))
                }
            }
        }
        collect(panelNode, section: "Actions")
        return out
    }

    public func filteredActions() -> [ResolvedTSXAction] {
        let all = resolvedActions()
        let q = actionSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter {
            TextSearchMatcher.matches(query: q, inAny: [$0.title, $0.section, $0.shortcut ?? ""], allowSubsequence: true)
        }
    }

    public func executePrimaryOrSelectedAction() {
        if showActionsPopover {
            let acts = filteredActions()
            guard !acts.isEmpty else { return }
            let idx = max(0, min(acts.count - 1, selectedActionIndex))
            executeAction(acts[idx])
            return
        }
        if let first = resolvedActions().first {
            executeAction(first)
        }
    }

    public func executeAction(_ action: ResolvedTSXAction) {
        showActionsPopover = false
        let selIdsVal: JSONValue = .array(orderedSelectedItemIds().map { .string($0) })
        switch action.nodeType {
        case "Action.CopyToClipboard":
            let internalWrite = action.props["internal"]?.boolValue ?? false
            if let imgPath = action.props["imagePath"]?.stringValue, !imgPath.isEmpty {
                performNativeAction(.copyImageToClipboard(imgPath, internalWrite: internalWrite))
                if action.props["__has_onCopy"]?.boolValue == true {
                    sendEvent(nodeId: action.nodeId, event: "onCopy", payload: ["imagePath": .string(imgPath), "selectedIds": selIdsVal])
                }
            } else {
                let content = action.props["content"]?.stringValue ?? ""
                let html = action.props["html"]?.stringValue ?? ""
                if !html.isEmpty {
                    performNativeAction(.copyRichTextToClipboard(text: content, html: html, internalWrite: internalWrite))
                } else {
                    performNativeAction(.copyToClipboard(content, internalWrite: internalWrite))
                }
                if action.props["__has_onCopy"]?.boolValue == true {
                    var payload: [String: JSONValue] = ["content": .string(content), "selectedIds": selIdsVal]
                    if !html.isEmpty {
                        payload["html"] = .string(html)
                    }
                    sendEvent(nodeId: action.nodeId, event: "onCopy", payload: payload)
                }
            }
            if action.props["closeOnAction"]?.boolValue == true {
                closeSession(result: .object(["ok": .bool(true), "action": .string("copy")]))
            }

        case "Action.Paste":
            if let imgPath = action.props["imagePath"]?.stringValue, !imgPath.isEmpty {
                if action.props["__has_onPaste"]?.boolValue == true {
                    sendEvent(nodeId: action.nodeId, event: "onPaste", payload: ["imagePath": .string(imgPath), "selectedIds": selIdsVal])
                }
                closeSession(result: .object(["ok": .bool(true), "action": .string("paste")]))
                performNativeAction(.pasteImageToExternal(imgPath))
            } else {
                let content = action.props["content"]?.stringValue ?? ""
                let html = action.props["html"]?.stringValue ?? ""
                if action.props["__has_onPaste"]?.boolValue == true {
                    var payload: [String: JSONValue] = ["content": .string(content), "selectedIds": selIdsVal]
                    if !html.isEmpty {
                        payload["html"] = .string(html)
                    }
                    sendEvent(nodeId: action.nodeId, event: "onPaste", payload: payload)
                }
                closeSession(result: .object(["ok": .bool(true), "action": .string("paste")]))
                if !html.isEmpty {
                    performNativeAction(.pasteRichTextToExternal(text: content, html: html))
                } else {
                    performNativeAction(.pasteToExternal(content))
                }
            }

        case "Action.OpenInBrowser":
            if let url = action.props["url"]?.stringValue, !url.isEmpty {
                performNativeAction(.openInBrowser(url))
                if action.props["closeOnAction"]?.boolValue != false {
                    closeSession(result: .object(["ok": .bool(true), "action": .string("openURL")]))
                }
            }

        case "Action.ShowInFinder":
            if let path = action.props["path"]?.stringValue, !path.isEmpty {
                closeSession(result: .object(["ok": .bool(true), "action": .string("showInFinder")]))
                performNativeAction(.showInFinder(path))
            }

        case "Action.OpenInEditor":
            if let path = action.props["path"]?.stringValue, !path.isEmpty {
                closeSession(result: .object(["ok": .bool(true), "action": .string("openInEditor")]))
                performNativeAction(.openInEditor(path))
            }

        case "Action.Push":
            sendEvent(nodeId: action.nodeId, event: "onPush")

        case "Action.SubmitForm":
            submitActiveForm(actionNodeId: action.nodeId)

        default:
            sendEvent(nodeId: action.nodeId, event: "onAction", payload: ["selectedIds": selIdsVal])
        }
    }

    public func submitActiveForm(actionNodeId: Int? = nil) {
        guard let root = activeRootNode, root.type == "Form" else { return }
        for field in store.childNodes(of: root.id) {
            if let err = field.stringProp("error"), !err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                showToast(style: "failure", title: "Validation Failed", message: err)
                return
            }
        }
        let targetId = actionNodeId ?? resolvedActions().first(where: { $0.nodeType == "Action.SubmitForm" })?.nodeId ?? root.id
        sendEvent(nodeId: targetId, event: "onSubmit", payload: ["values": .object(formValues)])
    }

    public func setFormValue(fieldId: String, nodeId: Int, value: JSONValue) {
        formValues[fieldId] = value
        if let node = store.node(nodeId), node.hasHandler("onChange") {
            sendEvent(nodeId: nodeId, event: "onChange", payload: ["value": value])
        }
    }

    public static func hasMarkedText(in window: NSWindow?) -> Bool {
        guard let window else { return false }
        if let textInput = window.firstResponder as? NSTextInputClient, textInput.hasMarkedText() {
            return true
        }
        if let textField = window.firstResponder as? NSTextField,
           let editor = textField.currentEditor() as? NSTextInputClient,
           editor.hasMarkedText() {
            return true
        }
        return false
    }

    public static func hasActiveIMECommandTextField(in window: NSWindow?) -> Bool {
        guard let window else { return false }
        if window.firstResponder is TSXIMECommandTextField {
            return true
        }
        if let tv = window.firstResponder as? NSTextView,
           let delegate = tv.delegate as AnyObject?,
           delegate is TSXIMECommandTextField {
            return true
        }
        return false
    }

    public static func discardActiveIMEComposition(in window: NSWindow?) {
        guard let tv = window?.firstResponder as? NSTextView else { return }
        tv.inputContext?.discardMarkedText()
        if tv.hasMarkedText() {
            tv.setMarkedText(
                "",
                selectedRange: NSRange(location: 0, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0)
            )
        }
    }

    public func handleKeyEvent(_ event: NSEvent) -> Bool {
        if let custom = configuration.customKeyHandler, custom(event, self) {
            return true
        }

        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let hasMarkedText = Self.hasMarkedText(in: event.window)
        let inIMECommandField = Self.hasActiveIMECommandTextField(in: event.window)

        // Cmd+K -> Toggle Actions Popover (yields to rich-text link shortcut when Form has <= 1 action)
        if mods == .command && event.keyCode == 40 {
            let actions = resolvedActions()
            let inRichTextEditor = (event.window?.firstResponder is TSXRichTextEditingView)
                && (activeRootNode?.type == "Form")
                && !showActionsPopover
            if inRichTextEditor && actions.count <= 1 {
                return false
            }
            if !actions.isEmpty {
                Self.discardActiveIMEComposition(in: event.window)
                showActionsPopover.toggle()
                return true
            }
        }

        // Never steal non-Command keystrokes while an IME composition is active (e.g., Return committing pinyin/English).
        if hasMarkedText && !mods.contains(.command) {
            return false
        }

        // Ctrl+N / Ctrl+P -> List & Actions navigation
        if !inIMECommandField && mods == .control {
            if event.keyCode == 45 { // Ctrl+N
                moveSelection(1)
                return true
            }
            if event.keyCode == 35 { // Ctrl+P
                moveSelection(-1)
                return true
            }
        }

        // Cmd+Return -> Submit Form or Show in Finder
        if mods == .command && (event.keyCode == 36 || event.keyCode == 76) {
            if let root = activeRootNode, root.type == "Form" {
                submitActiveForm()
                return true
            }
            if let matched = resolvedActions().first(where: { Self.matchesShortcut($0.shortcut, event: event) }) {
                executeAction(matched)
                return true
            }
            if let finderAct = resolvedActions().first(where: { $0.nodeType == "Action.ShowInFinder" }) {
                executeAction(finderAct)
                return true
            }
        }

        let inForm = (activeRootNode?.type == "Form") && !showActionsPopover
        let inWebView = (activeRootNode?.type == "WebView") && !showActionsPopover

        // Cmd+A -> Select All visible items when multiSelect is enabled and search field is empty
        if !inForm && !inWebView && !showActionsPopover && isMultiSelectEnabled
            && mods == .command && event.keyCode == 0 && searchText.isEmpty {
            selectAllVisibleItems()
            return true
        }

        // Generic declared <Action shortcut="..." /> matching
        if !inForm && !inWebView && !mods.isEmpty {
            let editingText = !showActionsPopover && !searchText.isEmpty
            let isPlainCopyOrDelete = mods == .command && (event.keyCode == 8 || event.keyCode == 51)
            if !(editingText && isPlainCopyOrDelete),
               let matched = resolvedActions().first(where: { Self.matchesShortcut($0.shortcut, event: event) }) {
                executeAction(matched)
                return true
            }
        }

        // Fallback Cmd+E -> Open in Preferred Editor
        if !inForm && !inWebView && mods == .command && event.keyCode == 14 {
            if let edAct = resolvedActions().first(where: { $0.nodeType == "Action.OpenInEditor" }) {
                executeAction(edAct)
                return true
            }
        }

        // When an AppKit TSXIMECommandTextField owns focus, let AppKit's NSTextInputContext / IME
        // handle Return, Up/Down, Ctrl+N/P, and Escape first; unhandled commands arrive via doCommandBy:.
        if !inForm && !inWebView && !inIMECommandField {
            switch event.keyCode {
            case 125: // Down
                moveSelection(1, extendSelection: mods == .shift)
                return true
            case 126: // Up
                moveSelection(-1, extendSelection: mods == .shift)
                return true
            case 36, 76: // Return
                if mods.isEmpty {
                    executePrimaryOrSelectedAction()
                    return true
                }
            default:
                break
            }
        }

        if !inIMECommandField && event.keyCode == 53 { // Escape
            popOrClose()
            return true
        }
        return false
    }

    public static func matchesShortcut(_ rawSpec: String?, event: NSEvent) -> Bool {
        guard let rawSpec, !rawSpec.isEmpty else { return false }
        var reqMods: NSEvent.ModifierFlags = []
        var keyPart = ""
        for ch in rawSpec {
            switch ch {
            case "⌘": reqMods.insert(.command)
            case "⇧": reqMods.insert(.shift)
            case "⌥": reqMods.insert(.option)
            case "⌃": reqMods.insert(.control)
            case " ": continue
            default: keyPart.append(ch)
            }
        }
        guard !reqMods.isEmpty, !keyPart.isEmpty else { return false }
        let eventMods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard eventMods == reqMods else { return false }

        switch keyPart {
        case "↩", "↵":
            return event.keyCode == 36 || event.keyCode == 76
        case "⌫", "⌦":
            return event.keyCode == 51 || event.keyCode == 117
        case ".":
            return event.keyCode == 47 || event.charactersIgnoringModifiers == "."
        default:
            return (event.charactersIgnoringModifiers ?? "").uppercased() == keyPart.uppercased()
        }
    }

    private func handleSearchTextChanged() {
        showActionsPopover = false
        guard let root = activeRootNode, root.type == "List" else { return }
        let nativeFiltering = root.boolProp("filtering", default: !root.hasHandler("onSearchTextChange"))
        if !nativeFiltering && root.hasHandler("onSearchTextChange") {
            let text = searchText
            let nodeId = root.id
            searchDebounce?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.sendEvent(nodeId: nodeId, event: "onSearchTextChange", payload: ["text": .string(text)])
            }
            searchDebounce = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
        } else {
            let items = flatVisibleListItems()
            let prevSel = selectedItemId
            if let first = items.first {
                let k = itemKey(first)
                selectedItemId = k
                selectedItemIds = [k]
                selectionAnchorId = k
            } else {
                selectedItemId = nil
                selectedItemIds.removeAll()
                selectionAnchorId = nil
            }
            if selectedItemId != prevSel {
                emitSelectionChangeIfNeeded()
            }
        }
    }

    private static func nextSurvivingKey(
        previousVisibleKeys: [String],
        previousFocusedIndex: Int?,
        visibleKeys: Set<String>
    ) -> String? {
        guard let idx = previousFocusedIndex,
              idx >= 0, idx < previousVisibleKeys.count else {
            return nil
        }
        if idx + 1 < previousVisibleKeys.count {
            for candidate in previousVisibleKeys[(idx + 1)...] where visibleKeys.contains(candidate) {
                return candidate
            }
        }
        if idx > 0 {
            for candidate in previousVisibleKeys[..<idx].reversed() where visibleKeys.contains(candidate) {
                return candidate
            }
        }
        return nil
    }

    private func syncDefaultsAfterStoreChange(
        previousVisibleKeys: [String] = [],
        previousFocusedIndex: Int? = nil
    ) {
        guard let root = activeRootNode else { return }
        if root.type == "List" {
            let items = flatVisibleListItems()
            let prevSel = selectedItemId
            let visibleKeys = Set(items.map(itemKey))
            selectedItemIds = selectedItemIds.intersection(visibleKeys)
            if let sel = selectedItemId, visibleKeys.contains(sel) {
                if selectedItemIds.isEmpty {
                    selectedItemIds = [sel]
                }
            } else if let first = items.first {
                let k = Self.nextSurvivingKey(
                    previousVisibleKeys: previousVisibleKeys,
                    previousFocusedIndex: previousFocusedIndex,
                    visibleKeys: visibleKeys
                ) ?? itemKey(first)
                selectedItemId = k
                selectedItemIds = [k]
                selectionAnchorId = k
            } else {
                selectedItemId = nil
                selectedItemIds.removeAll()
                selectionAnchorId = nil
            }
            if prevSel != nil && selectedItemId != prevSel {
                emitSelectionChangeIfNeeded()
            }
            if let accessory = store.slotNode("searchBarAccessory", of: root.id) {
                if let controlled = accessory.stringProp("value"), !controlled.isEmpty {
                    if dropdownSelection != controlled {
                        dropdownSelection = controlled
                    }
                } else if dropdownSelection.isEmpty {
                    dropdownSelection = accessory.stringProp("defaultValue")
                        ?? store.childNodes(of: accessory.id).first?.stringProp("value")
                        ?? ""
                }
            }
        } else if root.type == "Form" {
            for field in store.childNodes(of: root.id) {
                guard let fid = field.stringProp("id"), !fid.isEmpty else { continue }
                let syncVer = field.props["syncVersion"]?.intValue
                let versionBumped = (syncVer != nil && formSyncVersions[fid] != syncVer)
                if let syncVer {
                    formSyncVersions[fid] = syncVer
                }
                if let explicit = field.props["value"] {
                    formValues[fid] = explicit
                } else if versionBumped || formValues[fid] == nil, let def = field.props["defaultValue"] {
                    formValues[fid] = def
                }
                if let iconFid = field.stringProp("iconFieldId"), !iconFid.isEmpty {
                    let iconVer = field.props["iconSyncVersion"]?.intValue ?? syncVer
                    let iconBumped = (iconVer != nil && formSyncVersions[iconFid] != iconVer)
                    if let iconVer { formSyncVersions[iconFid] = iconVer }
                    if let explicitIcon = field.props["iconValue"] {
                        formValues[iconFid] = explicitIcon
                    } else if iconBumped || formValues[iconFid] == nil, let defIcon = field.props["defaultIconValue"] {
                        formValues[iconFid] = defIcon
                    }
                }
                if let htmlFid = field.stringProp("htmlFieldId"), !htmlFid.isEmpty {
                    let htmlVer = field.props["htmlSyncVersion"]?.intValue ?? syncVer
                    let htmlBumped = (htmlVer != nil && formSyncVersions[htmlFid] != htmlVer)
                    if let htmlVer { formSyncVersions[htmlFid] = htmlVer }
                    if let explicitHtml = field.props["htmlValue"] {
                        formValues[htmlFid] = explicitHtml
                    } else if htmlBumped || formValues[htmlFid] == nil, let defHtml = field.props["defaultHtml"] {
                        formValues[htmlFid] = defHtml
                    }
                }
            }
        } else {
            // Sync Canvas interactive controls (TextField, TextArea, Toggle, Picker, Slider)
            for node in store.allNodes {
                switch node.type {
                case "TextField", "TextArea", "Toggle", "Picker", "Slider", "SearchField", "Tabs", "ShortcutRecorder":
                    let key = "canvas-\(node.id)"
                    if let explicit = node.props["value"] {
                        formValues[key] = explicit
                    } else if formValues[key] == nil, let def = node.props["defaultValue"] {
                        formValues[key] = def
                    }
                default:
                    break
                }
            }
        }
    }
}
