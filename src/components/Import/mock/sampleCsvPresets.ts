import { daysAgoYmd } from "./mockSeedData.js";

export type SampleCsvPreset = {
  id: string;
  title: string;
  filename: string;
  badge: string;
  description: string;
  buildCsv: (anchor?: Date) => string;
};

function csvEscape(value: string): string {
  if (value.includes(",") || value.includes('"') || value.includes("\n")) {
    return `"${value.replace(/"/g, '""')}"`;
  }
  return value;
}

function toCsv(headers: string[], rows: string[][]): string {
  return [
    headers.map(csvEscape).join(","),
    ...rows.map((r) => r.map(csvEscape).join(",")),
  ].join("\n");
}

function buildMultiAccountCsv(anchor: Date = new Date()): string {
  const d = (ago: number) => daysAgoYmd(ago, anchor);
  const headers = [
    "Date",
    "Original Statement",
    "Merchant",
    "Category",
    "Account",
    "Amount",
    "Reference ID",
    "Notes",
  ];

  const rows: string[][] = [
    // === Chase Checking (Normal polarity: expenses negative) ===
    [d(4), "WHOLE FOODS MKT #104 AUSTIN", "Whole Foods", "Groceries", "Chase Checking", "-82.40", "CHK-101", "Weekly groceries"],
    [d(7), "ACME CORP PAYROLL", "Acme Corp", "Salary", "Chase Checking", "3250.00", "CHK-102", ""],
    // Medium confidence renamed merchant (no raw statement similarity to ZELLE TO JANE DOE)
    [d(10), "Monthly Rent Payment", "Rent", "Rent", "Chase Checking", "-1850.00", "CHK-103", "Apartment"],
    // Unmatched inside overlap window (defaults to Skip)
    [d(12), "LOCAL BAKERY AUSTIN", "Local Bakery", "Coffee", "Chase Checking", "-14.50", "CHK-104", "Pastries"],
    [d(14), "AUSTIN ENERGY AUTOPAY", "Austin Energy", "Utilities", "Chase Checking", "-128.45", "CHK-105", ""],
    [d(19), "GOOGLE FIBER INTERNET", "Google Fiber", "Internet", "Chase Checking", "-79.99", "CHK-106", ""],
    [d(21), "ACME CORP PAYROLL", "Acme Corp", "Salary", "Chase Checking", "3250.00", "CHK-107", ""],
    // Category conflict: DB is Household, CSV is Shopping
    [d(26), "TARGET 000182 AUSTIN", "Target", "Shopping", "Chase Checking", "-45.10", "CHK-108", ""],
    [d(31), "HEB GROCERY #408", "H-E-B", "Groceries", "Chase Checking", "-52.80", "CHK-109", ""],
    // Skipped category example (Transfer)
    [d(28), "ONLINE PAYMENT THANK YOU", "Credit Card Payment", "Transfer", "Chase Checking", "-950.00", "CHK-110", "Internal transfer"],
    [d(34), "SHELL OIL 574421", "Shell", "Gas", "Chase Checking", "-38.00", "CHK-111", ""],
    // Historical rows below Chase Checking cutoff (34 days ago)
    [d(38), "WHOLE FOODS MKT #104", "Whole Foods", "Groceries", "Chase Checking", "-94.15", "CHK-112", ""],
    [d(41), "ZELLE TO JANE DOE", "Rent", "Rent", "Chase Checking", "-1850.00", "CHK-113", ""],
    [d(44), "ACME CORP PAYROLL", "Acme Corp", "Salary", "Chase Checking", "3250.00", "CHK-114", ""],
    [d(47), "TRADER JOE'S #142", "Trader Joe's", "Groceries", "Chase Checking", "-71.30", "CHK-115", ""],
    [d(51), "AUSTIN ENERGY AUTOPAY", "Austin Energy", "Utilities", "Chase Checking", "-119.20", "CHK-116", ""],
    [d(55), "GOOGLE FIBER INTERNET", "Google Fiber", "Internet", "Chase Checking", "-79.99", "CHK-117", ""],
    [d(62), "HEB GROCERY #408", "H-E-B", "Groceries", "Chase Checking", "-88.65", "CHK-118", ""],
    [d(68), "SOUTHWEST AIRLINES", "Southwest Airlines", "Travel", "Chase Checking", "-312.40", "CHK-119", "Weekend trip"],
    [d(75), "SHELL OIL 574421", "Shell", "Gas", "Chase Checking", "-42.10", "CHK-120", ""],

    // === Apple Card (INVERTED polarity: expenses positive, credits negative!) ===
    // Tests automatic per-account polarity detection!
    // Pending/tip-delta hint: DB has pending -$40.00, CSV has settled 48.00 (+$8 tip)
    [d(3), "TST* THE LOCAL BISTRO", "The Local Bistro", "Dining", "Apple Card", "48.00", "AC-201", "Includes $8 tip"],
    // Category conflict: DB has Household, CSV has Shopping
    [d(6), "TARGET 000182", "Target", "Shopping", "Apple Card", "45.10", "AC-202", ""],
    // UTC +/- 1 day shift: CSV = 9 days ago, DB = 8 days ago
    [d(9), "WHOLE FOODS MARKET", "Whole Foods", "Groceries", "Apple Card", "67.85", "AC-203", ""],
    // 2-to-1 Split group: $60 Groceries + $40 Household = $100 Target
    [d(12), "TARGET 000182 AUSTIN TX", "Target", "Groceries", "Apple Card", "60.00", "AC-204A", "Split 1/2"],
    [d(12), "TARGET 000182 AUSTIN TX", "Target", "Household", "Apple Card", "40.00", "AC-204B", "Split 2/2"],
    // Matched unchanged (same category Streaming)
    [d(15), "NETFLIX.COM", "Netflix", "Streaming", "Apple Card", "15.49", "AC-205", ""],
    // Purchase & same-amount refund (signed amounts match accurately once inverted!)
    [d(16), "AMZN MKTP US REFUND", "Amazon", "Refunds", "Apple Card", "-50.00", "AC-206", "Return"],
    [d(18), "AMZN MKTP US*2K91A", "Amazon", "Shopping", "Apple Card", "50.00", "AC-207", ""],
    // Medium confidence renamed merchant (DB is SQ *METRO AUTO SERVICE)
    [d(22), "Oil Change & Tire Rotation", "Car Maintenance", "Auto Maintenance", "Apple Card", "118.50", "AC-208", ""],
    // Pass 0 Already Imported (matches link-seed-1 external_id REF-BB-1001)
    [d(25), "BLUE BOTTLE COFFEE", "Blue Bottle Coffee", "Coffee", "Apple Card", "6.25", "REF-BB-1001", ""],
    // Unmatched inside overlap window
    [d(27), "PARKING METER DOWNTOWN", "City Parking", "Transit", "Apple Card", "9.50", "AC-210", ""],
    // Boundary match straddling cutoff: CSV date 33 days ago matches DB posted 31 days ago!
    [d(33), "UBER TRIP", "Uber", "Transit", "Apple Card", "29.40", "AC-211", "Airport ride"],
    // Historical rows below Apple Card cutoff (31 days ago)
    [d(36), "TRADER JOE'S #142", "Trader Joe's", "Groceries", "Apple Card", "58.20", "AC-212", ""],
    [d(40), "STARBUCKS STORE 1492", "Starbucks", "Coffee", "Apple Card", "7.45", "AC-213", ""],
    [d(45), "DELTA AIR LINES", "Delta Air Lines", "Travel", "Apple Card", "428.00", "AC-214", ""],
    [d(49), "SPOTIFY USA", "Spotify", "Streaming", "Apple Card", "11.99", "AC-215", ""],
    [d(53), "CHIPOTLE 2081", "Chipotle", "Dining", "Apple Card", "16.80", "AC-216", ""],
    [d(58), "HOME DEPOT #0582", "Home Depot", "Household", "Apple Card", "84.90", "AC-217", ""],
    [d(64), "WHOLE FOODS MKT #104", "Whole Foods", "Groceries", "Apple Card", "103.25", "AC-218", ""],

    // === Unmapped historical account (tests inline "+ New account" or "Skip account") ===
    [d(80), "OPENING DEPOSIT", "Treasury Direct", "Interest", "Legacy Savings (Closed)", "1200.00", "LEG-1", ""],
    [d(95), "MONTHLY INTEREST", "Treasury Direct", "Interest", "Legacy Savings (Closed)", "14.22", "LEG-2", ""],
    [d(110), "CLOSING WITHDRAWAL", "Bank Transfer", "Transfer", "Legacy Savings (Closed)", "-1214.22", "LEG-3", ""],
  ];

  return toCsv(headers, rows);
}

