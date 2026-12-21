import {
  Alert,
  Box,
  Button,
  Group,
  NumberInput,
  Paper,
  SimpleGrid,
  Stack,
  Switch,
  Text,
} from "@mantine/core";
import { useMutation } from "@tanstack/react-query";
import { useState, type FormEvent } from "react";
import type { SyncSettings } from "../../models/index.js";
import { settingsMutations } from "../../queries/settings.js";
import {
  fromSyncSettings,
  isSyncSettingsFormDirty,
  isSyncSettingsFormValid,
  toProviderSyncSettings,
  validateSyncSettingsForm,
  type SyncSettingsFormErrors,
  type SyncSettingsFormValues,
} from "./syncSettingsForm.js";

type ProviderSyncCardProps = {
  title: string;
  description?: string;
  syncSettings: SyncSettings;
  provider: keyof SyncSettings;
};

export function ProviderSyncCard({
  title,
  description,
  syncSettings,
  provider,
}: ProviderSyncCardProps) {
  const saved = syncSettings[provider];
  const [values, setValues] = useState<SyncSettingsFormValues>(() =>
    fromSyncSettings(saved),
  );
  const [errors, setErrors] = useState<SyncSettingsFormErrors>({});
  const [errorDismissed, setErrorDismissed] = useState(false);
  const mutation = useMutation(settingsMutations.updateSync);
  const isDirty = isSyncSettingsFormDirty(values, saved);

  const handleFieldChange = (
    field: "intervalMinutes" | "timeoutMinutes",
    value: string,
  ) => {
    setValues((prev) => ({ ...prev, [field]: value }));
    // Changing the interval can resolve a cross-field timeout error.
    setErrors((prev) =>
      field === "intervalMinutes"
        ? { ...prev, intervalMinutes: undefined, timeoutMinutes: undefined }
        : { ...prev, timeoutMinutes: undefined },
    );
  };

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    const nextErrors = validateSyncSettingsForm(values);
    if (!isSyncSettingsFormValid(values)) {
      setErrors(nextErrors);
      return;
    }
    setErrors({});
    setErrorDismissed(false);
    mutation.mutate({
      ...syncSettings,
      [provider]: toProviderSyncSettings(values),
    });
  };

  return (
    <Paper withBorder p="md" radius="sm">
      <Stack gap="sm">
        <Stack gap={2}>
          <Text fw={600} size="sm" c="var(--mantine-color-bright)">
            {title}
          </Text>
          {description ? <Text size="xs">{description}</Text> : null}
        </Stack>
        <Box component="form" onSubmit={handleSubmit} noValidate>
          <Stack gap="md">
            <Switch
              label="Sync automatically"
              checked={values.enabled}
              onChange={(event) => {
                const { checked } = event.currentTarget;
                setValues((prev) => ({ ...prev, enabled: checked }));
              }}
            />
            <SimpleGrid
              cols={{ base: 1, sm: 2 }}
              spacing="md"
              style={{ alignItems: "start" }}
            >
              <NumberInput
                label="How often (minutes)"
                placeholder="360"
                value={values.intervalMinutes}
                onChange={(value) =>
                  handleFieldChange("intervalMinutes", String(value))
                }
                error={errors.intervalMinutes}
                disabled={!values.enabled}
                hideControls
                allowDecimal={false}
                allowNegative={false}
                clampBehavior="none"
              />
              <NumberInput
                label="Sync timeout (minutes)"
                placeholder="5"
                value={values.timeoutMinutes}
                onChange={(value) =>
                  handleFieldChange("timeoutMinutes", String(value))
                }
                error={errors.timeoutMinutes}
                disabled={!values.enabled}
                hideControls
                allowDecimal={false}
                allowNegative={false}
                clampBehavior="none"
              />
            </SimpleGrid>
            {mutation.isError && !errorDismissed ? (
              <Alert
                color="red"
                title="Could not save sync settings"
                withCloseButton
                onClose={() => setErrorDismissed(true)}
              >
                {mutation.error.message}
              </Alert>
            ) : null}
            <Group>
              <Button
                type="submit"
                disabled={!isDirty}
                loading={mutation.isPending}
              >
                Save
              </Button>
            </Group>
          </Stack>
        </Box>
      </Stack>
    </Paper>
  );
}
