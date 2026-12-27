import {
  AccountIntegration,
  AccountKind,
  type Account,
  type Transaction,
} from "../../../models";
import type {
  AccountDiffCounts,
  AccountImportPreview,
  AccountMapping,
  CategoryMapping,
  ColumnMapping,
  CsvOnlyTimelineEntry,
  ExistingOnlyTimelineEntry,
  ExistingTransactionSummary,
  ImportOptions,
  ImportPreview,
  MatchedTimelineEntry,
  NormalizedCsvRow,
  PolarityConfidence,
  ResolvedPolarity,
  RowWarning,
  SplitGroupTimelineEntry,
  TimelineEntry,
} from "../../../models/csvImport.js";
import {
  buildHeaderIndex,
  centsToDecimalString,
  detectDateFormat,
  parseCsvTable,
  parseDateWithFormat,
  parseRowAmountCents,
  parseAmountToCents,
} from "../csvParser.js";
import { formatUtcYmd, type MockCsvLink } from "./mockSeedData.js";

type NormalizedText = {
  canonical: string;
  tokens: Set<string>;
};

const STOPWORDS = new Set([
  "inc",
  "llc",
  "corp",
  "ltd",
  "co",
  "the",
  "www",
  "com",
]);

const BOILERPLATE_PATTERNS: readonly RegExp[] = [
  /\bsq\s*\*/g,
  /\btst\s*\*/g,
  /\bsp\s+/g,
  /\bpp\s*\*/g,
  /\bpaypal\s*\*/g,
  /\bvenmo\s*\*/g,
  /\baplpay\s+/g,
  /\bapple\.com\/bill\b/g,
  /\bamzn\s+mktp\s+us\s*\*?/g,
  /\bamazon\.com\s*\*?/g,
  /\bpos\s+debit\b/g,
  /\bpos\s+purchase\b/g,
  /\bdebit\s+card\s+purchase\b/g,
  /\bcheckcard\b/g,
  /\bach\s+debit\b/g,
  /\bach\s+credit\b/g,
  /\bpurchase\s+authorized\s+on\s+\d{1,2}\/\d{1,2}\b/g,
  /\brecurring\s+payment\b/g,
  /\bonline\s+payment\b/g,
  /#\d+/g,
  /\bstore\s*\d+\b/g,
  /\b\d{4,}\b/g,
];

export function normalizeTextForMatching(raw: string): NormalizedText {
  let s = raw
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase();

  for (const pattern of BOILERPLATE_PATTERNS) {
    s = s.replace(pattern, " ");
  }

  s = s.replace(/\b[a-z]{2}\s*(?:us|usa)?$/g, " ");
  s = s.replace(/[^a-z0-9]+/g, " ").trim();

  const rawTokens = s.split(/\s+/).filter(Boolean);
  const filtered = rawTokens.filter((t) => t.length > 1 && !STOPWORDS.has(t));
  const finalTokens = filtered.length > 0 ? filtered : rawTokens;
  return {
    canonical: finalTokens.join(" "),
    tokens: new Set(finalTokens),
  };
}

function trigrams(s: string): Set<string> {
  const compact = s.replace(/\s+/g, "");
  const out = new Set<string>();
  if (compact.length < 3) {
    if (compact.length > 0) out.add(compact);
    return out;
  }
  for (let i = 0; i <= compact.length - 3; i += 1) {
    out.add(compact.slice(i, i + 3));
  }
  return out;
}

export function textSimilarity(rawA: string, rawB: string): number {
  const a = normalizeTextForMatching(rawA);
  const b = normalizeTextForMatching(rawB);
  if (!a.canonical || !b.canonical) return 0;
  if (a.canonical === b.canonical) return 1.0;

  let intersection = 0;
  for (const tok of a.tokens) {
    if (b.tokens.has(tok)) intersection += 1;
  }
  const minSize = Math.min(a.tokens.size, b.tokens.size);
  const unionSize = a.tokens.size + b.tokens.size - intersection;
  const containment = minSize > 0 ? intersection / minSize : 0;
  const jaccard = unionSize > 0 ? intersection / unionSize : 0;

  const triA = trigrams(a.canonical);
  const triB = trigrams(b.canonical);
  let triOverlap = 0;
  for (const t of triA) {
    if (triB.has(t)) triOverlap += 1;
  }
  const triDice =
    triA.size + triB.size > 0 ? (2 * triOverlap) / (triA.size + triB.size) : 0;

  return 0.5 * containment + 0.3 * jaccard + 0.2 * triDice;
}

