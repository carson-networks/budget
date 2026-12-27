import type {
  AmountMode,
  ColumnMapping,
  DateFormatOption,
  Delimiter,
  RowWarning,
} from "../../models/csvImport.js";

export type RawCsvTable = {
  delimiter: Delimiter;
  headers: string[];
  rows: { lineNumber: number; cells: string[] }[];
  totalDataRows: number;
};

export type DistinctAccountSummary = {
  csvName: string;
  rowCount: number;
  minDate?: string;
  maxDate?: string;
};

export type DistinctCategorySummary = {
  csvName: string;
  rowCount: number;
  netCents: number;
  signHint: "Mostly expenses" | "Mostly income" | "Mixed";
};

export type SamplePreviewRow = {
  lineNumber: number;
  date: string;
  dateValid: boolean;
  amount: string;
  amountCents: number | null;
  name: string;
  merchant: string;
  account: string;
  category: string;
  warning?: string;
};

export type DateDetectionResult = {
  format: Exclude<DateFormatOption, "auto">;
  ambiguous: boolean;
};

export function stripBomAndNormalizeNewlines(raw: string): string {
  const withoutBom = raw.startsWith("\uFEFF") ? raw.slice(1) : raw;
  return withoutBom.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
}

function splitCsvLine(line: string, delimiter: Delimiter): string[] {
  const fields: string[] = [];
  let current = "";
  let inQuotes = false;

  for (let i = 0; i < line.length; i += 1) {
    const ch = line[i];
    if (inQuotes) {
      if (ch === '"') {
        if (line[i + 1] === '"') {
          current += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else {
        current += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === delimiter) {
      fields.push(current);
      current = "";
    } else {
      current += ch;
    }
  }
  fields.push(current);
  return fields;
}

export function detectDelimiter(raw: string): Delimiter {
  const text = stripBomAndNormalizeNewlines(raw);
  const sampleLines = text
    .split("\n")
    .map((line) => line.trim())
    .filter((line) => line.length > 0)
    .slice(0, 10);

  if (sampleLines.length === 0) {
    return ",";
  }

  const candidates: Delimiter[] = [",", ";", "\t"];
  let bestDelimiter: Delimiter = ",";
  let bestScore = -1;

  for (const candidate of candidates) {
    const counts = sampleLines.map((line) => splitCsvLine(line, candidate).length);
    const min = Math.min(...counts);
    const max = Math.max(...counts);
    if (max <= 1) continue;
    const consistency = max === min ? 10 : 10 / (1 + (max - min));
    const score = consistency * Math.min(min, 20);
    if (score > bestScore) {
      bestScore = score;
      bestDelimiter = candidate;
    }
  }

  return bestDelimiter;
}

export function parseCsvRecords(
  raw: string,
  delimiter: Delimiter,
): { lineNumber: number; cells: string[] }[] {
  const text = stripBomAndNormalizeNewlines(raw);
  const records: { lineNumber: number; cells: string[] }[] = [];
  let cells: string[] = [];
  let current = "";
  let inQuotes = false;
  let currentLine = 1;
  let recordStartLine = 1;

  const pushRecord = () => {
    cells.push(current);
    const hasContent = cells.some((cell) => cell.trim().length > 0);
    if (hasContent) {
      records.push({ lineNumber: recordStartLine, cells });
    }
    cells = [];
    current = "";
  };

  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === '"') {
        if (text[i + 1] === '"') {
          current += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else {
        if (ch === "\n") {
          currentLine += 1;
        }
        current += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === delimiter) {
      cells.push(current);
      current = "";
    } else if (ch === "\n") {
      pushRecord();
      currentLine += 1;
      recordStartLine = currentLine;
    } else {
      current += ch;
    }
  }

  if (current.length > 0 || cells.length > 0) {
    pushRecord();
  }

  return records;
}

export function parseCsvTable(
  raw: string,
  options: { delimiter: Delimiter; skipRows: number; hasHeader: boolean },
): RawCsvTable {
  const allRecords = parseCsvRecords(raw, options.delimiter);
  const sliced = allRecords.slice(Math.max(0, options.skipRows));
  if (sliced.length === 0) {
    return {
      delimiter: options.delimiter,
      headers: [],
      rows: [],
      totalDataRows: 0,
    };
  }

  if (options.hasHeader) {
    const rawHeaders = sliced[0].cells.map((cell, idx) => {
      const trimmed = cell.trim();
      return trimmed.length > 0 ? trimmed : `Column ${idx + 1}`;
    });
    const seen = new Map<string, number>();
    const headers = rawHeaders.map((header) => {
      const count = seen.get(header) ?? 0;
      seen.set(header, count + 1);
      return count === 0 ? header : `${header} (${count + 1})`;
    });
    const rows = sliced.slice(1);
    return {
      delimiter: options.delimiter,
      headers,
      rows,
      totalDataRows: rows.length,
    };
  }

  const maxCols = sliced.reduce((max, r) => Math.max(max, r.cells.length), 0);
  const headers = Array.from({ length: maxCols }, (_, idx) => `Column ${idx + 1}`);
  return {
    delimiter: options.delimiter,
    headers,
    rows: sliced,
    totalDataRows: sliced.length,
  };
}

const MONTH_NAMES: Record<string, number> = {
  jan: 1,
  feb: 2,
  mar: 3,
  apr: 4,
  may: 5,
  jun: 6,
  jul: 7,
  aug: 8,
  sep: 9,
  sept: 9,
  oct: 10,
  nov: 11,
  dec: 12,
};

function isValidYmd(year: number, month: number, day: number): boolean {
  if (year < 1900 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
    return false;
  }
  const d = new Date(Date.UTC(year, month - 1, day));
  return (
    d.getUTCFullYear() === year &&
    d.getUTCMonth() === month - 1 &&
    d.getUTCDate() === day
  );
}

function formatYmd(year: number, month: number, day: number): string {
  return `${String(year).padStart(4, "0")}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
}

export function parseDateWithFormat(
  raw: string,
  format: Exclude<DateFormatOption, "auto">,
): string | null {
  const trimmed = raw.trim();
  if (!trimmed) return null;

  if (format === "YYYY-MM-DD") {
    const match = /^(\d{4})-(\d{1,2})-(\d{1,2})(?:[T\s].*)?$/.exec(trimmed);
    if (!match) return null;
    const year = Number(match[1]);
    const month = Number(match[2]);
    const day = Number(match[3]);
    return isValidYmd(year, month, day) ? formatYmd(year, month, day) : null;
  }

  if (format === "YYYY/MM/DD") {
    const match = /^(\d{4})\/(\d{1,2})\/(\d{1,2})$/.exec(trimmed);
    if (!match) return null;
    const year = Number(match[1]);
    const month = Number(match[2]);
    const day = Number(match[3]);
    return isValidYmd(year, month, day) ? formatYmd(year, month, day) : null;
  }

  if (format === "MM/DD/YYYY" || format === "DD/MM/YYYY") {
    const match = /^(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})$/.exec(trimmed);
    if (!match) return null;
    const a = Number(match[1]);
    const b = Number(match[2]);
    const rawYear = Number(match[3]);
    const year = rawYear < 100 ? 2000 + rawYear : rawYear;
    const month = format === "MM/DD/YYYY" ? a : b;
    const day = format === "MM/DD/YYYY" ? b : a;
    return isValidYmd(year, month, day) ? formatYmd(year, month, day) : null;
  }

  if (format === "MMM D, YYYY") {
    const match = /^([A-Za-z]{3,4})\.?\s+(\d{1,2}),?\s+(\d{4})$/.exec(trimmed);
    if (!match) return null;
    const month = MONTH_NAMES[match[1].toLowerCase()];
    if (!month) return null;
    const day = Number(match[2]);
    const year = Number(match[3]);
    return isValidYmd(year, month, day) ? formatYmd(year, month, day) : null;
  }

  return null;
}

export function detectDateFormat(values: string[]): DateDetectionResult {
  const sample = values
    .map((v) => v.trim())
    .filter((v) => v.length > 0)
    .slice(0, 500);

  if (sample.length === 0) {
    return { format: "YYYY-MM-DD", ambiguous: false };
  }

  const formats: Exclude<DateFormatOption, "auto">[] = [
    "YYYY-MM-DD",
    "YYYY/MM/DD",
    "MMM D, YYYY",
    "MM/DD/YYYY",
    "DD/MM/YYYY",
  ];

  const scores = new Map<Exclude<DateFormatOption, "auto">, number>();
  for (const format of formats) {
    let ok = 0;
    for (const value of sample) {
      if (parseDateWithFormat(value, format) !== null) {
        ok += 1;
      }
    }
    scores.set(format, ok);
  }

  const isoScore = scores.get("YYYY-MM-DD") ?? 0;
  const slashIsoScore = scores.get("YYYY/MM/DD") ?? 0;
  const textMonthScore = scores.get("MMM D, YYYY") ?? 0;
  const mdyScore = scores.get("MM/DD/YYYY") ?? 0;
  const dmyScore = scores.get("DD/MM/YYYY") ?? 0;

  if (isoScore >= mdyScore && isoScore >= dmyScore && isoScore > 0) {
    return { format: "YYYY-MM-DD", ambiguous: false };
  }
  if (slashIsoScore >= mdyScore && slashIsoScore >= dmyScore && slashIsoScore > 0) {
    return { format: "YYYY/MM/DD", ambiguous: false };
  }
  if (textMonthScore >= mdyScore && textMonthScore >= dmyScore && textMonthScore > 0) {
    return { format: "MMM D, YYYY", ambiguous: false };
  }

  if (mdyScore === 0 && dmyScore === 0) {
    return { format: "YYYY-MM-DD", ambiguous: false };
  }

  if (mdyScore > dmyScore) {
    return { format: "MM/DD/YYYY", ambiguous: false };
  }
  if (dmyScore > mdyScore) {
    return { format: "DD/MM/YYYY", ambiguous: false };
  }

  return { format: "MM/DD/YYYY", ambiguous: true };
}

export function parseAmountToCents(raw: string): number | null {
  let text = raw.replace(/\u00A0/g, " ").trim();
  if (!text) return null;

  let negative = false;
  if (text.startsWith("(") && text.endsWith(")")) {
    negative = true;
    text = text.slice(1, -1).trim();
  }
  if (text.endsWith("-")) {
    negative = true;
    text = text.slice(0, -1).trim();
  }

  text = text.replace(/^(USD|\$)\s*/i, "").replace(/\s*(USD|\$)$/i, "").trim();

  if (text.startsWith("-")) {
    negative = !negative;
    text = text.slice(1).trim();
  } else if (text.startsWith("+")) {
    text = text.slice(1).trim();
  }

  text = text.replace(/^\$\s*/, "").trim();
  if (!text) return null;

  // Reject multiple dots
  if ((text.match(/\./g) ?? []).length > 1) {
    return null;
  }

  // Strip valid thousands separators
  const cleaned = text.replace(/,(?=\d{3}(?:\D|$))/g, "");
  if (!/^\d+(?:\.\d{1,4})?$/.test(cleaned)) {
    return null;
  }

  const [wholePart, fracPart = ""] = cleaned.split(".");
  const paddedFrac = fracPart.padEnd(2, "0");
  const whole = Number.parseInt(wholePart, 10);
  const centsFraction = Number.parseInt(paddedFrac.slice(0, 2), 10);
  const extraDigit = paddedFrac.length > 2 ? Number.parseInt(paddedFrac[2], 10) : 0;
  const roundedCents = whole * 100 + centsFraction + (extraDigit >= 5 ? 1 : 0);

  if (!Number.isSafeInteger(roundedCents)) {
    return null;
  }

  if (roundedCents === 0) return 0;
  return negative ? -roundedCents : roundedCents;
}

export function centsToDecimalString(cents: number): string {
  const sign = cents < 0 ? "-" : "";
  const abs = Math.abs(cents);
  const dollars = Math.floor(abs / 100);
  const remainder = abs % 100;
  return `${sign}${dollars}.${String(remainder).padStart(2, "0")}`;
}

export function parseRowAmountCents(
  cells: string[],
  headerIndex: Map<string, number>,
  mapping: Pick<
    ColumnMapping,
    "amountMode" | "amountColumn" | "debitColumn" | "creditColumn"
  >,
): { cents: number | null; error?: string } {
  const cellOf = (colName: string): string => {
    if (!colName) return "";
    const idx = headerIndex.get(colName);
    return idx === undefined ? "" : (cells[idx] ?? "").trim();
  };

  if (mapping.amountMode === "single_signed") {
    const raw = cellOf(mapping.amountColumn);
    const parsed = parseAmountToCents(raw);
    if (parsed === null) {
      return { cents: null, error: `Invalid amount "${raw || "(empty)"}"` };
    }
    return { cents: parsed };
  }

  const rawDebit = cellOf(mapping.debitColumn);
  const rawCredit = cellOf(mapping.creditColumn);
  const debit = rawDebit ? parseAmountToCents(rawDebit) : 0;
  const credit = rawCredit ? parseAmountToCents(rawCredit) : 0;

  if (rawDebit && debit === null) {
    return { cents: null, error: `Invalid debit "${rawDebit}"` };
  }
  if (rawCredit && credit === null) {
    return { cents: null, error: `Invalid credit "${rawCredit}"` };
  }
  if (!rawDebit && !rawCredit) {
    return { cents: null, error: "Both debit and credit are empty" };
  }

  const normalizedDebit = debit !== null ? Math.abs(debit) : 0;
  const normalizedCredit = credit !== null ? Math.abs(credit) : 0;
  return { cents: normalizedCredit - normalizedDebit };
}

export function buildHeaderIndex(headers: string[]): Map<string, number> {
  const map = new Map<string, number>();
  headers.forEach((h, i) => map.set(h, i));
  return map;
}

export function buildSamplePreview(
  table: RawCsvTable,
  mapping: ColumnMapping,
  limit = 5,
): {
  detectedDate: DateDetectionResult;
  samples: SamplePreviewRow[];
  warnings: RowWarning[];
} {
  const headerIndex = buildHeaderIndex(table.headers);
  const cellOf = (cells: string[], col: string): string => {
    if (!col) return "";
    const idx = headerIndex.get(col);
    return idx === undefined ? "" : (cells[idx] ?? "").trim();
  };

  const dateColIdx = headerIndex.get(mapping.dateColumn);
  const dateValues =
    dateColIdx === undefined
      ? []
      : table.rows.map((r) => r.cells[dateColIdx] ?? "");
  const detectedDate = detectDateFormat(dateValues);
  const activeFormat =
    mapping.dateFormat === "auto" ? detectedDate.format : mapping.dateFormat;

  const warnings: RowWarning[] = [];
  const samples: SamplePreviewRow[] = [];

  table.rows.forEach((row, rowIndex) => {
    const rawDate = cellOf(row.cells, mapping.dateColumn);
    const parsedDate = parseDateWithFormat(rawDate, activeFormat);
    const amountRes = parseRowAmountCents(row.cells, headerIndex, mapping);
    const name = cellOf(row.cells, mapping.nameColumn);
    const merchant = cellOf(row.cells, mapping.merchantColumn);
    const account = cellOf(row.cells, mapping.accountColumn);
    const category = cellOf(row.cells, mapping.categoryColumn);

    const rowErrors: string[] = [];
    if (!parsedDate) {
      rowErrors.push(`Unparseable date "${rawDate || "(empty)"}"`);
    }
    if (amountRes.cents === null) {
      rowErrors.push(amountRes.error ?? "Invalid amount");
    }
    if (!name && !merchant) {
      rowErrors.push("Missing description and merchant");
    }

    if (rowErrors.length > 0) {
      warnings.push({
        rowIndex,
        lineNumber: row.lineNumber,
        message: rowErrors.join("; "),
      });
    }

    if (samples.length < limit) {
      samples.push({
        lineNumber: row.lineNumber,
        date: parsedDate ?? rawDate,
        dateValid: parsedDate !== null,
        amount:
          amountRes.cents !== null
            ? centsToDecimalString(amountRes.cents)
            : mapping.amountMode === "single_signed"
              ? cellOf(row.cells, mapping.amountColumn)
              : `${cellOf(row.cells, mapping.debitColumn)} / ${cellOf(row.cells, mapping.creditColumn)}`,
        amountCents: amountRes.cents,
        name: name || merchant,
        merchant,
        account,
        category,
        warning: rowErrors.length > 0 ? rowErrors.join("; ") : undefined,
      });
    }
  });

  return { detectedDate, samples, warnings };
}

export function extractDistinctAccounts(
  table: RawCsvTable,
  mapping: ColumnMapping,
): DistinctAccountSummary[] {
  const headerIndex = buildHeaderIndex(table.headers);
  const dateIdx = headerIndex.get(mapping.dateColumn);
  const accountIdx = headerIndex.get(mapping.accountColumn);

  const dateValues =
    dateIdx === undefined ? [] : table.rows.map((r) => r.cells[dateIdx] ?? "");
  const activeFormat =
    mapping.dateFormat === "auto"
      ? detectDateFormat(dateValues).format
      : mapping.dateFormat;

  if (accountIdx === undefined) {
    let minDate: string | undefined;
    let maxDate: string | undefined;
    for (const row of table.rows) {
      const parsed =
        dateIdx !== undefined
          ? parseDateWithFormat(row.cells[dateIdx] ?? "", activeFormat)
          : null;
      if (parsed) {
        if (!minDate || parsed < minDate) minDate = parsed;
        if (!maxDate || parsed > maxDate) maxDate = parsed;
      }
    }
    return [
      {
        csvName: "",
        rowCount: table.rows.length,
        minDate,
        maxDate,
      },
    ];
  }

  const byName = new Map<string, DistinctAccountSummary>();
  for (const row of table.rows) {
    const rawName = (row.cells[accountIdx] ?? "").trim() || "(Unnamed account)";
    const parsedDate =
      dateIdx !== undefined
        ? parseDateWithFormat(row.cells[dateIdx] ?? "", activeFormat)
        : null;
    const entry = byName.get(rawName) ?? {
      csvName: rawName,
      rowCount: 0,
    };
    entry.rowCount += 1;
    if (parsedDate) {
      if (!entry.minDate || parsedDate < entry.minDate) {
        entry.minDate = parsedDate;
      }
      if (!entry.maxDate || parsedDate > entry.maxDate) {
        entry.maxDate = parsedDate;
      }
    }
    byName.set(rawName, entry);
  }

  return Array.from(byName.values()).sort((a, b) => b.rowCount - a.rowCount);
}

export function extractDistinctCategories(
  table: RawCsvTable,
  mapping: ColumnMapping,
  skippedCsvAccounts: ReadonlySet<string> = new Set(),
  invertedCsvAccounts: ReadonlySet<string> = new Set(),
): DistinctCategorySummary[] {
  const headerIndex = buildHeaderIndex(table.headers);
  const categoryIdx = headerIndex.get(mapping.categoryColumn);
  if (categoryIdx === undefined) {
    return [];
  }
  const accountIdx = headerIndex.get(mapping.accountColumn);

  const byName = new Map<
    string,
    { rowCount: number; netCents: number; positiveCount: number; negativeCount: number }
  >();

  for (const row of table.rows) {
    let signMultiplier = 1;
    if (accountIdx !== undefined) {
      const accName = (row.cells[accountIdx] ?? "").trim() || "(Unnamed account)";
      if (skippedCsvAccounts.has(accName)) continue;
      if (invertedCsvAccounts.has(accName)) signMultiplier = -1;
    } else if (invertedCsvAccounts.has("")) {
      signMultiplier = -1;
    }
    const rawCat = (row.cells[categoryIdx] ?? "").trim();
    if (!rawCat) continue;
    const amt = parseRowAmountCents(row.cells, headerIndex, mapping);
    const current = byName.get(rawCat) ?? {
      rowCount: 0,
      netCents: 0,
      positiveCount: 0,
      negativeCount: 0,
    };
    current.rowCount += 1;
    if (amt.cents !== null) {
      const signed = amt.cents === 0 ? 0 : amt.cents * signMultiplier;
      current.netCents += signed;
      if (signed > 0) current.positiveCount += 1;
      if (signed < 0) current.negativeCount += 1;
    }
    byName.set(rawCat, current);
  }

  return Array.from(byName.entries())
    .map(([csvName, stats]) => {
      let signHint: DistinctCategorySummary["signHint"] = "Mixed";
      if (stats.negativeCount > 0 && stats.positiveCount === 0) {
        signHint = "Mostly expenses";
      } else if (stats.positiveCount > 0 && stats.negativeCount === 0) {
        signHint = "Mostly income";
      } else if (stats.negativeCount >= stats.positiveCount * 2) {
        signHint = "Mostly expenses";
      } else if (stats.positiveCount >= stats.negativeCount * 2) {
        signHint = "Mostly income";
      }
      return {
        csvName,
        rowCount: stats.rowCount,
        netCents: stats.netCents,
        signHint,
      };
    })
    .sort((a, b) => b.rowCount - a.rowCount || a.csvName.localeCompare(b.csvName));
}

export function isColumnMappingReady(
  mapping: ColumnMapping,
  amountMode: AmountMode = mapping.amountMode,
): boolean {
  const hasDate = mapping.dateColumn.trim().length > 0;
  const hasAmount =
    amountMode === "single_signed"
      ? mapping.amountColumn.trim().length > 0
      : mapping.debitColumn.trim().length > 0 &&
        mapping.creditColumn.trim().length > 0;
  const hasDescription =
    mapping.nameColumn.trim().length > 0 ||
    mapping.merchantColumn.trim().length > 0;
  return hasDate && hasAmount && hasDescription;
}
