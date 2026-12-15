# swiftui-tsx

**Embeddable, zero-dependency TSX → Native SwiftUI rendering engine and scripting runtime for macOS (Swift 6, macOS 14+).**

`swiftui-tsx` lets any macOS SwiftUI application execute TypeScript/TSX scripts natively inside `JavaScriptCore` and render them as real SwiftUI & AppKit views via a versioned, microtask-batched incremental delta-op protocol.

It is designed specifically for **AI-assisted scripting and plugin UIs**:
- **Zero external prerequisites** — ships an in-process Sucrase TS/TSX transpiler (`transpiler.js`) with optional atomic disk caching. End users never need Node.js, Bun, or `npm install`.
- **Two composable component suites on one protocol**:
  - **Canvas Suite (`SwiftUITSX`)** — general, restrained SwiftUI primitives (`VStack`, `HStack`, `ZStack`, `ScrollView`, `Grid`, `Card`, `Section`, `Text`, `Button`, `TextField`, `TextArea`, `Toggle`, `Picker`, `Slider`, `Image`, `Badge`, `Progress`, `EmptyState`, `WebView`) that embed directly into any SwiftUI window, sidebar, sheet, popover, or `MenuBarExtra`.
  - **Palette Suite (`SwiftUITSXPalette`)** — Raycast-style command-palette UI (`List` with native Chinese Pinyin filtering & Master-Detail, `Detail` with Markdown & Metadata, `Form`, `ActionPanel`/`Action`, searchable `⌘K` popover, and warm resident floating `NSPanel` host).
- **Host extensibility** — register native Swift functions (`host.call` / `host.callSync`), custom SwiftUI components (`ComponentRendererRegistry`), and auto-generate `.d.ts` declarations so IDEs and AI coding agents write valid TSX against your app on the first try.
- **Deterministic headless verification** — run and assert TSX trees, state updates, effects, and host calls without creating any `NSWindow`.

---

## Architecture

| Module | Dependencies | Responsibilities |
|---|---|---|
| `SwiftUITSXCore` | Foundation | `JSONValue`, Protocol v1 (`UINode`, `UIOp`, `UISessionEvent`, `ReactiveUISessionStore`, `UIIconDescriptor`, `UIAccessory`), `PinyinConverter` / `TextSearchMatcher` |
| `SwiftUITSXRuntime` | Foundation, JavaScriptCore | `TSXTranspiler` (bundled Sucrase + disk cache), `TSXReconcilerJS` (JSX + Hooks + Delta-Op Reconciler), `TSXRuntime` (in-process JSC host), `TSXHeadlessSession`, `TSXTypeDefGenerator` |
| `SwiftUITSX` | SwiftUI, AppKit, WebKit | `TSXSessionController`, `ComponentRendererRegistry`, Canvas primitives, `TSXWebViewSurfaceView`, `TSXCanvasView`, drop-in `TSXView` |
| `SwiftUITSXPalette` | SwiftUI, AppKit | `TSXPaletteKit`, `List`, `Detail`, `Form`, `TSXPaletteRootView`, warm resident `StandaloneTSXPanelHost`, `TSXPaletteUIService` |

Because the wire protocol (`UIOp` + `UISessionEvent`) is transport-agnostic, ordinary apps can use the built-in in-process `TSXRuntime`, while apps requiring hard `SIGKILL` process isolation (such as `open-btt`) can drive `SwiftUITSX` / `SwiftUITSXPalette` over a subprocess IPC channel using the exact same protocol and reconciler.

---

## Installation (Swift Package Manager)

Add `swiftui-tsx` to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/aztack/swiftui-tsx.git", branch: "main")
]
```

Pick only the products you need:
- General embedded TSX views & scripting: `SwiftUITSX` (pulls in `SwiftUITSXCore` + `SwiftUITSXRuntime`)
- Command-palette / Raycast-style plugin windows: add `SwiftUITSXPalette`
- Custom subprocess runner without SwiftUI: `SwiftUITSXCore` + `SwiftUITSXRuntime`

---

## 5-Minute Quick Start

### 1. Create a runtime and expose native Swift capabilities

```swift
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore
import SwiftUITSXRuntime

