import { Box, Stack, Text } from "@mantine/core";
import type { SyncSettings } from "../../models/index.js";
import { SectionCard } from "../shared/SectionCard.js";
import { ProviderSyncCard } from "./ProviderSyncCard.js";

type SyncSettingsSectionProps = {
  settings: SyncSettings;
};

export function SyncSettingsSection({ settings }: SyncSettingsSectionProps) {
  // Remount when saved server values change so inputs reset without an effect.
  const plaidKey = `plaid-${settings.plaid.enabled}-${settings.plaid.intervalMinutes}-${settings.plaid.timeoutMinutes}`;

  return (
    <SectionCard
      header={
        <Text fw={700} size="sm">
          Automatic sync
        </Text>
      }
    >
      <Box p="md">
        <Stack gap="md">
          <Text size="sm" c="dimmed">
            Sync bank accounts on a schedule. Apple Wallet accounts sync from
            the iPhone app.
          </Text>
          <ProviderSyncCard
            key={plaidKey}
            provider="plaid"
            title="Plaid"
            syncSettings={settings}
          />
        </Stack>
      </Box>
    </SectionCard>
  );
}
