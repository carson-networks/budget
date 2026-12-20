import { describe, expect, it } from "vitest";
import type {
  InstanceSettings as WireInstanceSettings,
  SyncSettings as WireSyncSettings,
} from "../connectRPC/types.js";
import {
  DEFAULT_SYNC_SETTINGS,
  mapInstanceSettings,
  mapSyncSettings,
} from "./settings.js";

describe("mapSyncSettings", () => {
  it("maps populated wire fields to domain", () => {
    const wire: WireSyncSettings = {
      $typeName: "settings.v1.SyncSettings",
      $unknown: undefined,
      enabled: true,
      intervalMinutes: 180,
      timeoutMinutes: 15,
    };

    expect(mapSyncSettings(wire)).toEqual({
      enabled: true,
      intervalMinutes: 180,
      timeoutMinutes: 15,
    });
  });

  it("returns defaults when wire message is undefined", () => {
    const mapped = mapSyncSettings(undefined);
    expect(mapped).toEqual(DEFAULT_SYNC_SETTINGS);
    expect(mapped).not.toBe(DEFAULT_SYNC_SETTINGS);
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
        enabled: true,
        intervalMinutes: 720,
        timeoutMinutes: 10,
      },
    };

    expect(mapInstanceSettings(wire)).toEqual({
      sync: {
        enabled: true,
        intervalMinutes: 720,
        timeoutMinutes: 10,
      },
    });
  });

  it("returns default sync settings when instance or sync is undefined", () => {
    expect(mapInstanceSettings(undefined)).toEqual({
      sync: DEFAULT_SYNC_SETTINGS,
    });
    expect(
      mapInstanceSettings({
        $typeName: "settings.v1.InstanceSettings",
        $unknown: undefined,
        sync: undefined,
      }),
    ).toEqual({
      sync: DEFAULT_SYNC_SETTINGS,
    });
  });
});
