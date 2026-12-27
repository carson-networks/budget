import { create } from "zustand";
import {
  AccountIntegration,
  AccountKind,
  CategoryKind,
  type Account,
  type Category,
  type Transaction,
} from "../../../models";
import type {
  ImportBatch,
  ImportBatchAccountSummary,
} from "../../../models/csvImport.js";
import { centsToDecimalString, parseAmountToCents } from "../csvParser.js";
import {
  computeSeedData,
  daysAgoYmd,
  utcDateFromYmd,
  type MockCsvLink,
} from "./mockSeedData.js";

export type PlannedInsert = {
  accountId: string;
  categoryId?: string;
  amountCents: number;
  transactionName: string;
  merchantName?: string;
  dateUtc: string;
  sourceKey: string;
};

export type PlannedUpdate = {
  transactionId: string;
  accountId: string;
  nextCategoryId?: string;
  applyCategory: boolean;
  nextMerchantName?: string;
  applyMerchant: boolean;
  clearNeedsReview: boolean;
  sourceKey: string;
};

export type PlannedAccountCommit = {
  accountId: string;
  accountName: string;
  isSyncedAccount: boolean;
  adjustManualBalance: boolean;
  inserts: PlannedInsert[];
  updates: PlannedUpdate[];
  unchangedCount: number;
  skippedCount: number;
};

export type CommitExecutionResult =
  | { ok: true; batch: ImportBatch }
  | { ok: false; code: "ABORTED"; message: string };

type ImportSandboxState = {
  accounts: Account[];
  categories: Category[];
  transactions: Transaction[];
  batches: ImportBatch[];
  links: MockCsvLink[];
  dbVersion: number;
  idCounter: number;

  createManualAccount: (input: {
    name: string;
    accountKind: AccountKind;
    subType: string;
    startingBalance: string;
  }) => Account;

  createCategory: (input: {
    name: string;
    categoryKind: CategoryKind;
    parentCategoryId?: string;
  }) => Category;

  commitImport: (input: {
    filename: string;
    expectedStateHash: string;
    plans: PlannedAccountCommit[];
  }) => CommitExecutionResult;

  rollbackBatch: (batchId: string) => void;
  simulateBackgroundSync: () => Transaction;
  resetSandbox: () => void;
};

function createInitialState() {
  const seed = computeSeedData();
  return {
    accounts: seed.accounts,
    categories: seed.categories,
    transactions: seed.transactions,
    batches: seed.batches,
    links: seed.links,
    dbVersion: 1,
    idCounter: 1000,
  };
}

