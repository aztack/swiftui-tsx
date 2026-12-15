import Foundation
import SwiftUITSXCore

/// Headless TSX UI session for unit testing and AI self-verification without creating any macOS window.
public final class TSXHeadlessSession: @unchecked Sendable {
    public let sessionId: String
    public let title: String
    public let store: ReactiveUISessionStore

    private let lock = NSLock()
    private var _opsHistory: [UIOp] = []
    private var _toasts: [TSXToastMessage] = []
    private var _consoleLogs: [TSXConsoleEntry] = []
    private var _errors: [String] = []
    private var _closedResult: JSONValue?
    private let runtimeSession: TSXRuntimeSession

    init(
        sessionId: String,
        title: String,
        store: ReactiveUISessionStore,
        runtimeSession: TSXRuntimeSession,
        initialOps: [UIOp],
        consoleLogs: [TSXConsoleEntry],
        errors: [String]
    ) {
        self.sessionId = sessionId
        self.title = title
        self.store = store
        self.runtimeSession = runtimeSession
        self._opsHistory = initialOps
        self._consoleLogs = consoleLogs
        self._errors = errors
    }

    internal func appendOps(_ ops: [UIOp]) {
        store.apply(ops: ops)
        lock.withLock { _opsHistory.append(contentsOf: ops) }
    }

    internal func appendToast(_ toast: TSXToastMessage) {
        lock.withLock { _toasts.append(toast) }
    }

    internal func appendConsole(_ entry: TSXConsoleEntry) {
        lock.withLock { _consoleLogs.append(entry) }
    }

    internal func appendError(_ err: String) {
        lock.withLock { _errors.append(err) }
    }

    internal func setClosed(_ result: JSONValue?) {
        lock.withLock { _closedResult = result ?? .object(["ok": .bool(true)]) }
    }

    public var opsHistory: [UIOp] { lock.withLock { _opsHistory } }
    public var toasts: [TSXToastMessage] { lock.withLock { _toasts } }
    public var consoleLogs: [TSXConsoleEntry] { lock.withLock { _consoleLogs } }
    public var errors: [String] { lock.withLock { _errors } }
    public var closedResult: JSONValue? { lock.withLock { _closedResult } }
    public var isClosed: Bool { lock.withLock { _closedResult != nil } }

    public var rootNode: UINode? {
        guard let id = store.activeRootId else { return nil }
        return store.node(id)
    }

    public func findFirst(type: String) -> UINode? {
        store.allNodes.first(where: { $0.type == type })
    }

    public func findAll(type: String) -> [UINode] {
        store.allNodes.filter { $0.type == type }
    }

    /// Dispatches an event to JS and waits briefly for microtask-batched delta ops & effects to commit.
    public func dispatchEvent(
        nodeId: Int,
        event: String,
        payload: [String: JSONValue] = [:],
        settleMs: Int = 25
    ) async {
        runtimeSession.dispatchEvent(
            UISessionEvent(sessionId: sessionId, nodeId: nodeId, event: event, payload: payload)
        )
        if settleMs > 0 {
            try? await Task.sleep(for: .milliseconds(settleMs))
        }
    }

    public func stop() {
        runtimeSession.stop()
    }

    /// Produces a compact deterministic text snapshot of the active UINode tree for debugging or AI inspection.
    public func dumpTree() -> String {
        guard let rootId = store.activeRootId else { return "<empty>" }
        var lines: [String] = []
        func walk(_ id: Int, indent: String, slotPrefix: String = "") {
            guard let node = store.node(id) else { return }
            let propSummary = node.props.keys.sorted().filter { !$0.hasPrefix("__has_") }.prefix(6).map { k -> String in
                let v = node.props[k] ?? .null
                switch v {
                case .string(let s): return "\(k)=\"\(s.prefix(40))\""
                case .int(let i): return "\(k)=\(i)"
                case .double(let d): return "\(k)=\(d)"
                case .bool(let b): return "\(k)=\(b)"
                default: return "\(k)=..."
                }
            }.joined(separator: " ")
            let suffix = propSummary.isEmpty ? "" : " " + propSummary
            lines.append("\(indent)\(slotPrefix)<\(node.type)#\(node.id)\(suffix)>")
            for slotName in node.slots.keys.sorted() {
                if let targetId = node.slots[slotName] {
                    walk(targetId, indent: indent + "  ", slotPrefix: "@\(slotName): ")
                }
            }
            for childId in node.children {
                walk(childId, indent: indent + "  ")
            }
        }
        walk(rootId, indent: "")
        return lines.joined(separator: "\n")
    }
}

