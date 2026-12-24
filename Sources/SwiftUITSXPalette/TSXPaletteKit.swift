import AppKit
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore
import SwiftUITSXRuntime

// MARK: - Palette Kit Registration

public enum TSXPaletteKit {
    @MainActor
    public static func registerComponents(in registry: ComponentRendererRegistry = .shared) {
        if !registry.hasRenderer(for: "List") {
            registry.register("List") { node, ctrl in AnyView(TSXListSurfaceView(listNode: node, controller: ctrl)) }
        }
        if !registry.hasRenderer(for: "Detail") {
            registry.register("Detail") { node, ctrl in AnyView(TSXDetailSurfaceView(detailNode: node, controller: ctrl)) }
        }
        if !registry.hasRenderer(for: "Form") {
            registry.register("Form") { node, ctrl in AnyView(TSXFormSurfaceView(formNode: node, controller: ctrl)) }
        }
    }
}

// MARK: - Standalone Warm Resident Panel Host

private final class TSXKeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class TSXKeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
private final class TSXPanelHostBox: ObservableObject {
    @Published var controller: TSXSessionController?
    @Published var isTitled: Bool = false
    let registry: ComponentRendererRegistry

    init(registry: ComponentRendererRegistry) {
        self.registry = registry
    }
}

private struct TSXPanelContainerView: View {
    @ObservedObject var box: TSXPanelHostBox

    var body: some View {
        if let controller = box.controller {
            if box.isTitled {
                TSXPaletteRootView(controller: controller, registry: box.registry)
                    .background(Color(nsColor: .windowBackgroundColor))
            } else {
                TSXPaletteRootView(controller: controller, registry: box.registry)
                    .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
            }
        } else {
            Color.clear
        }
    }
}

@MainActor
private final class StandaloneTSXPanelHost: NSObject, NSWindowDelegate {
    private var panel: NSWindow?
    private let hostBox: TSXPanelHostBox
    private var panelWindowStyle: String = ""
    private var activeController: TSXSessionController?
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var presentedAt: Date = .distantPast

    init(registry: ComponentRendererRegistry) {
        self.hostBox = TSXPanelHostBox(registry: registry)
        super.init()
    }

    func present(controller: TSXSessionController) {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
            app.finishLaunching()
        }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        if let prev = activeController, prev !== controller {
            prev.closeSession(result: .object(["cancelled": .bool(true), "superseded": .bool(true)]))
        }
        activeController = controller
        presentedAt = Date()

        let rootNode = controller.activeRootNode
        let windowStyle = rootNode?.stringProp("windowStyle") ?? (rootNode?.type == "WebView" ? "titled" : "floating")
        let isTitled = (windowStyle == "titled")
        let defaultWidth: CGFloat = {
            if rootNode?.type == "WebView" { return 1120 }
            if rootNode?.type == "List", rootNode?.boolProp("isShowingDetail", default: false) == true { return 860 }
            return 780
        }()
        let defaultHeight: CGFloat = {
            if rootNode?.type == "WebView" { return 700 }
            if rootNode?.type == "List", rootNode?.boolProp("isShowingDetail", default: false) == true { return 560 }
            return 520
        }()
        let width = CGFloat(rootNode?.props["width"]?.doubleValue ?? Double(defaultWidth))
        let height = CGFloat(rootNode?.props["height"]?.doubleValue ?? Double(defaultHeight))

        hostBox.isTitled = isTitled
        hostBox.controller = controller

        if let existing = panel, panelWindowStyle != windowStyle {
            existing.delegate = nil
            existing.orderOut(nil)
            existing.close()
            self.panel = nil
        }

