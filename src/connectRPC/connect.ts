import { createClient, type Client } from "@connectrpc/connect";
import { createConnectTransport } from "@connectrpc/connect-web";
import { AccountService } from "./gen/account/v1/account_pb.js";
import { APIKeyService } from "./gen/apikey/v1/apikey_pb.js";
import { BudgetService } from "./gen/budget/v1/budget_pb.js";
import { CategoryService } from "./gen/category/v1/category_pb.js";
import { PlaidService } from "./gen/plaid/v1/plaid_pb.js";
import { SettingsService } from "./gen/settings/v1/settings_pb.js";
import { TransactionService } from "./gen/transaction/v1/transaction_pb.js";

const transport = createConnectTransport({
  // The API is served same-origin under /api; the deployment's proxy (or Vite in dev) routes it.
  baseUrl: "/api",
  useBinaryFormat: false,
});

export const accountClient: Client<typeof AccountService> = createClient(
  AccountService,
  transport,
);

export const apiKeyClient: Client<typeof APIKeyService> = createClient(
  APIKeyService,
  transport,
);

export const budgetClient: Client<typeof BudgetService> = createClient(
  BudgetService,
  transport,
);

export const categoryClient: Client<typeof CategoryService> = createClient(
  CategoryService,
  transport,
);

export const plaidClient: Client<typeof PlaidService> = createClient(
  PlaidService,
  transport,
);

export const settingsClient: Client<typeof SettingsService> = createClient(
  SettingsService,
  transport,
);

export const transactionClient: Client<typeof TransactionService> = createClient(
  TransactionService,
  transport,
);
