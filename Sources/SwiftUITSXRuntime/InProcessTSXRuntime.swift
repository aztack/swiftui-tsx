import Foundation
@preconcurrency import JavaScriptCore
import SwiftUITSXCore

public struct TSXConsoleEntry: Equatable, Sendable {
    public let level: String
    public let message: String
    public let timestamp: Date

    public init(level: String, message: String, timestamp: Date = Date()) {
        self.level = level
        self.message = message
        self.timestamp = timestamp
    }
}

public struct TSXToastMessage: Equatable, Sendable {
    public let style: String
    public let title: String
    public let message: String

    public init(style: String, title: String, message: String) {
        self.style = style
        self.title = title
        self.message = message
    }
}

public struct TSXHostFunctionDoc: Equatable, Sendable {
    public let name: String
    public let paramsType: String
    public let returnType: String
    public let description: String
    public let isAsync: Bool

    public init(
        name: String,
        paramsType: String = "Record<string, unknown>",
        returnType: String = "unknown",
        description: String = "",
        isAsync: Bool = true
    ) {
        self.name = name
        self.paramsType = paramsType
        self.returnType = returnType
        self.description = description
        self.isAsync = isAsync
    }
}

public struct TSXCustomComponentDoc: Equatable, Sendable {
    public let name: String
    public let propsInterface: String
    public let description: String

    public init(name: String, propsInterface: String = "Record<string, unknown>", description: String = "") {
        self.name = name
        self.propsInterface = propsInterface
        self.description = description
    }
}

public enum TSXRuntimeError: Error, LocalizedError, Sendable {
    case contextAllocationFailed
    case scriptError(String)
    case hostFunctionNotFound(String)
    case sessionDidNotRender(String)

    public var errorDescription: String? {
        switch self {
        case .contextAllocationFailed:
            return "Failed to allocate JavaScriptCore context"
        case .scriptError(let msg):
            return msg
        case .hostFunctionNotFound(let name):
            return "Host function '\(name)' is not registered"
        case .sessionDidNotRender(let detail):
            return "TSX script did not render any UI session: \(detail)"
        }
    }
}

public struct TSXSessionCallbacks: Sendable {
    public var onOpen: @Sendable (_ sessionId: String, _ title: String, _ initialOps: [UIOp]) -> Void
    public var onCommitOps: @Sendable (_ sessionId: String, _ ops: [UIOp]) -> Void
    public var onToast: @Sendable (_ sessionId: String, _ toast: TSXToastMessage) -> Void
    public var onClose: @Sendable (_ sessionId: String, _ result: JSONValue?) -> Void
    public var onError: @Sendable (_ message: String) -> Void
    public var onConsole: @Sendable (_ entry: TSXConsoleEntry) -> Void

    public init(
        onOpen: @escaping @Sendable (_ sessionId: String, _ title: String, _ initialOps: [UIOp]) -> Void = { _, _, _ in },
        onCommitOps: @escaping @Sendable (_ sessionId: String, _ ops: [UIOp]) -> Void = { _, _ in },
        onToast: @escaping @Sendable (_ sessionId: String, _ toast: TSXToastMessage) -> Void = { _, _ in },
        onClose: @escaping @Sendable (_ sessionId: String, _ result: JSONValue?) -> Void = { _, _ in },
        onError: @escaping @Sendable (_ message: String) -> Void = { _ in },
        onConsole: @escaping @Sendable (_ entry: TSXConsoleEntry) -> Void = { _ in }
    ) {
        self.onOpen = onOpen
        self.onCommitOps = onCommitOps
        self.onToast = onToast
        self.onClose = onClose
        self.onError = onError
        self.onConsole = onConsole
    }
}

internal final class JSContextBox: @unchecked Sendable {
    var ctx: JSContext?
    init(_ ctx: JSContext) { self.ctx = ctx }
}

private final class JSVMBox: @unchecked Sendable {
    let vm: JSVirtualMachine
    init() { self.vm = JSVirtualMachine() }
}

