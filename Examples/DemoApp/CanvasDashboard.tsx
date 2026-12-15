import {
  VStack,
  HStack,
  Grid,
  Card,
  Text,
  Button,
  TextField,
  Toggle,
  Badge,
  Spacer,
  callHost,
  useState,
  useEffect,
  showToast
} from "swiftui-tsx";

interface ProjectStatus {
  name: string;
  branch: string;
  clean: boolean;
}

export default function WorkspaceDashboard() {
  const [filter, setFilter] = useState("");
  const [onlyDirty, setOnlyDirty] = useState(false);
  const [projects, setProjects] = useState<ProjectStatus[]>([
    { name: "swiftui-tsx", branch: "main", clean: true },
    { name: "open-btt", branch: "develop", clean: false }
  ]);

  const visible = projects.filter((p) => {
    if (onlyDirty && p.clean) return false;
    return !filter || p.name.toLowerCase().includes(filter.toLowerCase());
  });

  return (
    <VStack spacing={14} padding={16}>
      <HStack spacing={10}>
        <Text font="title2" weight="bold" value="Workspace Dashboard" />
        <Spacer />
        <Badge text={visible.length + " repos"} color="#007AFF" />
      </HStack>

      <HStack spacing={12}>
        <TextField placeholder="Filter repositories..." value={filter} onChange={setFilter} maxWidth="infinity" />
        <Toggle label="Dirty only" value={onlyDirty} onChange={setOnlyDirty} />
      </HStack>

      <Grid columns={2} spacing={12}>
        {visible.map((repo) => (
          <Card
            key={repo.name}
            title={repo.name}
            subtitle={"branch: " + repo.branch}
            header={<Badge text={repo.clean ? "Clean" : "Modified"} color={repo.clean ? "#34C759" : "#FF9500"} />}
            footer={
              <HStack>
                <Button
                  title="Ping Host"
                  variant="bordered"
                  onClick={async () => {
                    try {
                      const res = await callHost<{ message: string }>("pingRepo", { name: repo.name });
                      showToast({ title: res.message });
                    } catch {
                      showToast({ title: "Selected " + repo.name });
                    }
                  }}
                />
              </HStack>
            }
          />
        ))}
      </Grid>
    </VStack>
  );
}
