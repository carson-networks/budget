import { create } from "@bufbuild/protobuf";
import { useMutation, useQuery } from "@tanstack/react-query";
import { act, renderHook, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  APIKeySchema,
  CreateAPIKeyResponseSchema,
  ListAPIKeysResponseSchema,
} from "../connectRPC/types.js";
import {
  createTestQueryClient,
  createWrapper,
} from "../test/renderWithProviders.js";
import { apiKeyMutations, apiKeyQueries } from "./apiKeys.js";

const api = vi.hoisted(() => ({
  listAPIKeys: vi.fn(),
  createAPIKey: vi.fn(),
  revokeAPIKey: vi.fn(),
}));
vi.mock("../connectRPC/connect.js", () => ({ apiKeyClient: api }));

describe("apiKeyQueries.list", () => {
  beforeEach(() => vi.resetAllMocks());

  it("fetches and maps API keys", async () => {
    api.listAPIKeys.mockResolvedValue(
      create(ListAPIKeysResponseSchema, {
        apiKeys: [
          create(APIKeySchema, {
            id: "k1",
            name: "Carson's iPhone",
          }),
        ],
      }),
    );

    const { result } = renderHook(() => useQuery(apiKeyQueries.list()), {
      wrapper: createWrapper(createTestQueryClient()),
    });

    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(api.listAPIKeys).toHaveBeenCalledWith({});
    expect(result.current.data).toEqual([
      expect.objectContaining({ id: "k1", name: "Carson's iPhone" }),
    ]);
  });

  it("surfaces RPC failures as Error", async () => {
    api.listAPIKeys.mockRejectedValue(new Error("down"));
    const { result } = renderHook(() => useQuery(apiKeyQueries.list()), {
      wrapper: createWrapper(createTestQueryClient()),
    });

    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.error?.message).toBe("down");
  });
});

describe("apiKeyMutations", () => {
  beforeEach(() => {
    vi.resetAllMocks();
    api.createAPIKey.mockResolvedValue(
      create(CreateAPIKeyResponseSchema, {
        apiKey: create(APIKeySchema, { id: "k2", name: "iPhone" }),
        token: "secret-token",
      }),
    );
    api.revokeAPIKey.mockResolvedValue({});
  });

  it("create sends the key name, returns the mapped token, and invalidates apiKeys", async () => {
    const qc = createTestQueryClient();
    qc.setQueryData(
      apiKeyQueries.list().queryKey,
      create(ListAPIKeysResponseSchema, { apiKeys: [] }),
    );

    const { result } = renderHook(() => useMutation(apiKeyMutations.create), {
      wrapper: createWrapper(qc),
    });

    let created;
    await act(async () => {
      created = await result.current.mutateAsync("iPhone");
    });

    expect(api.createAPIKey).toHaveBeenCalledWith({ name: "iPhone" });
    expect(created).toEqual({
      apiKey: expect.objectContaining({ id: "k2", name: "iPhone" }),
      token: "secret-token",
    });
    expect(qc.getQueryState(apiKeyQueries.list().queryKey)?.isInvalidated).toBe(
      true,
    );
  });

  it("revoke sends the key id and invalidates apiKeys", async () => {
    const qc = createTestQueryClient();
    qc.setQueryData(
      apiKeyQueries.list().queryKey,
      create(ListAPIKeysResponseSchema, { apiKeys: [] }),
    );

    const { result } = renderHook(() => useMutation(apiKeyMutations.revoke), {
      wrapper: createWrapper(qc),
    });

    await act(async () => {
      await result.current.mutateAsync("k2");
    });

    expect(api.revokeAPIKey).toHaveBeenCalledWith({ id: "k2" });
    expect(qc.getQueryState(apiKeyQueries.list().queryKey)?.isInvalidated).toBe(
      true,
    );
  });
});