/// Active in-process TSX session backed by an isolated JavaScriptCore context.
public final class TSXRuntimeSession: @unchecked Sendable {
    public let sessionId: String
    private let queue: DispatchQueue
    private let ctxBox: JSContextBox
    private let stateLock = NSLock()
    private var timers: [Int: DispatchSourceTimer] = [:]
    private var activeOpenCallId: Int?
    private var stopped = false
    private let onCloseCallback: @Sendable (_ sessionId: String, _ result: JSONValue?) -> Void

    init(
        sessionId: String,
        queue: DispatchQueue,
        ctxBox: JSContextBox,
        onClose: @escaping @Sendable (_ sessionId: String, _ result: JSONValue?) -> Void
    ) {
        self.sessionId = sessionId
        self.queue = queue
        self.ctxBox = ctxBox
        self.onCloseCallback = onClose
    }

    internal func setOpenCallId(_ callId: Int) {
        stateLock.withLock { activeOpenCallId = callId }
    }

    internal func registerTimer(id: Int, timer: DispatchSourceTimer) {
        stateLock.withLock {
            if stopped {
                timer.cancel()
            } else {
                timers[id] = timer
            }
        }
    }

    internal func cancelTimer(id: Int) {
        let timer = stateLock.withLock { timers.removeValue(forKey: id) }
        timer?.cancel()
    }

    /// Dispatches a host UI event into the JS reconciler asynchronously on the JSC queue.
    public func dispatchEvent(_ event: UISessionEvent) {
        let sid = event.sessionId.isEmpty ? sessionId : event.sessionId
        let nodeId = event.nodeId
        let eventName = event.event
        let payloadJSON = JSONValue.object(event.payload)
        queue.async { [weak self] in
            guard let self, !self.isStopped, let ctx = self.ctxBox.ctx else { return }
            guard let fn = ctx.objectForKeyedSubscript("__tsxDispatchUIEvent"), !fn.isUndefined else { return }
            fn.call(withArguments: [sid, nodeId, eventName, payloadJSON.toAny()])
        }
    }

    /// Resolves the JS render() openPromise and tears down the session cleanly.
    public func completeAndStop(result: JSONValue? = nil) {
        let alreadyStopped = stateLock.withLock { () -> Bool in
            if stopped { return true }
            stopped = true
            return false
        }
        guard !alreadyStopped else { return }

        let allTimers = stateLock.withLock { () -> [DispatchSourceTimer] in
            let list = Array(timers.values)
            timers.removeAll()
            return list
        }
        for t in allTimers { t.cancel() }

        let openId = stateLock.withLock { () -> Int? in
            let id = activeOpenCallId
            activeOpenCallId = nil
            return id
        }

        let resJSON = result ?? .object(["ok": .bool(true)])
        let sid = self.sessionId
        queue.async { [ctxBox] in
            if let ctx = ctxBox.ctx {
                if let dispatchFn = ctx.objectForKeyedSubscript("__tsxDispatchUIEvent"), !dispatchFn.isUndefined {
                    dispatchFn.call(withArguments: [sid, 0, "onUnmount", [String: Any]()])
                }
                if let openId,
                   let resolveFn = ctx.objectForKeyedSubscript("__tsxResolveAsync"),
                   !resolveFn.isUndefined {
                    resolveFn.call(withArguments: [openId, true, resJSON.toAny()])
                }
                _ = ctx.evaluateScript("if (globalThis.__tsxTimers) globalThis.__tsxTimers.clear(); if (globalThis.__tsxPendingAsync) globalThis.__tsxPendingAsync.clear();")
            }
            ctxBox.ctx = nil
        }
        onCloseCallback(sessionId, result)
    }

    public func stop() {
        completeAndStop(result: .object(["cancelled": .bool(true)]))
    }

    public var isStopped: Bool {
        stateLock.withLock { stopped }
    }

    deinit {
        if !isStopped {
            stop()
        }
    }
}

/// Zero-dependency in-process JavaScriptCore TSX scripting runtime.
/// Apps register native Swift functions and virtual modules here, then mount TSX scripts via TSXView or renderHeadless().
public final class TSXRuntime: @unchecked Sendable {
    public typealias SyncHostHandler = @Sendable ([String: JSONValue]) throws -> JSONValue
    public typealias AsyncHostHandler = @Sendable ([String: JSONValue]) async throws -> JSONValue

