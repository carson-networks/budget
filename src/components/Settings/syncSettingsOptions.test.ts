import { describe, expect, it } from "vitest";
import {
  formatSyncInterval,
  formatSyncTimeout,
  SYNC_INTERVAL_OPTIONS,
  SYNC_TIMEOUT_OPTIONS,
} from "./syncSettingsOptions.js";

describe("formatSyncInterval", () => {
  it.each([
    [60, "Every hour"],
    [180, "Every 3 hours"],
    [360, "Every 6 hours"],
    [720, "Every 12 hours"],
    [1440, "Every 24 hours"],
  ])("formats preset %d minutes as %s", (minutes, expected) => {
    expect(formatSyncInterval(minutes)).toBe(expected);
  });

  it("formats off-preset values as Every N minutes", () => {
    expect(formatSyncInterval(90)).toBe("Every 90 minutes");
    expect(formatSyncInterval(45)).toBe("Every 45 minutes");
  });
});

describe("formatSyncTimeout", () => {
  it.each([
    [5, "5 minutes"],
    [10, "10 minutes"],
    [15, "15 minutes"],
    [30, "30 minutes"],
  ])("formats preset %d minutes as %s", (minutes, expected) => {
    expect(formatSyncTimeout(minutes)).toBe(expected);
  });

  it("formats off-preset values as N minutes", () => {
    expect(formatSyncTimeout(45)).toBe("45 minutes");
    expect(formatSyncTimeout(2)).toBe("2 minutes");
  });
});

describe("sync setting presets", () => {
  it("satisfies timeout < interval and interval >= 60 for every pair", () => {
    for (const timeout of SYNC_TIMEOUT_OPTIONS) {
      for (const interval of SYNC_INTERVAL_OPTIONS) {
        expect(interval.minutes).toBeGreaterThanOrEqual(60);
        expect(timeout.minutes).toBeLessThan(interval.minutes);
      }
    }
  });
});
