import {
  ScrollView,
  VStack,
  HStack,
  Grid,
  Card,
  Text,
  Button,
  Toggle,
  Badge,
  Divider,
  Spacer,
  // OpenBTT-distilled components
  ShortcutBadge,
  ShortcutRecorder,
  StatusBanner,
  WaterfallBar,
  CodeBlock,
  KeyValueList,
  // Common macOS desktop components
  Tabs,
  SplitView,
  StatCard,
  SearchField,
  SettingRow,
  DataTable,
  Disclosure,
  TagList,
  Icon,
  Color,
  useState,
  useMemo,
  showToast
} from "swiftui-tsx";

const SERVICES = [
  { id: "svc-1", name: "EventTapEngine", status: "Running", latency: "0.4 ms", tag: "core" },
  { id: "svc-2", name: "TSXTranspiler", status: "Warm Cache", latency: "0.2 ms", tag: "runtime" },
  { id: "svc-3", name: "ProcessJSCRuntime", status: "4 Workers", latency: "1.8 ms", tag: "runtime" },
  { id: "svc-4", name: "VisionOCRService", status: "Idle", latency: "42.0 ms", tag: "system" },
  { id: "svc-5", name: "ClipboardMonitor", status: "Running", latency: "0.9 ms", tag: "system" }
];

const SAMPLE_SWIFT = `// Register any custom SwiftUI component in 3 lines:
ComponentRendererRegistry.shared.register("MetricGauge") { node, _ in
    let value = node.doubleProp("value") ?? 0
    return AnyView(Gauge(value: value, in: 0...100) { Text(node.stringProp("label") ?? "") })
}`;

