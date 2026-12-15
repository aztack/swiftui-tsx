import AppKit
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore
import SwiftUITSXPalette
import SwiftUITSXRuntime

// MARK: - App Activation Delegate (Required when launched via `swift run`)

@MainActor
final class DemoAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

// MARK: - Demo Host Runtime & Custom Native Component

@MainActor
final class DemoTSXHost: ObservableObject {
    let runtime: TSXRuntime
    let paletteService = TSXPaletteUIService()

    @Published var lastPaletteResult: String = "Not launched yet"
    @Published var lastError: String?

    init() {
        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("swiftui-tsx-demo-cache", isDirectory: true)
        self.runtime = TSXRuntime(
            transpiler: TSXTranspiler(options: TSXTranspilerOptions(cacheDirectory: cacheDir)),
            defaultTitle: "SwiftUITSX Demo"
        )

        TSXPaletteKit.registerComponents()
        registerCustomComponents()
        registerHostFunctions()
    }

    private func registerCustomComponents() {
        ComponentRendererRegistry.shared.register("MetricGauge") { node, _ in
            let label = node.stringProp("label") ?? "Metric"
            let value = node.doubleProp("value") ?? 0
            let maxVal = max(1, node.doubleProp("max") ?? 100)
            let unit = node.stringProp("unit") ?? "%"
            let tint = node.stringProp("color").flatMap(Color.tsxHex) ?? .accentColor
            return AnyView(
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.0f\(unit)", value))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(tint)
                    }
                    Gauge(value: min(max(value, 0), maxVal), in: 0...maxVal) {
                        EmptyView()
                    }
                    .gaugeStyle(.linearCapacity)
                    .tint(tint)
                }
                .padding(10)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            )
        }

        runtime.registerComponentDoc(TSXCustomComponentDoc(
            name: "MetricGauge",
            propsInterface: "{ label: string; value: number; max?: number; unit?: string; color?: string }",
            description: "Native SwiftUI linear Gauge registered by the Demo host app"
        ))
    }

    private func registerHostFunctions() {
        runtime.registerAsyncFunction(
            "pingRepo",
            doc: TSXHostFunctionDoc(
                name: "pingRepo",
                paramsType: "{ name: string }",
                returnType: "{ message: string; timestamp: string }",
                description: "Async Swift host function that pings a repository and returns a timestamped greeting",
                isAsync: true
            )
        ) { params in
            let name = params["name"]?.stringValue ?? "unknown"
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            let ts = fmt.string(from: Date())
            return .object([
                "message": .string("Pinged \(name) at \(ts)"),
                "timestamp": .string(ts)
            ])
        }

        runtime.registerFunction(
            "systemInfo",
            doc: TSXHostFunctionDoc(
                name: "systemInfo",
                paramsType: "Record<string, never>",
                returnType: "{ macOS: string; cpus: number; host: string }",
                description: "Synchronous Swift host function returning macOS host information",
                isAsync: false
            )
        ) { _ in
            let info = ProcessInfo.processInfo
            return .object([
                "macOS": .string(info.operatingSystemVersionString),
                "cpus": .int(info.activeProcessorCount),
                "host": .string(info.hostName)
            ])
        }
    }

    func bundledScriptURL(_ name: String) -> URL? {
        Bundle.module.url(forResource: name, withExtension: "tsx")
    }

    func bundledScriptSource(_ name: String) -> String {
        guard let url = bundledScriptURL(name),
              let src = try? String(contentsOf: url, encoding: .utf8) else {
            return "// Missing bundled script \(name).tsx"
        }
        return src
    }

    func launchPaletteDemo() {
        let source = bundledScriptSource("CommandPaletteDemo")
        let url = bundledScriptURL("CommandPaletteDemo")
        Task {
            do {
                let res = try await paletteService.present(
                    source: source,
                    filename: url?.path ?? "CommandPaletteDemo.tsx",
                    fileURL: url,
                    hostKey: "demo-palette",
                    runtime: runtime
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(res), let str = String(data: data, encoding: .utf8) {
                    self.lastPaletteResult = str
                } else {
                    self.lastPaletteResult = String(describing: res)
                }
            } catch {
                self.lastError = error.localizedDescription
                self.lastPaletteResult = "Error: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Starter Playground TSX Presets

private enum PlaygroundPreset: String, CaseIterable, Identifiable {
    case customGauge = "Custom Gauge + Host API"
    case navigation = "Multi-Screen Navigation"
    case dashboard = "Canvas Dashboard"
    case gallery = "Component Gallery"

    var id: String { rawValue }

    @MainActor
    func source(host: DemoTSXHost) -> String {
        switch self {
        case .dashboard:
            return host.bundledScriptSource("CanvasDashboard")

        case .gallery:
            return host.bundledScriptSource("ComponentGallery")

        case .customGauge:
            return #"""
import {
  ScrollView, VStack, HStack, Card, Text, Button, Slider, Toggle, Badge, Divider,
  defineHostComponent, callHostSync, showToast, useState
} from "swiftui-tsx";

const MetricGauge = defineHostComponent<{
  label: string;
  value: number;
  max?: number;
  unit?: string;
  color?: string;
}>("MetricGauge");

export default function LivePlayground() {
  const sys = callHostSync<{ macOS: string; cpus: number; host: string }>("systemInfo");
  const [cpuBudget, setCpuBudget] = useState(64);
  const [turbo, setTurbo] = useState(true);

  return (
    <ScrollView padding={16} spacing={14}>
      <Card
        title="Host-Extended TSX View"
        subtitle={sys.host + " · " + sys.cpus + " cores"}
        header={<Badge text={turbo ? "Turbo ON" : "Eco Mode"} color={turbo ? "#34C759" : "#FF9500"} />}
      >
        <Text font="caption" color="secondary" value={sys.macOS} selectable />
        <Divider />
        <MetricGauge
          label="Allocated Compute Budget"
          value={turbo ? cpuBudget : Math.round(cpuBudget * 0.6)}
          max={100}
          unit="%"
          color={cpuBudget > 80 ? "#FF3B30" : "#007AFF"}
        />
        <Slider label="Target Budget" value={cpuBudget} min={10} max={100} step={2} onChange={setCpuBudget} />
        <HStack spacing={12}>
          <Toggle label="Turbo Boost" value={turbo} onChange={setTurbo} />
          <Button
            title="Apply Profile"
            variant="prominent"
            onClick={() => showToast({ title: "Applied " + cpuBudget + "% (" + (turbo ? "Turbo" : "Eco") + ")" })}
          />
        </HStack>
      </Card>
    </ScrollView>
  );
}
"""#

        case .navigation:
            return #"""
import { VStack, HStack, Card, Text, Button, Badge, useNavigation, useState } from "swiftui-tsx";

function DetailView({ topic, likes, onLike }: { topic: string; likes: number; onLike: () => void }) {
  const nav = useNavigation();
  return (
    <VStack spacing={14} padding={16}>
      <Card title={topic} subtitle="Pushed via useNavigation().push()">
        <Text value={"Current likes: " + likes} />
        <HStack spacing={10}>
          <Button title="Like +1" variant="prominent" onClick={onLike} />
          <Button title="Back" variant="bordered" onClick={() => nav.pop()} />
        </HStack>
      </Card>
    </VStack>
  );
}

export default function NavDemo() {
  const nav = useNavigation();
  const [likes, setLikes] = useState(3);
  const topics = ["Delta-Op Reconciler", "In-Process JSC Host", "AI TypeDef Generator"];

  return (
    <VStack spacing={10} padding={16}>
      <HStack spacing={8}>
        <Text font="title3" weight="bold" value="Navigation Stack Demo" />
        <Badge text={likes + " likes"} color="#AF52DE" />
      </HStack>
      {topics.map((topic) => (
        <Card key={topic} title={topic}>
          <Button
            title="Inspect Topic"
            onClick={() => nav.push(<DetailView topic={topic} likes={likes} onLike={() => setLikes((n) => n + 1)} />)}
          />
        </Card>
      ))}
    </VStack>
  );
}
"""#
        }
    }
}

// MARK: - TSX Source Code Inspector Pane

private struct TSXSnippetFilter: Identifiable, Hashable {
    let id: String
    let title: String
    let startAnchor: String
    let endAnchor: String
}

private struct TSXSourceInspectorPane: View {
    let filename: String
    let fullSource: String
    let filters: [TSXSnippetFilter]
    let onEditInPlayground: () -> Void

    @State private var selectedFilterId: String = "__full__"
    @State private var copied: Bool = false

    private var displayedSlice: (startLine: Int, code: String) {
        let lines = fullSource.components(separatedBy: "\n")
        guard selectedFilterId != "__full__",
              let filter = filters.first(where: { $0.id == selectedFilterId }),
              let startIdx = lines.firstIndex(where: { $0.contains(filter.startAnchor) }) else {
            return (1, fullSource)
        }
        let endIdx = lines[startIdx...].firstIndex(where: { $0.contains(filter.endAnchor) }) ?? min(lines.count - 1, startIdx + 28)
        let rawSlice = Array(lines[startIdx...endIdx])
        // Trim shared leading indentation so snippets read cleanly when copied
        let nonEmptyIndents = rawSlice.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { line in
            line.prefix(while: { $0 == " " }).count
        }
        let commonIndent = nonEmptyIndents.min() ?? 0
        let dedented = rawSlice.map { line in
            commonIndent > 0 && line.count >= commonIndent ? String(line.dropFirst(commonIndent)) : line
        }
        return (startIdx + 1, dedented.joined(separator: "\n"))
    }

    private var numberedText: String {
        let slice = displayedSlice
        let lines = slice.code.components(separatedBy: "\n")
        let width = max(2, String(slice.startLine + lines.count).count)
        return lines.enumerated().map { idx, line in
            let ln = String(slice.startLine + idx)
            let pad = String(repeating: " ", count: max(0, width - ln.count))
            return "\(pad)\(ln) │ \(line)"
        }.joined(separator: "\n")
    }

    var body: some View {
        let slice = displayedSlice
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(filename)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(slice.code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { copied = false }
                } label: {
                    Label(copied ? "Copied" : "Copy TSX", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11.5))
                }
                .controlSize(.small)

                Button {
                    onEditInPlayground()
                } label: {
                    Label("Edit in Playground", systemImage: "play.fill")
                        .font(.system(size: 11.5))
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.03))

            if !filters.isEmpty {
                Divider().opacity(0.5)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip(id: "__full__", title: "Full File")
                        ForEach(filters) { f in
                            filterChip(id: f.id, title: f.title)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                }
            }

            Divider().opacity(0.6)

            ScrollView([.vertical, .horizontal]) {
                Text(numberedText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.65))
        }
        .onChange(of: filename) { _, _ in
            selectedFilterId = "__full__"
        }
    }

    private func filterChip(id: String, title: String) -> some View {
        let active = selectedFilterId == id
        return Button {
            selectedFilterId = id
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? Color.white : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? Color.accentColor : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct SidebarResizeHandle: View {
    @Binding var trailingWidth: CGFloat
    let minWidth: CGFloat
    let maxWidth: CGFloat

    @State private var dragStartWidth: CGFloat?
    @State private var isHovering: Bool = false

    var body: some View {
        ZStack {
            Divider()
            Rectangle()
                .fill(isHovering || dragStartWidth != nil ? Color.accentColor.opacity(0.45) : Color.clear)
                .frame(width: 3)
        }
        .frame(width: 8)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering && !isHovering {
                isHovering = true
                NSCursor.resizeLeftRight.push()
            } else if !hovering && isHovering {
                isHovering = false
                NSCursor.pop()
            }
        }
        .onDisappear {
            if isHovering {
                isHovering = false
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartWidth == nil {
                        dragStartWidth = trailingWidth
                    }
                    let proposed = (dragStartWidth ?? trailingWidth) - value.translation.width
                    trailingWidth = min(max(proposed, minWidth), maxWidth)
                }
                .onEnded { _ in
                    dragStartWidth = nil
                }
        )
    }
}

// MARK: - Main Demo Window UI

enum DemoTab: String, CaseIterable, Identifiable {
    case gallery = "Component Gallery"
    case canvas = "Canvas Dashboard"
    case playground = "TSX Playground"
    case palette = "Command Palette"

    var id: String { rawValue }
}

struct DemoContentView: View {
    private static let galleryFilters: [TSXSnippetFilter] = [
        TSXSnippetFilter(id: "banner", title: "StatusBanner", startAnchor: "<StatusBanner", endAnchor: "onDismiss={() => setBannerVisible(false)}"),
        TSXSnippetFilter(id: "shortcut", title: "ShortcutRecorder & Badge", startAnchor: "<Card title=\"ShortcutRecorder & ShortcutBadge\"", endAnchor: "</Card>"),
        TSXSnippetFilter(id: "waterfall", title: "WaterfallBar", startAnchor: "<WaterfallBar", endAnchor: "/>"),
        TSXSnippetFilter(id: "kv", title: "KeyValueList", startAnchor: "<KeyValueList", endAnchor: "/>"),
        TSXSnippetFilter(id: "code", title: "CodeBlock", startAnchor: "<CodeBlock", endAnchor: "/>"),
        TSXSnippetFilter(id: "stat", title: "StatCard", startAnchor: "<Grid columns={3}", endAnchor: "</Grid>"),
        TSXSnippetFilter(id: "table", title: "SearchField + TagList + DataTable", startAnchor: "<Card title=\"SearchField + TagList + DataTable\"", endAnchor: "</Card>"),
        TSXSnippetFilter(id: "split", title: "SplitView + SettingRow + Disclosure", startAnchor: "<Card title=\"SplitView + SettingRow + Disclosure\"", endAnchor: "</Card>")
    ]

    @ObservedObject var host: DemoTSXHost
    @State private var selectedTab: DemoTab = .gallery
    @State private var selectedPreset: PlaygroundPreset = .customGauge
    @State private var editorCode: String = ""
    @State private var liveCode: String = ""
    @State private var treeSnapshot: String = ""
    @State private var showTypeDefsSheet: Bool = false
    @State private var showSourcePane: Bool = true
    @State private var sourcePaneWidth: CGFloat = 460

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("", selection: $selectedTab) {
                    ForEach(DemoTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()

                Spacer()

                if selectedTab == .gallery || selectedTab == .canvas {
                    Button {
                        showSourcePane.toggle()
                    } label: {
                        Label(
                            showSourcePane ? "Hide TSX" : "Show TSX",
                            systemImage: showSourcePane ? "sidebar.right" : "chevron.left.forwardslash.chevron.right"
                        )
                    }
                    .fixedSize()
                    .keyboardShortcut("\\", modifiers: [.command])
                }

                Button {
                    showTypeDefsSheet = true
                } label: {
                    Label(".d.ts", systemImage: "doc.text.magnifyingglass")
                }
                .fixedSize()

                Button {
                    host.launchPaletteDemo()
                } label: {
                    Label("Palette", systemImage: "command")
                }
                .fixedSize()
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            Group {
                switch selectedTab {
                case .gallery:
                    previewWithSource(
                        scriptName: "ComponentGallery",
                        filename: "ComponentGallery.tsx",
                        filters: Self.galleryFilters,
                        playgroundPreset: .gallery
                    )

                case .canvas:
                    previewWithSource(
                        scriptName: "CanvasDashboard",
                        filename: "CanvasDashboard.tsx",
                        filters: [],
                        playgroundPreset: .dashboard
                    )

                case .playground:
                    playgroundView

                case .palette:
                    paletteTabView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 960, minHeight: 640)
        .onAppear {
            if editorCode.isEmpty {
                let initial = PlaygroundPreset.customGauge.source(host: host)
                editorCode = initial
                liveCode = initial
            }
        }
        .sheet(isPresented: $showTypeDefsSheet) {
            TypeDefsSheetView(dts: host.runtime.generateTypeDefinitions())
        }
    }

    @ViewBuilder
    private func previewWithSource(
        scriptName: String,
        filename: String,
        filters: [TSXSnippetFilter],
        playgroundPreset: PlaygroundPreset
    ) -> some View {
        let preview = Group {
            if let url = host.bundledScriptURL(scriptName) {
                TSXView(fileURL: url, runtime: host.runtime)
            } else {
                Text("\(filename) resource missing").foregroundStyle(.secondary)
            }
        }
        // Keep preview at a stable structural position so toggling or resizing the TSX sidebar never remounts TSXView.
        GeometryReader { geo in
            let maxSidebarWidth = max(320, geo.size.width - 360)
            let clampedWidth = min(max(sourcePaneWidth, 280), maxSidebarWidth)
            HStack(spacing: 0) {
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showSourcePane {
                    SidebarResizeHandle(
                        trailingWidth: $sourcePaneWidth,
                        minWidth: 280,
                        maxWidth: maxSidebarWidth
                    )
                    TSXSourceInspectorPane(
                        filename: filename,
                        fullSource: host.bundledScriptSource(scriptName),
                        filters: filters,
                        onEditInPlayground: {
                            let src = host.bundledScriptSource(scriptName)
                            selectedPreset = playgroundPreset
                            editorCode = src
                            liveCode = src
                            treeSnapshot = ""
                            selectedTab = .playground
                        }
                    )
                    .frame(width: clampedWidth)
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private var playgroundView: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Picker("Preset", selection: $selectedPreset) {
                        ForEach(PlaygroundPreset.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 210)
                    .onChange(of: selectedPreset) { _, next in
                        let src = next.source(host: host)
                        editorCode = src
                        liveCode = src
                        treeSnapshot = ""
                    }

                    Spacer()

                    Button("Headless Tree") {
                        Task {
                            do {
                                let sess = try await host.runtime.renderHeadless(source: editorCode, filename: "playground.tsx")
                                treeSnapshot = sess.dumpTree()
                                sess.stop()
                            } catch {
                                treeSnapshot = "Error: \(error.localizedDescription)"
                            }
                        }
                    }

                    Button("Render") {
                        liveCode = editorCode
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("r", modifiers: [.command])
                }
                .padding(10)

                Divider()

                TextEditor(text: $editorCode)
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(6)
            }
            .frame(minWidth: 380, idealWidth: 450)

            VStack(spacing: 0) {
                TSXView(source: liveCode, filename: "playground.tsx", runtime: host.runtime)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !treeSnapshot.isEmpty {
                    Divider()
                    ScrollView {
                        Text(treeSnapshot)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(height: 150)
                    .background(Color.primary.opacity(0.03))
                }
            }
            .frame(minWidth: 380)
        }
    }

    private var paletteTabView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Command Palette Floating Panel (SwiftUITSXPalette)")
                        .font(.headline)
                    Text("Try Pinyin search (e.g. 'gjxm' for 构建项目), ⌘P to pin, ⌘K for Actions, Return to copy, and Esc to dismiss.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Launch Floating Palette") {
                    host.launchPaletteDemo()
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CommandPaletteDemo.tsx")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        Text(host.bundledScriptSource("CommandPaletteDemo"))
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Last Returned Session Result")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        Text(host.lastPaletteResult)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(width: 260)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                }
            }
        }
        .padding(18)
    }
}

private struct TypeDefsSheetView: View {
    let dts: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Generated swiftui-tsx.d.ts (Built-ins + Demo Host APIs)")
                    .font(.headline)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(dts, forType: .string)
                }
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(12)
            Divider()
            ScrollView {
                Text(dts)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
        }
        .frame(width: 720, height: 520)
    }
}

@main
struct SwiftUITSXDemoApp: App {
    @NSApplicationDelegateAdaptor(DemoAppDelegate.self) private var appDelegate
    @StateObject private var host = DemoTSXHost()

    var body: some Scene {
        WindowGroup("SwiftUITSX Demo") {
            DemoContentView(host: host)
        }
        .defaultSize(width: 1220, height: 720)
    }
}
