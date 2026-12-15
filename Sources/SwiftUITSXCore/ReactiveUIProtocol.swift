import Foundation

/// Versioned, framework-agnostic wire protocol for Reactive TSX UI sessions.
/// Uses flat node IDs, named slots, and incremental delta patch operations instead of full-tree JSON snapshots.
public enum ReactiveUIProtocol {
    public static let version: Int = 1
}

/// Typed zero-base64 icon/media descriptor resolved natively by Swift (off-thread ImageIO thumbnails for imagePath).
public enum UIIconDescriptor: Codable, Equatable, Hashable, Sendable {
    case sfSymbol(name: String, tintHex: String?)
    case appIcon(bundleId: String)
    case fileIcon(path: String)
    case imagePath(path: String)
    case colorSwatch(hex: String)

    public static func decode(from value: JSONValue?) -> UIIconDescriptor? {
        guard let value else { return nil }
        switch value {
        case .string(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.hasPrefix("#") {
                return .colorSwatch(hex: trimmed)
            }
            if trimmed.hasPrefix("/") || trimmed.hasPrefix("~/") {
                let expanded = (trimmed as NSString).expandingTildeInPath
                let ext = (expanded as NSString).pathExtension.lowercased()
                if ["png", "jpg", "jpeg", "webp", "gif", "heic", "tiff"].contains(ext) {
                    return .imagePath(path: expanded)
                }
                return .fileIcon(path: expanded)
            }
            return .sfSymbol(name: trimmed, tintHex: nil)

        case .object(let obj):
            if let sym = obj["sfSymbol"]?.stringValue ?? obj["symbol"]?.stringValue, !sym.isEmpty {
                return .sfSymbol(name: sym, tintHex: obj["tint"]?.stringValue ?? obj["tintColor"]?.stringValue)
            }
            if let bid = obj["appIcon"]?.stringValue, !bid.isEmpty {
                return .appIcon(bundleId: bid)
            }
            if let fp = obj["fileIcon"]?.stringValue, !fp.isEmpty {
                return .fileIcon(path: (fp as NSString).expandingTildeInPath)
            }
            if let ip = obj["imagePath"]?.stringValue ?? obj["source"]?.stringValue, !ip.isEmpty {
                return .imagePath(path: (ip as NSString).expandingTildeInPath)
            }
            if let hex = obj["color"]?.stringValue ?? obj["colorSwatch"]?.stringValue, !hex.isEmpty {
                return .colorSwatch(hex: hex)
            }
            return nil

        default:
            return nil
        }
    }
}

/// Right-hand badge/tag accessory displayed on List.Item rows and Metadata rows.
public struct UIAccessory: Codable, Equatable, Hashable, Sendable {
    public var text: String?
    public var tag: String?
    public var tagColor: String?
    public var icon: UIIconDescriptor?
    public var tooltip: String?

    public init(
        text: String? = nil,
        tag: String? = nil,
        tagColor: String? = nil,
        icon: UIIconDescriptor? = nil,
        tooltip: String? = nil
    ) {
        self.text = text
        self.tag = tag
        self.tagColor = tagColor
        self.icon = icon
        self.tooltip = tooltip
    }

    public static func decodeList(from value: JSONValue?) -> [UIAccessory] {
        guard case .array(let arr) = value else { return [] }
        return arr.compactMap { elem -> UIAccessory? in
            switch elem {
            case .string(let s):
                return UIAccessory(text: s)
            case .object(let obj):
                var tagVal: String?
                var tagColor: String?
                if case .object(let tagObj) = obj["tag"] {
                    tagVal = tagObj["value"]?.stringValue ?? tagObj["text"]?.stringValue
                    tagColor = tagObj["color"]?.stringValue
                } else if let s = obj["tag"]?.stringValue {
                    tagVal = s
                }
                let txt = obj["text"]?.stringValue ?? (obj["text"]?.objectValue?["value"]?.stringValue)
                let icon = UIIconDescriptor.decode(from: obj["icon"])
                let tooltip = obj["tooltip"]?.stringValue
                return UIAccessory(text: txt, tag: tagVal, tagColor: tagColor, icon: icon, tooltip: tooltip)
            default:
                return nil
            }
        }
    }
}

/// Generic request/response envelope for <WebView> JS-to-Swift host bridges.
public struct TSXWebViewBridgeRequest: Codable, Equatable, Sendable {
    public var callId: String
    public var kind: String
    public var target: String?
    public var params: [String: JSONValue]?
    public var result: JSONValue?

