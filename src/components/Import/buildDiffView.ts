import type {
  AccountImportPreview,
  AccountMapping,
  CsvOnlyTimelineEntry,
  ExistingOnlyTimelineEntry,
  ExistingTransactionSummary,
  MatchedTimelineEntry,
  NormalizedCsvRow,
  RowOverride,
  SplitGroupTimelineEntry,
  SplitOverride,
  SplitResolution,
} from "../../models/csvImport.js";
import type { DiffFilter } from "./importDraft.js";
import { bestTextSimilarity, dayDiffUtc } from "./mock/mockMatcherEngine.js";
import type {
  PlannedAccountCommit,
  PlannedInsert,
  PlannedUpdate,
} from "./mock/useImportSandboxStore.js";

export type GutterSymbol = "+" | "~" | "=" | "!" | "⚡" | "?" | "×" | "·";

export type EffectiveMatchedItem = {
  kind: "matched";
  id: string;
  effectiveDate: string;
  gutter: "~" | "=" | "!";
  csvRow: NormalizedCsvRow;
  existingTx: ExistingTransactionSummary;
  score: number;
  confidence: "high" | "medium";
  dateDeltaDays: number;
  textSimilarity: number;
  hasCategoryConflict: boolean;
  resolvedCategoryId?: string;
  willUpdateCategory: boolean;
  willFillMerchant: boolean;
  willClearNeedsReview: boolean;
  needsAttention: boolean;
  acceptedByUser: boolean;
  manualPair: boolean;
  alreadyImported: boolean;
  isZeroAmount: boolean;
  categoryChoice: "keep" | "csv" | "custom";
};

export type EffectiveSplitItem = {
  kind: "split_group";
  id: string;
  groupId: string;
  effectiveDate: string;
  gutter: "⚡";
  existingTx: ExistingTransactionSummary;
  csvRows: NormalizedCsvRow[];
  isSyncedAccount: boolean;
  resolution: SplitResolution;
  chosenCategoryId?: string;
  resolvedByUser: boolean;
  needsAttention: boolean;
};

export type EffectiveCsvOnlyItem = {
  kind: "csv_only";
  id: string;
  effectiveDate: string;
  gutter: "+" | "?" | "×";
  csvRow: NormalizedCsvRow;
  region: "history" | "overlap";
  action: "import" | "skip";
  wasUnmatchedFromPair: boolean;
  skippedByCategory: boolean;
  overriddenByUser: boolean;
  pendingHint?: CsvOnlyTimelineEntry["pendingHint"];
};

export type EffectiveExistingOnlyItem = {
  kind: "existing_only";
  id: string;
  effectiveDate: string;
  gutter: "·";
  existingTx: ExistingTransactionSummary;
  releasedFromMatch: boolean;
  pendingHintCsvRowIndex?: number;
};

export type EffectiveTimelineItem =
  | EffectiveMatchedItem
  | EffectiveSplitItem
  | EffectiveCsvOnlyItem
  | EffectiveExistingOnlyItem;

export type EffectiveAccountCounts = {
  all: number;
  needsAttention: number;
  matched: number;
  matchedUpdate: number;
  matchedUnchanged: number;
  historyImport: number;
  toInsert: number;
  skipped: number;
  existingOnly: number;
  splitGroups: number;
};

export type DerivedAccountDiff = {
  accountId: string;
  accountName: string;
  isSyncedAccount: boolean;
  activeCutoffDate: string | null;
  defaultCutoffDate: string | null;
  isCutoffCustom: boolean;
  existingBelowCutoffCount: number;
  aboveCutoffItems: EffectiveTimelineItem[];
  belowCutoffItems: EffectiveTimelineItem[];
  allItems: EffectiveTimelineItem[];
  unmatchedDbPool: ExistingTransactionSummary[];
  counts: EffectiveAccountCounts;
  insertedNetCents: number;
};

export type ManualPairCandidate = {
  tx: ExistingTransactionSummary;
  dateDeltaDays: number;
  exactAmountMatch: boolean;
  textSimilarity: number;
};

