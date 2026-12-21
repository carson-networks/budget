import { mutationOptions, queryOptions } from "@tanstack/react-query";
import { settingsClient } from "../connectRPC/connect.js";
import { mapInstanceSettings, type SyncSettings } from "../models";
import { invalidatesOnSettled } from "./invalidate.js";
import { rpc } from "./rpc.js";

export const settingsQueries = {
  all: () => ["settings"] as const,

  instance: () =>
    queryOptions({
      queryKey: [...settingsQueries.all(), "instance"] as const,
      queryFn: () => rpc(settingsClient.getInstanceSettings({})),
      select: (response) => mapInstanceSettings(response.settings),
    }),
};

export const settingsMutations = {
  updateSync: mutationOptions({
    mutationKey: ["settings", "instance", "sync"],
    mutationFn: (sync: SyncSettings) =>
      rpc(
        settingsClient.updateInstanceSettings({
          namespace: { case: "sync", value: { plaid: sync.plaid } },
        }),
      ).then((response) => mapInstanceSettings(response.settings)),
    ...invalidatesOnSettled(settingsQueries.all()),
  }),
};