    public init(
        callId: String,
        kind: String,
        target: String? = nil,
        params: [String: JSONValue]? = nil,
        result: JSONValue? = nil
    ) {
        self.callId = callId
        self.kind = kind
        self.target = target
        self.params = params
        self.result = result
    }
}

public struct TSXWebViewBridgeResponse: Codable, Equatable, Sendable {
    public var callId: String
    public var ok: Bool
    public var result: JSONValue?
    public var error: String?

    public init(callId: String, ok: Bool, result: JSONValue? = nil, error: String? = nil) {
        self.callId = callId
        self.ok = ok
        self.result = result
        self.error = error
    }
}

/// Flat node in the Reactive UI tree with named slots (actions, detail, searchBarAccessory, emptyView, metadata, target, header, footer, accessory).
public struct UINode: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public var type: String
    public var props: [String: JSONValue]
    public var slots: [String: Int]
    public var children: [Int]

    public init(
        id: Int,
        type: String,
        props: [String: JSONValue] = [:],
        slots: [String: Int] = [:],
        children: [Int] = []
    ) {
        self.id = id
        self.type = type
        self.props = props
        self.slots = slots
        self.children = children
    }

    public func stringProp(_ key: String) -> String? {
        props[key]?.stringValue
    }

    public func boolProp(_ key: String, default fallback: Bool = false) -> Bool {
        props[key]?.boolValue ?? fallback
    }

    public func intProp(_ key: String) -> Int? {
        props[key]?.intValue
    }

    public func doubleProp(_ key: String) -> Double? {
        props[key]?.doubleValue
    }

    public func hasHandler(_ propName: String) -> Bool {
        props["__has_\(propName)"]?.boolValue ?? false
    }
}

/// Incremental delta patch operation streamed from JS reconciler to Swift host.
public enum UIOp: Equatable, Sendable {
    case create(UINode)
    case updateProps(id: Int, props: [String: JSONValue])
    case setSlot(id: Int, slot: String, targetId: Int?)
    case setChildren(id: Int, children: [Int])
    case remove(id: Int)
    case setRoot(rootId: Int?)
    case pushRoot(rootId: Int)
    case popRoot
    case popToRoot

    public static func decode(from value: JSONValue) -> UIOp? {
        guard case .object(let obj) = value, let op = obj["op"]?.stringValue else { return nil }
        switch op {
        case "create":
            guard let id = obj["id"]?.intValue, let type = obj["type"]?.stringValue else { return nil }
            let props = obj["props"]?.objectValue ?? [:]
            var slots: [String: Int] = [:]
            if let rawSlots = obj["slots"]?.objectValue {
                for (k, v) in rawSlots {
                    if let sid = v.intValue { slots[k] = sid }
                }
            }
            let children: [Int] = {
                guard case .array(let arr) = obj["children"] else { return [] }
                return arr.compactMap(\.intValue)
            }()
            return .create(UINode(id: id, type: type, props: props, slots: slots, children: children))

        case "updateProps":
            guard let id = obj["id"]?.intValue else { return nil }
            return .updateProps(id: id, props: obj["props"]?.objectValue ?? [:])

        case "setSlot":
            guard let id = obj["id"]?.intValue, let slot = obj["slot"]?.stringValue else { return nil }
            return .setSlot(id: id, slot: slot, targetId: obj["targetId"]?.intValue)

        case "setChildren":
            guard let id = obj["id"]?.intValue else { return nil }
            let children: [Int] = {
                guard case .array(let arr) = obj["children"] else { return [] }
                return arr.compactMap(\.intValue)
            }()
            return .setChildren(id: id, children: children)

        case "remove":
            guard let id = obj["id"]?.intValue else { return nil }
            return .remove(id: id)

        case "setRoot":
            return .setRoot(rootId: obj["rootId"]?.intValue)

        case "pushRoot":
            guard let rootId = obj["rootId"]?.intValue else { return nil }
            return .pushRoot(rootId: rootId)

        case "popRoot":
            return .popRoot

        case "popToRoot":
            return .popToRoot

        default:
            return nil
        }
    }

