export interface SyncSettingOption {
  minutes: number;
  label: string;
}

export const SYNC_INTERVAL_OPTIONS: readonly SyncSettingOption[] = [
  { minutes: 60, label: "Every hour" },
  { minutes: 180, label: "Every 3 hours" },
  { minutes: 360, label: "Every 6 hours" },
  { minutes: 720, label: "Every 12 hours" },
  { minutes: 1440, label: "Every 24 hours" },
];

export const SYNC_TIMEOUT_OPTIONS: readonly SyncSettingOption[] = [
  { minutes: 5, label: "5 minutes" },
  { minutes: 10, label: "10 minutes" },
  { minutes: 15, label: "15 minutes" },
  { minutes: 30, label: "30 minutes" },
];

export function formatSyncInterval(minutes: number): string {
  const match = SYNC_INTERVAL_OPTIONS.find((opt) => opt.minutes === minutes);
  return match ? match.label : `Every ${minutes} minutes`;
}

export function formatSyncTimeout(minutes: number): string {
  const match = SYNC_TIMEOUT_OPTIONS.find((opt) => opt.minutes === minutes);
  return match ? match.label : `${minutes} minutes`;
}
