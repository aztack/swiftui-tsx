import SwiftUI
import SwiftUITSXCore
import SwiftUITSXRuntime

/// Drop-in SwiftUI View that compiles and runs a TSX script in-process via TSXRuntime and renders it natively.
public struct TSXView: View {
    private enum Source: Equatable {
        case inline(code: String, filename: String)
        case file(URL)
    }

    private let source: Source
    private let runtime: TSXRuntime
    private let props: [String: JSONValue]
    private let registry: ComponentRendererRegistry
    private let configuration: TSXSessionConfiguration
    private let webViewBridge: TSXWebViewBridgeConfiguration?
    private let onNativeAction: @MainActor (TSXNativeAction) -> Void
    private let onClose: @MainActor (JSONValue?) -> Void
    private let onError: @MainActor (String) -> Void

    @State private var controller: TSXSessionController?
    @State private var runtimeSession: TSXRuntimeSession?
    @State private var errorMessage: String?

    public init(
        source: String,
        filename: String = "inline.tsx",
        runtime: TSXRuntime = TSXRuntime(),
        props: [String: JSONValue] = [:],
        registry: ComponentRendererRegistry = .shared,
        configuration: TSXSessionConfiguration = TSXSessionConfiguration(),
        webViewBridge: TSXWebViewBridgeConfiguration? = nil,
        onNativeAction: @escaping @MainActor (TSXNativeAction) -> Void = TSXSessionController.defaultNativeActionHandler,
        onClose: @escaping @MainActor (JSONValue?) -> Void = { _ in },
        onError: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.source = .inline(code: source, filename: filename)
        self.runtime = runtime
        self.props = props
        self.registry = registry
        self.configuration = configuration
        self.webViewBridge = webViewBridge
        self.onNativeAction = onNativeAction
        self.onClose = onClose
        self.onError = onError
    }

    public init(
        fileURL: URL,
        runtime: TSXRuntime = TSXRuntime(),
        props: [String: JSONValue] = [:],
        registry: ComponentRendererRegistry = .shared,
        configuration: TSXSessionConfiguration = TSXSessionConfiguration(),
        webViewBridge: TSXWebViewBridgeConfiguration? = nil,
        onNativeAction: @escaping @MainActor (TSXNativeAction) -> Void = TSXSessionController.defaultNativeActionHandler,
        onClose: @escaping @MainActor (JSONValue?) -> Void = { _ in },
        onError: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.source = .file(fileURL)
        self.runtime = runtime
        self.props = props
        self.registry = registry
        self.configuration = configuration
        self.webViewBridge = webViewBridge
        self.onNativeAction = onNativeAction
        self.onClose = onClose
        self.onError = onError
    }

    public var body: some View {
        Group {
            if let errorMessage {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(.orange)
                    Text("TSX Render Error")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let controller {
                TSXCanvasView(controller: controller, registry: registry)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { mountSession() }
        .onChange(of: source) { _, _ in mountSession() }
        .onDisappear { teardownSession() }
    }

    private func mountSession() {
        teardownSession()
        errorMessage = nil

        let rawCode: String
        let filename: String
        let fileURL: URL?
        switch source {
        case .inline(let code, let fn):
            rawCode = code
            filename = fn
            fileURL = nil
        case .file(let url):
            do {
                rawCode = try String(contentsOf: url, encoding: .utf8)
                filename = url.path
                fileURL = url
            } catch {
                let msg = "Failed to read TSX file \(url.path): \(error.localizedDescription)"
                errorMessage = msg
                onError(msg)
                return
            }
        }

        final class SessionBox: @unchecked Sendable {
            var session: TSXRuntimeSession?
            var controller: TSXSessionController?
        }
        let box = SessionBox()

        let callbacks = TSXSessionCallbacks(
            onOpen: { sid, title, initialOps in
                Task { @MainActor in
                    let ctrl = TSXSessionController(
                        sessionId: sid,
                        title: title,
                        embeddedInHost: true,
                        initialOps: initialOps,
                        webViewBridge: webViewBridge,
                        configuration: configuration,
                        dispatchToJS: { event in
                            box.session?.dispatchEvent(event)
                        },
                        performNativeAction: onNativeAction,
                        onFinish: { result in
                            box.session?.completeAndStop(result: result)
                            onClose(result)
                        }
                    )
                    box.controller = ctrl
                    self.controller = ctrl
                }
            },
            onCommitOps: { _, ops in
                Task { @MainActor in
                    box.controller?.applyOps(ops)
                }
            },
            onToast: { _, toast in
                Task { @MainActor in
                    box.controller?.showToast(style: toast.style, title: toast.title, message: toast.message)
                }
            },
            onClose: { _, result in
                Task { @MainActor in
                    onClose(result)
                }
            },
            onError: { msg in
                Task { @MainActor in
                    self.errorMessage = msg
                    onError(msg)
                }
            }
        )

        do {
            let sess = try runtime.startSession(
                source: rawCode,
                filename: filename,
                fileURL: fileURL,
                props: props,
                callbacks: callbacks
            )
            box.session = sess
            self.runtimeSession = sess
        } catch {
            let msg = error.localizedDescription
            errorMessage = msg
            onError(msg)
        }
    }

    private func teardownSession() {
        runtimeSession?.stop()
        runtimeSession = nil
        controller = nil
    }
}
