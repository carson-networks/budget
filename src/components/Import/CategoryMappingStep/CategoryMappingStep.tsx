import {
  Badge,
  Button,
  Group,
  Paper,
  Select,
  Stack,
  Text,
  Title,
  type ComboboxItemGroup,
} from "@mantine/core";
import { IconPlus } from "@tabler/icons-react";
import { useMemo, useState } from "react";
import { AccountKind, CategoryKind, type Account, type Category } from "../../../models";
import type {
  AccountMapping,
  CategoryMapping,
  ColumnMapping,
} from "../../../models/csvImport.js";
import { buildTransactionCategorySelectData } from "../../TransactionsView/transactionCategorySelectData.js";
import {
  buildHeaderIndex,
  extractDistinctCategories,
  parseCsvTable,
  parseRowAmountCents,
} from "../csvParser.js";
import { InlineCreateCategoryModal } from "./InlineCreateCategoryModal.js";

const LEAVE_UNCATEGORIZED_VALUE = "__uncategorized__";
const SKIP_ROWS_VALUE = "__skip_rows__";

type CategoryMappingStepProps = {
  csvText: string;
  columnMapping: ColumnMapping;
  accountMappings: readonly AccountMapping[];
  accounts: readonly Account[];
  categoryMappings: readonly CategoryMapping[];
  categories: readonly Category[];
  onUpdateCategoryMapping: (
    csvCategoryName: string,
    patch: Partial<CategoryMapping>,
  ) => void;
  onBulkUnmapped: (action: "leave_uncategorized" | "skip_rows") => void;
  onCreateCategory: (input: {
    name: string;
    categoryKind: CategoryKind;
    parentCategoryId?: string;
  }) => Category;
  onBack: () => void;
  onNext: () => void;
};