function buildDebitCreditAmbiguousCsv(anchor: Date = new Date()): string {
  const year = anchor.getUTCFullYear();
  const headers = [
    "Transaction Date",
    "Description",
    "Payee",
    "Debit",
    "Credit",
    "Category Name",
  ];

  // All dates have both month <= 12 and day <= 12 so date auto-detection flags ambiguity!
  const rows: string[][] = [
    [`03/04/${year}`, "WHOLE FOODS MARKET #104", "Whole Foods", "74.20", "", "Groceries"],
    [`03/06/${year}`, "BLUE BOTTLE COFFEE", "Blue Bottle", "6.50", "", "Coffee"],
    [`03/08/${year}`, "SHELL SERVICE STATION", "Shell", "44.10", "", "Gas"],
    [`03/09/${year}`, "ONLINE RETURN CREDIT", "Target", "", "25.00", "Refunds"],
    [`03/10/${year}`, "LOCAL BOOKSHOP", "BookPeople", "32.45", "", "Shopping"],
    [`03/11/${year}`, "UBER EATS DELIVERY", "Uber Eats", "28.90", "", "Dining"],
    [`03/12/${year}`, "SPOTIFY SUBSCRIPTION", "Spotify", "11.99", "", "Streaming"],
    [`02/05/${year}`, "TRADER JOE'S #142", "Trader Joe's", "61.80", "", "Groceries"],
    [`02/09/${year}`, "FARMERS MARKET STAND", "Farmers Market", "24.00", "", "Groceries"],
    [`02/11/${year}`, "COFFEE ROASTERS", "Houndstooth", "5.75", "", "Coffee"],
  ];

  return toCsv(headers, rows);
}

