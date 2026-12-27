import type { ColumnMapping, Delimiter } from "../../models/csvImport.js";

type LogicalField =
  | "date"
  | "amount"
  | "debit"
  | "credit"
  | "name"
  | "merchant"
  | "account"
  | "category"
  | "externalId";

const HEADER_SYNONYMS: Record<LogicalField, readonly string[]> = {
  date: [
    "date",
    "transaction date",
    "trans date",
    "posted date",
    "posting date",
    "post date",
  ],
  amount: ["amount", "transaction amount", "total"],
  debit: ["debit", "outflow", "withdrawal", "charge", "money out"],
  credit: ["credit", "inflow", "deposit", "payment", "money in"],
  name: [
    "original statement",
    "description",
    "transaction name",
    "memo",
    "details",
    "statement",
    "name",
  ],
  merchant: ["merchant", "merchant name", "payee", "vendor"],
  account: ["account", "account name", "card", "account number"],
  category: ["category", "category name", "subcategory", "type"],
  externalId: ["id", "transaction id", "reference", "reference id", "fitid"],
};

function normalizeHeader(header: string): string {
  return header
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

export function suggestColumnMapping(
  headers: readonly string[],
  delimiter: Delimiter,
  skipRows = 0,
  hasHeader = true,
): ColumnMapping {
  const normalized = headers.map((raw) => ({
    raw,
    norm: normalizeHeader(raw),
  }));
  const used = new Set<string>();

  const claim = (field: LogicalField): string => {
    const synonyms = HEADER_SYNONYMS[field];
    for (const syn of synonyms) {
      const match = normalized.find(
        (h) => !used.has(h.raw) && h.norm === syn,
      );
      if (match) {
        used.add(match.raw);
        return match.raw;
      }
    }
    return "";
  };

  const dateColumn = claim("date");
  const amountColumn = claim("amount");
  const debitColumn = claim("debit");
  const creditColumn = claim("credit");
  const nameColumn = claim("name");
  const merchantColumn = claim("merchant");
  const accountColumn = claim("account");
  const categoryColumn = claim("category");
  const externalIdColumn = claim("externalId");

  const useDebitCredit =
    !amountColumn && debitColumn.length > 0 && creditColumn.length > 0;

  return {
    delimiter,
    skipRows,
    hasHeader,
    dateColumn,
    dateFormat: "auto",
    amountMode: useDebitCredit ? "debit_credit" : "single_signed",
    amountColumn,
    debitColumn,
    creditColumn,
    nameColumn,
    merchantColumn,
    accountColumn,
    categoryColumn,
    externalIdColumn,
  };
}