    public let transpiler: TSXTranspiler
    public let defaultTitle: String
    private let queue = DispatchQueue(label: "io.aztack.swiftui-tsx.runtime", qos: .userInitiated)
    private let vmBox = JSVMBox()
    private let lock = NSLock()

    private var syncHandlers: [String: SyncHostHandler] = [:]
    private var asyncHandlers: [String: AsyncHostHandler] = [:]
    private var virtualModules: [String: String] = [:]
    private var functionDocs: [TSXHostFunctionDoc] = []
    private var componentDocs: [TSXCustomComponentDoc] = []

    public init(
        transpiler: TSXTranspiler = TSXTranspiler(),
        defaultTitle: String = "SwiftUITSX"
    ) {
        self.transpiler = transpiler
        self.defaultTitle = defaultTitle
    }

    public func registerFunction(
        _ name: String,
        doc: TSXHostFunctionDoc? = nil,
        handler: @escaping SyncHostHandler
    ) {
        lock.withLock {
            syncHandlers[name] = handler
            if let doc {
                functionDocs.removeAll { $0.name == doc.name }
                functionDocs.append(doc)
            }
        }
    }

    public func registerAsyncFunction(
        _ name: String,
        doc: TSXHostFunctionDoc? = nil,
        handler: @escaping AsyncHostHandler
    ) {
        lock.withLock {
            asyncHandlers[name] = handler
            if let doc {
                functionDocs.removeAll { $0.name == doc.name }
                functionDocs.append(doc)
            }
        }
    }

    public func registerModule(_ specifier: String, source: String) {
        lock.withLock {
            virtualModules[specifier] = source
        }
    }

    public func registerComponentDoc(_ doc: TSXCustomComponentDoc) {
        lock.withLock {
            componentDocs.removeAll { $0.name == doc.name }
            componentDocs.append(doc)
        }
    }

    public func generateTypeDefinitions(moduleName: String = "swiftui-tsx") -> String {
        let (fDocs, cDocs) = lock.withLock { (functionDocs, componentDocs) }
        return TSXTypeDefGenerator.generate(
            moduleName: moduleName,
            hostFunctions: fDocs,
            customComponents: cDocs
        )
    }