function buildLargeHistoryBackfillCsv(anchor: Date = new Date()): string {
  const d = (ago: number) => daysAgoYmd(ago, anchor);
  const headers = [
    "Date",
    "Description",
    "Merchant",
    "Category",
    "Account",
    "Amount",
  ];

  const merchants: [string, string, string, number][] = [
    ["WHOLE FOODS MKT #104", "Whole Foods", "Groceries", -78.4],
    ["TRADER JOE'S #142", "Trader Joe's", "Groceries", -62.15],
    ["STARBUCKS STORE 1492", "Starbucks", "Coffee", -6.45],
    ["SHELL OIL 574421", "Shell", "Gas", -43.8],
    ["CHIPOTLE MEXICAN GRILL", "Chipotle", "Dining", -15.9],
    ["TARGET 000182", "Target", "Household", -54.2],
    ["NETFLIX.COM", "Netflix", "Streaming", -15.49],
    ["AUSTIN ENERGY", "Austin Energy", "Utilities", -112.6],
    ["UBER *TRIP", "Uber", "Transit", -22.5],
    ["AMAZON MARKETPLACE", "Amazon", "Shopping", -39.99],
  ];

  const rows: string[][] = [
    // A few overlap matches with Chase Checking
    [d(4), "WHOLE FOODS MKT #104", "Whole Foods", "Groceries", "Chase Checking", "-82.40"],
    [d(14), "AUSTIN ENERGY AUTOPAY", "Austin Energy", "Utilities", "Chase Checking", "-128.45"],
    [d(19), "GOOGLE FIBER INTERNET", "Google Fiber", "Internet", "Chase Checking", "-79.99"],
    [d(31), "HEB GROCERY #408", "H-E-B", "Groceries", "Chase Checking", "-52.80"],
  ];

  // 340 historical rows spanning ~2.5 years below cutoff
  for (let i = 0; i < 340; i += 1) {
    const daysAgo = 36 + i * 2 + (i % 3);
    const [rawDesc, merchant, category, baseAmt] = merchants[i % merchants.length];
    const jitter = ((i * 37) % 1900) / 100 - 9.5;
    const amount = Math.min(-2.5, baseAmt + jitter).toFixed(2);
    rows.push([d(daysAgo), rawDesc, merchant, category, "Chase Checking", amount]);
  }

  return toCsv(headers, rows);
}

export const SAMPLE_CSV_PRESETS: readonly SampleCsvPreset[] = [
  {
    id: "multi-account",
    title: "Multi-account statement",
    filename: "multi-account-export.csv",
    badge: "42 rows · 3 accounts",
    description:
      "Showcases auto-inverted Apple Card signs, 2→1 split group, category conflicts, medium-confidence match, pending tip hint, and pre-cutoff history.",
    buildCsv: buildMultiAccountCsv,
  },
  {
    id: "debit-credit",
    title: "Debit & credit columns",
    filename: "credit-card-debit-credit.csv",
    badge: "10 rows · Single account",
    description:
      "Single-account export with separate Debit/Credit columns and ambiguous MM/DD vs. DD/MM dates.",
    buildCsv: buildDebitCreditAmbiguousCsv,
  },
  {
    id: "large-history",
    title: "Multi-year backfill",
    filename: "full-history-backfill.csv",
    badge: "344 rows · Collapsible history",
    description:
      "Over 340 historical transactions below the cutoff line to test collapsible history and sliding the cutoff date.",
    buildCsv: buildLargeHistoryBackfillCsv,
  },
];