        if let panel {
            let curSize = panel.contentRect(forFrameRect: panel.frame).size
            if abs(curSize.width - width) > 2 || abs(curSize.height - height) > 2 {
                panel.setContentSize(NSSize(width: width, height: height))
            }
            if isTitled {
                panel.title = rootNode?.stringProp("navigationTitle") ?? controller.title
            }
        } else {
            let hosting = NSHostingView(rootView: TSXPanelContainerView(box: hostBox))
            hosting.sizingOptions = []
            hosting.translatesAutoresizingMaskIntoConstraints = true
            hosting.autoresizingMask = [.width, .height]
            hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let mask: NSWindow.StyleMask = isTitled
                ? [.titled, .closable, .resizable, .miniaturizable]
                : [.borderless, .resizable]
            let p: NSWindow = isTitled
                ? TSXKeyableWindow(
                    contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                    styleMask: mask,
                    backing: .buffered,
                    defer: false
                )
                : TSXKeyablePanel(
                    contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                    styleMask: mask,
                    backing: .buffered,
                    defer: false
                )
            p.isOpaque = isTitled
            p.backgroundColor = isTitled ? .windowBackgroundColor : .clear
            p.hasShadow = true
            p.isMovable = true
            p.isMovableByWindowBackground = !isTitled
            p.minSize = NSSize(width: isTitled ? 680 : 580, height: isTitled ? 480 : 380)
            p.hidesOnDeactivate = false
            p.level = isTitled ? .normal : .floating
            p.collectionBehavior = isTitled
                ? [.moveToActiveSpace, .fullScreenPrimary]
                : [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            if isTitled {
                p.title = rootNode?.stringProp("navigationTitle") ?? controller.title
            }
            p.contentView = hosting
            self.panel = p
            self.panelWindowStyle = windowStyle
        }

        guard let panel else { return }
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: vf.midX - width / 2, y: vf.midY - height / 2 + 44))
        } else {
            panel.center()
        }
        panel.delegate = self
        installKeyMonitor()
        panel.orderFrontRegardless()
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        app.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        focusSearchField(force: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self, let p = self.panel, p.isVisible else { return }
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApplication.shared.activate(ignoringOtherApps: true)
            p.makeKeyAndOrderFront(nil)
            self.focusSearchField(force: false)
        }
    }

    func hide(restoreFocus: Bool) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        panel?.delegate = nil
        panel?.orderOut(nil)
        activeController = nil
        hostBox.controller = nil
        if restoreFocus, let prev = previousApp {
            NSApplication.shared.yieldActivation(to: prev)
            prev.activate()
        }
        previousApp = nil
    }

    func windowDidBecomeKey(_ notification: Notification) {
        focusSearchField(force: false)
    }

    func windowDidResignKey(_ notification: Notification) {
        if NSApplication.shared.modalWindow != nil { return }
        guard Date().timeIntervalSince(presentedAt) > 0.35 else { return }
        if let root = activeController?.activeRootNode {
            let dismissOnBlur = root.boolProp("dismissOnBlur", default: root.type != "WebView")
            if !dismissOnBlur { return }
        }
        activeController?.closeSession(result: .object(["cancelled": .bool(true)]))
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        activeController?.closeSession(result: .object(["cancelled": .bool(true)]))
        return false
    }

    private func focusSearchField(force: Bool) {
        Task { @MainActor [weak self] in
            guard let self, let panel = self.panel, panel.isVisible, let content = panel.contentView else { return }
            if !force && (panel.firstResponder is NSTextView) { return }
            let desiredRole: TSXPaletteSearchFieldRole =
                (self.activeController?.showActionsPopover == true) ? .actionsSearch : .search
            var preferredField: TSXPaletteCommandTextField?
            var firstField: NSTextField?
            @MainActor func find(_ v: NSView) {
                if let ptf = v as? TSXPaletteCommandTextField, ptf.isEditable, ptf.isEnabled, !ptf.isHidden {
                    if ptf.fieldRole == desiredRole {
                        preferredField = ptf
                    }
                    if firstField == nil {
                        firstField = ptf
                    }
                    return
                }
                if let tf = v as? NSTextField, tf.isEditable, tf.isEnabled, !tf.isHidden {
                    if firstField == nil {
                        firstField = tf
                    }
                    return
                }
                for sub in v.subviews { find(sub) }
            }
            find(content)
            if let tf = preferredField ?? firstField {
                panel.makeFirstResponder(tf)
                if let editor = panel.fieldEditor(false, for: tf) as? NSTextView, !editor.hasMarkedText() {
                    let end = (tf.stringValue as NSString).length
                    editor.selectedRange = NSRange(location: end, length: 0)
                }
            }
        }
    }

    private func installKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, let ctrl = self.activeController, event.window === panel else {
                return event
            }
            return ctrl.handleKeyEvent(event) ? nil : event
        }
    }
}

// MARK: - TSXPaletteUIService Coordinator

/// Manages dual-host presentation of Palette TSX sessions:
/// embeds into a host launcher NavigationStack when available, or opens in a warm resident floating/titled panel.
public final class TSXPaletteUIService: @unchecked Sendable {
    private let lock = NSLock()
    private var embedInHostHandler: (@MainActor @Sendable (TSXSessionController) -> Bool)?
    private var dismissFromHostHandler: (@MainActor @Sendable (String, Bool) -> Void)?
    private var nativeActionHandler: (@MainActor @Sendable (TSXNativeAction) -> Void)?
    private var suppressFocusRestoreActions: Set<String> = ["paste", "openURL", "showInFinder", "openInEditor"]
    private var hideHostOnActions: Set<String> = []

