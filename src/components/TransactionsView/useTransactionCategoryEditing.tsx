import { useMutation } from "@tanstack/react-query";
import { useCallback, useMemo } from "react";
import type { Category, Transaction } from "../../models";
import { transactionMutations } from "../../queries/transactions.js";
import { CategorySelect } from "./CategorySelect.js";
import { buildTransactionCategorySelectData } from "./transactionCategorySelectData.js";

export function useTransactionCategoryEditing(
  categories: readonly Category[],
) {
  const updateCategory = useMutation(transactionMutations.updateCategory);
  const data = useMemo(
    () => buildTransactionCategorySelectData(categories),
    [categories],
  );

  const { mutate, isPending, isError, error, reset } = updateCategory;

  const renderCategory = useCallback(
    (transaction: Transaction) => (
      <CategorySelect
        categories={categories}
        data={data}
        currentCategoryId={transaction.categoryId}
        transactionName={transaction.transactionName}
        pending={isPending}
        onCategoryChange={(categoryId) =>
          mutate({ transactionId: transaction.id, categoryId })
        }
      />
    ),
    [categories, data, isPending, mutate],
  );

  return {
    renderCategory,
    error: isError ? error : null,
    dismissError: reset,
  };
}
