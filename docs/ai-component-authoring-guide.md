# AI Component Authoring Handbook — From Screenshot / Wireframe to Native SwiftUI TSX Component

> **Purpose**: Give this handbook (or its raw GitHub URL) to an AI coding agent together with a **screenshot, mockup, or wireframe**. The agent can turn the visual design into a native macOS SwiftUI component, register it into `ComponentRendererRegistry`, expose TypeScript types, and immediately use it from `.tsx` scripts.
>
> Raw URL: `https://raw.githubusercontent.com/aztack/swiftui-tsx/main/docs/ai-component-authoring-guide.md`

---

## Step 0: Compose First, Build Native Only When Needed

Before writing a new Swift file, check whether the user's screenshot or wireframe can be composed directly in TSX using existing built-in components:

- **Layout & Core Canvas**: `VStack`, `HStack`, `ZStack`, `ScrollView`, `Grid`, `Card`, `Section`, `Spacer`, `Divider`, `Text`, `Button`, `TextField`, `TextArea`, `Toggle`, `Picker`, `Slider`, `Image`, `Badge`, `Progress`, `EmptyState`, `WebView`
- **Common macOS & OpenBTT Kit (`TSXCommonComponentKit`)**: `ShortcutBadge`, `ShortcutRecorder`, `StatusBanner`, `WaterfallBar`, `CodeBlock`, `KeyValueList`, `Tabs` (`Tabs.Item`), `SplitView`, `StatCard`, `SearchField`, `SettingRow`, `DataTable`, `Disclosure`, `TagList`
- **Command Palette Kit (`SwiftUITSXPalette`)**: `List`, `Detail`, `Form`, `ActionPanel`, `Action`

Create a **new native SwiftUI component** when the screenshot/wireframe requires any of:
1. Custom SwiftUI drawing / Charts / Gauges / Canvas / Shapes (e.g., sparklines, radial gauges, waterfall bars);
2. AppKit `NSViewRepresentable` capabilities not expressible in pure JSX (e.g., global/local key capture like `ShortcutRecorder`, drag-and-drop dropzones, specialized native pickers);
3. A reusable domain-specific visual card/control that will appear across multiple TSX scripts and benefits from consistent native macOS typography, density, and zero-jitter rendering.

---

## Step 1: Deconstruct the Screenshot / Wireframe into a Component Contract

Map every visual element in the image to one of four `UINode` primitives:

| Visual Element in Screenshot | Map To | How Swift Reads It |
|---|---|---|
| Static/dynamic data (titles, numbers, arrays, flags, colors) | `node.props` | `node.stringProp("title")`, `node.doubleProp("value")`, `node.boolProp("active")`, `node.props["items"]` |
| Icons, thumbnails, app icons, color swatches | `UIIconDescriptor` | `UIIconDescriptor.decode(from: node.props["icon"])` -> render via `TSXIconView` (never base64!) |
| Named secondary sub-views (header, footer, trailing accessory, empty view) | Named `slots` | `controller.store.slotNode("accessory", of: node.id)` -> render via `registry.render(node:controller:)` |
| Arbitrary nested content inside the component | `children` | `controller.store.childNodes(of: node.id)` -> render each via `registry.render(node:controller:)` |
| User actions (click, change, toggle, row tap, capture) | Events | Check `node.hasHandler("onChange")` and call `controller.sendEvent(nodeId: node.id, event: "onChange", payload: [...])` |

### Supported Named Slots in Protocol v1
Built-in slot prop names automatically extracted by `TSXReconcilerJS`:
`actions`, `detail`, `searchBarAccessory`, `emptyView`, `metadata`, `target`, `header`, `footer`, `accessory`.

### Controlled vs. Uncontrolled State Rule
If the component manages user input (text, toggle, active tab, slider, recorded hotkey):
- Store the live value in `controller.formValues["canvas-\(node.id)"]` (or a dedicated `@State` seeded from `node.props["value"] ?? node.props["defaultValue"]`).
- Always dispatch `onChange` with `payload: ["value": newJSONValue]` so TSX `useState` stays synchronized.

---

## Step 2: Implement the Native SwiftUI Component

Follow these strict macOS + Swift 6 rules (matching `AGENTS.md`):
- Keep the view `@MainActor` (implicit on `View`) and avoid unnecessary wrapper layers.
- Use `Color.tsxHex(_:)` for hex & semantic color strings (`"#34C759"`, `"secondary"`, `"accent"`).
- Use `TSXIconView(descriptor:size:)` / `TSXAsyncImageView(path:maxPixel:maxHeight:)` for zero-base64 media.
- For `.pickerStyle(.segmented)`, ALWAYS attach `.fixedSize()` to prevent macOS layout oscillation.
- For `NSViewRepresentable` with `NSEvent` monitors or observers, ALWAYS clean up in `viewWillMove(toWindow: nil)` and `dismantleNSView`.
- Never place an unbounded `HSplitView`/`VSplitView` inside a `ScrollView` without an explicit `height`/`minHeight` and `.clipped()` — AppKit `NSSplitView` reports zero intrinsic height and overflows onto sibling views.
- Keep diagnostic/code/value text selectable (`.textSelection(.enabled)`).

### Template A — Pure SwiftUI Component (Data Props + Named Slot + Events)

