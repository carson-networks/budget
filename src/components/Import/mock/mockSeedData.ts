import {
  AccountIntegration,
  AccountKind,
  CategoryKind,
  type Account,
  type Category,
  type Transaction,
} from "../../../models";
import type { ImportBatch } from "../../../models/csvImport.js";

export type MockCsvLink = {
  id: string;
  importBatchId: string;
  transactionId: string;
  accountId: string;
  sourceKey: string;
  action: "inserted" | "matched_updated" | "matched_unchanged";
  previousCategoryId?: string;
  previousMerchantName?: string;
  previousNeedsReview: boolean;
};

export function formatUtcYmd(date: Date): string {
  const y = date.getUTCFullYear();
  const m = String(date.getUTCMonth() + 1).padStart(2, "0");
  const d = String(date.getUTCDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

export function daysAgoYmd(daysAgo: number, anchor: Date = new Date()): string {
  const d = new Date(
    Date.UTC(
      anchor.getUTCFullYear(),
      anchor.getUTCMonth(),
      anchor.getUTCDate() - daysAgo,
    ),
  );
  return formatUtcYmd(d);
}

export function utcDateFromYmd(ymd: string, hourUtc = 0): Date {
  const [y, m, d] = ymd.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d, hourUtc, 0, 0));
}