export function CategoryMappingStep({
  csvText,
  columnMapping,
  accountMappings,
  accounts,
  categoryMappings,
  categories,
  onUpdateCategoryMapping,
  onBulkUnmapped,
  onCreateCategory,
  onBack,
  onNext,
}: CategoryMappingStepProps) {
  const [creatingFor, setCreatingFor] = useState<{
    csvName: string;
    inferredKind: CategoryKind;
  } | null>(null);

  const distinctCategories = useMemo(() => {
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

    // Detect inverted credit card CSV accounts so sign hints accurately reflect cash flow
    const accountById = new Map(accounts.map((a) => [a.id, a]));
    const headerIndex = buildHeaderIndex(table.headers);
    const accColIdx = headerIndex.get(columnMapping.accountColumn);
    const signStats = new Map<string, { pos: number; total: number }>();
    for (const row of table.rows) {
      const accName =
        accColIdx !== undefined
          ? (row.cells[accColIdx] ?? "").trim() || "(Unnamed account)"
          : "";
      const amt = parseRowAmountCents(row.cells, headerIndex, columnMapping);
      if (amt.cents === null || amt.cents === 0) continue;
      const cur = signStats.get(accName) ?? { pos: 0, total: 0 };
      cur.total += 1;
      if (amt.cents > 0) cur.pos += 1;
      signStats.set(accName, cur);
    }

    const invertedCsvAccounts = new Set<string>();
    for (const m of accountMappings) {
      if (m.action !== "map_existing") continue;
      if (m.signPolarity === "inverted") {
        invertedCsvAccounts.add(m.csvAccountName);
        continue;
      }
      if (m.signPolarity === "normal") continue;
      const target = accountById.get(m.targetAccountId);
      const stats = signStats.get(m.csvAccountName);
      if (
        target?.accountKind === AccountKind.CreditCards &&
        stats &&
        stats.total >= 3 &&
        stats.pos / stats.total > 0.75
      ) {
        invertedCsvAccounts.add(m.csvAccountName);
      }
    }

    return extractDistinctCategories(
      table,
      columnMapping,
      skippedAccounts,
      invertedCsvAccounts,
    );
  }, [csvText, columnMapping, accountMappings, accounts]);

  const summaryByName = useMemo(
    () => new Map(distinctCategories.map((c) => [c.csvName, c])),
    [distinctCategories],
  );

  const selectData: ComboboxItemGroup[] = useMemo(() => {
    const groupedCategories = buildTransactionCategorySelectData(categories);
    return [
      {
        group: "Special actions",
        items: [
          {
            value: LEAVE_UNCATEGORIZED_VALUE,
            label: "Leave uncategorized",
          },
          {
            value: SKIP_ROWS_VALUE,
            label: "Skip transactions (exclude from import)",
          },
        ],
      },
      ...groupedCategories,
    ];
  }, [categories]);

  const mappedCount = categoryMappings.filter(
    (m) => m.action === "map_existing" && m.targetCategoryId,
  ).length;
  const skippedCount = categoryMappings.filter(
    (m) => m.action === "skip_rows",
  ).length;
  const uncategorizedCount =
    categoryMappings.length - mappedCount - skippedCount;

  return (
    <Stack gap="md">
      <Paper withBorder radius="md" p="md">
        <Stack gap="md">
          <Group justify="space-between" align="flex-start" wrap="wrap" gap="sm">
            <div>
              <Title order={5}>Map categories</Title>
              <Text size="sm">
                Sorted by transaction count. Mapped categories transfer onto
                matched uncategorized transactions and new historical rows.
              </Text>
            </div>
            <Group gap="xs" wrap="wrap">
              <Badge variant="outline" color="teal">
                {mappedCount} mapped
              </Badge>
              <Badge variant="outline">{uncategorizedCount} uncategorized</Badge>
              {skippedCount > 0 ? (
                <Badge variant="outline" color="gray">
                  {skippedCount} skipped
                </Badge>
              ) : null}
            </Group>
          </Group>

          {/* Bulk helper toolbar */}
          <Group gap="xs" wrap="wrap">
            <Button
              size="xs"
              variant="default"
              onClick={() => onBulkUnmapped("leave_uncategorized")}
            >
              Leave remaining unmapped as uncategorized
            </Button>
            <Button
              size="xs"
              variant="default"
              onClick={() => onBulkUnmapped("skip_rows")}
            >
              Skip remaining unmapped
            </Button>
          </Group>

          <Stack gap="xs">
            {categoryMappings.map((mapping) => {
              const summary = summaryByName.get(mapping.csvCategoryName);
              const selectValue =
                mapping.action === "map_existing" && mapping.targetCategoryId
                  ? mapping.targetCategoryId
                  : mapping.action === "skip_rows"
                    ? SKIP_ROWS_VALUE
                    : LEAVE_UNCATEGORIZED_VALUE;

              const inferredKind =
                summary?.signHint === "Mostly income"
                  ? CategoryKind.Income
                  : CategoryKind.Expense;

              return (
                <Paper
                  key={mapping.csvCategoryName}
                  withBorder
                  radius="md"
                  p="sm"
                >
                  <Group
                    justify="space-between"
                    align="center"
                    wrap="wrap"
                    gap="sm"
                  >
                    <Stack gap={2} style={{ minWidth: 180, flex: "1 1 200px" }}>
                      <Group gap="xs" wrap="wrap">
                        <Text fw={600} size="sm">
                          {mapping.csvCategoryName}
                        </Text>
                        {summary ? (
                          <Badge variant="outline" size="xs">
                            {summary.rowCount}{" "}
                            {summary.rowCount === 1 ? "tx" : "txs"}
                          </Badge>
                        ) : null}
                      </Group>
                      {summary ? (
                        <Text size="xs">{summary.signHint}</Text>
                      ) : null}
                    </Stack>

                    <Group
                      gap="xs"
                      align="center"
                      wrap="wrap"
                      style={{ flex: "2 1 320px" }}
                    >
                      <Select
                        aria-label={`Budget category for ${mapping.csvCategoryName}`}
                        placeholder="Select category..."
                        searchable
                        data={selectData}
                        value={selectValue}
                        onChange={(val) => {
                          if (!val || val === LEAVE_UNCATEGORIZED_VALUE) {
                            onUpdateCategoryMapping(mapping.csvCategoryName, {
                              action: "leave_uncategorized",
                              targetCategoryId: "",
                            });
                          } else if (val === SKIP_ROWS_VALUE) {
                            onUpdateCategoryMapping(mapping.csvCategoryName, {
                              action: "skip_rows",
                              targetCategoryId: "",
                            });
                          } else {
                            onUpdateCategoryMapping(mapping.csvCategoryName, {
                              action: "map_existing",
                              targetCategoryId: val,
                            });
                          }
                        }}
                        style={{ flex: 1, minWidth: 220 }}
                        comboboxProps={{ withinPortal: true }}
                      />

                      <Button
                        variant="default"
                        size="sm"
                        leftSection={<IconPlus size={15} />}
                        onClick={() =>
                          setCreatingFor({
                            csvName: mapping.csvCategoryName,
                            inferredKind,
                          })
                        }
                      >
                        New category
                      </Button>
                    </Group>
                  </Group>
                </Paper>
              );
            })}
          </Stack>
        </Stack>
      </Paper>

      <Group justify="space-between">
        <Button variant="default" onClick={onBack}>
          Back
        </Button>
        <Button onClick={onNext}>Preview matches & cutoff</Button>
      </Group>

      {creatingFor ? (
        <InlineCreateCategoryModal
          key={creatingFor.csvName}
          open
          initialName={creatingFor.csvName}
          initialKind={creatingFor.inferredKind}
          categories={categories}
          onClose={() => setCreatingFor(null)}
          onCreate={(input) => {
            const created = onCreateCategory(input);
            onUpdateCategoryMapping(creatingFor.csvName, {
              action: "map_existing",
              targetCategoryId: created.id,
            });
            return created;
          }}
        />
      ) : null}
    </Stack>
  );
}
