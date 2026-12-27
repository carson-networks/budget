export type Delimiter = "," | ";" | "\t";

export type AmountMode = "single_signed" | "debit_credit";

export type SignPolarity = "auto" | "normal" | "inverted";

export type ResolvedPolarity = "normal" | "inverted";

export type PolarityConfidence = "high" | "low";

export type ManualBalanceMode = "keep_balance" | "adjust_balance";

export type AccountMappingAction = "map_existing" | "skip";

export type CategoryMappingAction =
  | "map_existing"
  | "leave_uncategorized"
  | "skip_rows";

export type DateFormatOption =
  | "auto"
  | "YYYY-MM-DD"
  | "MM/DD/YYYY"
  | "DD/MM/YYYY"
  | "YYYY/MM/DD"
  | "MMM D, YYYY";

export type ColumnMapping = {
  delimiter: Delimiter;
  skipRows: number;
  hasHeader: boolean;
  dateColumn: string;
  dateFormat: DateFormatOption;
  amountMode: AmountMode;
  amountColumn: string;
  debitColumn: string;
  creditColumn: string;
  nameColumn: string;
  merchantColumn: string;
  accountColumn: string;
  categoryColumn: string;
  externalIdColumn: string;
};

export type AccountMapping = {
  csvAccountName: string;
  action: AccountMappingAction;
  targetAccountId: string;
  signPolarity: SignPolarity;
  manualBalanceMode: ManualBalanceMode;
  cutoffDate?: string;
};

export type CategoryMapping = {
  csvCategoryName: string;
  action: CategoryMappingAction;
  targetCategoryId: string;
};

export type ImportOptions = {
  maxDateWindowDays: number;
  overwriteExistingCategories: boolean;
};

export type RowWarning = {
  rowIndex: number;
  lineNumber: number;
  message: string;
};

export type NormalizedCsvRow = {
  rowIndex: number;
  lineNumber: number;
  dateUtc: string;
  rawAmountCents: number;
  normalizedAmountCents: number;
  normalizedAmount: string;
  name: string;
  merchant: string;
  csvAccountName: string;
  csvCategoryName: string;
  mappedCategoryId?: string;
  skippedByCategory: boolean;
  externalId: string;
  sourceKey: string;
};

export type ExistingTransactionSummary = {
  id: string;
  accountId: string;
  categoryId?: string;
  amount: string;
  amountCents: number;
  transactionName: string;
  merchantName?: string;
  dateUtc: string;
  needsReview: boolean;
  pending: boolean;
};

export type MatchConfidence = "high" | "medium";

export type MatchedTimelineEntry = {
  kind: "matched";
  id: string;
  effectiveDate: string;
  csvRow: NormalizedCsvRow;
  existingTx: ExistingTransactionSummary;
  score: number;
  confidence: MatchConfidence;
  dateDeltaDays: number;
  textSimilarity: number;
  hasCategoryConflict: boolean;
  willUpdateCategory: boolean;
  willFillMerchant: boolean;
  alreadyImported: boolean;
  isZeroAmount: boolean;
};

export type SplitGroupTimelineEntry = {
  kind: "split_group";
  id: string;
  groupId: string;
  effectiveDate: string;
  existingTx: ExistingTransactionSummary;
  csvRows: NormalizedCsvRow[];
  defaultCategoryId?: string;
  isSyncedAccount: boolean;
};

export type CsvOnlyTimelineEntry = {
  kind: "csv_only";
  id: string;
  effectiveDate: string;
  csvRow: NormalizedCsvRow;
  region: "history" | "overlap";
  defaultAction: "import" | "skip";
  alreadyImported: boolean;
  skippedByCategory: boolean;
  pendingHint?: {
    txId: string;
    txName: string;
    txAmount: string;
    txDate: string;
  };
};

export type ExistingOnlyTimelineEntry = {
  kind: "existing_only";
  id: string;
  effectiveDate: string;
  existingTx: ExistingTransactionSummary;
  pendingHintCsvRowIndex?: number;
};

export type TimelineEntry =
  | MatchedTimelineEntry
  | SplitGroupTimelineEntry
  | CsvOnlyTimelineEntry
  | ExistingOnlyTimelineEntry;

export type AccountDiffCounts = {
  matchedUpdate: number;
  matchedUnchanged: number;
  historyImport: number;
  needsAttention: number;
  splitGroups: number;
  overlapUnmatched: number;
  skippedByCategory: number;
  alreadyImported: number;
  existingOnly: number;
};

export type AccountImportPreview = {
  accountId: string;
  accountName: string;
  isSyncedAccount: boolean;
  csvAccountNames: string[];
  resolvedPolarity: ResolvedPolarity;
  polarityConfidence: PolarityConfidence;
  signMismatchWarning: boolean;
  defaultCutoffDate?: string;
  activeCutoffDate?: string;
  counts: AccountDiffCounts;
  entries: TimelineEntry[];
};

export type ImportPreview = {
  stateHash: string;
  detectedDateFormat: Exclude<DateFormatOption, "auto">;
  dateFormatAmbiguous: boolean;
  parseWarnings: RowWarning[];
  accounts: AccountImportPreview[];
};

export type RowDecision =
  | "import"
  | "skip"
  | "unmatch"
  | "accept"
  | "manual_pair"
  | "keep_category"
  | "overwrite_category"
  | "set_category";

export type RowOverride = {
  csvRowIndex: number;
  decision: RowDecision;
  manualTargetTxId?: string;
  overrideCategoryId?: string;
};

export type SplitResolution = "keep_existing" | "skip_all" | "import_splits";

export type SplitOverride = {
  groupId: string;
  resolution: SplitResolution;
  chosenCategoryId?: string;
};

export type ImportBatchStatus = "committed" | "rolled_back";

export type ImportBatchAccountSummary = {
  accountId: string;
  accountName: string;
  insertedCount: number;
  updatedCount: number;
  unchangedCount: number;
  skippedCount: number;
  balanceDelta: string;
  isSyncedAccount: boolean;
};

export type ImportBatch = {
  id: string;
  filename: string;
  status: ImportBatchStatus;
  createdAt: Date;
  rolledBackAt?: Date;
  insertedCount: number;
  updatedCount: number;
  unchangedCount: number;
  skippedCount: number;
  balanceAdjustments: Record<string, string>;
  accountSummaries: ImportBatchAccountSummary[];
};