export function computeSeedData(anchor: Date = new Date()): {
  accounts: Account[];
  categories: Category[];
  transactions: Transaction[];
  batches: ImportBatch[];
  links: MockCsvLink[];
} {
  const twoHoursAgo = new Date(anchor.getTime() - 2 * 60 * 60 * 1000);
  const oneHourAgo = new Date(anchor.getTime() - 60 * 60 * 1000);

  const accounts: Account[] = [
    {
      id: "acc-checking",
      name: "Chase Checking",
      accountKind: AccountKind.Cash,
      subType: "Checking",
      balance: "6420.50",
      startingBalance: "2500.00",
      integration: AccountIntegration.Plaid,
      lastSyncedAt: twoHoursAgo,
    },
    {
      id: "acc-apple-card",
      name: "Apple Card",
      accountKind: AccountKind.CreditCards,
      subType: "Credit Card",
      balance: "1284.30",
      startingBalance: "0.00",
      creditLimit: "15000.00",
      integration: AccountIntegration.FinanceKit,
      lastSyncedAt: oneHourAgo,
    },
    {
      id: "acc-savings",
      name: "High-Yield Savings",
      accountKind: AccountKind.Cash,
      subType: "Savings",
      balance: "18500.00",
      startingBalance: "15000.00",
      integration: AccountIntegration.Plaid,
      lastSyncedAt: twoHoursAgo,
    },
    {
      id: "acc-cash-wallet",
      name: "Cash Wallet",
      accountKind: AccountKind.Cash,
      subType: "Cash",
      balance: "340.00",
      startingBalance: "200.00",
      integration: AccountIntegration.Manual,
    },
  ];

  const categories: Category[] = [
    // Parents
    {
      id: "cat-p-income",
      name: "Income",
      isParent: true,
      isDisabled: false,
      categoryKind: CategoryKind.Income,
    },
    {
      id: "cat-p-housing",
      name: "Housing & Utilities",
      isParent: true,
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-p-food",
      name: "Food & Dining",
      isParent: true,
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-p-shopping",
      name: "Shopping & Home",
      isParent: true,
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-p-transport",
      name: "Transportation",
      isParent: true,
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-p-lifestyle",
      name: "Entertainment & Travel",
      isParent: true,
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },

    // Children - Income
    {
      id: "cat-paycheck",
      name: "Paycheck",
      isParent: false,
      parentCategoryId: "cat-p-income",
      isDisabled: false,
      categoryKind: CategoryKind.Income,
    },
    {
      id: "cat-interest",
      name: "Interest & Dividends",
      isParent: false,
      parentCategoryId: "cat-p-income",
      isDisabled: false,
      categoryKind: CategoryKind.Income,
    },
    {
      id: "cat-refunds",
      name: "Refunds",
      isParent: false,
      parentCategoryId: "cat-p-income",
      isDisabled: false,
      categoryKind: CategoryKind.Income,
    },

    // Children - Housing
    {
      id: "cat-rent",
      name: "Rent & Mortgage",
      isParent: false,
      parentCategoryId: "cat-p-housing",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-utilities",
      name: "Electric & Gas",
      isParent: false,
      parentCategoryId: "cat-p-housing",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-internet",
      name: "Internet",
      isParent: false,
      parentCategoryId: "cat-p-housing",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },

    // Children - Food
    {
      id: "cat-groceries",
      name: "Groceries",
      isParent: false,
      parentCategoryId: "cat-p-food",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-restaurants",
      name: "Restaurants",
      isParent: false,
      parentCategoryId: "cat-p-food",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-coffee",
      name: "Coffee Shops",
      isParent: false,
      parentCategoryId: "cat-p-food",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },

    // Children - Shopping & Home
    {
      id: "cat-household",
      name: "Household",
      isParent: false,
      parentCategoryId: "cat-p-shopping",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-shopping",
      name: "Shopping",
      isParent: false,
      parentCategoryId: "cat-p-shopping",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },

    // Children - Transport
    {
      id: "cat-gas",
      name: "Gas & Fuel",
      isParent: false,
      parentCategoryId: "cat-p-transport",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-transit",
      name: "Transit & Rideshare",
      isParent: false,
      parentCategoryId: "cat-p-transport",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },

    // Children - Lifestyle
    {
      id: "cat-streaming",
      name: "Streaming",
      isParent: false,
      parentCategoryId: "cat-p-lifestyle",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
    {
      id: "cat-travel",
      name: "Travel",
      isParent: false,
      parentCategoryId: "cat-p-lifestyle",
      isDisabled: false,
      categoryKind: CategoryKind.Expense,
    },
  ];

  const tx = (
    id: string,
    accountId: string,
    daysAgo: number,
    amount: string,
    transactionName: string,
    opts?: {
      categoryId?: string;
      merchantName?: string;
      needsReview?: boolean;
      pending?: boolean;
      hourUtc?: number;
    },
  ): Transaction => ({
    id,
    accountId,
    amount,
    transactionName,
    merchantName: opts?.merchantName,
    categoryId: opts?.categoryId,
    transactionDate: utcDateFromYmd(daysAgoYmd(daysAgo, anchor), opts?.hourUtc ?? 0),
    createdAt: utcDateFromYmd(daysAgoYmd(daysAgo, anchor), opts?.hourUtc ?? 0),
    needsReview: opts?.needsReview ?? !opts?.categoryId,
    pending: opts?.pending ?? false,
  });

  const transactions: Transaction[] = [
    // --- Chase Checking (Plaid, synced back 35 days) ---
    tx("tx-chk-1", "acc-checking", 1, "-64.12", "TRADER JOE'S #142 AUSTIN TX", {
      merchantName: "Trader Joe's",
      needsReview: true,
    }),
    tx("tx-chk-2", "acc-checking", 4, "-82.40", "WHOLE FOODS MKT #104", {
      needsReview: true,
    }),
    tx("tx-chk-3", "acc-checking", 7, "3250.00", "ACME CORP PAYROLL ACH CREDIT", {
      merchantName: "Acme Corp",
      categoryId: "cat-paycheck",
      needsReview: false,
    }),
    tx("tx-chk-4", "acc-checking", 10, "-1850.00", "ZELLE TO JANE DOE", {
      needsReview: true,
    }),
    tx("tx-chk-5", "acc-checking", 14, "-128.45", "AUSTIN ENERGY AUTOPAY", {
      categoryId: "cat-utilities",
      merchantName: "Austin Energy",
      needsReview: false,
    }),
    tx("tx-chk-6", "acc-checking", 19, "-79.99", "GOOGLE FIBER INTERNET", {
      needsReview: true,
    }),
    tx("tx-chk-7", "acc-checking", 21, "3250.00", "ACME CORP PAYROLL ACH CREDIT", {
      merchantName: "Acme Corp",
      needsReview: true,
    }),
    tx("tx-chk-8", "acc-checking", 26, "-45.10", "TARGET 000182 AUSTIN", {
      categoryId: "cat-household",
      merchantName: "Target",
      needsReview: false,
    }),
    tx("tx-chk-9", "acc-checking", 31, "-52.80", "HEB GROCERY #408", {
      needsReview: true,
    }),
    // Earliest DB row on Chase Checking = 34 days ago (sets default cutoff!)
    tx("tx-chk-10", "acc-checking", 34, "-38.00", "SHELL OIL 574421", {
      needsReview: true,
    }),

    // --- Apple Card (FinanceKit, synced back 32 days) ---
    tx("tx-ac-1", "acc-apple-card", 1, "-19.99", "APPLE.COM/BILL", {
      merchantName: "Apple Services",
      needsReview: true,
      hourUtc: 4,
    }),
    // Pending restaurant pre-auth ($40.00) vs settled CSV tip ($48.00) -> Pass 3 hint!
    tx("tx-ac-2", "acc-apple-card", 3, "-40.00", "TST* THE LOCAL BISTRO", {
      merchantName: "The Local Bistro",
      pending: true,
      needsReview: true,
      hourUtc: 3,
    }),
    // Category conflict: DB has Household, CSV has Shopping
    tx("tx-ac-3", "acc-apple-card", 6, "-45.10", "TARGET 000182", {
      categoryId: "cat-household",
      merchantName: "Target",
      needsReview: false,
      hourUtc: 4,
    }),
    // High-confidence UTC +1 day shift match (CSV = 9 days ago, DB = 8 days ago 04:00Z)
    tx("tx-ac-4", "acc-apple-card", 8, "-67.85", "WHOLEFDS #10248", {
      needsReview: true,
      hourUtc: 4,
    }),
    // 2-to-1 Split Group target: DB single -$100.00 Target charge vs CSV -$60 Groceries + -$40 Household
    tx("tx-ac-5", "acc-apple-card", 12, "-100.00", "TARGET 000182 AUSTIN TX", {
      merchantName: "Target",
      needsReview: true,
      hourUtc: 2,
    }),
    // Already categorized with same category -> Matched Unchanged (=)
    tx("tx-ac-6", "acc-apple-card", 15, "-15.49", "NETFLIX.COM", {
      categoryId: "cat-streaming",
      merchantName: "Netflix",
      needsReview: false,
    }),
    // Purchase & same-amount refund within 3 days (proves signed-amount matching doesn't confuse them!)
    tx("tx-ac-7", "acc-apple-card", 18, "-50.00", "AMZN MKTP US*2K91A", {
      needsReview: true,
    }),
    tx("tx-ac-8", "acc-apple-card", 16, "50.00", "AMZN MKTP US REFUND", {
      needsReview: true,
    }),
    // Medium confidence renamed merchant on Apple Card
    tx("tx-ac-9", "acc-apple-card", 22, "-118.50", "SQ *METRO AUTO SERVICE", {
      needsReview: true,
    }),
    // Pass 0 Already Imported transaction (linked to prior batch!)
    tx("tx-ac-10", "acc-apple-card", 25, "-6.25", "BLUE BOTTLE COFFEE", {
      categoryId: "cat-coffee",
      merchantName: "Blue Bottle Coffee",
      needsReview: false,
    }),
    // Boundary match straddling cutoff: DB posted 31 days ago, CSV date is 33 days ago!
    tx("tx-ac-11", "acc-apple-card", 31, "-29.40", "UBER *TRIP HELP.UBER.COM", {
      merchantName: "Uber",
      needsReview: true,
    }),

    // --- Cash Wallet (Manual, 1 existing tx) ---
    tx("tx-cash-1", "acc-cash-wallet", 5, "-18.00", "Farmers Market", {
      categoryId: "cat-groceries",
      needsReview: false,
    }),
  ];

  const batch1Date = new Date(anchor.getTime() - 14 * 24 * 60 * 60 * 1000);
  const batch2Date = new Date(anchor.getTime() - 28 * 24 * 60 * 60 * 1000);
  const batch2RollbackDate = new Date(anchor.getTime() - 27 * 24 * 60 * 60 * 1000);

  const batches: ImportBatch[] = [
    {
      id: "batch-seed-1",
      filename: "apple-card-october.csv",
      status: "committed",
      createdAt: batch1Date,
      insertedCount: 14,
      updatedCount: 9,
      unchangedCount: 3,
      skippedCount: 2,
      balanceAdjustments: {},
      accountSummaries: [
        {
          accountId: "acc-apple-card",
          accountName: "Apple Card",
          insertedCount: 14,
          updatedCount: 9,
          unchangedCount: 3,
          skippedCount: 2,
          balanceDelta: "0.00",
          isSyncedAccount: true,
        },
      ],
    },
    {
      id: "batch-seed-2",
      filename: "checking-test-export.csv",
      status: "rolled_back",
      createdAt: batch2Date,
      rolledBackAt: batch2RollbackDate,
      insertedCount: 22,
      updatedCount: 4,
      unchangedCount: 0,
      skippedCount: 1,
      balanceAdjustments: {},
      accountSummaries: [
        {
          accountId: "acc-checking",
          accountName: "Chase Checking",
          insertedCount: 22,
          updatedCount: 4,
          unchangedCount: 0,
          skippedCount: 1,
          balanceDelta: "0.00",
          isSyncedAccount: true,
        },
      ],
    },
  ];

  // Link for tx-ac-10 using external_id "REF-BB-1001" so Pass 0 triggers in Preset 1
  const links: MockCsvLink[] = [
    {
      id: "link-seed-1",
      importBatchId: "batch-seed-1",
      transactionId: "tx-ac-10",
      accountId: "acc-apple-card",
      sourceKey: "ext:acc-apple-card|REF-BB-1001",
      action: "matched_updated",
      previousCategoryId: undefined,
      previousMerchantName: undefined,
      previousNeedsReview: true,
    },
  ];

  return { accounts, categories, transactions, batches, links };
}