    /// Starts an interactive TSX UI session in a fresh isolated JavaScriptCore context.
    public func startSession(
        source: String,
        filename: String = "inline.tsx",
        fileURL: URL? = nil,
        props: [String: JSONValue] = [:],
        callbacks: TSXSessionCallbacks
    ) throws -> TSXRuntimeSession {
        let compiled = try transpiler.transpileIfNeeded(source: source, filename: filename, fileURL: fileURL)
        let sessionId = "tsx-\(UUID().uuidString.prefix(12))"

        let baseDir: URL? = {
            if let fileURL { return fileURL.deletingLastPathComponent() }
            if filename.hasPrefix("/") { return URL(fileURLWithPath: filename).deletingLastPathComponent() }
            return nil
        }()

        guard let ctx = queue.sync(execute: { JSContext(virtualMachine: vmBox.vm) }) else {
            throw TSXRuntimeError.contextAllocationFailed
        }
        let ctxBox = JSContextBox(ctx)
        let session = TSXRuntimeSession(
            sessionId: sessionId,
            queue: queue,
            ctxBox: ctxBox,
            onClose: callbacks.onClose
        )

        let propsJSON = JSONValue.object(props)
        let defaultTitle = self.defaultTitle
        let transpiler = self.transpiler

        queue.async { [weak self, weak session] in
            guard let self, let session, let ctx = ctxBox.ctx else { return }

            ctx.exceptionHandler = { _, exc in
                let msg = exc?.toString() ?? "Unknown JavaScript exception"
                callbacks.onError(msg)
            }

            // 1. Console capture
            let consoleFn: @convention(block) (String, String) -> Void = { level, msg in
                callbacks.onConsole(TSXConsoleEntry(level: level, message: msg))
            }
            ctx.setObject(consoleFn, forKeyedSubscript: "__swiftConsole" as NSString)

            // 2. GC-safe Timers (stored in JS Map __tsxTimers; Swift only holds integer IDs)
            let scheduleTimerFn: @convention(block) (Int, Double, Bool) -> Void = { [weak session, weak self] timerId, delayMs, repeats in
                guard let self, let session, !session.isStopped else { return }
                let timer = DispatchSource.makeTimerSource(queue: self.queue)
                let delay = max(1.0, delayMs) / 1000.0
                if repeats {
                    timer.schedule(deadline: .now() + delay, repeating: delay)
                } else {
                    timer.schedule(deadline: .now() + delay)
                }
                timer.setEventHandler { [weak session] in
                    guard let session, !session.isStopped, let c = ctxBox.ctx else {
                        timer.cancel()
                        return
                    }
                    if !repeats {
                        session.cancelTimer(id: timerId)
                    }
                    if let fire = c.objectForKeyedSubscript("__tsxFireTimer"), !fire.isUndefined {
                        fire.call(withArguments: [timerId, repeats])
                    }
                }
                session.registerTimer(id: timerId, timer: timer)
                timer.resume()
            }
            ctx.setObject(scheduleTimerFn, forKeyedSubscript: "__swiftScheduleTimer" as NSString)

            let cancelTimerFn: @convention(block) (Int) -> Void = { [weak session] timerId in
                session?.cancelTimer(id: timerId)
            }
            ctx.setObject(cancelTimerFn, forKeyedSubscript: "__swiftCancelTimer" as NSString)

            // 3. Host Sync & Async function bridges (GC-safe via JS Map __tsxPendingAsync)
            let callSyncFn: @convention(block) (String, JSValue?) -> Any = { [weak self] name, rawParams in
                guard let self else { return ["ok": false, "error": "Runtime deallocated"] }
                let params = JSONValue.fromAny(rawParams?.toObject()).objectValue ?? [:]
                let handler = self.lock.withLock { self.syncHandlers[name] }
                guard let handler else {
                    return ["ok": false, "error": "Host sync function '\(name)' is not registered"]
                }
                do {
                    let result = try handler(params)
                    return ["ok": true, "value": result.toAny()]
                } catch {
                    return ["ok": false, "error": error.localizedDescription]
                }
            }
            ctx.setObject(callSyncFn, forKeyedSubscript: "__swiftHostCallSync" as NSString)

            let callAsyncFn: @convention(block) (Int, String, JSValue?) -> Void = { [weak self, weak session] callId, name, rawParams in
                guard let self, let session else { return }
                let params = JSONValue.fromAny(rawParams?.toObject()).objectValue ?? [:]
                let (asyncHandler, syncHandler) = self.lock.withLock { (self.asyncHandlers[name], self.syncHandlers[name]) }
                if let asyncHandler {
                    Task.detached { [weak self, weak session] in
                        do {
                            let value = try await asyncHandler(params)
                            self?.resolveAsync(session: session, ctxBox: ctxBox, callId: callId, ok: true, payload: value)
                        } catch {
                            self?.resolveAsync(session: session, ctxBox: ctxBox, callId: callId, ok: false, payload: .string(error.localizedDescription))
                        }
                    }
                } else if let syncHandler {
                    do {
                        let value = try syncHandler(params)
                        self.resolveAsync(session: session, ctxBox: ctxBox, callId: callId, ok: true, payload: value)
                    } catch {
                        self.resolveAsync(session: session, ctxBox: ctxBox, callId: callId, ok: false, payload: .string(error.localizedDescription))
                    }
                } else {
                    self.resolveAsync(session: session, ctxBox: ctxBox, callId: callId, ok: false, payload: .string("Host function '\(name)' is not registered"))
                }
            }
            ctx.setObject(callAsyncFn, forKeyedSubscript: "__swiftHostCallAsync" as NSString)

            // 4. UI Transport bridge (open / commit / toast / close)
            let uiOpenFn: @convention(block) (Int, JSValue?) -> Void = { [weak session] callId, rawSpec in
                guard let session else { return }
                session.setOpenCallId(callId)
                let spec = JSONValue.fromAny(rawSpec?.toObject()).objectValue ?? [:]
                let sid = spec["sessionId"]?.stringValue ?? session.sessionId
                let title = spec["title"]?.stringValue ?? defaultTitle
                let ops = UIOp.decodeList(from: spec["initialOps"])
                callbacks.onOpen(sid, title, ops)
            }
            ctx.setObject(uiOpenFn, forKeyedSubscript: "__swiftUIOpen" as NSString)

            let uiCommitFn: @convention(block) (String, JSValue?) -> Void = { sid, rawOps in
                let ops = UIOp.decodeList(from: JSONValue.fromAny(rawOps?.toObject()))
                if !ops.isEmpty {
                    callbacks.onCommitOps(sid, ops)
                }
            }
            ctx.setObject(uiCommitFn, forKeyedSubscript: "__swiftUICommit" as NSString)

            let uiToastFn: @convention(block) (String, JSValue?) -> Void = { sid, rawOpts in
                let obj = JSONValue.fromAny(rawOpts?.toObject()).objectValue ?? [:]
                let toast = TSXToastMessage(
                    style: obj["style"]?.stringValue ?? "success",
                    title: obj["title"]?.stringValue ?? "",
                    message: obj["message"]?.stringValue ?? ""
                )
                callbacks.onToast(sid, toast)
            }
            ctx.setObject(uiToastFn, forKeyedSubscript: "__swiftUIToast" as NSString)

            let uiCloseFn: @convention(block) (String, JSValue?) -> Void = { [weak session] _, rawResult in
                let res = JSONValue.fromAny(rawResult?.toObject())
                session?.completeAndStop(result: res)
            }
            ctx.setObject(uiCloseFn, forKeyedSubscript: "__swiftUIClose" as NSString)

            // 5. Module loader (built-in "swiftui-tsx", virtual modules, relative .ts/.tsx/.js/.json files)
            let resolveModuleFn: @convention(block) (String, String) -> Any = { [weak self] specifier, fromDir in
                guard let self else { return ["ok": false, "error": "Runtime deallocated"] }
                if specifier == "swiftui-tsx" || specifier == "swiftui-tsx/ui" || specifier == "swiftui-tsx/palette" {
                    return ["ok": true, "id": "swiftui-tsx", "format": "js", "code": TSXReconcilerJS.source, "dir": fromDir]
                }
                if let virt = self.lock.withLock({ self.virtualModules[specifier] }) {
                    let code = (try? transpiler.transpileIfNeeded(source: virt, filename: specifier + ".tsx")) ?? virt
                    return ["ok": true, "id": "virtual:" + specifier, "format": "js", "code": code, "dir": fromDir]
                }
                if specifier.hasPrefix(".") || specifier.hasPrefix("/") {
                    let base = fromDir.isEmpty ? baseDir : URL(fileURLWithPath: fromDir)
                    guard let resolved = Self.resolveLocalFile(specifier: specifier, baseDir: base) else {
                        return ["ok": false, "error": "Cannot resolve module '\(specifier)'"]
                    }
                    guard let raw = try? String(contentsOf: resolved, encoding: .utf8) else {
                        return ["ok": false, "error": "Failed to read module '\(resolved.path)'"]
                    }
                    if resolved.pathExtension.lowercased() == "json" {
                        return ["ok": true, "id": resolved.path, "format": "json", "code": raw, "dir": resolved.deletingLastPathComponent().path]
                    }
                    do {
                        let js = try transpiler.transpileIfNeeded(source: raw, filename: resolved.path, fileURL: resolved)
                        return ["ok": true, "id": resolved.path, "format": "js", "code": js, "dir": resolved.deletingLastPathComponent().path]
                    } catch {
                        return ["ok": false, "error": error.localizedDescription]
                    }
                }
                return ["ok": false, "error": "Module '\(specifier)' is not registered"]
            }
            ctx.setObject(resolveModuleFn, forKeyedSubscript: "__swiftResolveModule" as NSString)

            // 6. Bootstrap JS environment
            ctx.setObject(sessionId, forKeyedSubscript: "__tsxDefaultSessionId" as NSString)
            ctx.setObject(defaultTitle, forKeyedSubscript: "__tsxDefaultTitle" as NSString)
            ctx.setObject(propsJSON.toAny(), forKeyedSubscript: "__tsxInitialProps" as NSString)
            ctx.setObject(baseDir?.path ?? "", forKeyedSubscript: "__tsxEntryDir" as NSString)
            ctx.setObject(filename, forKeyedSubscript: "__tsxEntryFile" as NSString)

            ctx.evaluateScript(Self.bootstrapJS)

            // 7. Evaluate user TSX script and auto-mount default export if no explicit render() occurred
            let wrapped = """
            (async () => {
              const module = { exports: {} };
              const exports = module.exports;
              const require = globalThis.__tsxMakeRequire(globalThis.__tsxEntryDir);
              const params = globalThis.__tsxInitialProps || {};
              const props = params;
              \(compiled)
              if (!globalThis.__tsxDidOpenSession && typeof globalThis.__tsxAutoMountIfExported === "function") {
                await globalThis.__tsxAutoMountIfExported(module, exports, params);
              }
            })().catch((err) => {
              const msg = err && err.message ? err.message : String(err);
              __swiftConsole("error", msg);
              if (typeof globalThis.__tsxReportFatal === "function") {
                globalThis.__tsxReportFatal(msg);
              }
            });
            """

            let reportFatal: @convention(block) (String) -> Void = { msg in
                callbacks.onError(msg)
            }
            ctx.setObject(reportFatal, forKeyedSubscript: "__tsxReportFatal" as NSString)

            ctx.evaluateScript(wrapped, withSourceURL: fileURL ?? URL(fileURLWithPath: filename))
        }

        return session
    }