export function findManualPairCandidates(
  csvRow: NormalizedCsvRow,
  unmatchedDbPool: readonly ExistingTransactionSummary[],
  maxWindowDays = 14,
): ManualPairCandidate[] {
  const candidates: ManualPairCandidate[] = [];
  for (const tx of unmatchedDbPool) {
    const delta = dayDiffUtc(csvRow.dateUtc, tx.dateUtc);
    if (Math.abs(delta) > maxWindowDays) continue;
    const exactAmountMatch = tx.amountCents === csvRow.normalizedAmountCents;
    const textSim = bestTextSimilarity(csvRow, tx);
    candidates.push({
      tx,
      dateDeltaDays: delta,
      exactAmountMatch,
      textSimilarity: textSim,
    });
  }
  candidates.sort((a, b) => {
    if (a.exactAmountMatch !== b.exactAmountMatch) {
      return a.exactAmountMatch ? -1 : 1;
    }
    const absA = Math.abs(a.dateDeltaDays);
    const absB = Math.abs(b.dateDeltaDays);
    if (absA !== absB) return absA - absB;
    return b.textSimilarity - a.textSimilarity;
  });
  return candidates;
}

export function deriveAccountDiff(
  accountPreview: AccountImportPreview,
  params: {
    cutoffOverride?: string | null;
    overwriteExistingCategories: boolean;
    rowOverrides: Readonly<Record<number, RowOverride>>;
    splitOverrides: Readonly<Record<string, SplitOverride>>;
  },
): DerivedAccountDiff {
  const defaultCutoffDate = accountPreview.defaultCutoffDate ?? null;
  const activeCutoffDate =
    params.cutoffOverride !== undefined
      ? params.cutoffOverride
      : (accountPreview.activeCutoffDate ?? defaultCutoffDate);
  const isCutoffCustom = activeCutoffDate !== defaultCutoffDate;

  // Build map of all existing DB transactions in this account preview
  const allDbById = new Map<string, ExistingTransactionSummary>();
  for (const entry of accountPreview.entries) {
    if (
      entry.kind === "matched" ||
      entry.kind === "split_group" ||
      entry.kind === "existing_only"
    ) {
      allDbById.set(entry.existingTx.id, entry.existingTx);
    }
  }

  // Track which DB txs are manually claimed by a row override
  const manualClaimByDbId = new Map<string, number>();
  for (const ov of Object.values(params.rowOverrides)) {
    if (ov.decision === "manual_pair" && ov.manualTargetTxId) {
      if (allDbById.has(ov.manualTargetTxId)) {
        manualClaimByDbId.set(ov.manualTargetTxId, ov.csvRowIndex);
      }
    }
  }

  const releasedDbTxs: ExistingTransactionSummary[] = [];
  const rawItems: EffectiveTimelineItem[] = [];

  const evaluateCategoryForMatch = (
    csvRow: NormalizedCsvRow,
    existingTx: ExistingTransactionSummary,
    ov: RowOverride | undefined,
  ): {
    hasConflict: boolean;
    resolvedCategoryId?: string;
    willUpdateCategory: boolean;
    categoryChoice: "keep" | "csv" | "custom";
    resolvedConflictByUser: boolean;
  } => {
    const hasConflict = Boolean(
      existingTx.categoryId &&
        csvRow.mappedCategoryId &&
        existingTx.categoryId !== csvRow.mappedCategoryId,
    );

    if (ov?.decision === "set_category" && ov.overrideCategoryId) {
      return {
        hasConflict,
        resolvedCategoryId: ov.overrideCategoryId,
        willUpdateCategory: ov.overrideCategoryId !== existingTx.categoryId,
        categoryChoice: "custom",
        resolvedConflictByUser: true,
      };
    }

    if (ov?.decision === "keep_category") {
      return {
        hasConflict,
        resolvedCategoryId: existingTx.categoryId,
        willUpdateCategory: false,
        categoryChoice: "keep",
        resolvedConflictByUser: true,
      };
    }

    if (ov?.decision === "overwrite_category") {
      const target = csvRow.mappedCategoryId;
      return {
        hasConflict,
        resolvedCategoryId: target ?? existingTx.categoryId,
        willUpdateCategory: Boolean(target && target !== existingTx.categoryId),
        categoryChoice: "csv",
        resolvedConflictByUser: true,
      };
    }

    if (!existingTx.categoryId && csvRow.mappedCategoryId) {
      return {
        hasConflict: false,
        resolvedCategoryId: csvRow.mappedCategoryId,
        willUpdateCategory: true,
        categoryChoice: "csv",
        resolvedConflictByUser: false,
      };
    }

    if (hasConflict) {
      if (params.overwriteExistingCategories) {
        return {
          hasConflict: true,
          resolvedCategoryId: csvRow.mappedCategoryId,
          willUpdateCategory: true,
          categoryChoice: "csv",
          resolvedConflictByUser: false,
        };
      }
      return {
        hasConflict: true,
        resolvedCategoryId: existingTx.categoryId,
        willUpdateCategory: false,
        categoryChoice: "keep",
        resolvedConflictByUser: false,
      };
    }

    return {
      hasConflict: false,
      resolvedCategoryId: existingTx.categoryId,
      willUpdateCategory: false,
      categoryChoice: "keep",
      resolvedConflictByUser: false,
    };
  };

  for (const entry of accountPreview.entries) {
    if (entry.kind === "matched") {
      const m: MatchedTimelineEntry = entry;
      const ov = params.rowOverrides[m.csvRow.rowIndex];

      if (ov?.decision === "unmatch") {
        // Release DB tx back to unmatched pool (unless manually paired elsewhere)
        if (!manualClaimByDbId.has(m.existingTx.id)) {
          releasedDbTxs.push(m.existingTx);
        }
        const isHistory = !activeCutoffDate || m.csvRow.dateUtc < activeCutoffDate;
        const action = isHistory ? "import" : "skip";
        rawItems.push({
          kind: "csv_only",
          id: `unmatched-${m.csvRow.rowIndex}`,
          effectiveDate: m.csvRow.dateUtc,
          gutter: action === "import" ? "+" : "?",
          csvRow: m.csvRow,
          region: isHistory ? "history" : "overlap",
          action,
          wasUnmatchedFromPair: true,
          skippedByCategory: false,
          overriddenByUser: true,
        });
        continue;
      }

      const catEval = evaluateCategoryForMatch(m.csvRow, m.existingTx, ov);
      const acceptedByUser = ov?.decision === "accept";
      const willFillMerchant = Boolean(
        !m.existingTx.merchantName && m.csvRow.merchant.trim().length > 0,
      );
      const willClearNeedsReview = Boolean(
        m.existingTx.needsReview &&
          catEval.willUpdateCategory &&
          catEval.resolvedCategoryId,
      );
      const willModify =
        catEval.willUpdateCategory || willFillMerchant || willClearNeedsReview;
      const unresolvedMedium = m.confidence === "medium" && !acceptedByUser;
      const unresolvedConflict =
        catEval.hasConflict && !catEval.resolvedConflictByUser;
      const needsAttention =
        unresolvedMedium || unresolvedConflict || (m.isZeroAmount && !acceptedByUser);

      const gutter: "~" | "=" | "!" = needsAttention
        ? "!"
        : willModify
          ? "~"
          : "=";

      rawItems.push({
        kind: "matched",
        id: m.id,
        effectiveDate: m.effectiveDate,
        gutter,
        csvRow: m.csvRow,
        existingTx: m.existingTx,
        score: m.score,
        confidence: m.confidence,
        dateDeltaDays: m.dateDeltaDays,
        textSimilarity: m.textSimilarity,
        hasCategoryConflict: catEval.hasConflict,
        resolvedCategoryId: catEval.resolvedCategoryId,
        willUpdateCategory: catEval.willUpdateCategory,
        willFillMerchant,
        willClearNeedsReview,
        needsAttention,
        acceptedByUser,
        manualPair: false,
        alreadyImported: m.alreadyImported,
        isZeroAmount: m.isZeroAmount,
        categoryChoice: catEval.categoryChoice,
      });
    } else if (entry.kind === "split_group") {
      const s: SplitGroupTimelineEntry = entry;
      const ov = params.splitOverrides[s.groupId];
      const resolution: SplitResolution = ov?.resolution ?? "keep_existing";
      const chosenCategoryId =
        ov !== undefined ? ov.chosenCategoryId : s.defaultCategoryId;
      const resolvedByUser = ov !== undefined;
      rawItems.push({
        kind: "split_group",
        id: s.id,
        groupId: s.groupId,
        effectiveDate: s.effectiveDate,
        gutter: "⚡",
        existingTx: s.existingTx,
        csvRows: s.csvRows,
        isSyncedAccount: s.isSyncedAccount,
        resolution,
        chosenCategoryId,
        resolvedByUser,
        needsAttention: !resolvedByUser,
      });
    } else if (entry.kind === "csv_only") {
      const c: CsvOnlyTimelineEntry = entry;
      const ov = params.rowOverrides[c.csvRow.rowIndex];

      if (ov?.decision === "manual_pair" && ov.manualTargetTxId) {
        const targetTx = allDbById.get(ov.manualTargetTxId);
        if (targetTx) {
          const catEval = evaluateCategoryForMatch(c.csvRow, targetTx, undefined);
          const willFillMerchant = Boolean(
            !targetTx.merchantName && c.csvRow.merchant.trim().length > 0,
          );
          const willClearNeedsReview = Boolean(
            targetTx.needsReview &&
              catEval.willUpdateCategory &&
              catEval.resolvedCategoryId,
          );
          const willModify =
            catEval.willUpdateCategory || willFillMerchant || willClearNeedsReview;
          rawItems.push({
            kind: "matched",
            id: `manual-${c.csvRow.rowIndex}-${targetTx.id}`,
            effectiveDate: targetTx.dateUtc || c.csvRow.dateUtc,
            gutter: willModify ? "~" : "=",
            csvRow: c.csvRow,
            existingTx: targetTx,
            score: 1.0,
            confidence: "high",
            dateDeltaDays: dayDiffUtc(c.csvRow.dateUtc, targetTx.dateUtc),
            textSimilarity: bestTextSimilarity(c.csvRow, targetTx),
            hasCategoryConflict: catEval.hasConflict,
            resolvedCategoryId: catEval.resolvedCategoryId,
            willUpdateCategory: catEval.willUpdateCategory,
            willFillMerchant,
            willClearNeedsReview,
            needsAttention: false,
            acceptedByUser: true,
            manualPair: true,
            alreadyImported: false,
            isZeroAmount: c.csvRow.normalizedAmountCents === 0,
            categoryChoice: catEval.categoryChoice,
          });
          continue;
        }
      }

      const isHistory = !activeCutoffDate || c.csvRow.dateUtc < activeCutoffDate;
      const defaultAction = c.skippedByCategory
        ? "skip"
        : isHistory
          ? "import"
          : "skip";
      const action =
        ov?.decision === "import"
          ? "import"
          : ov?.decision === "skip"
            ? "skip"
            : defaultAction;
      const overriddenByUser = ov?.decision === "import" || ov?.decision === "skip";

      let gutter: "+" | "?" | "×";
      if (action === "import") {
        gutter = "+";
      } else if (c.skippedByCategory || overriddenByUser) {
        gutter = "×";
      } else {
        gutter = "?";
      }

      rawItems.push({
        kind: "csv_only",
        id: c.id,
        effectiveDate: c.effectiveDate,
        gutter,
        csvRow: c.csvRow,
        region: isHistory ? "history" : "overlap",
        action,
        wasUnmatchedFromPair: false,
        skippedByCategory: c.skippedByCategory,
        overriddenByUser,
        pendingHint: c.pendingHint,
      });
    } else if (entry.kind === "existing_only") {
      const e: ExistingOnlyTimelineEntry = entry;
      if (manualClaimByDbId.has(e.existingTx.id)) {
        continue;
      }
      rawItems.push({
        kind: "existing_only",
        id: e.id,
        effectiveDate: e.effectiveDate,
        gutter: "·",
        existingTx: e.existingTx,
        releasedFromMatch: false,
        pendingHintCsvRowIndex: e.pendingHintCsvRowIndex,
      });
    }
  }

  for (const tx of releasedDbTxs) {
    rawItems.push({
      kind: "existing_only",
      id: `released-${tx.id}`,
      effectiveDate: tx.dateUtc,
      gutter: "·",
      existingTx: tx,
      releasedFromMatch: true,
    });
  }

  rawItems.sort(
    (a, b) =>
      b.effectiveDate.localeCompare(a.effectiveDate) || a.id.localeCompare(b.id),
  );

  // Partition above vs below activeCutoffDate.
  // Matched rows stay above the cutoff even if csvRow.dateUtc < cutoff (boundary-match precedence).
  const aboveCutoffItems: EffectiveTimelineItem[] = [];
  const belowCutoffItems: EffectiveTimelineItem[] = [];
  let existingBelowCutoffCount = 0;

  for (const item of rawItems) {
    if (!activeCutoffDate) {
      belowCutoffItems.push(item);
      continue;
    }
    if (item.kind === "matched" || item.kind === "split_group") {
      aboveCutoffItems.push(item);
      if (item.existingTx.dateUtc < activeCutoffDate) {
        existingBelowCutoffCount += 1;
      }
    } else if (item.kind === "existing_only") {
      if (item.existingTx.dateUtc < activeCutoffDate) {
        existingBelowCutoffCount += 1;
        belowCutoffItems.push(item);
      } else {
        aboveCutoffItems.push(item);
      }
    } else {
      if (item.csvRow.dateUtc < activeCutoffDate) {
        belowCutoffItems.push(item);
      } else {
        aboveCutoffItems.push(item);
      }
    }
  }

  const unmatchedDbPool: ExistingTransactionSummary[] = rawItems
    .filter((i): i is EffectiveExistingOnlyItem => i.kind === "existing_only")
    .map((i) => i.existingTx);

  const counts: EffectiveAccountCounts = {
    all: rawItems.length,
    needsAttention: 0,
    matched: 0,
    matchedUpdate: 0,
    matchedUnchanged: 0,
    historyImport: 0,
    toInsert: 0,
    skipped: 0,
    existingOnly: 0,
    splitGroups: 0,
  };
  let insertedNetCents = 0;

  for (const item of rawItems) {
    if (item.kind === "matched") {
      counts.matched += 1;
      if (
        item.willUpdateCategory ||
        item.willFillMerchant ||
        item.willClearNeedsReview
      ) {
        counts.matchedUpdate += 1;
      } else {
        counts.matchedUnchanged += 1;
      }
      if (item.needsAttention) counts.needsAttention += 1;
    } else if (item.kind === "split_group") {
      counts.splitGroups += 1;
      if (item.needsAttention) counts.needsAttention += 1;
      if (item.resolution === "import_splits") {
        counts.toInsert += item.csvRows.length;
        for (const r of item.csvRows) {
          insertedNetCents += r.normalizedAmountCents;
        }
      } else if (
        item.resolution === "keep_existing" &&
        item.chosenCategoryId &&
        item.chosenCategoryId !== item.existingTx.categoryId
      ) {
        counts.matchedUpdate += 1;
        counts.skipped += item.csvRows.length;
      } else {
        counts.skipped += item.csvRows.length;
      }
    } else if (item.kind === "csv_only") {
      if (item.action === "import") {
        counts.toInsert += 1;
        insertedNetCents += item.csvRow.normalizedAmountCents;
        if (item.region === "history") {
          counts.historyImport += 1;
        }
      } else {
        counts.skipped += 1;
      }
    } else {
      counts.existingOnly += 1;
    }
  }

  return {
    accountId: accountPreview.accountId,
    accountName: accountPreview.accountName,
    isSyncedAccount: accountPreview.isSyncedAccount,
    activeCutoffDate,
    defaultCutoffDate,
    isCutoffCustom,
    existingBelowCutoffCount,
    aboveCutoffItems,
    belowCutoffItems,
    allItems: rawItems,
    unmatchedDbPool,
    counts,
    insertedNetCents,
  };
}

