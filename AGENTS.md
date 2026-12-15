# AGENTS.md — `swiftui-tsx`

Zero-dependency Swift 6 (`// swift-tools-version: 6.0`, macOS 14+) TSX → Native SwiftUI rendering engine and JavaScriptCore scripting library.

## Repository Map

- `Sources/SwiftUITSXCore/` — Pure Foundation: `JSONValue`, Protocol v1 (`UINode`, `UIOp`, `UISessionEvent`, `ReactiveUISessionStore`, `UIIconDescriptor`, `UIAccessory`, `TSXWebViewBridgeRequest/Response`), `PinyinConverter` & `TextSearchMatcher`.
- `Sources/SwiftUITSXRuntime/` — Foundation + JavaScriptCore: `TSXTranspiler` (+ `Resources/transpiler.js` bundled Sucrase), `TSXReconcilerJS` (JSX + Hooks + microtask-batched delta reconciler), `TSXRuntime` / `TSXRuntimeSession` (in-process JSC host), `TSXHeadlessSession`, `TSXTypeDefGenerator`.
- `Sources/SwiftUITSX/` — SwiftUI + AppKit + WebKit: `TSXSessionController`, `ComponentRendererRegistry`, `TSXImageCache` / `TSXIconView` / `TSXAsyncImageView`, Canvas primitives (`TSXCanvasComponents`), Common macOS/OpenBTT component kit (`TSXCommonComponents` / `TSXCommonComponentKit`), `TSXWebViewSurfaceView`, `TSXCanvasView`, drop-in `TSXView`.
- `Sources/SwiftUITSXPalette/` — Command-Palette / Raycast-style kit: `TSXPaletteKit`, `TSXPaletteRootView`, `TSXListSurfaceView`, `TSXDetailSurfaceView`, `TSXFormSurfaceView`, `StandaloneTSXPanelHost`, `TSXPaletteUIService`.
- `Tests/` — Swift Testing suites (`SwiftUITSXCoreTests`, `SwiftUITSXRuntimeTests`, `SwiftUITSXUITests`).
- `docs/` & `llms.txt` — AI integration prompt (`docs/ai-integration-prompt.md`) and component reference (`docs/component-reference.md`), and screenshot/wireframe component authoring guide (`docs/ai-component-authoring-guide.md`).
- `scripts/build-transpiler-bundle.sh` — Reproducible Sucrase IIFE bundler for `Resources/transpiler.js`.

## Verification Commands

```bash
swift build
swift test
```

Zero compiler warnings are required on `swift build`.

## Critical Engineering Invariants

1. **Zero Third-Party Swift Dependencies**: Keep `Package.swift` strictly dependency-free (Foundation, CryptoKit, JavaScriptCore, AppKit, SwiftUI, ImageIO, WebKit only).
2. **GC-Safe JSC Async & Timer Bridge**: Never hold Promise `resolve`/`reject` or timer callbacks from Swift via `JSManagedValue` owned by `JSContext`. Store pending callbacks in JS-owned `Map`s (`__tsxPendingAsync`, `__tsxTimers`) and resolve from Swift by integer ID via `__tsxResolveAsync` / `__tsxFireTimer`.
3. **Host-Agnostic Core**: Never hardcode host-application concepts (such as OpenBTT plugin settings, `btt` globals, or specific template placeholder strings) inside `SwiftUITSXCore`, `SwiftUITSXRuntime`, `SwiftUITSX`, or `SwiftUITSXPalette`. Inject host specifics through `TSXRuntime.registerFunction`, `TSXSessionConfiguration`, `TSXWebViewBridgeConfiguration`, and `ComponentRendererRegistry`.
4. **Borderless `NSPanel` & Segmented Picker Safety**: Always set `NSHostingView.sizingOptions = []` and `panel.hidesOnDeactivate = false` on standalone floating panels (`StandaloneTSXPanelHost`), and apply `.fixedSize()` to `.pickerStyle(.segmented)` controls to prevent macOS layout oscillation.
5. **Non-Persistent `WKWebView` & Full Teardown**: `TSXWebViewSurfaceView` must always use `WKWebsiteDataStore.nonPersistent()`, `WeakTSXWKMessageHandler`, and complete handler/script cleanup in `dismantleNSView`.
6. **App Bundle Resource Discovery**: When host apps bundle binaries into a `.app`, they must copy `swiftui-tsx_SwiftUITSXRuntime.bundle` into `Contents/Resources/`. Keep `TSXTranspiler.locateTranspilerBundle()` able to resolve both `Bundle.module` and `Contents/Resources/swiftui-tsx_SwiftUITSXRuntime.bundle/transpiler.js`.
7. **Protocol v1 Backward Compatibility**: Keep `ReactiveUIProtocol.version == 1` wire ops (`create`, `updateProps`, `setSlot`, `setChildren`, `remove`, `setRoot`, `pushRoot`, `popRoot`, `popToRoot`) additive and framework-agnostic so both in-process and subprocess JS hosts remain compatible.

## Extension Seams

- **New Canvas Primitive**: Add `defineHostComponent("...")` to `TSXReconcilerJS.swift` -> register SwiftUI renderer in `ComponentRendererRegistry.registerCanvasPrimitives()` -> document props in `TSXTypeDefGenerator.swift` and `docs/component-reference.md`.
- **New Palette Surface**: Add tag in `TSXReconcilerJS.swift` -> register in `TSXPaletteKit.registerComponents(in:)` -> update `TSXTypeDefGenerator.swift`.
- **Rebuilding Sucrase Bundle**: Run `./scripts/build-transpiler-bundle.sh` and re-run `swift test`.

## Git Hygiene

- Use repo-local Git identity (`aztack <aztack@163.com>`); never alter global Git config.
- Follow `.commit-grouped.json` (`lang: "en"`) for grouped conventional commits in module dependency order.
- Do not commit `.build/` or `Package.resolved`.
