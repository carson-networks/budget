import type {
  InstanceSettings as WireInstanceSettings,
  SyncSettings as WireSyncSettings,
} from "../connectRPC/types.js";

export interface SyncSettings {
  enabled: boolean;
  intervalMinutes: number;
  timeoutMinutes: number;
}

export interface InstanceSettings {
  sync: SyncSettings;
}

// Mirrors budget-server's DefaultSyncSettings().
export const DEFAULT_SYNC_SETTINGS: SyncSettings = {
  enabled: false,
  intervalMinutes: 360,
  timeoutMinutes: 5,
};

export function mapSyncSettings(wire?: WireSyncSettings): SyncSettings {
  if (!wire) {
    return { ...DEFAULT_SYNC_SETTINGS };
  }
  return {
    enabled: wire.enabled,
    intervalMinutes: wire.intervalMinutes,
    timeoutMinutes: wire.timeoutMinutes,
  };
}

export function mapInstanceSettings(
  wire?: WireInstanceSettings,
): InstanceSettings {
  return {
    sync: mapSyncSettings(wire?.sync),
  };
}
