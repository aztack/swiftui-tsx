import Foundation
import SwiftUITSXCore
import SwiftUITSXRuntime
import Testing

@Suite("SwiftUITSXRuntime Tests")
struct SwiftUITSXRuntimeTests {
    @Test("TSXTranspiler compiles TS/TSX with custom pragma and invalidates disk cache on file change")
    func transpilerCacheAndPragmas() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("stsx-cache-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let cacheDir = tmpDir.appendingPathComponent("cache", isDirectory: true)
        let srcFile = tmpDir.appendingPathComponent("sample.tsx")
        let source1 = """
        interface Props { label: string }
        export default function Demo(p: Props) { return <VStack><Text>{p.label}</Text></VStack>; }
        """
        try source1.write(to: srcFile, atomically: true, encoding: .utf8)

        let defaultTranspiler = TSXTranspiler(options: TSXTranspilerOptions(cacheDirectory: cacheDir))
        let first = try defaultTranspiler.transpileIfNeededWithStats(source: source1, filename: srcFile.path, fileURL: srcFile)
        #expect(first.cacheHit == false)
        #expect(first.code.contains("__tsxJSX(VStack"))
        #expect(!first.code.contains("interface Props"))

        let second = try defaultTranspiler.transpileIfNeededWithStats(source: source1, filename: srcFile.path, fileURL: srcFile)
        #expect(second.cacheHit == true)
        #expect(second.code == first.code)

        // Different pragma must not collide in the same cache directory
        let customPragmaTranspiler = TSXTranspiler(options: TSXTranspilerOptions(
            cacheDirectory: cacheDir,
            jsxPragma: "__customJSX",
            jsxFragmentPragma: "__customFrag"
        ))
        let customOut = try customPragmaTranspiler.transpileIfNeededWithStats(source: source1, filename: srcFile.path, fileURL: srcFile)
        #expect(customOut.cacheHit == false)
        #expect(customOut.code.contains("__customJSX(VStack"))

        // Updating file invalidates disk cache
        let source2 = """
        export default function Demo() { return <VStack><Text>Changed Content Here</Text></VStack>; }
        """
        try source2.write(to: srcFile, atomically: true, encoding: .utf8)
        let third = try defaultTranspiler.transpileIfNeededWithStats(source: source2, filename: srcFile.path, fileURL: srcFile)
        #expect(third.cacheHit == false)
        #expect(third.code.contains("Changed Content Here"))

        // Plain JS passes through untouched
        let plain = try defaultTranspiler.transpileIfNeededWithStats(source: "const x = 1;", filename: "plain.js")
        #expect(plain.code == "const x = 1;")
        #expect(plain.cacheHit == true)

        // Broken TSX reports syntax error
        #expect(throws: Error.self) {
            _ = try defaultTranspiler.transpileIfNeeded(source: "export default () => <VStack><Text>", filename: "broken.tsx")
        }
    }

    @Test("In-process TSXRuntime mounts Canvas TSX, handles useState delta ops, useEffect cleanup, and useNavigation")
    func inProcessCanvasHooksAndNavigation() async throws {
        let runtime = TSXRuntime(defaultTitle: "TestApp")
        let source = """
        import { VStack, HStack, Card, Text, Button, Badge, useState, useEffect, useMemo, useRef, useNavigation, showToast } from "swiftui-tsx";

        function DetailScreen({ count }: { count: number }) {
          const nav = useNavigation();
          return (
            <VStack>
              <Text value={"Detail:" + count} />
              <Button title="Back" onClick={() => nav.pop()} />
            </VStack>
          );
        }

        export default function CounterApp() {
          const [count, setCount] = useState(1);
          const nav = useNavigation();
          const renderRef = useRef(0);
          renderRef.current += 1;
          const doubled = useMemo(() => count * 2, [count]);

          useEffect(() => {
            console.log("mounted:" + count);
            return () => { console.log("cleanup:" + count); };
          }, [count]);

          return (
            <VStack spacing={12}>
              <Card title="Counter" header={<Badge text={"x2=" + doubled} />}>
                <Text value={"Count:" + count} />
                <HStack>
                  <Button title="Inc" onClick={() => { setCount((c) => c + 1); showToast({ title: "Incremented" }); }} />
                  <Button title="Open Detail" onClick={() => nav.push(<DetailScreen count={count} />)} />
                </HStack>
              </Card>
            </VStack>
          );
        }
        """

        let session = try await runtime.renderHeadless(source: source, filename: "counter.tsx")
        defer { session.stop() }

        #expect(session.errors.isEmpty)
        #expect(session.rootNode?.type == "VStack")
        let card = session.findFirst(type: "Card")
        #expect(card != nil)
        #expect(session.store.slotNode("header", of: card!.id)?.stringProp("text") == "x2=2")

        let countTextBefore = session.findAll(type: "Text").first(where: { $0.stringProp("value") == "Count:1" })
        #expect(countTextBefore != nil)
        let opsBefore = session.opsHistory.count

        // Click "Inc" button -> minimal delta updateProps (not full tree recreation)
        let incBtn = session.findAll(type: "Button").first(where: { $0.stringProp("title") == "Inc" })!
        await session.dispatchEvent(nodeId: incBtn.id, event: "onClick")

        let countTextAfter = session.store.node(countTextBefore!.id)
        #expect(countTextAfter?.stringProp("value") == "Count:2")
        #expect(session.store.slotNode("header", of: card!.id)?.stringProp("text") == "x2=4")
        #expect(session.toasts.last?.title == "Incremented")

        let deltaOps = Array(session.opsHistory.dropFirst(opsBefore))
        #expect(deltaOps.contains(where: { if case .updateProps = $0 { return true }; return false }))
        #expect(!deltaOps.contains(where: { if case .create = $0 { return true }; return false }))

        // Push Detail screen via useNavigation
        let detailBtn = session.findAll(type: "Button").first(where: { $0.stringProp("title") == "Open Detail" })!
        await session.dispatchEvent(nodeId: detailBtn.id, event: "onClick")
        #expect(session.store.canPop == true)
        #expect(session.findAll(type: "Text").contains(where: { $0.stringProp("value") == "Detail:2" }))

        // Pop back to root
        let backBtn = session.findAll(type: "Button").first(where: { $0.stringProp("title") == "Back" })!
        await session.dispatchEvent(nodeId: backBtn.id, event: "onClick")
        #expect(session.store.canPop == false)

        // Stop session and confirm useEffect cleanup ran
        session.stop()
        try? await Task.sleep(for: .milliseconds(25))
        #expect(session.consoleLogs.contains(where: { $0.message == "cleanup:2" }))
    }

    @Test("In-process TSXRuntime bridges sync/async Swift host functions, virtual modules, timers, and custom components")
    func hostFunctionsVirtualModulesTimersAndCustomComponents() async throws {
        let runtime = TSXRuntime(defaultTitle: "HostBridgeTest")
        runtime.registerFunction("appVersion", doc: TSXHostFunctionDoc(name: "appVersion", returnType: "string", description: "App version", isAsync: false)) { _ in
            .string("2.4.0")
        }
        runtime.registerAsyncFunction("computeGreeting", doc: TSXHostFunctionDoc(name: "computeGreeting", paramsType: "{ name: string }", returnType: "{ greeting: string }", description: "Async greeting", isAsync: true)) { params in
            try? await Task.sleep(for: .milliseconds(10))
            let name = params["name"]?.stringValue ?? "World"
            return .object(["greeting": .string("Hello, \(name)!")])
        }
        runtime.registerModule("myapp/widgets", source: """
        import { defineHostComponent } from "swiftui-tsx";
        export const Sparkline = defineHostComponent("Sparkline");
        export const TAG = "v-mod";
        """)
        runtime.registerComponentDoc(TSXCustomComponentDoc(name: "Sparkline", propsInterface: "{ points: number[] }", description: "Custom SwiftUI chart"))

        let dts = runtime.generateTypeDefinitions()
        #expect(dts.contains("computeGreeting"))
        #expect(dts.contains("appVersion"))
        #expect(dts.contains("export const Sparkline"))

        let source = """
        import { VStack, Text, Button, callHost, callHostSync, useState, useEffect, closeWindow } from "swiftui-tsx";
        import { Sparkline, TAG } from "myapp/widgets";

        export default function BridgeDemo({ props }: { props: { user?: string } }) {
          const ver = callHostSync("appVersion");
          const [greeting, setGreeting] = useState("loading");
          const [ticked, setTicked] = useState(false);

          useEffect(() => {
            let active = true;
            callHost("computeGreeting", { name: props.user || "Guest" }).then((res: any) => {
              if (active) setGreeting(res.greeting);
            });
            const tid = setTimeout(() => setTicked(true), 15);
            return () => { active = false; clearTimeout(tid); };
          }, []);

          return (
            <VStack>
              <Text value={ver + ":" + TAG + ":" + greeting + ":" + (ticked ? "tick" : "wait")} />
              <Sparkline points={[1, 3, 2, 5]} />
              <Button title="Done" onClick={() => closeWindow({ done: true })} />
            </VStack>
          );
        }
        """

        let session = try await runtime.renderHeadless(
            source: source,
            filename: "bridge.tsx",
            props: ["user": .string("Aztack")],
            settleMs: 80
        )
        defer { session.stop() }

        #expect(session.errors.isEmpty)
        let textVal = session.findFirst(type: "Text")?.stringProp("value")
        #expect(textVal == "2.4.0:v-mod:Hello, Aztack!:tick")
        let spark = session.findFirst(type: "Sparkline")
        #expect(spark?.props["points"]?.arrayValue?.count == 4)

        let doneBtn = session.findFirst(type: "Button")!
        await session.dispatchEvent(nodeId: doneBtn.id, event: "onClick")
        #expect(session.isClosed == true)
        #expect(session.closedResult?.objectValue?["done"]?.boolValue == true)
    }

    @Test("In-process TSXRuntime resolves relative .tsx imports from disk")
    func relativeFileImports() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("stsx-mod-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let helperURL = tmpDir.appendingPathComponent("Header.tsx")
        try """
        import { Text } from "swiftui-tsx";
        export function Header({ title }: { title: string }) {
          return <Text value={"HDR:" + title} />;
        }
        """.write(to: helperURL, atomically: true, encoding: .utf8)

        let entryURL = tmpDir.appendingPathComponent("Main.tsx")
        let entrySource = """
        import { VStack } from "swiftui-tsx";
        import { Header } from "./Header";
        export default function Main() {
          return <VStack><Header title="LocalImport" /></VStack>;
        }
        """
        try entrySource.write(to: entryURL, atomically: true, encoding: .utf8)

        let runtime = TSXRuntime()
        let session = try await runtime.renderHeadless(source: entrySource, filename: entryURL.path, fileURL: entryURL)
        defer { session.stop() }

        #expect(session.errors.isEmpty)
        #expect(session.findFirst(type: "Text")?.stringProp("value") == "HDR:LocalImport")
    }

    @Test("Bundled Examples/DemoApp TSX files compile and mount headlessly without errors")
    func exampleTSXScriptsMountCleanly() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let canvasURL = repoRoot.appendingPathComponent("Examples/DemoApp/CanvasDashboard.tsx")
        let paletteURL = repoRoot.appendingPathComponent("Examples/DemoApp/CommandPaletteDemo.tsx")

        let runtime = TSXRuntime(defaultTitle: "Examples")
        runtime.registerAsyncFunction("pingRepo") { params in
            .object(["message": .string("Pong " + (params["name"]?.stringValue ?? ""))])
        }

        let canvasSrc = try String(contentsOf: canvasURL, encoding: .utf8)
        let canvasSess = try await runtime.renderHeadless(source: canvasSrc, filename: canvasURL.path, fileURL: canvasURL)
        defer { canvasSess.stop() }
        #expect(canvasSess.errors.isEmpty)
        #expect(canvasSess.rootNode?.type == "VStack")
        #expect(canvasSess.findAll(type: "Card").count == 2)
        #expect(!canvasSess.dumpTree().isEmpty)

        let paletteSrc = try String(contentsOf: paletteURL, encoding: .utf8)
        let paletteSess = try await runtime.renderHeadless(source: paletteSrc, filename: paletteURL.path, fileURL: paletteURL)
        defer { paletteSess.stop() }
        #expect(paletteSess.errors.isEmpty)
        #expect(paletteSess.rootNode?.type == "List")
        #expect(paletteSess.findAll(type: "List.Item").count == 3)

        let galleryURL = repoRoot.appendingPathComponent("Examples/DemoApp/ComponentGallery.tsx")
        let gallerySrc = try String(contentsOf: galleryURL, encoding: .utf8)
        let gallerySess = try await runtime.renderHeadless(source: gallerySrc, filename: galleryURL.path, fileURL: galleryURL)
        defer { gallerySess.stop() }
        #expect(gallerySess.errors.isEmpty)
        #expect(gallerySess.findFirst(type: "Tabs") != nil)
        #expect(gallerySess.findFirst(type: "ShortcutRecorder") != nil)
        #expect(gallerySess.findFirst(type: "WaterfallBar") != nil)
        #expect(gallerySess.findFirst(type: "CodeBlock") != nil)
        #expect(gallerySess.findFirst(type: "KeyValueList") != nil)
        #expect(gallerySess.findFirst(type: "StatusBanner") != nil)
        #expect(gallerySess.findFirst(type: "DataTable") != nil)
        #expect(gallerySess.findFirst(type: "StatCard") != nil)
        #expect(gallerySess.findFirst(type: "SettingRow") != nil)
        #expect(gallerySess.findFirst(type: "SplitView") != nil)
    }
}
