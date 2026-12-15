import CryptoKit
import Foundation
@preconcurrency import JavaScriptCore
import SwiftUITSXCore

public struct TSXTranspilerOptions: Sendable, Equatable {
    public var cacheDirectory: URL?
    public var jsxPragma: String
    public var jsxFragmentPragma: String
    public var cacheVersion: String

    public init(
        cacheDirectory: URL? = nil,
        jsxPragma: String = "__tsxJSX",
        jsxFragmentPragma: String = "__tsxFragment",
        cacheVersion: String = "v1"
    ) {
        self.cacheDirectory = cacheDirectory
        self.jsxPragma = jsxPragma
        self.jsxFragmentPragma = jsxFragmentPragma
        self.cacheVersion = cacheVersion
    }
}

/// In-process zero-dependency TypeScript / TSX transpiler backed by bundled pure-JS Sucrase
/// running in a dedicated JavaScriptCore context, with optional atomic disk caching.
public final class TSXTranspiler: @unchecked Sendable {
    public static let shared = TSXTranspiler()

    private let lock = NSLock()
    private var jscContext: JSContext?
    public let options: TSXTranspilerOptions

    public init(options: TSXTranspilerOptions = TSXTranspilerOptions()) {
        self.options = options
    }

    public static func needsTranspile(filename: String) -> (needed: Bool, isJSX: Bool) {
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "tsx", "jsx":
            return (true, true)
        case "ts", "mts", "cts":
            return (true, false)
        default:
            return (false, false)
        }
    }

    /// Transpiles TypeScript / JSX source to CommonJS if filename has a .ts/.tsx/.jsx extension.
    /// Uses (path, pragma, mtime, size) disk cache when cacheDirectory & fileURL are present.
    public func transpileIfNeeded(source: String, filename: String, fileURL: URL? = nil) throws -> String {
        try transpileIfNeededWithStats(source: source, filename: filename, fileURL: fileURL).code
    }

    /// Transpiles TypeScript / JSX source and returns compilation duration and disk-cache hit telemetry.
    public func transpileIfNeededWithStats(
        source: String,
        filename: String,
        fileURL: URL? = nil
    ) throws -> (code: String, durationMs: Int, cacheHit: Bool) {
        let check = Self.needsTranspile(filename: filename)
        guard check.needed else { return (source, 0, true) }

        let started = Date()
        let resolvedURL: URL? = {
            if let fileURL { return fileURL }
            if filename.hasPrefix("/") && FileManager.default.fileExists(atPath: filename) {
                return URL(fileURLWithPath: filename)
            }
            return nil
        }()

        let cacheURL = resolvedURL.flatMap { cacheFileURL(for: $0) }
        if let cacheURL, let cached = try? String(contentsOf: cacheURL, encoding: .utf8), !cached.isEmpty {
            let elapsed = max(0, Int(Date().timeIntervalSince(started) * 1000))
            return (cached, elapsed, true)
        }

        let compiled = try runSucrase(source: source, filename: filename, isJSX: check.isJSX)

        if let cacheURL, let cacheDir = options.cacheDirectory {
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            let tmp = cacheDir.appendingPathComponent(".\(UUID().uuidString).tmp")
            if let data = compiled.data(using: .utf8) {
                try? data.write(to: tmp, options: .atomic)
                if FileManager.default.fileExists(atPath: cacheURL.path) {
                    _ = try? FileManager.default.replaceItemAt(cacheURL, withItemAt: tmp)
                } else {
                    try? FileManager.default.moveItem(at: tmp, to: cacheURL)
                }
            }
        }
        let elapsed = max(0, Int(Date().timeIntervalSince(started) * 1000))
        return (compiled, elapsed, false)
    }

    private func cacheFileURL(for fileURL: URL) -> URL? {
        guard let cacheDir = options.cacheDirectory else { return nil }
        let realPath = fileURL.resolvingSymlinksInPath().path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: realPath),
              let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970,
              let size = (attrs[.size] as? NSNumber)?.uint64Value else {
            return nil
        }
        let keyInput = "\(realPath)|\(options.jsxPragma)|\(options.jsxFragmentPragma)"
        let digest = SHA256.hash(data: Data(keyInput.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        let mtimeMs = Int64((mtime * 1000.0).rounded())
        return cacheDir.appendingPathComponent("\(options.cacheVersion)-\(hex)-\(mtimeMs)-\(size).cjs")
    }

    private func runSucrase(source: String, filename: String, isJSX: Bool) throws -> String {
        try lock.withLock {
            let ctx = try ensureContextLocked()
            var excMessage: String?
            ctx.exceptionHandler = { _, exc in
                excMessage = exc?.toString() ?? "Unknown transpiler error"
            }
            let result: JSValue?
            if let fn = ctx.objectForKeyedSubscript("__tsxTranspile"), !fn.isUndefined {
                result = fn.call(withArguments: [source, filename, isJSX, options.jsxPragma, options.jsxFragmentPragma])
            } else if let legacy = ctx.objectForKeyedSubscript("__bttTranspileTSX"), !legacy.isUndefined {
                result = legacy.call(withArguments: [source, filename, isJSX])
            } else {
                throw NSError(domain: "SwiftUITSXTranspiler", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "Bundled TS/TSX transpiler function missing"
                ])
            }
            if let err = excMessage {
                throw NSError(domain: "SwiftUITSXTranspiler", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "TypeScript/TSX syntax error in \(filename): \(err)"
                ])
            }
            guard let result, !result.isUndefined, let code = result.toString() else {
                throw NSError(domain: "SwiftUITSXTranspiler", code: 4, userInfo: [
                    NSLocalizedDescriptionKey: "Transpiler returned empty output for \(filename)"
                ])
            }
            return code
        }
    }

    private func ensureContextLocked() throws -> JSContext {
        if let existing = jscContext {
            return existing
        }
        guard let url = Self.locateTranspilerBundle(),
              let script = try? String(contentsOf: url, encoding: .utf8) else {
            throw NSError(domain: "SwiftUITSXTranspiler", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Bundled transpiler.js resource not found"
            ])
        }
        guard let ctx = JSContext() else {
            throw NSError(domain: "SwiftUITSXTranspiler", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Failed to allocate JavaScriptCore context for transpiler"
            ])
        }
        var initErr: String?
        ctx.exceptionHandler = { _, exc in
            initErr = exc?.toString() ?? "Transpiler bootstrap failed"
        }
        ctx.evaluateScript(script)
        if let initErr {
            throw NSError(domain: "SwiftUITSXTranspiler", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Failed to initialize TS/TSX transpiler: \(initErr)"
            ])
        }
        jscContext = ctx
        return ctx
    }

    public static func locateTranspilerBundle() -> URL? {
        let fm = FileManager.default
        if let url = Bundle.module.url(forResource: "transpiler", withExtension: "js"),
           fm.fileExists(atPath: url.path) {
            return url
        }
        let execDir = URL(fileURLWithPath: CommandLine.arguments[0])
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()
        var candidates: [URL] = [
            execDir.appendingPathComponent("swiftui-tsx_SwiftUITSXRuntime.bundle/transpiler.js"),
            execDir.deletingLastPathComponent().appendingPathComponent("Resources/swiftui-tsx_SwiftUITSXRuntime.bundle/transpiler.js"),
            execDir.deletingLastPathComponent().appendingPathComponent("Resources/transpiler.js")
        ]
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("swiftui-tsx_SwiftUITSXRuntime.bundle/transpiler.js"))
            candidates.append(resURL.appendingPathComponent("transpiler.js"))
        }
        for c in candidates where fm.fileExists(atPath: c.path) {
            return c
        }
        return nil
    }
}
