# AI Integration Prompt — Integrating `swiftui-tsx` into a macOS App

> **How to use this document**
> Paste either the raw URL of this file (`https://raw.githubusercontent.com/aztack/swiftui-tsx/main/docs/ai-integration-prompt.md`) or the prompt block below into your AI coding assistant (Codex, Claude Code, Cursor, etc.) inside your target macOS SwiftUI project.

---

## Copy-Paste Integration Prompt

```markdown
Please integrate `swiftui-tsx` (https://github.com/aztack/swiftui-tsx) into this macOS SwiftUI application so the app supports AI-authored / user-authored TypeScript + TSX native UI scripts.

### 1. Package Dependency
- Add SwiftPM dependency:
  `.package(url: "https://github.com/aztack/swiftui-tsx.git", branch: "main")`
  (or local `.package(path: "../swiftui-tsx")` during local development).
- Link `SwiftUITSX` (for general embedded SwiftUI Canvas views + in-process scripting runtime) and optionally `SwiftUITSXPalette` (if the app needs Raycast-style command palettes, searchable Lists, Detail views, Forms, or floating panels).
- If this project uses a custom `.app` bundling script instead of Xcode, ensure `swiftui-tsx_SwiftUITSXRuntime.bundle` from `swift build --show-bin-path` is copied into `MyApp.app/Contents/Resources/` so `TSXTranspiler` can locate `transpiler.js`.

### 2. Create a Host Scripting Runtime
Create a single app-owned runtime manager (e.g. `AppTSXRuntime.swift`):
1. Instantiate `TSXRuntime(transpiler: TSXTranspiler(options: .init(cacheDirectory: <appCacheDir>)), defaultTitle: "<AppName>")`.
2. Audit the app's existing domain services and expose a small, safe set of host functions via:
   - `runtime.registerFunction("name", doc: TSXHostFunctionDoc(...)) { params in ... }` (synchronous)
   - `runtime.registerAsyncFunction("name", doc: TSXHostFunctionDoc(...)) { params in ... }` (async)
   Always provide `TSXHostFunctionDoc` so `.d.ts` generation stays authoritative.
3. First leverage the built-in Canvas primitives and `TSXCommonComponentKit` (`ShortcutBadge`, `ShortcutRecorder`, `StatusBanner`, `WaterfallBar`, `CodeBlock`, `KeyValueList`, `Tabs`, `SplitView`, `StatCard`, `SearchField`, `SettingRow`, `DataTable`, `Disclosure`, `TagList`). If the app needs custom native SwiftUI views (or to convert a user screenshot/wireframe into a component), follow `docs/ai-component-authoring-guide.md` and register them in (charts, canvases, editors, domain cards), register them in `ComponentRendererRegistry.shared.register("MyWidget") { node, controller in AnyView(...) }` and record their props with `runtime.registerComponentDoc(...)`.
4. Add a helper or CLI/menu action that writes `runtime.generateTypeDefinitions()` to `swiftui-tsx.d.ts` in the app's scripts directory so both developers and AI agents get full TypeScript autocomplete.

### 3. Choose the Right Presentation Surface
- **Embedded inside an existing SwiftUI View (Window / Sidebar / Sheet / Popover / MenuBarExtra)**:
  Use `TSXView(source: ..., runtime: runtime)` or `TSXView(fileURL: ..., runtime: runtime)` with the **Canvas Suite** (`VStack`, `HStack`, `ZStack`, `ScrollView`, `Grid`, `Card`, `Section`, `Text`, `Button`, `TextField`, `TextArea`, `Toggle`, `Picker`, `Slider`, `Image`, `Badge`, `Progress`, `EmptyState`, `WebView`).
- **Floating Command Palette / Plugin Window**:
  Use `TSXPaletteUIService` (`await paletteService.present(source: ..., runtime: runtime)`) with the **Palette Suite** (`List`, `Detail`, `Form`, `ActionPanel`, `Action`).
  Optionally configure `TSXSessionConfiguration` for custom keyboard shortcuts or `Form.TextArea` insert menu items, and `paletteService.setNativeActionHandler` for custom paste/clipboard/editor handling.

### 4. Rules for Writing TSX Scripts Against `swiftui-tsx`
- Always `import { ... } from "swiftui-tsx";` (zero `npm install`, no React import needed).
- Export a default functional component: `export default function MyTool({ props }) { ... }` (auto-mounted by the runtime).
- Prefer semantic components and restrained layout props (`spacing`, `padding`, `alignment`, `columns`, `width`/`height`/`maxWidth`, `background`, `cornerRadius`, `font`, `weight`, `color`). Do NOT write HTML/CSS (`<div>`, `<span>`, `className`, `style={{ display: "flex" }}`) outside `<WebView html={...} />`.
- Use `callHost("fn", params)` / `callHostSync("fn", params)` (or `host.call` / `host.callSync`) for native app operations.
- Keep heavy filtering on Swift when using `<List>` (`filtering={true}` gives <1ms native Pinyin search with zero JS round-trips).
- Never pass base64 images over props; pass local file paths (`imagePath="/path/to.png"`) or SF Symbols (`Icon.Sparkles`, `"star.fill"`).

### 5. Mandatory Verification Before Finishing
1. Run `swift build` with zero warnings.
2. Add or run a headless smoke verification using `let session = try await runtime.renderHeadless(source: script)`:
   - Assert `session.errors.isEmpty`.
   - Inspect `session.dumpTree()` and dispatch key user events (`await session.dispatchEvent(nodeId: ..., event: "onClick")`) to confirm reactive delta updates and host calls succeed.
   - Always call `session.stop()` so timers and `useEffect` cleanups tear down cleanly.
```

---

## Integration Checklist (Quick Reference for Host Apps)

1. **Permissions & Sandboxing**: Only register host functions you intentionally expose to scripts. Validate all `params: [String: JSONValue]` at the Swift boundary before touching disk, network, or system services.
2. **Process Isolation Choice**:
   - Trusted / first-party / user-owned scripts → built-in in-process `TSXRuntime` (minimal overhead, simplest integration).
   - Untrusted third-party scripts requiring hard `SIGKILL` watchdogs → run `TSXTranspiler` + `TSXReconcilerJS` inside a helper subprocess and forward `UIOp` / `UISessionEvent` over stdio into `TSXSessionController` / `TSXPaletteUIService`.
3. **WebView Escape Hatch**: For rich charts, canvases, or custom HTML micro-apps, render `<WebView html={...} />` and pass a `TSXWebViewBridgeConfiguration` to `TSXView` / `TSXPaletteUIService`.
4. **Live Reloading User Scripts**: Watch your scripts directory and pass the updated `source` or reload trigger to `TSXView` (which automatically tears down the prior session and remounts cleanly).