    public static func decodeList(from value: JSONValue?) -> [UIOp] {
        guard case .array(let arr) = value else { return [] }
        return arr.compactMap { decode(from: $0) }
    }
}

/// Host-to-JS event dispatched back to the active TSX runtime context.
public struct UISessionEvent: Codable, Equatable, Sendable {
    public let type: String
    public let sessionId: String
    public let nodeId: Int
    public let event: String
    public let payload: [String: JSONValue]

    public init(sessionId: String, nodeId: Int, event: String, payload: [String: JSONValue] = [:]) {
        self.type = "uiEvent"
        self.sessionId = sessionId
        self.nodeId = nodeId
        self.event = event
        self.payload = payload
    }
}

/// Pure-Swift flat node store applying incremental delta UIOps cleanly and tracking navigation stack + revision.
public final class ReactiveUISessionStore: @unchecked Sendable {
    private let lock = NSLock()
    private var _nodes: [Int: UINode] = [:]
    private var _navStack: [Int] = []
    private var _revision: UInt64 = 1

    public init() {}

    public var revision: UInt64 {
        lock.withLock { _revision }
    }

    public var navStack: [Int] {
        lock.withLock { _navStack }
    }

    public var activeRootId: Int? {
        lock.withLock { _navStack.last }
    }

    public var canPop: Bool {
        lock.withLock { _navStack.count > 1 }
    }

    public var nodeCount: Int {
        lock.withLock { _nodes.count }
    }

    public var allNodes: [UINode] {
        lock.withLock { Array(_nodes.values).sorted(by: { $0.id < $1.id }) }
    }

    public func node(_ id: Int) -> UINode? {
        lock.withLock { _nodes[id] }
    }

    public func slotNode(_ slot: String, of nodeId: Int) -> UINode? {
        lock.withLock {
            guard let parent = _nodes[nodeId], let targetId = parent.slots[slot] else { return nil }
            return _nodes[targetId]
        }
    }

    public func childNodes(of nodeId: Int) -> [UINode] {
        lock.withLock {
            guard let parent = _nodes[nodeId] else { return [] }
            return parent.children.compactMap { _nodes[$0] }
        }
    }

    /// Concatenates any direct Text child nodes or explicit value prop for convenient text resolution.
    public func resolvedText(for nodeId: Int) -> String {
        lock.withLock {
            guard let node = _nodes[nodeId] else { return "" }
            if let v = node.stringProp("value") {
                return v
            }
            if node.children.isEmpty {
                return ""
            }
            var parts: [String] = []
            for cid in node.children {
                if let child = _nodes[cid], child.type == "Text", let v = child.stringProp("value") {
                    parts.append(v)
                }
            }
            return parts.joined()
        }
    }

    public func apply(ops: [UIOp]) {
        guard !ops.isEmpty else { return }
        lock.withLock {
            for op in ops {
                switch op {
                case .create(let node):
                    _nodes[node.id] = node

                case .updateProps(let id, let patch):
                    guard var existing = _nodes[id] else { continue }
                    for (k, v) in patch {
                        if case .null = v {
                            existing.props.removeValue(forKey: k)
                        } else {
                            existing.props[k] = v
                        }
                    }
                    _nodes[id] = existing

                case .setSlot(let id, let slot, let targetId):
                    guard var existing = _nodes[id] else { continue }
                    if let targetId {
                        existing.slots[slot] = targetId
                    } else {
                        existing.slots.removeValue(forKey: slot)
                    }
                    _nodes[id] = existing

                case .setChildren(let id, let children):
                    guard var existing = _nodes[id] else { continue }
                    existing.children = children
                    _nodes[id] = existing

                case .remove(let id):
                    _nodes.removeValue(forKey: id)

                case .setRoot(let rootId):
                    if let rootId {
                        if _navStack.isEmpty {
                            _navStack = [rootId]
                        } else {
                            _navStack[_navStack.count - 1] = rootId
                        }
                    } else {
                        _navStack.removeAll()
                    }

                case .pushRoot(let rootId):
                    _navStack.append(rootId)

                case .popRoot:
                    if _navStack.count > 1 {
                        _navStack.removeLast()
                    }

                case .popToRoot:
                    if let first = _navStack.first {
                        _navStack = [first]
                    }
                }
            }
            _revision &+= 1
        }
    }
}