let runtime = TSXRuntime(defaultTitle: "MyApp Scripts")

runtime.registerAsyncFunction(
    "getSystemSummary",
    doc: TSXHostFunctionDoc(
        name: "getSystemSummary",
        returnType: "{ cpu: number; activeTasks: number }",
        description: "Returns live app metrics"
    )
) { _ in
    .object(["cpu": .double(14.2), "activeTasks": .int(3)])
}
```

### 2. Embed a TSX script in any SwiftUI View

```swift
struct ScriptPanel: View {
    let tsx = """
    import { VStack, HStack, Card, Text, Button, Badge, callHost, useState, useEffect } from "swiftui-tsx";

    export default function MetricsCard() {
      const [metrics, setMetrics] = useState({ cpu: 0, activeTasks: 0 });

      const refresh = async () => {
        const data = await callHost<{ cpu: number; activeTasks: number }>("getSystemSummary");
        setMetrics(data);
      };

      useEffect(() => { refresh(); }, []);

      return (
        <VStack spacing={12} padding={16}>
          <Card title="Live Workspace" header={<Badge text={metrics.activeTasks + " tasks"} color="#34C759" />}>
            <HStack spacing={12}>
              <Text font="title2" weight="bold" value={metrics.cpu.toFixed(1) + "% CPU"} />
              <Button title="Refresh" variant="prominent" onClick={refresh} />
            </HStack>
          </Card>
        </VStack>
      );
    }
    """

    var body: some View {
        TSXView(source: tsx, runtime: runtime)
            .frame(minWidth: 360, minHeight: 220)
    }
}
```

### 3. Register a custom SwiftUI component

```swift
ComponentRendererRegistry.shared.register("MetricGauge") { node, _ in
    let value = node.doubleProp("value") ?? 0
    return AnyView(Gauge(value: value, in: 0...100) { Text(node.stringProp("label") ?? "") })
}
```

In TSX:
```tsx
import { defineHostComponent } from "swiftui-tsx";
const MetricGauge = defineHostComponent<{ label: string; value: number }>("MetricGauge");
```

### 4. Generate TypeScript definitions & verify headlessly (ideal for AI workflows)

```swift
let dts = runtime.generateTypeDefinitions()
// Write dts to your scripts folder or pass into your AI prompt

let session = try await runtime.renderHeadless(source: tsx)
print(session.dumpTree())
session.stop()
```

---

## Interactive Demo

Run the standalone macOS demo app (Canvas Dashboard, live TSX Playground with custom `MetricGauge` component, `.d.ts` inspector, and floating Command Palette):

```bash
cd Examples/DemoApp
swift run
```

---
## Using AI to Integrate `swiftui-tsx`

Give your AI coding agent (Codex, Claude Code, Cursor, etc.) the online integration prompt:
- **Integration Guide & Prompt**: [`docs/ai-integration-prompt.md`](docs/ai-integration-prompt.md)
- **LLM Entrypoint**: [`llms.txt`](llms.txt)
- **AI Component Authoring Handbook (Screenshot/Wireframe → Component)**: [`docs/ai-component-authoring-guide.md`](docs/ai-component-authoring-guide.md)
- **Component & Prop Reference**: [`docs/component-reference.md`](docs/component-reference.md)

Raw GitHub URL for direct AI fetching:
```
https://raw.githubusercontent.com/aztack/swiftui-tsx/main/docs/ai-integration-prompt.md
https://raw.githubusercontent.com/aztack/swiftui-tsx/main/docs/ai-component-authoring-guide.md
```

---

## Verification

```bash
swift build
swift test
```

Zero compiler warnings are required on `swift build`.

## License

MIT — see [`LICENSE`](LICENSE).