export const useImportSandboxStore = create<ImportSandboxState>((set, get) => ({
  ...createInitialState(),

  createManualAccount: (input) => {
    const nextId = get().idCounter + 1;
    const balanceCents = parseAmountToCents(input.startingBalance) ?? 0;
    const formattedBalance = centsToDecimalString(balanceCents);
    const created: Account = {
      id: `acc-manual-${nextId}`,
      name: input.name.trim(),
      accountKind: input.accountKind,
      subType: input.subType.trim() || "Checking",
      balance: formattedBalance,
      startingBalance: formattedBalance,
      createdAt: new Date(),
      integration: AccountIntegration.Manual,
    };
    set((state) => ({
      accounts: [...state.accounts, created],
      idCounter: nextId,
      dbVersion: state.dbVersion + 1,
    }));
    return created;
  },

  createCategory: (input) => {
    const nextId = get().idCounter + 1;
    const created: Category = {
      id: `cat-custom-${nextId}`,
      name: input.name.trim(),
      isParent: false,
      parentCategoryId: input.parentCategoryId,
      isDisabled: false,
      categoryKind: input.categoryKind,
      createdAt: new Date(),
    };
    set((state) => ({
      categories: [...state.categories, created],
      idCounter: nextId,
    }));
    return created;
  },

  commitImport: ({ filename, expectedStateHash, plans }) => {
    const state = get();
    const currentHash = `mock-v${state.dbVersion}-${state.transactions.length}-${state.links.length}`;
    if (expectedStateHash !== currentHash) {
      return {
        ok: false,
        code: "ABORTED",
        message:
          "Account transactions changed while you were reviewing (a background sync completed). Refresh the preview to reconcile with the latest transactions—your mappings and overrides will be preserved.",
      };
    }

    let counter = state.idCounter;
    const batchId = `batch-${++counter}`;
    const nextTransactions = [...state.transactions];
    const txIndexById = new Map(nextTransactions.map((t, i) => [t.id, i]));
    const nextLinks = [...state.links];
    const nextAccounts = state.accounts.map((a) => ({ ...a }));
    const accIndexById = new Map(nextAccounts.map((a, i) => [a.id, i]));

    const balanceAdjustments: Record<string, string> = {};
    const accountSummaries: ImportBatchAccountSummary[] = [];
    let totalInserted = 0;
    let totalUpdated = 0;
    let totalUnchanged = 0;
    let totalSkipped = 0;

    for (const plan of plans) {
      let insertedNetCents = 0;

      for (const ins of plan.inserts) {
        const txId = `tx-imp-${++counter}`;
        const createdTx: Transaction = {
          id: txId,
          accountId: ins.accountId,
          categoryId: ins.categoryId,
          amount: centsToDecimalString(ins.amountCents),
          transactionName: ins.transactionName,
          merchantName: ins.merchantName || undefined,
          transactionDate: utcDateFromYmd(ins.dateUtc),
          createdAt: new Date(),
          needsReview: !ins.categoryId,
          pending: false,
        };
        nextTransactions.push(createdTx);
        txIndexById.set(txId, nextTransactions.length - 1);
        insertedNetCents += ins.amountCents;

        nextLinks.push({
          id: `link-${++counter}`,
          importBatchId: batchId,
          transactionId: txId,
          accountId: ins.accountId,
          sourceKey: ins.sourceKey,
          action: "inserted",
          previousNeedsReview: false,
        });
      }

      for (const upd of plan.updates) {
        const idx = txIndexById.get(upd.transactionId);
        if (idx === undefined) continue;
        const existing = nextTransactions[idx];
        const prevCategoryId = existing.categoryId;
        const prevMerchantName = existing.merchantName;
        const prevNeedsReview = existing.needsReview;

        nextTransactions[idx] = {
          ...existing,
          categoryId: upd.applyCategory ? upd.nextCategoryId : existing.categoryId,
          merchantName: upd.applyMerchant
            ? upd.nextMerchantName
            : existing.merchantName,
          needsReview: upd.clearNeedsReview ? false : existing.needsReview,
        };

        nextLinks.push({
          id: `link-${++counter}`,
          importBatchId: batchId,
          transactionId: existing.id,
          accountId: upd.accountId,
          sourceKey: upd.sourceKey,
          action: "matched_updated",
          previousCategoryId: prevCategoryId,
          previousMerchantName: prevMerchantName,
          previousNeedsReview: prevNeedsReview,
        });
      }

      let balanceDeltaStr = "0.00";
      if (!plan.isSyncedAccount && plan.adjustManualBalance && insertedNetCents !== 0) {
        const accIdx = accIndexById.get(plan.accountId);
        if (accIdx !== undefined) {
          const currentBalanceCents =
            parseAmountToCents(nextAccounts[accIdx].balance) ?? 0;
          const nextBalanceCents = currentBalanceCents + insertedNetCents;
          nextAccounts[accIdx] = {
            ...nextAccounts[accIdx],
            balance: centsToDecimalString(nextBalanceCents),
          };
          balanceDeltaStr = centsToDecimalString(insertedNetCents);
          balanceAdjustments[plan.accountId] = balanceDeltaStr;
        }
      }

      totalInserted += plan.inserts.length;
      totalUpdated += plan.updates.length;
      totalUnchanged += plan.unchangedCount;
      totalSkipped += plan.skippedCount;

      accountSummaries.push({
        accountId: plan.accountId,
        accountName: plan.accountName,
        insertedCount: plan.inserts.length,
        updatedCount: plan.updates.length,
        unchangedCount: plan.unchangedCount,
        skippedCount: plan.skippedCount,
        balanceDelta: balanceDeltaStr,
        isSyncedAccount: plan.isSyncedAccount,
      });
    }

    const batch: ImportBatch = {
      id: batchId,
      filename,
      status: "committed",
      createdAt: new Date(),
      insertedCount: totalInserted,
      updatedCount: totalUpdated,
      unchangedCount: totalUnchanged,
      skippedCount: totalSkipped,
      balanceAdjustments,
      accountSummaries,
    };

    set({
      accounts: nextAccounts,
      transactions: nextTransactions,
      links: nextLinks,
      batches: [batch, ...state.batches],
      dbVersion: state.dbVersion + 1,
      idCounter: counter,
    });

    return { ok: true, batch };
  },

  rollbackBatch: (batchId) => {
    const state = get();
    const targetBatch = state.batches.find((b) => b.id === batchId);
    if (!targetBatch || targetBatch.status === "rolled_back") return;

    const batchLinks = state.links.filter((l) => l.importBatchId === batchId);
    const insertedTxIds = new Set(
      batchLinks
        .filter((l) => l.action === "inserted")
        .map((l) => l.transactionId),
    );
    const updatedLinkByTxId = new Map(
      batchLinks
        .filter((l) => l.action === "matched_updated")
        .map((l) => [l.transactionId, l]),
    );

    const nextTransactions = state.transactions
      .filter((t) => !insertedTxIds.has(t.id))
      .map((t) => {
        const link = updatedLinkByTxId.get(t.id);
        if (!link) return t;
        return {
          ...t,
          categoryId: link.previousCategoryId,
          merchantName: link.previousMerchantName,
          needsReview: link.previousNeedsReview,
        };
      });

    const nextAccounts = state.accounts.map((acc) => {
      const deltaStr = targetBatch.balanceAdjustments[acc.id];
      if (!deltaStr) return acc;
      const curCents = parseAmountToCents(acc.balance) ?? 0;
      const deltaCents = parseAmountToCents(deltaStr) ?? 0;
      return {
        ...acc,
        balance: centsToDecimalString(curCents - deltaCents),
      };
    });

    const nextLinks = state.links.filter((l) => l.importBatchId !== batchId);
    const nextBatches = state.batches.map((b) =>
      b.id === batchId
        ? { ...b, status: "rolled_back" as const, rolledBackAt: new Date() }
        : b,
    );

    set({
      accounts: nextAccounts,
      transactions: nextTransactions,
      links: nextLinks,
      batches: nextBatches,
      dbVersion: state.dbVersion + 1,
    });
  },

  simulateBackgroundSync: () => {
    const state = get();
    const nextId = state.idCounter + 1;
    const syncedTx: Transaction = {
      id: `tx-sync-${nextId}`,
      accountId: "acc-checking",
      amount: "-12.75",
      transactionName: "FRESH COFFEE ROASTERS",
      merchantName: "Fresh Coffee Roasters",
      transactionDate: utcDateFromYmd(daysAgoYmd(0)),
      createdAt: new Date(),
      needsReview: true,
      pending: true,
    };
    set({
      transactions: [syncedTx, ...state.transactions],
      dbVersion: state.dbVersion + 1,
      idCounter: nextId,
    });
    return syncedTx;
  },

  resetSandbox: () => {
    set(createInitialState());
  },
}));