export function dayDiffUtc(fromYmd: string, toYmd: string): number {
  const [y1, m1, d1] = fromYmd.split("-").map(Number);
  const [y2, m2, d2] = toYmd.split("-").map(Number);
  const t1 = Date.UTC(y1, m1 - 1, d1);
  const t2 = Date.UTC(y2, m2 - 1, d2);
  return Math.round((t2 - t1) / 86_400_000);
}

const DATE_DECAY = [1.0, 0.92, 0.8, 0.65, 0.48, 0.32, 0.18, 0.08];

function scoreDate(absDelta: number): number {
  if (absDelta < DATE_DECAY.length) return DATE_DECAY[absDelta];
  return Math.max(0.02, 0.08 - 0.01 * (absDelta - 7));
}

function scoreOrder(signedDeltaDbMinusCsv: number): number {
  if (signedDeltaDbMinusCsv >= 0 && signedDeltaDbMinusCsv <= 3) return 1.0;
  if (signedDeltaDbMinusCsv === -1) return 0.6;
  return 0.2;
}

function scoreStatus(tx: ExistingTransactionSummary): number {
  if (tx.pending) return 0.4;
  return tx.categoryId ? 0.8 : 1.0;
}

export function bestTextSimilarity(
  csvRow: Pick<NormalizedCsvRow, "name" | "merchant">,
  tx: Pick<ExistingTransactionSummary, "transactionName" | "merchantName">,
): number {
  const csvTexts = [csvRow.name, csvRow.merchant].filter((s) => s.trim().length > 0);
  const dbTexts = [tx.transactionName, tx.merchantName ?? ""].filter(
    (s) => s.trim().length > 0,
  );
  let best = 0;
  for (const a of csvTexts) {
    for (const b of dbTexts) {
      const sim = textSimilarity(a, b);
      if (sim > best) best = sim;
    }
  }
  return best;
}

export function scorePair(
  csvRow: NormalizedCsvRow,
  tx: ExistingTransactionSummary,
  maxWindowDays: number,
): { score: number; dateDeltaDays: number; textSim: number } | null {
  if (csvRow.normalizedAmountCents !== tx.amountCents) return null;
  const signedDelta = dayDiffUtc(csvRow.dateUtc, tx.dateUtc);
  const absDelta = Math.abs(signedDelta);
  if (absDelta > maxWindowDays) return null;

  const sText = bestTextSimilarity(csvRow, tx);
  if (csvRow.normalizedAmountCents === 0 && (sText < 0.5 || absDelta > 2)) {
    return null;
  }

  const sDate = scoreDate(absDelta);
  const sOrder = scoreOrder(signedDelta);
  const sStatus = scoreStatus(tx);
  const score = 0.45 * sDate + 0.4 * sText + 0.05 * sOrder + 0.1 * sStatus;

  if (score < 0.45) return null;
  return { score, dateDeltaDays: signedDelta, textSim: sText };
}

/**
 * Exact maximum-weight bipartite matching (Hungarian algorithm) for a small
 * connected component with dummy unmatched edges (weight 0).
 */
function solveMaxWeightMatching(weights: number[][]): number[] {
  const rows = weights.length;
  const cols = rows > 0 ? weights[0].length : 0;
  if (rows === 0 || cols === 0) return [];

  const n = Math.max(rows, cols);
  // Cost matrix to minimize: maxWeight - weight
  let maxW = 0;
  for (let i = 0; i < rows; i += 1) {
    for (let j = 0; j < cols; j += 1) {
      if (weights[i][j] > maxW) maxW = weights[i][j];
    }
  }

  const cost: number[][] = Array.from({ length: n + 1 }, () =>
    Array<number>(n + 1).fill(maxW),
  );
  for (let i = 0; i < rows; i += 1) {
    for (let j = 0; j < cols; j += 1) {
      cost[i + 1][j + 1] = maxW - Math.max(0, weights[i][j]);
    }
  }

  const u = Array<number>(n + 1).fill(0);
  const v = Array<number>(n + 1).fill(0);
  const p = Array<number>(n + 1).fill(0);
  const way = Array<number>(n + 1).fill(0);

  for (let i = 1; i <= n; i += 1) {
    p[0] = i;
    let j0 = 0;
    const minv = Array<number>(n + 1).fill(Number.POSITIVE_INFINITY);
    const used = Array<boolean>(n + 1).fill(false);

    do {
      used[j0] = true;
      const i0 = p[j0];
      let delta = Number.POSITIVE_INFINITY;
      let j1 = 0;
      for (let j = 1; j <= n; j += 1) {
        if (!used[j]) {
          const cur = cost[i0][j] - u[i0] - v[j];
          if (cur < minv[j]) {
            minv[j] = cur;
            way[j] = j0;
          }
          if (minv[j] < delta) {
            delta = minv[j];
            j1 = j;
          }
        }
      }
      for (let j = 0; j <= n; j += 1) {
        if (used[j]) {
          u[p[j]] += delta;
          v[j] -= delta;
        } else {
          minv[j] -= delta;
        }
      }
      j0 = j1;
    } while (p[j0] !== 0);

    do {
      const j1 = way[j0];
      p[j0] = p[j1];
      j0 = j1;
    } while (j0 !== 0);
  }

  const matchForRow = Array<number>(rows).fill(-1);
  for (let j = 1; j <= cols; j += 1) {
    const rowIdx = p[j] - 1;
    if (rowIdx >= 0 && rowIdx < rows && weights[rowIdx][j - 1] > 0) {
      matchForRow[rowIdx] = j - 1;
    }
  }
  return matchForRow;
}