    @MainActor
    private var activeSessions: [String: (controller: TSXSessionController, continuation: CheckedContinuation<JSONValue, Never>, embedded: Bool, host: StandaloneTSXPanelHost?)] = [:]
    @MainActor
    private var residentHosts: [String: StandaloneTSXPanelHost] = [:]
    @MainActor
    private var residentOrder: [String] = []
    private static let maxResidentHosts = 4

    public init() {}

    public func setHostEmbedHandlers(
        onEmbed: @escaping @MainActor @Sendable (TSXSessionController) -> Bool,
        onDismiss: @escaping @MainActor @Sendable (String, Bool) -> Void
    ) {
        lock.withLock {
            embedInHostHandler = onEmbed
            dismissFromHostHandler = onDismiss
        }
    }

    public func setNativeActionHandler(_ handler: @escaping @MainActor @Sendable (TSXNativeAction) -> Void) {
        lock.withLock { nativeActionHandler = handler }
    }

    /// Configures action names (from close result["action"]) that should skip previous-app focus restore or hide the embedded host.
    public func setActionDismissBehavior(
        suppressFocusRestoreActions: Set<String>,
        hideHostOnActions: Set<String> = []
    ) {
        lock.withLock {
            self.suppressFocusRestoreActions = suppressFocusRestoreActions
            self.hideHostOnActions = hideHostOnActions
        }
    }

    /// Presents a TSX session from any external transport (such as a subprocess JSC worker pool or in-process runtime).
    public func openSession(
        sessionId: String,
        hostKey: String,
        title: String,
        metadata: [String: String] = [:],
        embedInHost: Bool = true,
        initialOps: [UIOp],
        webViewBridge: TSXWebViewBridgeConfiguration? = nil,
        configuration: TSXSessionConfiguration = TSXSessionConfiguration(),
        initialPerfBadge: String? = nil,
        registry: ComponentRendererRegistry? = nil,
        dispatchToJS: @escaping @Sendable (UISessionEvent) -> Void
    ) async -> JSONValue {
        await withCheckedContinuation { continuation in
            Task { @MainActor in
                let targetRegistry = registry ?? .shared
                TSXPaletteKit.registerComponents(in: targetRegistry)

                let embedHandler = self.lock.withLock { self.embedInHostHandler }
                let dismissHandler = self.lock.withLock { self.dismissFromHostHandler }
                let nativeHandler = self.lock.withLock { self.nativeActionHandler }

                let controller = TSXSessionController(
                    sessionId: sessionId,
                    title: title,
                    metadata: metadata,
                    embeddedInHost: embedInHost,
                    initialOps: initialOps,
                    webViewBridge: webViewBridge,
                    configuration: configuration,
                    initialPerfBadge: initialPerfBadge,
                    dispatchToJS: dispatchToJS,
                    performNativeAction: { action in
                        if let nativeHandler {
                            nativeHandler(action)
                        } else {
                            TSXSessionController.defaultNativeActionHandler(action)
                        }
                    },
                    onFinish: { [weak self] result in
                        guard let self else { return }
                        self.finishSession(sessionId: sessionId, result: result ?? .object(["ok": .bool(true)]), dismissHandler: dismissHandler)
                    }
                )

                let allowEmbed = embedInHost
                    && (controller.activeRootNode?.boolProp("embedInLauncher", default: controller.activeRootNode?.type != "WebView") ?? true)
                if allowEmbed, let embedHandler, embedHandler(controller) {
                    self.activeSessions[sessionId] = (controller, continuation, true, nil)
                } else {
                    let host = self.obtainResidentHost(key: hostKey, registry: targetRegistry)
                    self.activeSessions[sessionId] = (controller, continuation, false, host)
                    host.present(controller: controller)
                }
            }
        }
    }

