# Component & Hook Reference — `swiftui-tsx`

All exports are available via `import { ... } from "swiftui-tsx";`.

## Core Hooks & Runtime APIs

| Symbol | Signature | Notes |
|---|---|---|
| `useState` | `useState<T>(initial)` | Triggers microtask-batched delta reconciliation |
| `useEffect` | `useEffect(fn, deps?)` | Cleanup runs on deps change, nav pop, or session unmount |
| `useMemo` | `useMemo(factory, deps)` | Memoizes derived values |
| `useRef` | `useRef(initial)` | Mutable ref surviving re-renders |
| `useCallback` | `useCallback(fn, deps)` | Memoized callback |
| `useNavigation` | `{ push(el), pop(), popToRoot() }` | Multi-screen navigation stack |
| `callHost` | `callHost(name, params?) => Promise<T>` | Calls async/sync Swift host function |
| `callHostSync` | `callHostSync(name, params?) => T` | Calls synchronous Swift host function |
| `defineHostComponent` | `defineHostComponent(tagName)` | Creates TSX wrapper for a custom `ComponentRendererRegistry` view |
| `showToast` | `showToast(title | { title, message?, style? })` | Shows floating banner toast (`success`, `failure`, `animated`) |
| `closeWindow` / `closeMainWindow` | `closeWindow(result?)` | Closes the session and returns `result` to Swift |

---

## Canvas Suite (`SwiftUITSX`)

Embed directly in any SwiftUI view via `TSXView` or `TSXCanvasView`.

### Shared Layout Style Props
`padding`, `paddingHorizontal`, `paddingVertical`, `width`, `height`, `minWidth`, `maxWidth` (`number | "infinity"`), `minHeight`, `maxHeight` (`number | "infinity"`), `background` (hex or `"material"` / `"card"` / `"subtle"`), `cornerRadius`, `borderColor`, `opacity`.

### Containers
- **`<VStack spacing alignment>`** — Vertical stack (`alignment`: `"leading" | "center" | "trailing"`)
- **`<HStack spacing alignment>`** — Horizontal stack (`alignment`: `"top" | "center" | "bottom"`)
- **`<ZStack alignment>`** — Overlay stack
- **`<ScrollView axis spacing>`** — Scroll container (`axis`: `"vertical" | "horizontal"`)
- **`<Grid columns spacing>`** — Flexible `LazyVGrid`
- **`<Card title subtitle icon header footer>`** — Styled surface card with optional `header` and `footer` element slots
- **`<Section title subtitle spacing>`** — Titled grouping container
- **`<Spacer minLength>`**, **`<Divider opacity>`**

### Controls & Display
- **`<Text value font weight color monospaced lineLimit selectable alignment>`** — Supports `value` prop or text children (`<Text>Count: {n}</Text>`)
- **`<Button title icon variant disabled onClick>`** — `variant`: `"bordered" | "prominent" | "plain" | "destructive" | "link"`
- **`<TextField label placeholder value defaultValue onChange onSubmit>`**
- **`<TextArea label placeholder value defaultValue monospaced minHeight onChange>`**
- **`<Toggle label value defaultValue onChange>`**
- **`<Picker label value defaultValue style onChange>`** with `<Picker.Item title value />` (`style`: `"menu" | "segmented"`)
- **`<Slider label value min max step onChange>`**
- **`<Image source imagePath icon size fit>`** — Off-thread `ImageIO` downsampled thumbnails or typed `IconInput`
- **`<Badge text color icon>`** — Tinted capsule tag
- **`<Progress value total label>`** — Determinate bar or indeterminate spinner
- **`<EmptyState title description icon>`** — Centered empty state with optional child actions
- **`<WebView html url navigationTitle windowStyle dismissOnBlur>`** — Non-persistent `WKWebView` with configurable host bridge

---

## Palette Suite (`SwiftUITSXPalette`)

Command-palette / Raycast-style components rendered via `TSXPaletteRootView` or `TSXPaletteUIService`.

- **`<List navigationTitle searchBarPlaceholder filtering isShowingDetail multiSelect isLoading searchBarAccessory onSearchTextChange onSelectionChange>`**
  - `<List.Section title subtitle>`
  - `<List.Item id title subtitle keywords icon accessories detail actions>`
  - `<List.Item.Detail markdown imagePath colorHex plainText monospaced metadata>`
  - `<List.Dropdown value defaultValue icon onChange>` + `<List.Dropdown.Item>` / `<List.Dropdown.Section>`
  - `<List.EmptyView title description icon>`
- **`<Detail navigationTitle markdown imagePath colorHex plainText monospaced metadata actions>`**
  - `<Detail.Metadata title>` + `Label`, `TagList` / `TagList.Item`, `Link`, `Separator`
- **`<Form navigationTitle layout actions>`** (`layout`: `"vertical" | "horizontal"`)
  - `Form.TextField`, `Form.PasswordField`, `Form.TextArea` (supports `insertMenuItems`, `showPlaceholderMenu`, `showFilePicker`), `Form.Checkbox`, `Form.Dropdown` + `Item`, `Form.DatePicker`, `Form.FilePicker`, `Form.TagPicker` + `Item`, `Form.Description`, `Form.Separator`
- **`<ActionPanel>`** + `Section`, `Submenu`
  - `<Action title icon shortcut style onAction>`
  - Zero-JS standard actions: `Action.CopyToClipboard`, `Action.Paste`, `Action.OpenInBrowser`, `Action.ShowInFinder`, `Action.OpenInEditor`, `Action.Push`, `Action.SubmitForm`
