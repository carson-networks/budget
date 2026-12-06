import type {
  APIKey as WireAPIKey,
  CreateAPIKeyResponse,
} from "../connectRPC/types";
import { optionalDateFromTimestamp } from "./timestamp.js";

export type ApiKey = {
  id: string;
  name: string;
  createdAt?: Date;
  lastUsedAt?: Date;
  revokedAt?: Date;
};

export type CreatedApiKey = {
  apiKey?: ApiKey;
  token: string;
};

export function mapApiKey(wire: WireAPIKey): ApiKey {
  return {
    id: wire.id,
    name: wire.name,
    createdAt: optionalDateFromTimestamp(wire.createdAt),
    lastUsedAt: optionalDateFromTimestamp(wire.lastUsedAt),
    revokedAt: optionalDateFromTimestamp(wire.revokedAt),
  };
}

export function mapCreatedApiKey(wire: CreateAPIKeyResponse): CreatedApiKey {
  return {
    apiKey: wire.apiKey ? mapApiKey(wire.apiKey) : undefined,
    token: wire.token,
  };
}
