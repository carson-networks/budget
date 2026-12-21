import { create } from "@bufbuild/protobuf";
import { useMutation, useQuery } from "@tanstack/react-query";
import { act, renderHook, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  GetInstanceSettingsResponseSchema,
  InstanceSettingsSchema,
  ProviderSyncSettingsSchema,
  SyncSettingsSchema,
  UpdateInstanceSettingsResponseSchema,
} from "../connectRPC/types.js";
import {
  createTestQueryClient,
  createWrapper,
} from "../test/renderWithProviders.js";
import { settingsMutations, settingsQueries } from "./settings.js";

const api = vi.hoisted(() => ({
  getInstanceSettings: vi.fn(),
  updateInstanceSettings: vi.fn(),
}));
vi.mock("../connectRPC/connect.js", () => ({ settingsClient: api }));

describe("settingsQueries.instance", () => {
  beforeEach(() => vi.resetAllMocks());

  it("fetches and maps instance settings", async () => {
    api.getInstanceSettings.mockResolvedValue(
      create(GetInstanceSettingsResponseSchema, {
        settings: create(InstanceSettingsSchema, {
          sync: create(SyncSettingsSchema, {
            plaid: create(ProviderSyncSettingsSchema, {
              enabled: true,
              intervalMinutes: 360,
              timeoutMinutes: 10,
            }),
          }),
        }),
      }),
    );

    const { result } = renderHook(() => useQuery(settingsQueries.instance()), {
      wrapper: createWrapper(createTestQueryClient()),
    });

    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(api.getInstanceSettings).toHaveBeenCalledWith({});
    expect(result.current.data).toEqual({
      sync: {
        plaid: {
          enabled: true,
          intervalMinutes: 360,
          timeoutMinutes: 10,
        },
      },
    });
  });

  it("surfaces RPC failures as Error", async () => {
    api.getInstanceSettings.mockRejectedValue(new Error("down"));
    const { result } = renderHook(() => useQuery(settingsQueries.instance()), {
      wrapper: createWrapper(createTestQueryClient()),
    });

    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.error?.message).toBe("down");
  });
});

describe("settingsMutations.updateSync", () => {
  beforeEach(() => {
    vi.resetAllMocks();
    api.updateInstanceSettings.mockResolvedValue(
      create(UpdateInstanceSettingsResponseSchema, {
        settings: create(InstanceSettingsSchema, {
          sync: create(SyncSettingsSchema, {
            plaid: create(ProviderSyncSettingsSchema, {
              enabled: true,
              intervalMinutes: 180,
              timeoutMinutes: 15,
            }),
          }),
        }),
      }),
    );
  });

  it("sends the wholesale sync oneof case, returns mapped settings, and invalidates settings", async () => {
    const qc = createTestQueryClient();
    qc.setQueryData(
      settingsQueries.instance().queryKey,
      create(GetInstanceSettingsResponseSchema, {}),
    );

    const { result } = renderHook(
      () => useMutation(settingsMutations.updateSync),
      { wrapper: createWrapper(qc) },
    );

    const input = {
      plaid: {
        enabled: true,
        intervalMinutes: 180,
        timeoutMinutes: 15,
      },
    };

    let updated;
    await act(async () => {
      updated = await result.current.mutateAsync(input);
    });

    expect(api.updateInstanceSettings).toHaveBeenCalledExactlyOnceWith({
      namespace: { case: "sync", value: { plaid: input.plaid } },
    });
    expect(updated).toEqual({ sync: input });
    expect(
      qc.getQueryState(settingsQueries.instance().queryKey)?.isInvalidated,
    ).toBe(true);
  });

  it("invalidates settings even when the mutation fails, and surfaces the error", async () => {
    api.updateInstanceSettings.mockRejectedValue(new Error("save failed"));
    const qc = createTestQueryClient();
    qc.setQueryData(
      settingsQueries.instance().queryKey,
      create(GetInstanceSettingsResponseSchema, {}),
    );

    const { result } = renderHook(
      () => useMutation(settingsMutations.updateSync),
      { wrapper: createWrapper(qc) },
    );

    await expect(
      act(() =>
        result.current.mutateAsync({
          plaid: {
            enabled: false,
            intervalMinutes: 360,
            timeoutMinutes: 5,
          },
        }),
      ),
    ).rejects.toThrow("save failed");
    expect(
      qc.getQueryState(settingsQueries.instance().queryKey)?.isInvalidated,
    ).toBe(true);
  });
});
