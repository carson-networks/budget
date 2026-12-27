import type { Account, Category } from "../../models";

function normalizeLabel(value: string): string {
  return value
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

function tokenSet(value: string): Set<string> {
  return new Set(
    normalizeLabel(value)
      .split(" ")
      .filter((token) => token.length > 1),
  );
}

function scoreNameMatch(source: string, target: string): number {
  const a = normalizeLabel(source);
  const b = normalizeLabel(target);
  if (!a || !b) return 0;
  if (a === b) return 1.0;
  if (a.includes(b) || b.includes(a)) return 0.85;

  const setA = tokenSet(source);
  const setB = tokenSet(target);
  if (setA.size === 0 || setB.size === 0) return 0;

  let overlap = 0;
  for (const tok of setA) {
    if (setB.has(tok)) overlap += 1;
  }
  if (overlap === 0) return 0;

  const union = setA.size + setB.size - overlap;
  return 0.7 * (overlap / union);
}

export function suggestAccountMatch(
  csvAccountName: string,
  accounts: readonly Account[],
): string | null {
  if (!csvAccountName.trim()) {
    return accounts.length === 1 ? accounts[0].id : null;
  }

  let bestId: string | null = null;
  let bestScore = 0;
  for (const account of accounts) {
    const score = scoreNameMatch(csvAccountName, account.name);
    if (score > bestScore) {
      bestScore = score;
      bestId = account.id;
    }
  }
  return bestScore >= 0.45 ? bestId : null;
}

const CATEGORY_ALIASES: Record<string, readonly string[]> = {
  groceries: ["grocery", "supermarket", "groceries"],
  restaurants: ["dining", "dining out", "restaurants", "food dining"],
  "coffee shops": ["coffee", "cafe", "coffee shops"],
  "gas fuel": ["gas", "fuel", "auto fuel", "gas fuel"],
  "rent mortgage": ["rent", "mortgage", "housing"],
  "electric gas": ["utilities", "electric", "power"],
  "transit rideshare": ["transit", "rideshare", "uber", "lyft", "transportation"],
  streaming: ["subscriptions", "streaming", "media"],
  paycheck: ["salary", "payroll", "paycheck", "income"],
  "interest dividends": ["interest", "dividends"],
  household: ["home", "household", "home supplies"],
};

export function suggestCategoryMatch(
  csvCategoryName: string,
  categories: readonly Category[],
): string | null {
  const selectable = categories.filter((c) => !c.isParent && !c.isDisabled);
  const normSource = normalizeLabel(csvCategoryName);
  if (!normSource) return null;

  let bestId: string | null = null;
  let bestScore = 0;

  for (const category of selectable) {
    let score = scoreNameMatch(csvCategoryName, category.name);
    const normTarget = normalizeLabel(category.name);
    const aliases = CATEGORY_ALIASES[normTarget];
    if (aliases?.includes(normSource)) {
      score = Math.max(score, 0.92);
    }
    if (score > bestScore) {
      bestScore = score;
      bestId = category.id;
    }
  }

  return bestScore >= 0.5 ? bestId : null;
}

export function isLikelyTransferOrSkipCategory(csvCategoryName: string): boolean {
  const norm = normalizeLabel(csvCategoryName);
  return (
    norm === "transfer" ||
    norm === "transfers" ||
    norm === "credit card payment" ||
    norm === "payment transfer" ||
    norm === "internal transfer" ||
    norm === "balance adjustment"
  );
}
