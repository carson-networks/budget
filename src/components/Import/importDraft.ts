import type { Account, Category } from "../../models";
import type {
  AccountMapping,
  CategoryMapping,
  ColumnMapping,
  ImportBatch,
  ImportPreview,
  RowOverride,
  SignPolarity,
  SplitOverride,
} from "../../models/csvImport.js";
import {
  detectDelimiter,
  extractDistinctAccounts,
  extractDistinctCategories,
  parseCsvTable,
} from "./csvParser.js";
import { suggestColumnMapping } from "./columnHeuristics.js";
import {
  isLikelyTransferOrSkipCategory,
  suggestAccountMatch,
  suggestCategoryMatch,
} from "./mappingSuggestions.js";

export type DiffFilter =
  | "all"
  | "needs_attention"
  | "matched"
  | "history_import"
  | "skipped"
  | "existing_only";

export type ImportWizardDraft = {
  step: number;
  filename: string;
  fileSizeBytes: number;
  csvText: string;
  activePresetId: string | null;
  columnMapping: ColumnMapping;
  accountMappings: AccountMapping[];
  categoryMappings: CategoryMapping[];
  maxDateWindowDays: number;
  overwriteExistingCategories: boolean;
  activeAccountId: string | null;
  diffFilter: DiffFilter;
  cutoffOverrides: Record<string, string | null>;
  rowOverrides: Record<number, RowOverride>;
  splitOverrides: Record<string, SplitOverride>;
  preview: ImportPreview | null;
  commitConflictError: string | null;
  committedBatch: ImportBatch | null;
};

export function createEmptyColumnMapping(): ColumnMapping {
  return {
    delimiter: ",",
    skipRows: 0,
    hasHeader: true,
    dateColumn: "",
    dateFormat: "auto",
    amountMode: "single_signed",
    amountColumn: "",
    debitColumn: "",
    creditColumn: "",
    nameColumn: "",
    merchantColumn: "",
    accountColumn: "",
    categoryColumn: "",
    externalIdColumn: "",
  };
}

export function createInitialDraft(): ImportWizardDraft {
  return {
    step: 0,
    filename: "",
    fileSizeBytes: 0,
    csvText: "",
    activePresetId: null,
    columnMapping: createEmptyColumnMapping(),
    accountMappings: [],
    categoryMappings: [],
    maxDateWindowDays: 7,
    overwriteExistingCategories: false,
    activeAccountId: null,
    diffFilter: "all",
    cutoffOverrides: {},
    rowOverrides: {},
    splitOverrides: {},
    preview: null,
    commitConflictError: null,
    committedBatch: null,
  };
}

export function syncAccountMappingsForCsv(
  csvText: string,
  columnMapping: ColumnMapping,
  accounts: readonly Account[],
  existing: readonly AccountMapping[],
): AccountMapping[] {
  const table = parseCsvTable(csvText, {
    delimiter: columnMapping.delimiter,
    skipRows: columnMapping.skipRows,
    hasHeader: columnMapping.hasHeader,
  });
  const distinct = extractDistinctAccounts(table, columnMapping);
  const existingByName = new Map(existing.map((m) => [m.csvAccountName, m]));

  return distinct.map((item) => {
    const prev = existingByName.get(item.csvName);
    if (prev) {
      return prev;
    }
    const suggestedId = suggestAccountMatch(item.csvName, accounts);
    return {
      csvAccountName: item.csvName,
      action: suggestedId ? "map_existing" : "map_existing",
      targetAccountId: suggestedId ?? "",
      signPolarity: "auto",
      manualBalanceMode: "keep_balance",
    };
  });
}

export function syncCategoryMappingsForCsv(
  csvText: string,
  columnMapping: ColumnMapping,
  accountMappings: readonly AccountMapping[],
  categories: readonly Category[],
  existing: readonly CategoryMapping[],
): CategoryMapping[] {
  if (!columnMapping.categoryColumn) return [];
  const table = parseCsvTable(csvText, {
    delimiter: columnMapping.delimiter,
    skipRows: columnMapping.skipRows,
    hasHeader: columnMapping.hasHeader,
  });
  const skippedAccounts = new Set(
    accountMappings
      .filter((m) => m.action === "skip")
      .map((m) => m.csvAccountName),
  );
  const distinct = extractDistinctCategories(table, columnMapping, skippedAccounts);
  const existingByName = new Map(existing.map((m) => [m.csvCategoryName, m]));

  return distinct.map((item) => {
    const prev = existingByName.get(item.csvName);
    if (prev) return prev;
    if (isLikelyTransferOrSkipCategory(item.csvName)) {
      return {
        csvCategoryName: item.csvName,
        action: "skip_rows",
        targetCategoryId: "",
      };
    }
    const suggestedId = suggestCategoryMatch(item.csvName, categories);
    if (suggestedId) {
      return {
        csvCategoryName: item.csvName,
        action: "map_existing",
        targetCategoryId: suggestedId,
      };
    }
    return {
      csvCategoryName: item.csvName,
      action: "leave_uncategorized",
      targetCategoryId: "",
    };
  });
}

