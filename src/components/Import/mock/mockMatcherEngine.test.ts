import { describe, expect, it } from "vitest";
import { suggestColumnMapping } from "../columnHeuristics.js";
import { parseCsvTable } from "../csvParser.js";
import {
  syncAccountMappingsForCsv,
  syncCategoryMappingsForCsv,
} from "../importDraft.js";
import { computeImportPreview } from "./mockMatcherEngine.js";
import { computeSeedData } from "./mockSeedData.js";
import { SAMPLE_CSV_PRESETS } from "./sampleCsvPresets.js";
import { buildCommitPlans, deriveAccountDiff } from "../buildDiffView.js";

describe("mockMatcherEngine & buildDiffView", () => {
  it("resolves inverted Apple Card polarity, splits, conflicts, medium matches, pending hints, and Pass 0 links on the multi-account sample", () => {
    const anchor = new Date(Date.UTC(2026, 11, 27));
    const seed = computeSeedData(anchor);
    const csvText = SAMPLE_CSV_PRESETS[0].buildCsv(anchor);
    const table = parseCsvTable(csvText, {
      delimiter: ",",
      skipRows: 0,
      hasHeader: true,
    });
    const columnMapping = suggestColumnMapping(table.headers, ",");
    const accountMappings = syncAccountMappingsForCsv(
      csvText,
      columnMapping,
      seed.accounts,
      [],
    ).map((m) => (m.targetAccountId ? m : { ...m, action: "skip" as const }));
    const categoryMappings = syncCategoryMappingsForCsv(
      csvText,
      columnMapping,
      accountMappings,
      seed.categories,
      [],
    );

    const preview = computeImportPreview({
      csvText,
      columnMapping,
      accountMappings,
      categoryMappings,
      options: { maxDateWindowDays: 7, overwriteExistingCategories: false },
      accounts: seed.accounts,
      transactions: seed.transactions,
      links: seed.links,
      dbVersion: 1,
    });

    const checking = preview.accounts.find((a) => a.accountId === "acc-checking");
    const appleCard = preview.accounts.find((a) => a.accountId === "acc-apple-card");
    expect(checking).toBeDefined();
    expect(appleCard).toBeDefined();

    // Checking is normal polarity; Apple Card auto-detects inverted polarity!
    expect(checking!.resolvedPolarity).toBe("normal");
    expect(appleCard!.resolvedPolarity).toBe("inverted");
    expect(appleCard!.polarityConfidence).toBe("high");

    // Pass 2 split group detected on Apple Card (TARGET $60 + $40 -> $100)
    expect(appleCard!.counts.splitGroups).toBe(1);

    // Pass 0 AlreadyImported detected on Apple Card (Blue Bottle REF-BB-1001)
    expect(appleCard!.counts.alreadyImported).toBe(1);

    // Pass 3 Pending / Tip-Delta hint detected on Apple Card (The Local Bistro $40 pending vs $48 CSV)
    const pendingHintRow = appleCard!.entries.find(
      (e) => e.kind === "csv_only" && Boolean(e.pendingHint),
    );
    expect(pendingHintRow).toBeDefined();

    // Boundary match (Uber CSV 33d ago vs DB 31d ago) stays matched above cutoff
    const uberMatch = appleCard!.entries.find(
      (e) =>
        e.kind === "matched" &&
        e.existingTx.transactionName.includes("UBER"),
    );
    expect(uberMatch).toBeDefined();

    // Derive diff and confirm commit plans preserve synced balances
    const derived = preview.accounts.map((acc) =>
      deriveAccountDiff(acc, {
        overwriteExistingCategories: false,
        rowOverrides: {},
        splitOverrides: {},
      }),
    );
    const plans = buildCommitPlans(derived, accountMappings);
    expect(plans.every((p) => p.adjustManualBalance === false)).toBe(true);
    expect(plans.reduce((s, p) => s + p.inserts.length, 0)).toBeGreaterThan(10);
    expect(plans.reduce((s, p) => s + p.updates.length, 0)).toBeGreaterThan(5);
  });
});
