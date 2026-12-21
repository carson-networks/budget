import type {
  InstanceSettings as WireInstanceSettings,
  ProviderSyncSettings as WireProviderSyncSettings,
  SyncSettings as WireSyncSettings,
} from "../connectRPC/types.js";

export interface ProviderSyncSettings {
  enabled: boolean;
  intervalMinutes: number;
  timeoutMinutes: number;
}

export interface SyncSettings {
  plaid: ProviderSyncSettings;
}

export interface InstanceSettings {
  sync: SyncSettings;
}

// Client-side defaults shown before sync settings are saved (server returns zero values when unset).
export const DEFAULT_PROVIDER_SYNC_SETTINGS: ProviderSyncSettings = {
  enabled: false,
  intervalMinutes: 360,
  timeoutMinutes: 5,
};

export function mapProviderSyncSettings(
  wire?: WireProviderSyncSettings,
): ProviderSyncSettings {
  if (!wire) {
    return { ...DEFAULT_PROVIDER_SYNC_SETTINGS };
  }
  return {
    enabled: wire.enabled,
    intervalMinutes: wire.intervalMinutes,
    timeoutMinutes: wire.timeoutMinutes,
  };
}

export function mapSyncSettings(wire?: WireSyncSettings): SyncSettings {
  return {
    plaid: mapProviderSyncSettings(wire?.plaid),
  };
}

export function mapInstanceSettings(
  wire?: WireInstanceSettings,
): InstanceSettings {
  return {
    sync: mapSyncSettings(wire?.sync),
  };
}