export type ImportDraftAction =
  | {
      type: "LOAD_CSV";
      filename: string;
      fileSizeBytes: number;
      csvText: string;
      presetId: string | null;
    }
  | { type: "UPDATE_COLUMN_MAPPING"; patch: Partial<ColumnMapping> }
  | {
      type: "REPARSE_HEADERS";
      delimiter: ColumnMapping["delimiter"];
      skipRows: number;
      hasHeader: boolean;
    }
  | {
      type: "SYNC_ACCOUNTS";
      accounts: readonly Account[];
    }
  | {
      type: "UPDATE_ACCOUNT_MAPPING";
      csvAccountName: string;
      patch: Partial<AccountMapping>;
    }
  | {
      type: "SET_ACCOUNT_POLARITY";
      targetAccountId: string;
      polarity: SignPolarity;
    }
  | {
      type: "SYNC_CATEGORIES";
      categories: readonly Category[];
    }
  | {
      type: "UPDATE_CATEGORY_MAPPING";
      csvCategoryName: string;
      patch: Partial<CategoryMapping>;
    }
  | {
      type: "BULK_UNMAPPED_CATEGORIES";
      action: "leave_uncategorized" | "skip_rows";
    }
  | { type: "SET_STEP"; step: number }
  | { type: "SET_PREVIEW"; preview: ImportPreview; preserveOverrides?: boolean }
  | { type: "SET_ACTIVE_ACCOUNT"; accountId: string }
  | { type: "SET_DIFF_FILTER"; filter: DiffFilter }
  | { type: "SET_OVERWRITE_CATEGORIES"; overwrite: boolean }
  | { type: "SET_CUTOFF_OVERRIDE"; accountId: string; cutoffDate: string | null }
  | { type: "RESET_CUTOFF_OVERRIDE"; accountId: string }
  | { type: "SET_ROW_OVERRIDE"; override: RowOverride }
  | { type: "CLEAR_ROW_OVERRIDE"; csvRowIndex: number }
  | { type: "SET_SPLIT_OVERRIDE"; override: SplitOverride }
  | { type: "SET_COMMIT_CONFLICT"; message: string | null }
  | { type: "SET_COMMITTED_BATCH"; batch: ImportBatch }
  | { type: "MARK_COMMITTED_ROLLED_BACK" }
  | { type: "RESET_WIZARD" };

