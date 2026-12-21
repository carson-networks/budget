import type { ProviderSyncSettings } from "../../models";

export const MIN_SYNC_INTERVAL_MINUTES = 60;
export const MIN_SYNC_TIMEOUT_MINUTES = 1;
export const MAX_SYNC_TIMEOUT_MINUTES = 60;

export interface SyncSettingsFormValues {
  enabled: boolean;
  intervalMinutes: string;
  timeoutMinutes: string;
}

export interface SyncSettingsFormErrors {
  intervalMinutes?: string;
  timeoutMinutes?: string;
}

const WHOLE_NUMBER_PATTERN = /^\d+$/;

function parseWholeMinutes(raw: string): number | null {
  const trimmed = raw.trim();
  if (!WHOLE_NUMBER_PATTERN.test(trimmed)) {
    return null;
  }
  const value = Number(trimmed);
  return Number.isSafeInteger(value) ? value : null;
}

export function fromSyncSettings(
  settings: ProviderSyncSettings,
): SyncSettingsFormValues {
  return {
    enabled: settings.enabled,
    intervalMinutes: String(settings.intervalMinutes),
    timeoutMinutes: String(settings.timeoutMinutes),
  };
}

// Mirrors server UpdateInstanceSettings sync rules regardless of whether enabled is true.
export function validateSyncSettingsForm(
  values: SyncSettingsFormValues,
): SyncSettingsFormErrors {
  const errors: SyncSettingsFormErrors = {};
  const interval = parseWholeMinutes(values.intervalMinutes);
  const timeout = parseWholeMinutes(values.timeoutMinutes);

  if (interval === null || interval < MIN_SYNC_INTERVAL_MINUTES) {
    errors.intervalMinutes = `Enter a whole number of at least ${MIN_SYNC_INTERVAL_MINUTES} minutes`;
  }

  if (
    timeout === null ||
    timeout < MIN_SYNC_TIMEOUT_MINUTES ||
    timeout > MAX_SYNC_TIMEOUT_MINUTES
  ) {
    errors.timeoutMinutes = `Enter a whole number between ${MIN_SYNC_TIMEOUT_MINUTES} and ${MAX_SYNC_TIMEOUT_MINUTES} minutes`;
  } else if (interval !== null && timeout >= interval) {
    errors.timeoutMinutes = "Must be less than the sync interval";
  }

  return errors;
}

export function isSyncSettingsFormValid(
  values: SyncSettingsFormValues,
): boolean {
  return Object.keys(validateSyncSettingsForm(values)).length === 0;
}

export function isSyncSettingsFormDirty(
  values: SyncSettingsFormValues,
  saved: ProviderSyncSettings,
): boolean {
  const baseline = fromSyncSettings(saved);
  return (
    values.enabled !== baseline.enabled ||
    values.intervalMinutes.trim() !== baseline.intervalMinutes ||
    values.timeoutMinutes.trim() !== baseline.timeoutMinutes
  );
}

/** Caller must have checked {@link isSyncSettingsFormValid}. */
export function toProviderSyncSettings(
  values: SyncSettingsFormValues,
): ProviderSyncSettings {
  const intervalMinutes = parseWholeMinutes(values.intervalMinutes);
  const timeoutMinutes = parseWholeMinutes(values.timeoutMinutes);
  if (intervalMinutes === null || timeoutMinutes === null) {
    throw new Error("Cannot convert invalid sync settings form values");
  }
  return {
    enabled: values.enabled,
    intervalMinutes,
    timeoutMinutes,
  };
}