function toExistingSummary(tx: Transaction): ExistingTransactionSummary {
  const parsedCents = parseAmountToCents(tx.amount) ?? 0;
  return {
    id: tx.id,
    accountId: tx.accountId,
    categoryId: tx.categoryId,
    amount: centsToDecimalString(parsedCents),
    amountCents: parsedCents,
    transactionName: tx.transactionName,
    merchantName: tx.merchantName,
    dateUtc: tx.transactionDate ? formatUtcYmd(tx.transactionDate) : "",
    needsReview: tx.needsReview,
    pending: tx.pending,
  };
}

function resolveAccountPolarity(
  account: Account,
  rawRows: {
    dateUtc: string;
    rawAmountCents: number;
    name: string;
    merchant: string;
  }[],
  dbTxs: ExistingTransactionSummary[],
  override: AccountMapping["signPolarity"],
): {
  polarity: ResolvedPolarity;
  confidence: PolarityConfidence;
} {
  if (override === "normal") {
    return { polarity: "normal", confidence: "high" };
  }
  if (override === "inverted") {
    return { polarity: "inverted", confidence: "high" };
  }

  const probe = (sign: 1 | -1) => {
    let matches = 0;
    let totalScore = 0;
    const usedDb = new Set<string>();
    for (const r of rawRows) {
      const amt = r.rawAmountCents * sign;
      let bestTx: ExistingTransactionSummary | null = null;
      let bestSim = 0;
      for (const tx of dbTxs) {
        if (usedDb.has(tx.id)) continue;
        if (tx.amountCents !== amt) continue;
        if (Math.abs(dayDiffUtc(r.dateUtc, tx.dateUtc)) > 3) continue;
        const sim = bestTextSimilarity(r, tx);
        if (sim >= 0.4 && sim > bestSim) {
          bestSim = sim;
          bestTx = tx;
        }
      }
      if (bestTx) {
        usedDb.add(bestTx.id);
        matches += 1;
        totalScore += bestSim;
      }
    }
    return { matches, totalScore };
  };

  if (dbTxs.length > 0 && rawRows.length > 0) {
    const pos = probe(1);
    const neg = probe(-1);
    if (pos.matches > 0 || neg.matches > 0) {
      const winner: ResolvedPolarity =
        neg.matches > pos.matches ||
        (neg.matches === pos.matches && neg.totalScore > pos.totalScore)
          ? "inverted"
          : "normal";
      const maxM = Math.max(pos.matches, neg.matches);
      const minM = Math.min(pos.matches, neg.matches);
      const confidence: PolarityConfidence =
        maxM >= 3 && maxM >= 2 * minM ? "high" : "low";
      return { polarity: winner, confidence };
    }
  }

  // Distribution fallback for credit cards with >75% positive rows
  const nonZero = rawRows.filter((r) => r.rawAmountCents !== 0);
  if (
    account.accountKind === AccountKind.CreditCards &&
    nonZero.length >= 3
  ) {
    const posRatio =
      nonZero.filter((r) => r.rawAmountCents > 0).length / nonZero.length;
    if (posRatio > 0.75) {
      return { polarity: "inverted", confidence: "low" };
    }
  }

  return {
    polarity: "normal",
    confidence: dbTxs.length > 0 ? "low" : "low",
  };
}