    private func resolveAsync(
        session: TSXRuntimeSession?,
        ctxBox: JSContextBox,
        callId: Int,
        ok: Bool,
        payload: JSONValue
    ) {
        queue.async {
            guard let session, !session.isStopped, let ctx = ctxBox.ctx else { return }
            if let fn = ctx.objectForKeyedSubscript("__tsxResolveAsync"), !fn.isUndefined {
                fn.call(withArguments: [callId, ok, payload.toAny()])
            }
        }
    }

    private static func resolveLocalFile(specifier: String, baseDir: URL?) -> URL? {
        let fm = FileManager.default
        let candidate: URL
        if specifier.hasPrefix("/") {
            candidate = URL(fileURLWithPath: specifier)
        } else if let baseDir {
            candidate = baseDir.appendingPathComponent(specifier).standardizedFileURL
        } else {
            return nil
        }

        var isDir: ObjCBool = false
        if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue {
            return candidate
        }
        let exts = ["tsx", "ts", "jsx", "js", "json"]
        for ext in exts {
            let withExt = URL(fileURLWithPath: candidate.path + "." + ext)
            if fm.fileExists(atPath: withExt.path, isDirectory: &isDir), !isDir.boolValue {
                return withExt
            }
        }
        if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
            for ext in exts {
                let idx = candidate.appendingPathComponent("index." + ext)
                if fm.fileExists(atPath: idx.path) {
                    return idx
                }
            }
        }
        return nil
    }

    private static let bootstrapJS: String = #"""
    (() => {
      function formatArgs(args) {
        return Array.from(args).map((a) => {
          if (typeof a === "string") return a;
          try { return JSON.stringify(a); } catch { return String(a); }
        }).join(" ");
      }
      globalThis.console = {
        log: (...args) => __swiftConsole("log", formatArgs(args)),
        info: (...args) => __swiftConsole("info", formatArgs(args)),
        warn: (...args) => __swiftConsole("warn", formatArgs(args)),
        error: (...args) => __swiftConsole("error", formatArgs(args))
      };

      // GC-safe async callback registry (JS-owned Map, Swift holds integer IDs only)
      let __nextAsyncId = 1;
      const __pendingAsync = new Map();
      globalThis.__tsxPendingAsync = __pendingAsync;
      globalThis.__tsxResolveAsync = function(id, ok, valueOrError) {
        const entry = __pendingAsync.get(id);
        if (!entry) return;
        __pendingAsync.delete(id);
        if (ok) entry.resolve(valueOrError);
        else entry.reject(new Error(String(valueOrError || "Async call failed")));
      };

      // GC-safe timers registry
      let __nextTimerId = 1;
      const __timers = new Map();
      globalThis.__tsxTimers = __timers;
      globalThis.__tsxFireTimer = function(id, repeats) {
        const fn = __timers.get(id);
        if (!fn) return;
        if (!repeats) __timers.delete(id);
        try { fn(); } catch (err) { console.error("Timer error:", err && err.message ? err.message : String(err)); }
      };
      globalThis.setTimeout = function(fn, ms) {
        const id = __nextTimerId++;
        __timers.set(id, typeof fn === "function" ? fn : () => {});
        __swiftScheduleTimer(id, Number(ms) || 0, false);
        return id;
      };
      globalThis.clearTimeout = function(id) {
        __timers.delete(id);
        __swiftCancelTimer(Number(id) || 0);
      };
      globalThis.setInterval = function(fn, ms) {
        const id = __nextTimerId++;
        __timers.set(id, typeof fn === "function" ? fn : () => {});
        __swiftScheduleTimer(id, Math.max(16, Number(ms) || 16), true);
        return id;
      };
      globalThis.clearInterval = globalThis.clearTimeout;

      // Host scripting bridge
      globalThis.host = {
        call: (name, params) => new Promise((resolve, reject) => {
          const id = __nextAsyncId++;
          __pendingAsync.set(id, { resolve, reject });
          __swiftHostCallAsync(id, String(name), params || {});
        }),
        callSync: (name, params) => {
          const res = __swiftHostCallSync(String(name), params || {});
          if (!res || !res.ok) throw new Error((res && res.error) || ("Host call failed: " + name));
          return res.value;
        }
      };

      // UI Host transport
      globalThis.__tsxDidOpenSession = false;
      globalThis.__tsxHost = {
        defaultTitle: () => globalThis.__tsxDefaultTitle || "SwiftUITSX",
        open: (spec) => new Promise((resolve, reject) => {
          globalThis.__tsxDidOpenSession = true;
          const id = __nextAsyncId++;
          __pendingAsync.set(id, { resolve, reject });
          const enriched = Object.assign({}, spec || {}, {
            sessionId: (spec && spec.sessionId) || globalThis.__tsxDefaultSessionId
          });
          __swiftUIOpen(id, enriched);
        }),
        commit: (sessionId, ops) => __swiftUICommit(String(sessionId || ""), ops || []),
        toast: (sessionId, opts) => __swiftUIToast(String(sessionId || ""), opts || {}),
        close: (sessionId, result) => __swiftUIClose(String(sessionId || ""), result === undefined ? null : result)
      };

      // CommonJS module loader
      const __moduleCache = Object.create(null);
      function makeRequire(fromDir) {
        return function require(specifier) {
          const res = __swiftResolveModule(String(specifier), String(fromDir || ""));
          if (!res || !res.ok) {
            throw new Error((res && res.error) || ("Cannot find module " + specifier));
          }
          if (__moduleCache[res.id]) return __moduleCache[res.id].exports;
          const mod = { exports: {} };
          __moduleCache[res.id] = mod;
          if (res.format === "json") {
            mod.exports = JSON.parse(res.code);
            return mod.exports;
          }
          const fn = new Function("module", "exports", "require", res.code);
          fn(mod, mod.exports, makeRequire(res.dir || fromDir));
          return mod.exports;
        };
      }
      globalThis.__tsxMakeRequire = makeRequire;

      // Preload built-in TSX reconciler so __tsxJSX / __tsxFragment are immediately available
      makeRequire("")("swiftui-tsx");
    })();
    """#
}