    /// Convenience helper for standalone macOS apps to present a TSX script directly in a Palette panel via TSXRuntime.
    public func present(
        source: String,
        filename: String = "inline.tsx",
        fileURL: URL? = nil,
        hostKey: String = "default",
        props: [String: JSONValue] = [:],
        runtime: TSXRuntime = TSXRuntime(),
        configuration: TSXSessionConfiguration = TSXSessionConfiguration(),
        webViewBridge: TSXWebViewBridgeConfiguration? = nil
    ) async throws -> JSONValue {
        final class SessionHolder: @unchecked Sendable {
            let lock = NSLock()
            var session: TSXRuntimeSession?
            var finished = false

            func claimFinish() -> Bool {
                lock.withLock {
                    if finished { return false }
                    finished = true
                    return true
                }
            }
        }
        let holder = SessionHolder()

        return try await withCheckedThrowingContinuation { outerCont in
            let callbacks = TSXSessionCallbacks(
                onOpen: { [weak self] sid, title, initialOps in
                    guard let self else { return }
                    Task {
                        let result = await self.openSession(
                            sessionId: sid,
                            hostKey: hostKey,
                            title: title,
                            embedInHost: true,
                            initialOps: initialOps,
                            webViewBridge: webViewBridge,
                            configuration: configuration,
                            dispatchToJS: { event in
                                holder.session?.dispatchEvent(event)
                            }
                        )
                        holder.session?.completeAndStop(result: result)
                        if holder.claimFinish() {
                            outerCont.resume(returning: result)
                        }
                    }
                },
                onCommitOps: { [weak self] sid, ops in
                    self?.commitOps(sessionId: sid, ops: ops)
                },
                onToast: { [weak self] sid, toast in
                    self?.showToast(sessionId: sid, style: toast.style, title: toast.title, message: toast.message)
                },
                onClose: { [weak self] sid, result in
                    self?.closeSession(sessionId: sid, result: result)
                },
                onError: { msg in
                    if holder.claimFinish() {
                        outerCont.resume(throwing: TSXRuntimeError.scriptError(msg))
                    }
                }
            )

            do {
                holder.session = try runtime.startSession(
                    source: source,
                    filename: filename,
                    fileURL: fileURL,
                    props: props,
                    callbacks: callbacks
                )
            } catch {
                if holder.claimFinish() {
                    outerCont.resume(throwing: error)
                }
            }
        }
    }

    /// Closes any currently open standalone session matching the given hostKey (useful for hotkey toggle-close).
    public func closeActiveSessionIfOpen(hostKey: String) async -> Bool {
        await MainActor.run {
            guard let targetHost = residentHosts[hostKey] else { return false }
            for (_, entry) in activeSessions where !entry.embedded && entry.host === targetHost {
                entry.controller.closeSession(result: .object(["cancelled": .bool(true), "toggledClosed": .bool(true)]))
                return true
            }
            return false
        }
    }

    public func commitOps(sessionId: String, ops: [UIOp]) {
        Task { @MainActor in
            self.activeSessions[sessionId]?.controller.applyOps(ops)
        }
    }

    public func showToast(sessionId: String, style: String, title: String, message: String) {
        Task { @MainActor in
            self.activeSessions[sessionId]?.controller.showToast(style: style, title: title, message: message)
        }
    }

    public func closeSession(sessionId: String, result: JSONValue?) {
        Task { @MainActor in
            self.activeSessions[sessionId]?.controller.closeSession(result: result)
        }
    }

    @MainActor
    private func finishSession(
        sessionId: String,
        result: JSONValue,
        dismissHandler: (@MainActor @Sendable (String, Bool) -> Void)?
    ) {
        guard let entry = activeSessions.removeValue(forKey: sessionId) else { return }
        let action = result.objectValue?["action"]?.stringValue ?? ""
        let (suppressSet, hideSet) = lock.withLock { (suppressFocusRestoreActions, hideHostOnActions) }
        if entry.embedded {
            dismissHandler?(sessionId, hideSet.contains(action))
        } else {
            let restoreFocus = !suppressSet.contains(action)
            entry.host?.hide(restoreFocus: restoreFocus)
        }
        entry.continuation.resume(returning: result)
    }

    @MainActor
    private func obtainResidentHost(key: String, registry: ComponentRendererRegistry) -> StandaloneTSXPanelHost {
        if let existing = residentHosts[key] {
            residentOrder.removeAll { $0 == key }
            residentOrder.append(key)
            return existing
        }
        let host = StandaloneTSXPanelHost(registry: registry)
        residentHosts[key] = host
        residentOrder.append(key)
        while residentOrder.count > Self.maxResidentHosts {
            let victimKey = residentOrder.removeFirst()
            if let victim = residentHosts.removeValue(forKey: victimKey) {
                victim.hide(restoreFocus: false)
            }
        }
        return host
    }
}