function findSplitSubset(
  rows: NormalizedCsvRow[],
  targetCents: number,
  targetTx: ExistingTransactionSummary,
): NormalizedCsvRow[] | null {
  const pool = rows.slice(0, 16);
  const n = pool.length;
  if (n < 2) return null;

  let bestSubset: NormalizedCsvRow[] | null = null;
  let bestScore = -1;

  const chosen: NormalizedCsvRow[] = [];
  const dfs = (idx: number, currentSum: number) => {
    if (chosen.length >= 2 && currentSum === targetCents) {
      const sims = chosen.map((c) => bestTextSimilarity(c, targetTx));
      const avgSim = sims.reduce((a, b) => a + b, 0) / sims.length;
      const maxSim = Math.max(...sims);
      const firstCanon = normalizeTextForMatching(chosen[0].name).canonical;
      const sameCanon =
        firstCanon.length > 0 &&
        chosen.every(
          (c) => normalizeTextForMatching(c.name).canonical === firstCanon,
        );
      if (avgSim >= 0.35 || (sameCanon && maxSim >= 0.35)) {
        const rank = (sameCanon ? 10 : 0) + avgSim * 5 - chosen.length * 0.1;
        if (rank > bestScore) {
          bestScore = rank;
          bestSubset = [...chosen];
        }
      }
    }
    if (chosen.length >= 8 || idx >= n) return;
    for (let i = idx; i < n; i += 1) {
      chosen.push(pool[i]);
      dfs(i + 1, currentSum + pool[i].normalizedAmountCents);
      chosen.pop();
    }
  };

  dfs(0, 0);
  return bestSubset;
}

export type PreviewEngineInput = {
  csvText: string;
  columnMapping: ColumnMapping;
  accountMappings: readonly AccountMapping[];
  categoryMappings: readonly CategoryMapping[];
  options: ImportOptions;
  accounts: readonly Account[];
  transactions: readonly Transaction[];
  links: readonly MockCsvLink[];
  dbVersion: number;
};