```swift
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore

struct StatusCardView: View {
    let node: UINode
    @ObservedObject var controller: TSXSessionController
    let registry: ComponentRendererRegistry

    var body: some View {
        let title = node.stringProp("title") ?? ""
        let value = node.stringProp("value") ?? ""
        let accent = node.stringProp("color").flatMap(Color.tsxHex) ?? .accentColor
        let icon = UIIconDescriptor.decode(from: node.props["icon"])
        let footerSlot = controller.store.slotNode("footer", of: node.id)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let icon {
                    TSXIconView(descriptor: icon, size: 18)
                }
                Text(title).font(.headline)
                Spacer()
                if node.hasHandler("onClick") {
                    Button(node.stringProp("actionTitle") ?? "Open") {
                        controller.sendEvent(nodeId: node.id, event: "onClick", payload: ["title": .string(title)])
                    }
                    .controlSize(.small)
                }
            }
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(accent)
                .textSelection(.enabled)

            if let footerSlot {
                Divider().opacity(0.5)
                registry.render(node: footerSlot, controller: controller)
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
    }
}
```

### Template B — AppKit `NSViewRepresentable` Component

See `TSXShortcutRecorderView` in `Sources/SwiftUITSX/TSXCommonComponents.swift` for a full production reference showing:
1. Refreshing closures inside `updateNSView` whenever SwiftUI reuses the `NSView`;
2. Removing `NSEvent` local monitors in `viewWillMove(toWindow: nil)`;
3. Forwarding structured payloads via `controller.sendEvent(nodeId: node.id, event: "onCapture", payload: [...])`.

---

## Step 3: Register the Component & Expose It to TSX

### 3.1 Register in Swift (`ComponentRendererRegistry`)

For a single component:
```swift
ComponentRendererRegistry.shared.register("StatusCard") { node, ctrl in
    AnyView(StatusCardView(node: node, controller: ctrl, registry: .shared))
}
```

For multiple components in your app, group them into a `ComponentKit` enum (exact pattern used by `TSXCommonComponentKit` and `TSXPaletteKit`):
```swift
public enum MyAppComponentKit {
    @MainActor
    public static func registerComponents(in registry: ComponentRendererRegistry = .shared) {
        registry.register("StatusCard") { node, ctrl in
            AnyView(StatusCardView(node: node, controller: ctrl, registry: registry))
        }
    }
}
```

### 3.2 Document for AI / IDE `.d.ts` Generation

```swift
runtime.registerComponentDoc(TSXCustomComponentDoc(
    name: "StatusCard",
    propsInterface: "{ title: string; value: string; color?: string; icon?: IconInput; actionTitle?: string; footer?: JSX.Element; onClick?: (p: { title: string }) => void }",
    description: "Rounded native status card with optional action button and footer slot"
))
```

### 3.3 Use Directly in TSX (Zero Build Tooling)

Option 1 — inline inside any `.tsx` file:
```tsx
import { VStack, Badge, defineHostComponent, showToast } from "swiftui-tsx";

const StatusCard = defineHostComponent<{
  title: string;
  value: string;
  color?: string;
  actionTitle?: string;
  footer?: JSX.Element;
  onClick?: () => void;
}>("StatusCard");

export default function MyView() {
  return (
    <VStack padding={16}>
      <StatusCard
        title="Build Pipeline"
        value="99.4% Pass"
        color="#34C759"
        actionTitle="Inspect"
        footer={<Badge text="main" color="#007AFF" />}
        onClick={() => showToast({ title: "Opening build report..." })}
      />
    </VStack>
  );
}
```

Option 2 — expose once for all scripts via a virtual module on `TSXRuntime`:
```swift
runtime.registerModule("myapp/ui", source: """
import { defineHostComponent } from "swiftui-tsx";
export const StatusCard = defineHostComponent("StatusCard");
""")
```
Then any script simply runs `import { StatusCard } from "myapp/ui";`.

*(If contributing a built-in component directly to `swiftui-tsx`, also add `defineHostComponent("...")` in `TSXReconcilerJS.swift`, register it in `TSXCommonComponentKit.registerComponents(in:)`, and add its declaration in `TSXTypeDefGenerator.swift`.)*

---

## Step 4: Verify Before Finishing

1. Run `swift build` with **zero compiler warnings**.
2. Run a headless verification with `TSXRuntime.renderHeadless(source:)`:
   - Assert `session.errors.isEmpty`.
   - Assert `session.findFirst(type: "StatusCard") != nil` and expected props/slots are decoded.
   - Dispatch key events (`await session.dispatchEvent(nodeId: node.id, event: "onClick")`) and assert the expected delta update or toast.
   - Call `session.stop()`.
3. Add a preview of the component in the host app or `Examples/DemoApp/ComponentGallery.tsx` for visual inspection.

---

## Copy-Paste User Prompt (Attach Any Screenshot or Wireframe)

```markdown
Look at the attached screenshot / wireframe and create a reusable native macOS component for `swiftui-tsx`.

Follow the authoring handbook at:
https://raw.githubusercontent.com/aztack/swiftui-tsx/main/docs/ai-component-authoring-guide.md

Please deliver:
1. A clean SwiftUI (or AppKit NSViewRepresentable) view decoding `UINode` props/slots/children and dispatching events via `TSXSessionController`;
2. Registration code for `ComponentRendererRegistry` (plus `runtime.registerComponentDoc` for `.d.ts` generation);
3. A ready-to-run `.tsx` usage example (using `defineHostComponent` or built-in export);
4. A headless Swift Testing check using `runtime.renderHeadless(source:)` and verify `swift build` passes with zero warnings.
```