export function matchesDiffFilter(
  item: EffectiveTimelineItem,
  filter: DiffFilter,
): boolean {
  switch (filter) {
    case "all":
      return true;
    case "needs_attention":
      if (item.kind === "matched") return item.needsAttention;
      if (item.kind === "split_group") return true;
      if (item.kind === "csv_only") {
        return item.gutter === "?" || Boolean(item.pendingHint);
      }
      return false;
    case "matched":
      return item.kind === "matched" || item.kind === "split_group";
    case "history_import":
      return item.kind === "csv_only" && item.action === "import";
    case "skipped":
      return (
        (item.kind === "csv_only" && item.action === "skip") ||
        (item.kind === "split_group" && item.resolution === "skip_all")
      );
    case "existing_only":
      return item.kind === "existing_only";
    default:
      return true;
  }
}

export function buildCommitPlans(
  derivedAccounts: readonly DerivedAccountDiff[],
  accountMappings: readonly AccountMapping[],
): PlannedAccountCommit[] {
  return derivedAccounts.map((derived) => {
    const mapping = accountMappings.find(
      (m) => m.action === "map_existing" && m.targetAccountId === derived.accountId,
    );
    const adjustManualBalance =
      !derived.isSyncedAccount &&
      mapping?.manualBalanceMode === "adjust_balance";

    const inserts: PlannedInsert[] = [];
    const updates: PlannedUpdate[] = [];
    let unchangedCount = 0;
    let skippedCount = 0;

    for (const item of derived.allItems) {
      if (item.kind === "matched") {
        if (
          item.willUpdateCategory ||
          item.willFillMerchant ||
          item.willClearNeedsReview
        ) {
          updates.push({
            transactionId: item.existingTx.id,
            accountId: derived.accountId,
            nextCategoryId: item.resolvedCategoryId,
            applyCategory: item.willUpdateCategory,
            nextMerchantName: item.csvRow.merchant || undefined,
            applyMerchant: item.willFillMerchant,
            clearNeedsReview: item.willClearNeedsReview,
            sourceKey: item.csvRow.sourceKey,
          });
        } else {
          unchangedCount += 1;
        }
      } else if (item.kind === "split_group") {
        if (item.resolution === "import_splits") {
          for (const row of item.csvRows) {
            inserts.push({
              accountId: derived.accountId,
              categoryId: row.mappedCategoryId,
              amountCents: row.normalizedAmountCents,
              transactionName: row.name,
              merchantName: row.merchant || undefined,
              dateUtc: row.dateUtc,
              sourceKey: row.sourceKey,
            });
          }
        } else if (
          item.resolution === "keep_existing" &&
          item.chosenCategoryId &&
          item.chosenCategoryId !== item.existingTx.categoryId
        ) {
          updates.push({
            transactionId: item.existingTx.id,
            accountId: derived.accountId,
            nextCategoryId: item.chosenCategoryId,
            applyCategory: true,
            applyMerchant: false,
            clearNeedsReview: item.existingTx.needsReview,
            sourceKey: item.csvRows[0]?.sourceKey ?? `split:${item.groupId}`,
          });
          skippedCount += item.csvRows.length;
        } else {
          skippedCount += item.csvRows.length;
        }
      } else if (item.kind === "csv_only") {
        if (item.action === "import") {
          inserts.push({
            accountId: derived.accountId,
            categoryId: item.csvRow.mappedCategoryId,
            amountCents: item.csvRow.normalizedAmountCents,
            transactionName: item.csvRow.name,
            merchantName: item.csvRow.merchant || undefined,
            dateUtc: item.csvRow.dateUtc,
            sourceKey: item.csvRow.sourceKey,
          });
        } else {
          skippedCount += 1;
        }
      }
    }

    return {
      accountId: derived.accountId,
      accountName: derived.accountName,
      isSyncedAccount: derived.isSyncedAccount,
      adjustManualBalance,
      inserts,
      updates,
      unchangedCount,
      skippedCount,
    };
  });
}
