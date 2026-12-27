import { describe, expect, it } from "vitest";
import {
  centsToDecimalString,
  detectDateFormat,
  detectDelimiter,
  parseAmountToCents,
  parseCsvTable,
  parseDateWithFormat,
} from "./csvParser.js";
import { suggestColumnMapping } from "./columnHeuristics.js";

describe("csvParser", () => {
  it("strips UTF-8 BOM, handles CRLF, and preserves quoted commas", () => {
    const raw =
      '\uFEFFDate,Description,Amount\r\n2026-05-01,"Whole Foods, Inc.",-82.40\r\n2026-05-02,"Quote ""Test""",15.00\r\n';
    expect(detectDelimiter(raw)).toBe(",");
    const table = parseCsvTable(raw, {
      delimiter: ",",
      skipRows: 0,
      hasHeader: true,
    });
    expect(table.headers).toEqual(["Date", "Description", "Amount"]);
    expect(table.rows).toHaveLength(2);
    expect(table.rows[0].cells).toEqual([
      "2026-05-01",
      "Whole Foods, Inc.",
      "-82.40",
    ]);
    expect(table.rows[1].cells[1]).toBe('Quote "Test"');
  });

  it("detects semicolon and tab delimiters", () => {
    const semi = "Date;Description;Amount\n2026-01-01;Coffee;-4.50";
    expect(detectDelimiter(semi)).toBe(";");
    const tsv = "Date\tDescription\tAmount\n2026-01-01\tCoffee\t-4.50";
    expect(detectDelimiter(tsv)).toBe("\t");
  });

  it("parses accounting negatives, currency prefixes, and rejects malformed values", () => {
    expect(parseAmountToCents("($1,234.56)")).toBe(-123456);
    expect(parseAmountToCents("45.10-")).toBe(-4510);
    expect(parseAmountToCents("USD +99.99")).toBe(9999);
    expect(parseAmountToCents("0.00")).toBe(0);
    expect(parseAmountToCents("1.2.3")).toBeNull();
    expect(centsToDecimalString(-123456)).toBe("-1234.56");
  });

  it("detects ambiguous MM/DD vs DD/MM dates and disambiguates when day > 12", () => {
    const amb = detectDateFormat(["03/04/2026", "05/06/2026"]);
    expect(amb.ambiguous).toBe(true);
    expect(amb.format).toBe("MM/DD/YYYY");

    const dmy = detectDateFormat(["24/03/2026", "05/04/2026"]);
    expect(dmy.ambiguous).toBe(false);
    expect(dmy.format).toBe("DD/MM/YYYY");
    expect(parseDateWithFormat("24/03/2026", "DD/MM/YYYY")).toBe("2026-03-24");
  });

  it("auto-suggests generic column headers including debit/credit mode", () => {
    const mapping = suggestColumnMapping(
      ["Transaction Date", "Description", "Payee", "Debit", "Credit", "Category"],
      ",",
    );
    expect(mapping.dateColumn).toBe("Transaction Date");
    expect(mapping.nameColumn).toBe("Description");
    expect(mapping.merchantColumn).toBe("Payee");
    expect(mapping.amountMode).toBe("debit_credit");
    expect(mapping.debitColumn).toBe("Debit");
    expect(mapping.creditColumn).toBe("Credit");
    expect(mapping.categoryColumn).toBe("Category");
  });
});