export default function ComponentGallery() {
  const [activeTab, setActiveTab] = useState("openbtt");
  const [recordedHotkey, setRecordedHotkey] = useState("⌘⇧K");
  const [bannerVisible, setBannerVisible] = useState(true);
  const [query, setQuery] = useState("");
  const [selectedTags, setSelectedTags] = useState<string[]>([]);
  const [selectedRowId, setSelectedRowId] = useState("svc-2");
  const [autoReload, setAutoReload] = useState(true);
  const [perfOverlay, setPerfOverlay] = useState(false);

  const filteredRows = useMemo(() => {
    const q = query.trim().toLowerCase();
    return SERVICES.filter((row) => {
      if (selectedTags.length > 0 && !selectedTags.includes(row.tag)) return false;
      if (!q) return true;
      return row.name.toLowerCase().includes(q) || row.status.toLowerCase().includes(q);
    });
  }, [query, selectedTags]);

  return (
    <ScrollView padding={16} spacing={14}>
      <HStack spacing={10}>
        <VStack spacing={2}>
          <Text font="title2" weight="bold" value="Built-in Component Gallery" />
          <Text font="caption" color="secondary" value="6 OpenBTT-distilled components + 8 common macOS desktop components registered via TSXCommonComponentKit." />
        </VStack>
        <Spacer />
        <Badge text="14 components" color={Color.Blue} />
      </HStack>

      <Tabs value={activeTab} style="segmented" onChange={setActiveTab}>
        <Tabs.Item id="openbtt" title="OpenBTT Components">
          <VStack spacing={14}>
            {bannerVisible ? (
              <StatusBanner
                kind="warning"
                title="StatusBanner (from OpenBTT PermissionBanner)"
                message="Supports info / success / warning / error styles, selectable text, action button, and optional dismiss."
                actionTitle="Test Action"
                onAction={() => showToast({ title: "Banner action triggered!" })}
                onDismiss={() => setBannerVisible(false)}
              />
            ) : (
              <Button title="Restore StatusBanner" onClick={() => setBannerVisible(true)} />
            )}

            <Card title="ShortcutRecorder & ShortcutBadge" subtitle="AppKit local keyDown capture + native macOS keycap chips">
              <VStack spacing={10}>
                <ShortcutRecorder
                  label="Global Trigger Hotkey"
                  value={recordedHotkey}
                  onChange={(sc) => {
                    setRecordedHotkey(sc);
                    if (sc) showToast({ title: "Recorded " + sc });
                  }}
                />
                <HStack spacing={10}>
                  <Text font="caption" color="secondary" value="Live keycaps:" />
                  <ShortcutBadge shortcut={recordedHotkey || "⌘K"} highlighted />
                  <ShortcutBadge shortcut="⌃⌥↩" />
                  <ShortcutBadge shortcut="⌘," size="small" />
                </HStack>
              </VStack>
            </Card>

            <WaterfallBar
              title="WaterfallBar — Plugin Open Breakdown (from OpenBTT Profiler)"
              totalMs={34}
              items={[
                { label: "Transpile Cache", durationMs: 2.1, offsetMs: 0, color: Color.Blue, detail: "Sucrase disk hit" },
                { label: "IPC Data Load", durationMs: 14.5, offsetMs: 2.1, color: Color.Purple, detail: "prim.clipboard.list" },
                { label: "First Render", durationMs: 11.2, offsetMs: 16.6, color: Color.Orange, detail: "232 delta ops" },
                { label: "Host Present", durationMs: 3.4, offsetMs: 27.8, color: Color.Green, detail: "Resident NSPanel" }
              ]}
            />

            <KeyValueList
              title="KeyValueList (Selectable & Click-to-Copy Inspector Rows)"
              items={[
                { label: "Protocol Version", value: "v1 (Delta-Op)", icon: Icon.Bolt },
                { label: "Engine", value: "JavaScriptCore + SwiftUI 6", icon: Icon.Code, copyable: true },
                { label: "Bundle Path", value: "swiftui-tsx_SwiftUITSXRuntime.bundle", icon: Icon.Finder, copyable: true },
                { label: "Status", value: "Healthy", color: Color.Green }
              ]}
            />

            <CodeBlock
              title="CodeBlock — Component Registration Example"
              language="swift"
              code={SAMPLE_SWIFT}
              copyable
            />
          </VStack>
        </Tabs.Item>

        <Tabs.Item id="common" title="Common macOS Components">
          <VStack spacing={14}>
            <Grid columns={3} spacing={12}>
              <StatCard title="Warm Open P50" value="14 ms" delta="-38%" trend="up" subtitle="Resident panel + cache" icon={Icon.Bolt} />
              <StatCard title="Active Scripts" value="12" delta="+3" trend="up" subtitle="TSX + JS workers" icon={Icon.Code} />
              <StatCard title="JS Heap" value="18 MB" delta="0%" trend="neutral" subtitle="Isolated JSC slots" icon={Icon.Gear} />
            </Grid>

            <Card title="SearchField + TagList + DataTable" subtitle="Interactive filtering and clickable table rows">
              <VStack spacing={10}>
                <HStack spacing={10}>
                  <SearchField value={query} placeholder="Filter services by name or status..." onChange={setQuery} />
                  <TagList
                    tags={[
                      { id: "core", label: "core", color: Color.Blue },
                      { id: "runtime", label: "runtime", color: Color.Purple },
                      { id: "system", label: "system", color: Color.Green }
                    ]}
                    selectable
                    selected={selectedTags}
                    onChange={setSelectedTags}
                  />
                </HStack>

                <DataTable
                  columns={[
                    { key: "name", title: "Service" },
                    { key: "tag", title: "Layer", width: 90 },
                    { key: "status", title: "Status", width: 110 },
                    { key: "latency", title: "Latency", width: 84, align: "trailing" }
                  ]}
                  rows={filteredRows}
                  selectedRowId={selectedRowId}
                  onRowClick={(e) => {
                    setSelectedRowId(e.id);
                    showToast({ title: "Selected " + String(e.row.name || e.id) });
                  }}
                />
              </VStack>
            </Card>

            <Card title="SplitView + SettingRow + Disclosure" subtitle="Classic macOS settings & sidebar layout">
              <SplitView direction="horizontal" minLeading={170} idealLeading={200} maxLeading={250} height={240}>
                <VStack spacing={6} padding={8}>
                  <Text font="caption" weight="semibold" color="secondary" value="CATEGORIES" />
                  <Badge text="General" color={Color.Blue} />
                  <Badge text="Scripting" color={Color.Purple} />
                  <Badge text="Shortcuts" color={Color.Orange} />
                </VStack>
                <ScrollView spacing={8} padding={8}>
                  <SettingRow
                    title="Hot-Reload TSX Scripts"
                    subtitle="Automatically re-transpile and remount on file save"
                    icon={Icon.ArrowCounterclockwise}
                    accessory={<Toggle label="" value={autoReload} onChange={setAutoReload} />}
                  />
                  <SettingRow
                    title="Show Performance Badge"
                    subtitle="Overlay first-paint ms and delta op count"
                    icon={Icon.Sparkles}
                    accessory={<Toggle label="" value={perfOverlay} onChange={setPerfOverlay} />}
                  />
                  <Disclosure title="Advanced Runtime Diagnostics" subtitle="Click to expand">
                    <Text font="caption" color="secondary" value="Disk transpile cache uses SHA-256(path + pragma) + mtime + size for sub-millisecond warm hits." />
                  </Disclosure>
                </ScrollView>
              </SplitView>
            </Card>
          </VStack>
        </Tabs.Item>
      </Tabs>
    </ScrollView>
  );
}