public extension TSXRuntime {
    /// Renders a TSX script headlessly (no NSWindow) and returns a live interactive TSXHeadlessSession.
    func renderHeadless(
        source: String,
        filename: String = "inline.tsx",
        fileURL: URL? = nil,
        props: [String: JSONValue] = [:],
        timeoutMs: Int = 3000,
        settleMs: Int = 30
    ) async throws -> TSXHeadlessSession {
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var session: TSXHeadlessSession?
            var preConsole: [TSXConsoleEntry] = []
            var preErrors: [String] = []
            var preToasts: [TSXToastMessage] = []
            var continuation: CheckedContinuation<(String, String, [UIOp]), Error>?
            var runtimeSession: TSXRuntimeSession?
            var settled = false
        }
        let box = Box()

        let (sid, title, initialOps): (String, String, [UIOp]) = try await withCheckedThrowingContinuation { cont in
            box.lock.withLock { box.continuation = cont }

            let callbacks = TSXSessionCallbacks(
                onOpen: { sid, title, ops in
                    let pending = box.lock.withLock { () -> CheckedContinuation<(String, String, [UIOp]), Error>? in
                        guard !box.settled else { return nil }
                        box.settled = true
                        let c = box.continuation
                        box.continuation = nil
                        return c
                    }
                    pending?.resume(returning: (sid, title, ops))
                },
                onCommitOps: { _, ops in
                    let s = box.lock.withLock { box.session }
                    s?.appendOps(ops)
                },
                onToast: { _, toast in
                    let s = box.lock.withLock { () -> TSXHeadlessSession? in
                        if let s = box.session { return s }
                        box.preToasts.append(toast)
                        return nil
                    }
                    s?.appendToast(toast)
                },
                onClose: { _, result in
                    let s = box.lock.withLock { box.session }
                    s?.setClosed(result)
                },
                onError: { msg in
                    let (s, pending) = box.lock.withLock { () -> (TSXHeadlessSession?, CheckedContinuation<(String, String, [UIOp]), Error>?) in
                        if let s = box.session { return (s, nil) }
                        box.preErrors.append(msg)
                        guard !box.settled else { return (nil, nil) }
                        box.settled = true
                        let c = box.continuation
                        box.continuation = nil
                        return (nil, c)
                    }
                    s?.appendError(msg)
                    pending?.resume(throwing: TSXRuntimeError.scriptError(msg))
                },
                onConsole: { entry in
                    let s = box.lock.withLock { () -> TSXHeadlessSession? in
                        if let s = box.session { return s }
                        box.preConsole.append(entry)
                        return nil
                    }
                    s?.appendConsole(entry)
                }
            )

            do {
                let rs = try self.startSession(
                    source: source,
                    filename: filename,
                    fileURL: fileURL,
                    props: props,
                    callbacks: callbacks
                )
                box.lock.withLock { box.runtimeSession = rs }
            } catch {
                let pending = box.lock.withLock { () -> CheckedContinuation<(String, String, [UIOp]), Error>? in
                    guard !box.settled else { return nil }
                    box.settled = true
                    let c = box.continuation
                    box.continuation = nil
                    return c
                }
                pending?.resume(throwing: error)
                return
            }

            Task.detached {
                try? await Task.sleep(for: .milliseconds(timeoutMs))
                let pending = box.lock.withLock { () -> CheckedContinuation<(String, String, [UIOp]), Error>? in
                    guard !box.settled else { return nil }
                    box.settled = true
                    let c = box.continuation
                    box.continuation = nil
                    return c
                }
                if let pending {
                    box.lock.withLock { box.runtimeSession }?.stop()
                    pending.resume(throwing: TSXRuntimeError.sessionDidNotRender("Timed out after \(timeoutMs)ms"))
                }
            }
        }

        let store = ReactiveUISessionStore()
        store.apply(ops: initialOps)
        let (rs, preConsole, preErrors, preToasts) = box.lock.withLock {
            (box.runtimeSession!, box.preConsole, box.preErrors, box.preToasts)
        }
        let headless = TSXHeadlessSession(
            sessionId: sid,
            title: title,
            store: store,
            runtimeSession: rs,
            initialOps: initialOps,
            consoleLogs: preConsole,
            errors: preErrors
        )
        for t in preToasts { headless.appendToast(t) }
        box.lock.withLock { box.session = headless }

        if settleMs > 0 {
            try? await Task.sleep(for: .milliseconds(settleMs))
        }
        return headless
    }
}
