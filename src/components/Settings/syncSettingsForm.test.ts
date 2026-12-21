import { describe, expect, it } from "vitest";
import type { ProviderSyncSettings } from "../../models";
import {
  fromSyncSettings,
  isSyncSettingsFormDirty,
  isSyncSettingsFormValid,
  MAX_SYNC_TIMEOUT_MINUTES,
  MIN_SYNC_INTERVAL_MINUTES,
  MIN_SYNC_TIMEOUT_MINUTES,
  toProviderSyncSettings,
  validateSyncSettingsForm,
  type SyncSettingsFormValues,
} from "./syncSettingsForm.js";

const savedSettings: ProviderSyncSettings = {
  enabled: true,
  intervalMinutes: 360,
  timeoutMinutes: 5,
};

const validValues: SyncSettingsFormValues = {
  enabled: true,
  intervalMinutes: "360",
  timeoutMinutes: "5",
};

describe("syncSettingsForm", () => {
  it("exports the expected server-matching bounds", () => {
    expect(MIN_SYNC_INTERVAL_MINUTES).toBe(60);
    expect(MIN_SYNC_TIMEOUT_MINUTES).toBe(1);
    expect(MAX_SYNC_TIMEOUT_MINUTES).toBe(60);
  });

  it("round-trips ProviderSyncSettings values including trimmed whitespace", () => {
    const formValues = fromSyncSettings(savedSettings);
    expect(formValues).toEqual({
      enabled: true,
      intervalMinutes: "360",
      timeoutMinutes: "5",
    });
    expect(toProviderSyncSettings(formValues)).toEqual(savedSettings);
    expect(
      toProviderSyncSettings({
        enabled: false,
        intervalMinutes: "  120 ",
        timeoutMinutes: "\t15\n",
      }),
    ).toEqual({
      enabled: false,
      intervalMinutes: 120,
      timeoutMinutes: 15,
    });
  });

  it("throws from toProviderSyncSettings when given unparseable values", () => {
    expect(() =>
      toProviderSyncSettings({
        enabled: true,
        intervalMinutes: "abc",
        timeoutMinutes: "5",
      }),
    ).toThrow();
  });

  describe("validateSyncSettingsForm / isSyncSettingsFormValid", () => {
    it.each([
      ["60", "1"],
      ["60", "59"],
      ["61", "60"],
      ["43200", "5"],
      [" 120 ", " 10 "],
    ])(
      "accepts valid boundaries interval=%s timeout=%s",
      (intervalMinutes, timeoutMinutes) => {
        const values: SyncSettingsFormValues = {
          enabled: true,
          intervalMinutes,
          timeoutMinutes,
        };
        expect(validateSyncSettingsForm(values)).toEqual({});
        expect(isSyncSettingsFormValid(values)).toBe(true);
      },
    );

    it.each([
      ["", "empty string"],
      ["   ", "whitespace only"],
      ["abc", "non-numeric"],
      ["60.5", "decimal"],
      ["-10", "negative"],
      ["60m", "trailing characters"],
      ["0", "zero"],
      ["59", "below minimum interval"],
    ])("rejects interval %j (%s)", (intervalMinutes) => {
      const values: SyncSettingsFormValues = {
        ...validValues,
        intervalMinutes,
      };
      const errors = validateSyncSettingsForm(values);
      expect(errors.intervalMinutes).toBeTruthy();
      expect(isSyncSettingsFormValid(values)).toBe(false);
    });

    it.each([
      ["", "empty string"],
      ["   ", "whitespace only"],
      ["abc", "non-numeric"],
      ["5.5", "decimal"],
      ["-10", "negative"],
      ["5m", "trailing characters"],
      ["0", "below minimum timeout"],
      ["61", "above maximum timeout"],
    ])("rejects timeout %j (%s)", (timeoutMinutes) => {
      const values: SyncSettingsFormValues = {
        ...validValues,
        timeoutMinutes,
      };
      const errors = validateSyncSettingsForm(values);
      expect(errors.timeoutMinutes).toBeTruthy();
      expect(isSyncSettingsFormValid(values)).toBe(false);
    });

    it("rejects non-safe integer strings", () => {
      const values: SyncSettingsFormValues = {
        ...validValues,
        intervalMinutes: "99999999999999999999",
      };
      expect(validateSyncSettingsForm(values).intervalMinutes).toBeTruthy();
      expect(isSyncSettingsFormValid(values)).toBe(false);
    });

    it("rejects timeout equal to interval", () => {
      const values: SyncSettingsFormValues = {
        enabled: true,
        intervalMinutes: "60",
        timeoutMinutes: "60",
      };
      expect(validateSyncSettingsForm(values)).toEqual({
        timeoutMinutes: "Must be less than the sync interval",
      });
      expect(isSyncSettingsFormValid(values)).toBe(false);
    });

    it("enforces validation even when enabled is false", () => {
      const values: SyncSettingsFormValues = {
        enabled: false,
        intervalMinutes: "30",
        timeoutMinutes: "65",
      };
      const errors = validateSyncSettingsForm(values);
      expect(errors.intervalMinutes).toBeTruthy();
      expect(errors.timeoutMinutes).toBeTruthy();
      expect(isSyncSettingsFormValid(values)).toBe(false);
    });
  });

  describe("isSyncSettingsFormDirty", () => {
    it("is false when unchanged, including surrounding whitespace", () => {
      expect(isSyncSettingsFormDirty(validValues, savedSettings)).toBe(false);
      expect(
        isSyncSettingsFormDirty(
          {
            enabled: true,
            intervalMinutes: " 360 ",
            timeoutMinutes: "\t5 ",
          },
          savedSettings,
        ),
      ).toBe(false);
    });

    it("is true when enabled, intervalMinutes, or timeoutMinutes differs", () => {
      expect(
        isSyncSettingsFormDirty(
          { ...validValues, enabled: false },
          savedSettings,
        ),
      ).toBe(true);
      expect(
        isSyncSettingsFormDirty(
          { ...validValues, intervalMinutes: "180" },
          savedSettings,
        ),
      ).toBe(true);
      expect(
        isSyncSettingsFormDirty(
          { ...validValues, timeoutMinutes: "10" },
          savedSettings,
        ),
      ).toBe(true);
    });
  });
});
