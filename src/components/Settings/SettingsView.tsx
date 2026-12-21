import { Stack } from "@mantine/core";
import { useQuery } from "@tanstack/react-query";
import { DEFAULT_PROVIDER_SYNC_SETTINGS } from "../../models/index.js";
import { settingsQueries } from "../../queries/settings.js";
import { ErrorAlert } from "../shared/ErrorAlert.js";
import { LoadingState } from "../shared/LoadingState.js";
import { ViewShell } from "../shared/ViewShell.js";
import { SyncSettingsSection } from "./SyncSettingsSection.js";

export default function SettingsView() {
  const { data, isLoading, error } = useQuery(settingsQueries.instance());

  if (isLoading) {
    return <LoadingState />;
  }

  if (error) {
    return <ErrorAlert error={error} />;
  }

  const sync = data?.sync ?? { plaid: DEFAULT_PROVIDER_SYNC_SETTINGS };

  return (
    <ViewShell title="Settings">
      <Stack gap="md" style={{ flex: 1, minHeight: 0, overflow: "auto" }}>
        <SyncSettingsSection settings={sync} />
      </Stack>
    </ViewShell>
  );
}
