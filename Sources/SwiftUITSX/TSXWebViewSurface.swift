import SwiftUI
import SwiftUITSXCore
import WebKit

@MainActor
private final class WeakTSXWKMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: TSXWebViewCoordinator?

    init(target: TSXWebViewCoordinator) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.handleMessage(message)
    }
}

@MainActor
public final class TSXWebViewCoordinator: NSObject {
    let handlerName: String
    weak var webView: WKWebView?
    weak var controller: TSXSessionController?
    var lastLoadedHTML: String?
    var lastLoadedURL: String?
    var isTornDown = false

    init(controller: TSXSessionController, handlerName: String) {
        self.controller = controller
        self.handlerName = handlerName
    }

    func handleMessage(_ message: WKScriptMessage) {
        guard !isTornDown, let controller else { return }
        guard JSONSerialization.isValidJSONObject(message.body),
              let data = try? JSONSerialization.data(withJSONObject: message.body),
              let req = try? JSONDecoder().decode(TSXWebViewBridgeRequest.self, from: data) else {
            return
        }

        if req.kind == "close" {
            resolveJS(TSXWebViewBridgeResponse(callId: req.callId, ok: true, result: req.result))
            controller.closeSession(result: req.result ?? .object(["ok": .bool(true)]))
            return
        }

        guard let bridgeCfg = controller.webViewBridge else {
            resolveJS(TSXWebViewBridgeResponse(callId: req.callId, ok: false, error: "WebView bridge unavailable in this session"))
            return
        }

        Task { @MainActor [weak self] in
            let resp = await bridgeCfg.handleMessage(req)
            self?.resolveJS(resp)
        }
    }

    private func resolveJS(_ resp: TSXWebViewBridgeResponse) {
        guard !isTornDown, let wv = webView,
              let data = try? JSONEncoder().encode(resp),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        wv.evaluateJavaScript("window.__tsxResolveWebBridge && window.__tsxResolveWebBridge(\(json));", completionHandler: nil)
    }
}

public struct TSXWebViewSurfaceView: NSViewRepresentable {
    public let webNode: UINode
    public let controller: TSXSessionController

    public init(webNode: UINode, controller: TSXSessionController) {
        self.webNode = webNode
        self.controller = controller
    }

    public func makeCoordinator() -> TSXWebViewCoordinator {
        let handlerName = controller.webViewBridge?.messageHandlerName ?? "swiftui_tsx"
        return TSXWebViewCoordinator(controller: controller, handlerName: handlerName)
    }

    public func makeNSView(context: Context) -> WKWebView {
        let handlerName = context.coordinator.handlerName
        let globalName = controller.webViewBridge?.globalObjectName ?? "tsxHost"

        let userContent = WKUserContentController()
        let bridgeScript = WKUserScript(
            source: """
            (() => {
              let __seq = 1;
              const __pending = new Map();
              window.__tsxResolveWebBridge = function(resp) {
                const entry = __pending.get(resp.callId);
                if (!entry) return;
                __pending.delete(resp.callId);
                if (resp.ok) entry.resolve(resp.result);
                else entry.reject(new Error(resp.error || "Bridge error"));
              };
              window.__bttResolveBridge = window.__tsxResolveWebBridge;
              function __send(payload) {
                const callId = "rwv-" + (__seq++);
                return new Promise((resolve, reject) => {
                  __pending.set(callId, { resolve, reject });
                  window.webkit.messageHandlers[\(Self.jsQuoted(handlerName))].postMessage(Object.assign({ callId }, payload));
                });
              }
              const api = {
                call: (method, params) => __send({ kind: "call", target: String(method), params: params || {} }),
                run: (actionId, params) => __send({ kind: "run", target: String(actionId), params: params || {} }),
                prim: (name, params) => __send({ kind: "prim", target: String(name), params: params || {} }),
                close: (result) => __send({ kind: "close", result: result === undefined ? null : result })
              };
              window[\(Self.jsQuoted(globalName))] = api;
              if (\(Self.jsQuoted(globalName)) !== "tsxHost") {
                window.tsxHost = api;
              }
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        userContent.addUserScript(bridgeScript)
        userContent.add(WeakTSXWKMessageHandler(target: context.coordinator), name: handlerName)

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.userContentController = userContent
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = wv
        context.coordinator.controller = controller
        loadContentIfNeeded(into: wv, coordinator: context.coordinator)
        return wv
    }

    public func updateNSView(_ wv: WKWebView, context: Context) {
        context.coordinator.controller = controller
        loadContentIfNeeded(into: wv, coordinator: context.coordinator)
    }

    public static func dismantleNSView(_ wv: WKWebView, coordinator: TSXWebViewCoordinator) {
        coordinator.isTornDown = true
        coordinator.webView = nil
        wv.stopLoading()
        wv.configuration.userContentController.removeScriptMessageHandler(forName: coordinator.handlerName)
        wv.configuration.userContentController.removeAllUserScripts()
    }

    private func loadContentIfNeeded(into wv: WKWebView, coordinator: TSXWebViewCoordinator) {
        if let html = webNode.stringProp("html"), !html.isEmpty {
            guard coordinator.lastLoadedHTML != html else { return }
            coordinator.lastLoadedHTML = html
            coordinator.lastLoadedURL = nil
            wv.loadHTMLString(html, baseURL: nil)
        } else if let urlStr = webNode.stringProp("url"), let url = URL(string: urlStr) {
            guard coordinator.lastLoadedURL != urlStr else { return }
            coordinator.lastLoadedURL = urlStr
            coordinator.lastLoadedHTML = nil
            wv.load(URLRequest(url: url))
        }
    }

    private static func jsQuoted(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value),
              let str = String(data: data, encoding: .utf8) else {
            return "\"tsxHost\""
        }
        return str
    }
}