export function importDraftReducer(
  state: ImportWizardDraft,
  action: ImportDraftAction,
): ImportWizardDraft {
  switch (action.type) {
    case "LOAD_CSV": {
      const delimiter = detectDelimiter(action.csvText);
      const table = parseCsvTable(action.csvText, {
        delimiter,
        skipRows: 0,
        hasHeader: true,
      });
      const columnMapping = suggestColumnMapping(table.headers, delimiter, 0, true);
      return {
        ...createInitialDraft(),
        filename: action.filename,
        fileSizeBytes: action.fileSizeBytes,
        csvText: action.csvText,
        activePresetId: action.presetId,
        columnMapping,
      };
    }

    case "UPDATE_COLUMN_MAPPING": {
      return {
        ...state,
        columnMapping: { ...state.columnMapping, ...action.patch },
        preview: null,
        commitConflictError: null,
      };
    }

    case "REPARSE_HEADERS": {
      const table = parseCsvTable(state.csvText, {
        delimiter: action.delimiter,
        skipRows: action.skipRows,
        hasHeader: action.hasHeader,
      });
      const nextMapping = suggestColumnMapping(
        table.headers,
        action.delimiter,
        action.skipRows,
        action.hasHeader,
      );
      return {
        ...state,
        columnMapping: {
          ...nextMapping,
          dateFormat: state.columnMapping.dateFormat,
        },
        accountMappings: [],
        categoryMappings: [],
        preview: null,
      };
    }

    case "SYNC_ACCOUNTS": {
      const accountMappings = syncAccountMappingsForCsv(
        state.csvText,
        state.columnMapping,
        action.accounts,
        state.accountMappings,
      );
      return { ...state, accountMappings };
    }

    case "UPDATE_ACCOUNT_MAPPING": {
      const accountMappings = state.accountMappings.map((m) =>
        m.csvAccountName === action.csvAccountName
          ? { ...m, ...action.patch }
          : m,
      );
      return { ...state, accountMappings, preview: null };
    }

    case "SET_ACCOUNT_POLARITY": {
      const accountMappings = state.accountMappings.map((m) =>
        m.targetAccountId === action.targetAccountId
          ? { ...m, signPolarity: action.polarity }
          : m,
      );
      return { ...state, accountMappings };
    }

    case "SYNC_CATEGORIES": {
      const categoryMappings = syncCategoryMappingsForCsv(
        state.csvText,
        state.columnMapping,
        state.accountMappings,
        action.categories,
        state.categoryMappings,
      );
      return { ...state, categoryMappings };
    }

    case "UPDATE_CATEGORY_MAPPING": {
      const categoryMappings = state.categoryMappings.map((m) =>
        m.csvCategoryName === action.csvCategoryName
          ? { ...m, ...action.patch }
          : m,
      );
      return { ...state, categoryMappings, preview: null };
    }

    case "BULK_UNMAPPED_CATEGORIES": {
      const categoryMappings = state.categoryMappings.map((m) =>
        m.action === "map_existing" && m.targetCategoryId
          ? m
          : { ...m, action: action.action, targetCategoryId: "" },
      );
      return { ...state, categoryMappings, preview: null };
    }

    case "SET_STEP":
      return { ...state, step: action.step, commitConflictError: null };

    case "SET_PREVIEW": {
      const firstAcc = action.preview.accounts[0]?.accountId ?? null;
      const keepActive =
        state.activeAccountId &&
        action.preview.accounts.some((a) => a.accountId === state.activeAccountId)
          ? state.activeAccountId
          : firstAcc;
      return {
        ...state,
        preview: action.preview,
        activeAccountId: keepActive,
        commitConflictError: null,
        ...(action.preserveOverrides
          ? {}
          : {
              cutoffOverrides: {},
              rowOverrides: {},
              splitOverrides: {},
              diffFilter: "all" as const,
            }),
      };
    }

    case "SET_ACTIVE_ACCOUNT":
      return { ...state, activeAccountId: action.accountId };

    case "SET_DIFF_FILTER":
      return { ...state, diffFilter: action.filter };

    case "SET_OVERWRITE_CATEGORIES":
      return { ...state, overwriteExistingCategories: action.overwrite };

    case "SET_CUTOFF_OVERRIDE":
      return {
        ...state,
        cutoffOverrides: {
          ...state.cutoffOverrides,
          [action.accountId]: action.cutoffDate,
        },
      };

    case "RESET_CUTOFF_OVERRIDE": {
      const next = { ...state.cutoffOverrides };
      delete next[action.accountId];
      return { ...state, cutoffOverrides: next };
    }

    case "SET_ROW_OVERRIDE":
      return {
        ...state,
        rowOverrides: {
          ...state.rowOverrides,
          [action.override.csvRowIndex]: action.override,
        },
      };

    case "CLEAR_ROW_OVERRIDE": {
      const next = { ...state.rowOverrides };
      delete next[action.csvRowIndex];
      return { ...state, rowOverrides: next };
    }

    case "SET_SPLIT_OVERRIDE":
      return {
        ...state,
        splitOverrides: {
          ...state.splitOverrides,
          [action.override.groupId]: action.override,
        },
      };

    case "SET_COMMIT_CONFLICT":
      return { ...state, commitConflictError: action.message };

    case "SET_COMMITTED_BATCH":
      return {
        ...state,
        committedBatch: action.batch,
        commitConflictError: null,
      };

    case "MARK_COMMITTED_ROLLED_BACK":
      return {
        ...state,
        committedBatch: state.committedBatch
          ? {
              ...state.committedBatch,
              status: "rolled_back",
              rolledBackAt: new Date(),
            }
          : null,
      };

    case "RESET_WIZARD":
      return createInitialDraft();

    default:
      return state;
  }
}
