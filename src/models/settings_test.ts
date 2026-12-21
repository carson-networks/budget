import { describe, expect, it } from "vitest";
import type {
  InstanceSettings as WireInstanceSettings,
  ProviderSyncSettings as WireProviderSyncSettings,
  SyncSettings as WireSyncSettings,
} from "../connectRPC/types.js";
import {
  DEFAULT_PROVIDER_SYNC_SETTINGS,
  mapInstanceSettings,
  mapProviderSyncSettings,
  mapSyncSettings,
} from "./settings.js";

describe("mapProviderSyncSettings", () => {
  it("maps populated wire fields to domain", () => {
    const wire: WireProviderSyncSettings = {
      $typeName: "settings.v1.ProviderSyncSettings",
      $unknown: undefined,
      enabled: true,
      intervalMinutes: 180,
      timeoutMinutes: 15,
    };

    expect(mapProviderSyncSettings(wire)).toEqual({
      enabled: true,
      intervalMinutes: 180,
      timeoutMinutes: 15,
    });
  });

  it("returns defaults when wire message is undefined", () => {
    const mapped = mapProviderSyncSettings(undefined);
    expect(mapped).toEqual(DEFAULT_PROVIDER_SYNC_SETTINGS);
    expect(mapped).not.toBe(DEFAULT_PROVIDER_SYNC_SETTINGS);
  });
});

describe("mapSyncSettings", () => {
  it("maps populated wire plaid settings to domain", () => {
    const wire: WireSyncSettings = {
      $typeName: "settings.v1.SyncSettings",
      $unknown: undefined,
      plaid: {
        $typeName: "settings.v1.ProviderSyncSettings",
        $unknown: undefined,
        enabled: true,
        intervalMinutes: 180,
        timeoutMinutes: 15,
      },
    };

    expect(mapSyncSettings(wire)).toEqual({
      plaid: {
        enabled: true,
        intervalMinutes: 180,
        timeoutMinutes: 15,
      },
    });
  });

  it("returns defaults when wire message or plaid is undefined", () => {
    const fromUndefined = mapSyncSettings(undefined);
    expect(fromUndefined).toEqual({
      plaid: DEFAULT_PROVIDER_SYNC_SETTINGS,
    });
    expect(fromUndefined.plaid).not.toBe(DEFAULT_PROVIDER_SYNC_SETTINGS);

    const fromMissingPlaid = mapSyncSettings({
      $typeName: "settings.v1.SyncSettings",
      $unknown: undefined,
      plaid: undefined,
    });
    expect(fromMissingPlaid).toEqual({
      plaid: DEFAULT_PROVIDER_SYNC_SETTINGS,
    });
    expect(fromMissingPlaid.plaid).not.toBe(DEFAULT_PROVIDER_SYNC_SETTINGS);
  });
});

describe("mapInstanceSettings", () => {
  it("maps populated wire instance settings to domain", () => {
    const wire: WireInstanceSettings = {
      $typeName: "settings.v1.InstanceSettings",
      $unknown: undefined,
      sync: {
        $typeName: "settings.v1.SyncSettings",
        $unknown: undefined,
        plaid: {
          $typeName: "settings.v1.ProviderSyncSettings",
          $unknown: undefined,
          enabled: true,
          intervalMinutes: 720,
          timeoutMinutes: 10,
        },
      },
    };

    expect(mapInstanceSettings(wire)).toEqual({
      sync: {
        plaid: {
          enabled: true,
          intervalMinutes: 720,
          timeoutMinutes: 10,
        },
      },
    });
  });

  it("returns default provider sync settings when instance or sync is undefined", () => {
    expect(mapInstanceSettings(undefined)).toEqual({
      sync: { plaid: DEFAULT_PROVIDER_SYNC_SETTINGS },
    });
    expect(
      mapInstanceSettings({
        $typeName: "settings.v1.InstanceSettings",
        $unknown: undefined,
        sync: undefined,
      }),
    ).toEqual({
      sync: { plaid: DEFAULT_PROVIDER_SYNC_SETTINGS },
    });
  });
});
