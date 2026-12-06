import { mutationOptions, queryOptions } from "@tanstack/react-query";
import { apiKeyClient } from "../connectRPC/connect.js";
import { mapApiKey, mapCreatedApiKey } from "../models";
import { invalidatesOnSettled } from "./invalidate.js";
import { rpc } from "./rpc.js";

export const apiKeyQueries = {
  all: () => ["apiKeys"] as const,

  list: () =>
    queryOptions({
      queryKey: [...apiKeyQueries.all(), "list"] as const,
      queryFn: () => rpc(apiKeyClient.listAPIKeys({})),
      select: (response) =>
        (response.apiKeys ?? []).filter(Boolean).map(mapApiKey),
    }),
};

export const apiKeyMutations = {
  create: mutationOptions({
    mutationKey: ["apiKeys", "create"],
    mutationFn: (name: string) =>
      rpc(apiKeyClient.createAPIKey({ name })).then(mapCreatedApiKey),
    ...invalidatesOnSettled(apiKeyQueries.all()),
  }),

  revoke: mutationOptions({
    mutationKey: ["apiKeys", "revoke"],
    mutationFn: (id: string) => rpc(apiKeyClient.revokeAPIKey({ id })),
    ...invalidatesOnSettled(apiKeyQueries.all()),
  }),
};
