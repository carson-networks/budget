import { describe, expect, it } from "vitest";
import { timestampFromDate } from "@bufbuild/protobuf/wkt";
import type {
  APIKey as WireAPIKey,
  CreateAPIKeyResponse,
} from "../connectRPC/types";
import { mapApiKey, mapCreatedApiKey } from "./apiKey.js";

describe("mapApiKey", () => {
  it("maps wire fields and optional timestamps to domain", () => {
    const createdAt = new Date("2026-12-01T10:00:00.000Z");
    const lastUsedAt = new Date("2026-12-05T12:00:00.000Z");
    const wire: WireAPIKey = {
      $typeName: "apikey.v1.APIKey",
      $unknown: undefined,
      id: "key-1",
      name: "Carson's iPhone",
      createdAt: timestampFromDate(createdAt),
      lastUsedAt: timestampFromDate(lastUsedAt),
    };

    expect(mapApiKey(wire)).toEqual({
      id: "key-1",
      name: "Carson's iPhone",
      createdAt,
      lastUsedAt,
      revokedAt: undefined,
    });
  });

  it("maps revokedAt when present", () => {
    const revokedAt = new Date("2026-12-05T15:00:00.000Z");
    const wire: WireAPIKey = {
      $typeName: "apikey.v1.APIKey",
      $unknown: undefined,
      id: "key-2",
      name: "Old iPhone",
      revokedAt: timestampFromDate(revokedAt),
    };

    expect(mapApiKey(wire).revokedAt).toEqual(revokedAt);
  });
});

describe("mapCreatedApiKey", () => {
  it("maps created key and raw token", () => {
    const createdAt = new Date("2026-12-05T10:00:00.000Z");
    const wire: CreateAPIKeyResponse = {
      $typeName: "apikey.v1.CreateAPIKeyResponse",
      $unknown: undefined,
      apiKey: {
        $typeName: "apikey.v1.APIKey",
        $unknown: undefined,
        id: "key-3",
        name: "iPhone",
        createdAt: timestampFromDate(createdAt),
      },
      token: "opf_secret_token",
    };

    expect(mapCreatedApiKey(wire)).toEqual({
      apiKey: {
        id: "key-3",
        name: "iPhone",
        createdAt,
        lastUsedAt: undefined,
        revokedAt: undefined,
      },
      token: "opf_secret_token",
    });
  });
});