export function computeImportPreview(input: PreviewEngineInput): ImportPreview {
  const table = parseCsvTable(input.csvText, {
    delimiter: input.columnMapping.delimiter,
    skipRows: input.columnMapping.skipRows,
    hasHeader: input.columnMapping.hasHeader,
  });
  const headerIndex = buildHeaderIndex(table.headers);
  const cellOf = (cells: string[], col: string): string => {
    if (!col) return "";
    const idx = headerIndex.get(col);
    return idx === undefined ? "" : (cells[idx] ?? "").trim();
  };

  const dateColIdx = headerIndex.get(input.columnMapping.dateColumn);
  const dateValues =
    dateColIdx === undefined
      ? []
      : table.rows.map((r) => r.cells[dateColIdx] ?? "");
  const detectedDate = detectDateFormat(dateValues);
  const activeDateFormat =
    input.columnMapping.dateFormat === "auto"
      ? detectedDate.format
      : input.columnMapping.dateFormat;

  const accountMapByCsvName = new Map<string, AccountMapping>();
  for (const m of input.accountMappings) {
    accountMapByCsvName.set(m.csvAccountName, m);
  }
  const categoryMapByCsvName = new Map<string, CategoryMapping>();
  for (const m of input.categoryMappings) {
    categoryMapByCsvName.set(m.csvCategoryName, m);
  }
  const accountById = new Map(input.accounts.map((a) => [a.id, a]));

  const parseWarnings: RowWarning[] = [];

  type StagedRow = {
    rowIndex: number;
    lineNumber: number;
    dateUtc: string;
    rawAmountCents: number;
    name: string;
    merchant: string;
    csvAccountName: string;
    csvCategoryName: string;
    mappedCategoryId?: string;
    skippedByCategory: boolean;
    externalId: string;
  };

  const rowsByTargetAccount = new Map<string, StagedRow[]>();
  const csvAccountNamesByTarget = new Map<string, Set<string>>();

  table.rows.forEach((row, rowIndex) => {
    const csvAccountName = input.columnMapping.accountColumn
      ? cellOf(row.cells, input.columnMapping.accountColumn) || "(Unnamed account)"
      : "";
    const accMapping = accountMapByCsvName.get(csvAccountName);
    if (!accMapping || accMapping.action === "skip" || !accMapping.targetAccountId) {
      return;
    }

    const rawDate = cellOf(row.cells, input.columnMapping.dateColumn);
    const parsedDate = parseDateWithFormat(rawDate, activeDateFormat);
    const amt = parseRowAmountCents(row.cells, headerIndex, input.columnMapping);
    const rawName = cellOf(row.cells, input.columnMapping.nameColumn);
    const merchant = cellOf(row.cells, input.columnMapping.merchantColumn);
    const name = rawName || merchant;

    if (!parsedDate || amt.cents === null || !name) {
      const reasons: string[] = [];
      if (!parsedDate) reasons.push(`Invalid date "${rawDate}"`);
      if (amt.cents === null) reasons.push(amt.error ?? "Invalid amount");
      if (!name) reasons.push("Missing description");
      parseWarnings.push({
        rowIndex,
        lineNumber: row.lineNumber,
        message: reasons.join("; "),
      });
      return;
    }

    const csvCategoryName = input.columnMapping.categoryColumn
      ? cellOf(row.cells, input.columnMapping.categoryColumn)
      : "";
    const catMapping = csvCategoryName
      ? categoryMapByCsvName.get(csvCategoryName)
      : undefined;
    const skippedByCategory = catMapping?.action === "skip_rows";
    const mappedCategoryId =
      catMapping?.action === "map_existing" && catMapping.targetCategoryId
        ? catMapping.targetCategoryId
        : undefined;

    const externalId = cellOf(row.cells, input.columnMapping.externalIdColumn);

    const list = rowsByTargetAccount.get(accMapping.targetAccountId) ?? [];
    list.push({
      rowIndex,
      lineNumber: row.lineNumber,
      dateUtc: parsedDate,
      rawAmountCents: amt.cents,
      name,
      merchant,
      csvAccountName,
      csvCategoryName,
      mappedCategoryId,
      skippedByCategory,
      externalId,
    });
    rowsByTargetAccount.set(accMapping.targetAccountId, list);

    const namesSet =
      csvAccountNamesByTarget.get(accMapping.targetAccountId) ?? new Set<string>();
    if (csvAccountName) namesSet.add(csvAccountName);
    csvAccountNamesByTarget.set(accMapping.targetAccountId, namesSet);
  });

  // Preserve account order from accountMappings
  const targetAccountOrder: string[] = [];
  for (const m of input.accountMappings) {
    if (
      m.action === "map_existing" &&
      m.targetAccountId &&
      !targetAccountOrder.includes(m.targetAccountId)
    ) {
      targetAccountOrder.push(m.targetAccountId);
    }
  }

  const accountPreviews: AccountImportPreview[] = [];

  for (const accountId of targetAccountOrder) {
    const account = accountById.get(accountId);
    if (!account) continue;

    const stagedRows = rowsByTargetAccount.get(accountId) ?? [];
    const dbTxs = input.transactions
      .filter((t) => t.accountId === accountId)
      .map(toExistingSummary)
      .sort(
        (a, b) =>
          b.dateUtc.localeCompare(a.dateUtc) || a.id.localeCompare(b.id),
      );

    const primaryMapping = input.accountMappings.find(
      (m) => m.action === "map_existing" && m.targetAccountId === accountId,
    );
    const polarityOverride = primaryMapping?.signPolarity ?? "auto";

    const activeRowsForPolarity = stagedRows.filter((r) => !r.skippedByCategory);
    const { polarity, confidence: polarityConfidence } = resolveAccountPolarity(
      account,
      activeRowsForPolarity,
      dbTxs,
      polarityOverride,
    );
    const signMultiplier = polarity === "inverted" ? -1 : 1;

    // Assign deterministic sourceKey with occurrence_index
    const occurrenceCount = new Map<string, number>();
    const normalizedRows: NormalizedCsvRow[] = stagedRows.map((r) => {
      const normalizedAmountCents =
        r.rawAmountCents === 0 ? 0 : r.rawAmountCents * signMultiplier;
      const normalizedAmount = centsToDecimalString(normalizedAmountCents);
      let sourceKey: string;
      if (r.externalId) {
        sourceKey = `ext:${accountId}|${r.externalId}`;
      } else {
        const canon = normalizeTextForMatching(r.name).canonical;
        const base = `${accountId}|${r.dateUtc}|${normalizedAmount}|${canon}`;
        const occ = occurrenceCount.get(base) ?? 0;
        occurrenceCount.set(base, occ + 1);
        sourceKey = `fp:${base}|${occ}`;
      }
      return {
        rowIndex: r.rowIndex,
        lineNumber: r.lineNumber,
        dateUtc: r.dateUtc,
        rawAmountCents: r.rawAmountCents,
        normalizedAmountCents,
        normalizedAmount,
        name: r.name,
        merchant: r.merchant,
        csvAccountName: r.csvAccountName,
        csvCategoryName: r.csvCategoryName,
        mappedCategoryId: r.mappedCategoryId,
        skippedByCategory: r.skippedByCategory,
        externalId: r.externalId,
        sourceKey,
      };
    });

    const isSyncedAccount =
      account.integration === AccountIntegration.Plaid ||
      account.integration === AccountIntegration.FinanceKit;

    const dbById = new Map(dbTxs.map((t) => [t.id, t]));
    const linksForAccount = new Map(
      input.links
        .filter((l) => l.accountId === accountId)
        .map((l) => [l.sourceKey, l]),
    );

    const matchedCsvIndices = new Set<number>();
    const matchedDbIds = new Set<string>();
    const entries: TimelineEntry[] = [];

    const makeMatchedEntry = (
      csvRow: NormalizedCsvRow,
      existingTx: ExistingTransactionSummary,
      score: number,
      dateDeltaDays: number,
      textSim: number,
      alreadyImported: boolean,
    ): MatchedTimelineEntry => {
      const confidence = score >= 0.78 ? "high" : "medium";
      const hasCategoryConflict = Boolean(
        existingTx.categoryId &&
          csvRow.mappedCategoryId &&
          existingTx.categoryId !== csvRow.mappedCategoryId,
      );
      const willUpdateCategory = Boolean(
        csvRow.mappedCategoryId &&
          (!existingTx.categoryId ||
            (hasCategoryConflict && input.options.overwriteExistingCategories)),
      );
      const willFillMerchant = Boolean(
        !existingTx.merchantName && csvRow.merchant.trim().length > 0,
      );
      return {
        kind: "matched",
        id: `matched-${csvRow.rowIndex}-${existingTx.id}`,
        effectiveDate: existingTx.dateUtc || csvRow.dateUtc,
        csvRow,
        existingTx,
        score,
        confidence,
        dateDeltaDays,
        textSimilarity: textSim,
        hasCategoryConflict,
        willUpdateCategory,
        willFillMerchant,
        alreadyImported,
        isZeroAmount: csvRow.normalizedAmountCents === 0,
      };
    };

    // === Pass 0: Link fast-path ===
    for (const row of normalizedRows) {
      if (row.skippedByCategory) continue;
      const existingLink = linksForAccount.get(row.sourceKey);
      if (existingLink) {
        const linkedTx = dbById.get(existingLink.transactionId);
        if (linkedTx && !matchedDbIds.has(linkedTx.id)) {
          matchedCsvIndices.add(row.rowIndex);
          matchedDbIds.add(linkedTx.id);
          entries.push(
            makeMatchedEntry(
              row,
              linkedTx,
              1.0,
              dayDiffUtc(row.dateUtc, linkedTx.dateUtc),
              1.0,
              true,
            ),
          );
        }
      }
    }

    // === Pass 1: Optimal 1-to-1 Bipartite Matching grouped by exact signed amount ===
    const poolCsv = normalizedRows.filter(
      (r) => !r.skippedByCategory && !matchedCsvIndices.has(r.rowIndex),
    );
    const poolDb = dbTxs.filter((t) => !matchedDbIds.has(t.id));

    const csvByAmount = new Map<number, NormalizedCsvRow[]>();
    const dbByAmount = new Map<number, ExistingTransactionSummary[]>();
    for (const r of poolCsv) {
      const arr = csvByAmount.get(r.normalizedAmountCents) ?? [];
      arr.push(r);
      csvByAmount.set(r.normalizedAmountCents, arr);
    }
    for (const t of poolDb) {
      const arr = dbByAmount.get(t.amountCents) ?? [];
      arr.push(t);
      dbByAmount.set(t.amountCents, arr);
    }

    for (const [amountCents, groupCsv] of csvByAmount.entries()) {
      const groupDb = dbByAmount.get(amountCents);
      if (!groupDb || groupDb.length === 0) continue;

      groupCsv.sort(
        (a, b) => a.dateUtc.localeCompare(b.dateUtc) || a.rowIndex - b.rowIndex,
      );
      groupDb.sort(
        (a, b) => a.dateUtc.localeCompare(b.dateUtc) || a.id.localeCompare(b.id),
      );

      const scoresGrid: (ReturnType<typeof scorePair>)[] [] = groupCsv.map(
        (csvRow) =>
          groupDb.map((tx) =>
            scorePair(csvRow, tx, input.options.maxDateWindowDays),
          ),
      );
      const weights = scoresGrid.map((row) =>
        row.map((cell) => (cell ? Math.round(cell.score * 10000) : 0)),
      );

      const assignment = solveMaxWeightMatching(weights);
      assignment.forEach((dbIdx, csvIdx) => {
        if (dbIdx === -1) return;
        const result = scoresGrid[csvIdx][dbIdx];
        if (!result) return;
        const csvRow = groupCsv[csvIdx];
        const existingTx = groupDb[dbIdx];
        matchedCsvIndices.add(csvRow.rowIndex);
        matchedDbIds.add(existingTx.id);
        entries.push(
          makeMatchedEntry(
            csvRow,
            existingTx,
            result.score,
            result.dateDeltaDays,
            result.textSim,
            false,
          ),
        );
      });
    }

    // === Default cutoff date (earliest existing DB transaction on this account) ===
    const defaultCutoffDate =
      dbTxs.length > 0
        ? dbTxs.reduce(
            (min, t) => (t.dateUtc < min ? t.dateUtc : min),
            dbTxs[0].dateUtc,
          )
        : undefined;
    const activeCutoffDate = primaryMapping?.cutoffDate ?? defaultCutoffDate;

    // === Pass 2: N-to-1 Split-Sum Detection inside overlap window ===
    const unmatchedCsvAfterPass1 = normalizedRows.filter(
      (r) => !r.skippedByCategory && !matchedCsvIndices.has(r.rowIndex),
    );
    const unmatchedDbAfterPass1 = dbTxs.filter((t) => !matchedDbIds.has(t.id));

    const splitClaimedCsv = new Set<number>();
    const splitClaimedDb = new Set<string>();

    const unmatchedCsvByDateAndSign = new Map<string, NormalizedCsvRow[]>();
    for (const r of unmatchedCsvAfterPass1) {
      if (activeCutoffDate && r.dateUtc < activeCutoffDate) continue;
      const signKey = r.normalizedAmountCents < 0 ? "neg" : "pos";
      const key = `${r.dateUtc}|${signKey}`;
      const list = unmatchedCsvByDateAndSign.get(key) ?? [];
      list.push(r);
      unmatchedCsvByDateAndSign.set(key, list);
    }

    let splitSeq = 0;
    for (const dbTx of unmatchedDbAfterPass1) {
      if (splitClaimedDb.has(dbTx.id)) continue;
      const dbSign = dbTx.amountCents < 0 ? "neg" : "pos";

      for (const [key, dateRows] of unmatchedCsvByDateAndSign.entries()) {
        const [groupDate, signKey] = key.split("|");
        if (signKey !== dbSign) continue;
        if (Math.abs(dayDiffUtc(groupDate, dbTx.dateUtc)) > 7) continue;

        const available = dateRows.filter((r) => !splitClaimedCsv.has(r.rowIndex));
        if (available.length < 2) continue;

        const subset = findSplitSubset(available, dbTx.amountCents, dbTx);
        if (subset) {
          splitSeq += 1;
          splitClaimedDb.add(dbTx.id);
          subset.forEach((r) => splitClaimedCsv.add(r.rowIndex));

          // Default category = largest magnitude split row's mapped category
          const sortedByMag = [...subset].sort(
            (a, b) =>
              Math.abs(b.normalizedAmountCents) - Math.abs(a.normalizedAmountCents),
          );
          const defaultCategoryId = sortedByMag.find(
            (r) => r.mappedCategoryId,
          )?.mappedCategoryId;

          const entry: SplitGroupTimelineEntry = {
            kind: "split_group",
            id: `split-${accountId}-${splitSeq}`,
            groupId: `split-${accountId}-${splitSeq}`,
            effectiveDate: dbTx.dateUtc,
            existingTx: dbTx,
            csvRows: subset,
            defaultCategoryId,
            isSyncedAccount,
          };
          entries.push(entry);
          break;
        }
      }
    }

    // === Pass 3: Soft diagnostics (Pending/Tip-delta & Opposite-sign warning) ===
    const remainingCsv = normalizedRows.filter(
      (r) =>
        !r.skippedByCategory &&
        !matchedCsvIndices.has(r.rowIndex) &&
        !splitClaimedCsv.has(r.rowIndex),
    );
    const remainingDb = dbTxs.filter(
      (t) => !matchedDbIds.has(t.id) && !splitClaimedDb.has(t.id),
    );

    const pendingHintByCsvRow = new Map<
      number,
      NonNullable<CsvOnlyTimelineEntry["pendingHint"]>
    >();
    const pendingHintByDbId = new Map<string, number>();

    for (const dbTx of remainingDb) {
      if (!dbTx.pending) continue;
      for (const csvRow of remainingCsv) {
        if (pendingHintByCsvRow.has(csvRow.rowIndex)) continue;
        const sameSign =
          (csvRow.normalizedAmountCents < 0 && dbTx.amountCents < 0) ||
          (csvRow.normalizedAmountCents > 0 && dbTx.amountCents > 0);
        if (!sameSign) continue;
        if (Math.abs(dayDiffUtc(csvRow.dateUtc, dbTx.dateUtc)) > 5) continue;
        const absCsv = Math.abs(csvRow.normalizedAmountCents);
        const absDb = Math.abs(dbTx.amountCents);
        if (absCsv <= absDb || absCsv > Math.round(absDb * 1.3)) continue;
        if (bestTextSimilarity(csvRow, dbTx) < 0.65) continue;

        pendingHintByCsvRow.set(csvRow.rowIndex, {
          txId: dbTx.id,
          txName: dbTx.transactionName,
          txAmount: dbTx.amount,
          txDate: dbTx.dateUtc,
        });
        pendingHintByDbId.set(dbTx.id, csvRow.rowIndex);
        break;
      }
    }

    // Opposite-sign diagnostic
    let oppositeSignMatches = 0;
    for (const csvRow of remainingCsv) {
      const flipped = -csvRow.normalizedAmountCents;
      const found = remainingDb.some(
        (tx) =>
          tx.amountCents === flipped &&
          Math.abs(dayDiffUtc(csvRow.dateUtc, tx.dateUtc)) <= 3 &&
          bestTextSimilarity(csvRow, tx) >= 0.6,
      );
      if (found) oppositeSignMatches += 1;
    }
    const signMismatchWarning = oppositeSignMatches >= 2;

    // Emit CsvOnly entries (including skipped-by-category rows so user can inspect them)
    for (const row of normalizedRows) {
      if (matchedCsvIndices.has(row.rowIndex) || splitClaimedCsv.has(row.rowIndex)) {
        continue;
      }
      const isHistory = !activeCutoffDate || row.dateUtc < activeCutoffDate;
      const entry: CsvOnlyTimelineEntry = {
        kind: "csv_only",
        id: `csv-${row.rowIndex}`,
        effectiveDate: row.dateUtc,
        csvRow: row,
        region: isHistory ? "history" : "overlap",
        defaultAction: row.skippedByCategory
          ? "skip"
          : isHistory
            ? "import"
            : "skip",
        alreadyImported: false,
        skippedByCategory: row.skippedByCategory,
        pendingHint: pendingHintByCsvRow.get(row.rowIndex),
      };
      entries.push(entry);
    }

    // Emit ExistingOnly entries
    for (const tx of remainingDb) {
      const entry: ExistingOnlyTimelineEntry = {
        kind: "existing_only",
        id: `db-${tx.id}`,
        effectiveDate: tx.dateUtc,
        existingTx: tx,
        pendingHintCsvRowIndex: pendingHintByDbId.get(tx.id),
      };
      entries.push(entry);
    }

    // Sort newest-first
    entries.sort(
      (a, b) =>
        b.effectiveDate.localeCompare(a.effectiveDate) ||
        a.id.localeCompare(b.id),
    );

    const counts: AccountDiffCounts = {
      matchedUpdate: 0,
      matchedUnchanged: 0,
      historyImport: 0,
      needsAttention: 0,
      splitGroups: 0,
      overlapUnmatched: 0,
      skippedByCategory: 0,
      alreadyImported: 0,
      existingOnly: 0,
    };

    for (const entry of entries) {
      if (entry.kind === "matched") {
        if (entry.alreadyImported) counts.alreadyImported += 1;
        if (entry.willUpdateCategory || entry.willFillMerchant) {
          counts.matchedUpdate += 1;
        } else {
          counts.matchedUnchanged += 1;
        }
        if (
          entry.confidence === "medium" ||
          entry.hasCategoryConflict ||
          entry.isZeroAmount
        ) {
          counts.needsAttention += 1;
        }
      } else if (entry.kind === "split_group") {
        counts.splitGroups += 1;
        counts.needsAttention += 1;
      } else if (entry.kind === "csv_only") {
        if (entry.skippedByCategory) {
          counts.skippedByCategory += 1;
        } else if (entry.defaultAction === "import") {
          counts.historyImport += 1;
        } else {
          counts.overlapUnmatched += 1;
        }
      } else {
        counts.existingOnly += 1;
      }
    }

    accountPreviews.push({
      accountId,
      accountName: account.name,
      isSyncedAccount,
      csvAccountNames: Array.from(csvAccountNamesByTarget.get(accountId) ?? []),
      resolvedPolarity: polarity,
      polarityConfidence,
      signMismatchWarning,
      defaultCutoffDate,
      activeCutoffDate,
      counts,
      entries,
    });
  }

  return {
    stateHash: `mock-v${input.dbVersion}-${input.transactions.length}-${input.links.length}`,
    detectedDateFormat: detectedDate.format,
    dateFormatAmbiguous: detectedDate.ambiguous,
    parseWarnings,
    accounts: accountPreviews,
  };
}
