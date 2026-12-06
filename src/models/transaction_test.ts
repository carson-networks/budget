import { describe, expect, it } from "vitest";
import { timestampFromDate } from "@bufbuild/protobuf/wkt";
import type {
  GetTransactionTotalsResponse,
  Transaction as WireTransaction,
} from "../connectRPC/types";
import {
  mapGetTransactionTotalsResponse,
  mapTransaction,
  mapTransactionTotalsCategory,
} from "./transaction.js";

describe("mapTransaction", () => {
  it("maps wire transaction fields", () => {
    const txDate = new Date("2025-01-10T08:00:00.000Z");
    const wire: WireTransaction = {
      $typeName: "transaction.v1.Transaction",
      $unknown: undefined,
      id: "t1",
      accountId: "a1",
      categoryId: "c1",
      amount: "-15.99",
      transactionName: "Coffee",
      merchantName: "Starbucks",
      transactionDate: timestampFromDate(txDate),
      createdAt: undefined,
      needsReview: true,
      pending: false,
    };

    expect(mapTransaction(wire)).toEqual({
      id: "t1",
      accountId: "a1",
      categoryId: "c1",
      amount: "-15.99",
      transactionName: "Coffee",
      merchantName: "Starbucks",
      transactionDate: txDate,
      createdAt: undefined,
      needsReview: true,
      pending: false,
    });
  });

  it("maps pending true when set on wire", () => {
    const wire: WireTransaction = {
      $typeName: "transaction.v1.Transaction",
      $unknown: undefined,
      id: "t-pending",
      accountId: "a1",
      amount: "-8.25",
      transactionName: "Bakery",
      transactionDate: undefined,
      createdAt: undefined,
      needsReview: true,
      pending: true,
    };

    expect(mapTransaction(wire).pending).toBe(true);
  });

  it("omits merchantName when the wire field is unset", () => {
    const wire: WireTransaction = {
      $typeName: "transaction.v1.Transaction",
      $unknown: undefined,
      id: "t2",
      accountId: "a1",
      amount: "10.00",
      transactionName: "ACH Transfer",
      transactionDate: undefined,
      createdAt: undefined,
      needsReview: false,
      pending: false,
    };

    expect(mapTransaction(wire).merchantName).toBeUndefined();
    expect(mapTransaction(wire).needsReview).toBe(false);
  });
});

describe("transaction totals mappers", () => {
  it("mapTransactionTotalsCategory maps rows", () => {
    expect(
      mapTransactionTotalsCategory({
        $typeName: "transaction.v1.TransactionTotalsCategory",
        $unknown: undefined,
        categoryId: "c1",
        total: "100",
      }),
    ).toEqual({ categoryId: "c1", total: "100" });
  });

  it("mapGetTransactionTotalsResponse nests months", () => {
    const wire: GetTransactionTotalsResponse = {
      $typeName: "transaction.v1.GetTransactionTotalsResponse",
      $unknown: undefined,
      byMonth: [
        {
          $typeName: "transaction.v1.TransactionTotalsMonth",
          $unknown: undefined,
          year: 2025,
          month: 4,
          byCategory: [
            {
              $typeName: "transaction.v1.TransactionTotalsCategory",
              $unknown: undefined,
              categoryId: "c1",
              total: "50",
            },
          ],
        },
      ],
    };

    expect(mapGetTransactionTotalsResponse(wire)).toEqual({
      byMonth: [
        {
          year: 2025,
          month: 4,
          byCategory: [{ categoryId: "c1", total: "50" }],
        },
      ],
    });
  });
});
