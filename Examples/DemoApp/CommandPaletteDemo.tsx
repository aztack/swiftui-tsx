import { List, ActionPanel, Action, Icon, Color, useState, showToast } from "swiftui-tsx";

const COMMANDS = [
  { id: "build", title: "构建项目", subtitle: "swift build", tag: "Swift", color: Color.Blue },
  { id: "test", title: "运行测试", subtitle: "swift test", tag: "QA", color: Color.Green },
  { id: "docs", title: "打开文档", subtitle: "https://github.com/aztack/swiftui-tsx", tag: "Web", color: Color.Purple }
];

export default function CommandPaletteDemo() {
  const [pinned, setPinned] = useState<string[]>([]);

  return (
    <List navigationTitle="Quick Commands" searchBarPlaceholder="Search by English or Pinyin (e.g. gjxm)...">
      {COMMANDS.map((cmd) => {
        const isPinned = pinned.includes(cmd.id);
        return (
          <List.Item
            key={cmd.id}
            id={cmd.id}
            title={cmd.title}
            subtitle={cmd.subtitle}
            icon={isPinned ? Icon.Pin : Icon.Terminal}
            accessories={[{ tag: { value: cmd.tag, color: cmd.color } }]}
            actions={
              <ActionPanel>
                <Action.CopyToClipboard title="Copy Command" content={cmd.subtitle} />
                <Action
                  title={isPinned ? "Unpin" : "Pin"}
                  icon={isPinned ? Icon.PinSlash : Icon.Pin}
                  shortcut="⌘P"
                  onAction={() => {
                    setPinned((prev) => prev.includes(cmd.id) ? prev.filter((x) => x !== cmd.id) : [...prev, cmd.id]);
                    showToast({ title: isPinned ? "Unpinned" : "Pinned " + cmd.title });
                  }}
                />
              </ActionPanel>
            }
          />
        );
      })}
    </List>
  );
}
