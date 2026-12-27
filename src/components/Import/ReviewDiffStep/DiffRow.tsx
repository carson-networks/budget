import {
  ActionIcon,
  Alert,
  Badge,
  Box,
  Button,
  Group,
  Menu,
  Paper,
  Select,
  Stack,
  Text,
  type ComboboxItemGroup,
} from "@mantine/core";
import {
  IconCalendarEvent,
  IconCheck,
  IconDotsVertical,
  IconInfoCircle,
  IconLink,
  IconPlus,
  IconUnlink,
  IconX,
} from "@tabler/icons-react";
import { formatSignedCurrency } from "../../../models";
import type {
  NormalizedCsvRow,
  RowOverride,
} from "../../../models/csvImport.js";
import type {
  EffectiveCsvOnlyItem,
  EffectiveExistingOnlyItem,
  EffectiveMatchedItem,
  GutterSymbol,
} from "../buildDiffView.js";

const KEEP_EXISTING_VAL = "__keep__";
const USE_CSV_VAL = "__csv__";

type DiffRowProps = {
  item: EffectiveMatchedItem | EffectiveCsvOnlyItem | EffectiveExistingOnlyItem;
  categoryNameById: ReadonlyMap<string, string>;
  categorySelectData: ComboboxItemGroup[];
  onSetRowOverride: (override: RowOverride) => void;
  onClearRowOverride: (csvRowIndex: number) => void;
  onOpenManualPair: (csvRow: NormalizedCsvRow) => void;
  onMoveCutoffHere: (dateUtc: string) => void;
};

function gutterBorderColor(gutter: GutterSymbol): string {
  switch (gutter) {
    case "+":
      return "var(--mantine-color-teal-6)";
    case "~":
      return "var(--mantine-color-brand-5)";
    case "!":
      return "var(--mantine-color-yellow-6)";
    case "?":
      return "var(--mantine-color-orange-6)";
    case "×":
      return "var(--mantine-color-gray-5)";
    case "=":
      return "var(--mantine-color-gray-5)";
    case "·":
    default:
      return "var(--mantine-color-default-border)";
  }
}

function gutterBadgeColor(gutter: GutterSymbol): string {
  switch (gutter) {
    case "+":
      return "teal";
    case "~":
      return "brand";
    case "!":
      return "yellow";
    case "?":
      return "orange";
    case "×":
    case "=":
    case "·":
    default:
      return "gray";
  }
}

export function DiffRow({
  item,
  categoryNameById,
  categorySelectData,
  onSetRowOverride,
  onClearRowOverride,
  onOpenManualPair,
  onMoveCutoffHere,
}: DiffRowProps) {
  const catLabel = (id?: string) =>
    id ? (categoryNameById.get(id) ?? "Unknown") : "Uncategorized";

  if (item.kind === "existing_only") {
    const tx = item.existingTx;
    return (
      <Paper
        withBorder
        radius="md"
        p="xs"
        style={{
          borderLeft: `4px solid ${gutterBorderColor("·")}`,
        }}
      >
        <Group justify="space-between" align="flex-start" wrap="wrap" gap="xs">
          <Group gap="xs" align="flex-start" wrap="nowrap" style={{ flex: 1, minWidth: 200 }}>
            <Badge
              variant="outline"
              color="gray"
              size="sm"
              style={{ flexShrink: 0, width: 26, padding: 0 }}
            >
              ·
            </Badge>
            <Stack gap={2} style={{ minWidth: 0 }}>
              <Group gap="xs" wrap="wrap">
                <Text size="xs" fw={600} style={{ whiteSpace: "nowrap" }}>
                  {item.effectiveDate}
                </Text>
                <Badge variant="outline" color="gray" size="xs">
                  Existing only
                </Badge>
                {tx.pending ? (
                  <Badge variant="outline" color="yellow" size="xs">
                    Pending
                  </Badge>
                ) : null}
                {item.releasedFromMatch ? (
                  <Badge variant="outline" color="orange" size="xs">
                    Unmatched from CSV
                  </Badge>
                ) : null}
              </Group>
              <Text size="sm" fw={500} lineClamp={1}>
                {tx.transactionName}
              </Text>
              <Text size="xs">
                {catLabel(tx.categoryId)}
                {tx.merchantName ? ` · ${tx.merchantName}` : ""}
                {tx.needsReview ? " · Needs review" : ""}
              </Text>
            </Stack>
          </Group>

          <Group gap="xs" align="center" wrap="nowrap">
            <Text
              size="sm"
              fw={600}
              c={tx.amountCents > 0 ? "teal" : undefined}
              style={{
                whiteSpace: "nowrap",
                fontVariantNumeric: "tabular-nums",
              }}
            >
              {formatSignedCurrency(tx.amount)}
            </Text>
            <Menu position="bottom-end" withinPortal>
              <Menu.Target>
                <ActionIcon
                  variant="default"
                  size="sm"
                  aria-label={`Row actions for ${tx.transactionName}`}
                >
                  <IconDotsVertical size={14} />
                </ActionIcon>
              </Menu.Target>
              <Menu.Dropdown>
                <Menu.Item
                  leftSection={<IconCalendarEvent size={14} />}
                  onClick={() => onMoveCutoffHere(item.effectiveDate)}
                >
                  Move cutoff here ({item.effectiveDate})
                </Menu.Item>
              </Menu.Dropdown>
            </Menu>
          </Group>
        </Group>
      </Paper>
    );
  }

  if (item.kind === "csv_only") {
    const row = item.csvRow;
    const isImport = item.action === "import";
    const statusLabel = isImport
      ? item.region === "history"
        ? "Import (History)"
        : "Import (Opt-in)"
      : item.skippedByCategory
        ? "Skipped (Category)"
        : item.overriddenByUser
          ? "Skipped"
          : "Unmatched CSV (Overlap)";

    return (
      <Paper
        withBorder
        radius="md"
        p="xs"
        style={{
          borderLeft: `4px solid ${gutterBorderColor(item.gutter)}`,
        }}
      >
        <Stack gap="xs">
          <Group justify="space-between" align="flex-start" wrap="wrap" gap="xs">
            <Group
              gap="xs"
              align="flex-start"
              wrap="nowrap"
              style={{ flex: 1, minWidth: 200 }}
            >
              <Badge
                variant="outline"
                color={gutterBadgeColor(item.gutter)}
                size="sm"
                style={{ flexShrink: 0, width: 26, padding: 0 }}
              >
                {item.gutter}
              </Badge>
              <Stack gap={2} style={{ minWidth: 0 }}>
                <Group gap="xs" wrap="wrap">
                  <Text size="xs" fw={600} style={{ whiteSpace: "nowrap" }}>
                    {row.dateUtc}
                  </Text>
                  <Badge
                    variant="outline"
                    color={gutterBadgeColor(item.gutter)}
                    size="xs"
                  >
                    {statusLabel}
                  </Badge>
                </Group>
                <Text size="sm" fw={600} lineClamp={1}>
                  {row.merchant || row.name}
                </Text>
                <Text size="xs">
                  {row.merchant && row.merchant !== row.name
                    ? `${row.name} · `
                    : ""}
                  {row.mappedCategoryId
                    ? catLabel(row.mappedCategoryId)
                    : row.csvCategoryName
                      ? `${row.csvCategoryName} (${item.skippedByCategory ? "skipped" : "uncategorized"})`
                      : "Uncategorized"}
                </Text>
              </Stack>
            </Group>

            <Group gap="xs" align="center" wrap="wrap">
              <Text
                size="sm"
                fw={600}
                c={row.normalizedAmountCents > 0 ? "teal" : undefined}
                style={{
                  whiteSpace: "nowrap",
                  fontVariantNumeric: "tabular-nums",
                }}
              >
                {formatSignedCurrency(row.normalizedAmount)}
              </Text>

              {!item.skippedByCategory ? (
                <>
                  {isImport ? (
                    <Button
                      size="compact-xs"
                      variant="default"
                      leftSection={<IconX size={12} />}
                      onClick={() =>
                        onSetRowOverride({
                          csvRowIndex: row.rowIndex,
                          decision: "skip",
                        })
                      }
                    >
                      Skip
                    </Button>
                  ) : (
                    <Button
                      size="compact-xs"
                      variant="default"
                      leftSection={<IconPlus size={12} />}
                      onClick={() =>
                        onSetRowOverride({
                          csvRowIndex: row.rowIndex,
                          decision: "import",
                        })
                      }
                    >
                      Import
                    </Button>
                  )}

                  {item.region === "overlap" ? (
                    <Button
                      size="compact-xs"
                      variant="default"
                      leftSection={<IconLink size={12} />}
                      onClick={() => onOpenManualPair(row)}
                    >
                      Link…
                    </Button>
                  ) : null}
                </>
              ) : null}

              <Menu position="bottom-end" withinPortal>
                <Menu.Target>
                  <ActionIcon
                    variant="default"
                    size="sm"
                    aria-label={`Row actions for ${row.name}`}
                  >
                    <IconDotsVertical size={14} />
                  </ActionIcon>
                </Menu.Target>
                <Menu.Dropdown>
                  <Menu.Item
                    leftSection={<IconLink size={14} />}
                    onClick={() => onOpenManualPair(row)}
                  >
                    Link to existing transaction…
                  </Menu.Item>
                  <Menu.Item
                    leftSection={<IconCalendarEvent size={14} />}
                    onClick={() => onMoveCutoffHere(row.dateUtc)}
                  >
                    Move cutoff here ({row.dateUtc})
                  </Menu.Item>
                  {item.overriddenByUser ? (
                    <Menu.Item
                      onClick={() => onClearRowOverride(row.rowIndex)}
                    >
                      Reset row override
                    </Menu.Item>
                  ) : null}
                </Menu.Dropdown>
              </Menu>
            </Group>
          </Group>

          {item.pendingHint ? (
            <Alert
              color="yellow"
              variant="outline"
              p="xs"
              icon={<IconInfoCircle size={15} />}
            >
              <Group justify="space-between" align="center" wrap="wrap" gap="xs">
                <Text size="xs">
                  Possible pending tip/pre-auth match:{" "}
                  <strong>{item.pendingHint.txName}</strong> (
                  {formatSignedCurrency(item.pendingHint.txAmount)} on{" "}
                  {item.pendingHint.txDate}, pending). Linking applies this
                  category now; when the bank settles, your category is
                  preserved.
                </Text>
                <Button
                  size="compact-xs"
                  variant="default"
                  leftSection={<IconLink size={12} />}
                  onClick={() =>
                    onSetRowOverride({
                      csvRowIndex: row.rowIndex,
                      decision: "manual_pair",
                      manualTargetTxId: item.pendingHint!.txId,
                    })
                  }
                >
                  Link to pending tx
                </Button>
              </Group>
            </Alert>
          ) : null}
        </Stack>
      </Paper>
    );
  }

  // Matched entry (High, Medium, Category Conflict, Manual Pair, Already Imported)
  const { csvRow, existingTx } = item;
  const pct = Math.round(item.score * 100);
  const deltaText =
    item.dateDeltaDays === 0
      ? "Δ0d"
      : item.dateDeltaDays > 0
        ? `Δ+${item.dateDeltaDays}d`
        : `Δ${item.dateDeltaDays}d`;

  const matchBadgeText = item.alreadyImported
    ? "Already imported"
    : item.manualPair
      ? "Manually linked"
      : item.hasCategoryConflict
        ? `Conflict (${pct}%)`
        : item.confidence === "medium"
          ? `Match (Med ${pct}%)`
          : item.gutter === "~"
            ? `Matched (${pct}%)`
            : `Unchanged (${pct}%)`;

  const conflictSelectData: ComboboxItemGroup[] = [
    {
      group: "Conflict choice",
      items: [
        {
          value: KEEP_EXISTING_VAL,
          label: `Keep existing (${catLabel(existingTx.categoryId)})`,
        },
        {
          value: USE_CSV_VAL,
          label: `Use CSV (${catLabel(csvRow.mappedCategoryId)})`,
        },
      ],
    },
    ...categorySelectData,
  ];

  const conflictSelectValue =
    item.categoryChoice === "keep"
      ? KEEP_EXISTING_VAL
      : item.categoryChoice === "csv"
        ? USE_CSV_VAL
        : (item.resolvedCategoryId ?? KEEP_EXISTING_VAL);

  return (
    <Paper
      withBorder
      radius="md"
      p="xs"
      style={{
        borderLeft: `4px solid ${gutterBorderColor(item.gutter)}`,
      }}
    >
      <Stack gap="xs">
        <Group justify="space-between" align="flex-start" wrap="wrap" gap="xs">
          <Group
            gap="xs"
            align="flex-start"
            wrap="nowrap"
            style={{ flex: 1, minWidth: 200 }}
          >
            <Badge
              variant="outline"
              color={gutterBadgeColor(item.gutter)}
              size="sm"
              style={{ flexShrink: 0, width: 26, padding: 0 }}
            >
              {item.gutter}
            </Badge>
            <Stack gap={2} style={{ minWidth: 0 }}>
              <Group gap="xs" wrap="wrap">
                <Text size="xs" fw={600} style={{ whiteSpace: "nowrap" }}>
                  {item.effectiveDate}
                </Text>
                <Badge
                  variant="outline"
                  color={gutterBadgeColor(item.gutter)}
                  size="xs"
                >
                  {matchBadgeText}
                </Badge>
                {!item.alreadyImported && !item.manualPair ? (
                  <Text size="xs" style={{ whiteSpace: "nowrap" }}>
                    {deltaText}
                  </Text>
                ) : null}
                {existingTx.pending ? (
                  <Badge variant="outline" color="yellow" size="xs">
                    Pending
                  </Badge>
                ) : null}
                {item.isZeroAmount ? (
                  <Badge variant="outline" color="yellow" size="xs">
                    $0.00 auth
                  </Badge>
                ) : null}
              </Group>

              <Text size="sm" fw={600} lineClamp={1}>
                {existingTx.transactionName}
              </Text>

              {/* Compact DB vs CSV comparison */}
              <Box
                style={{
                  display: "grid",
                  gridTemplateColumns: "repeat(auto-fit, minmax(210px, 1fr))",
                  gap: 4,
                }}
              >
                <Text size="xs">
                  <strong>DB:</strong> {catLabel(existingTx.categoryId)}
                  {existingTx.needsReview ? " · Needs review" : ""}
                  {existingTx.merchantName ? ` · ${existingTx.merchantName}` : ""}
                </Text>
                <Text size="xs">
                  <strong>CSV:</strong>{" "}
                  {csvRow.mappedCategoryId
                    ? catLabel(csvRow.mappedCategoryId)
                    : "Uncategorized"}
                  {csvRow.merchant ? ` · ${csvRow.merchant}` : ""}
                  {csvRow.name !== existingTx.transactionName
                    ? ` ("${csvRow.name}")`
                    : ""}
                </Text>
              </Box>

              {item.willUpdateCategory || item.willFillMerchant ? (
                <Group gap="xs" wrap="wrap" mt={2}>
                  {item.willUpdateCategory && item.resolvedCategoryId ? (
                    <Badge variant="outline" color="brand" size="xs">
                      Category → {catLabel(item.resolvedCategoryId)}
                    </Badge>
                  ) : null}
                  {item.willFillMerchant ? (
                    <Badge variant="outline" color="brand" size="xs">
                      Merchant → {csvRow.merchant}
                    </Badge>
                  ) : null}
                  {item.willClearNeedsReview ? (
                    <Badge variant="outline" color="teal" size="xs">
                      Marks reviewed
                    </Badge>
                  ) : null}
                </Group>
              ) : null}
            </Stack>
          </Group>

          <Group gap="xs" align="center" wrap="wrap">
            <Text
              size="sm"
              fw={600}
              c={existingTx.amountCents > 0 ? "teal" : undefined}
              style={{
                whiteSpace: "nowrap",
                fontVariantNumeric: "tabular-nums",
              }}
            >
              {formatSignedCurrency(existingTx.amount)}
            </Text>

            {item.confidence === "medium" && !item.acceptedByUser ? (
              <Group gap={6} wrap="nowrap">
                <Button
                  size="compact-xs"
                  variant="default"
                  leftSection={<IconCheck size={12} />}
                  onClick={() =>
                    onSetRowOverride({
                      csvRowIndex: csvRow.rowIndex,
                      decision: "accept",
                    })
                  }
                >
                  Accept
                </Button>
                <Button
                  size="compact-xs"
                  variant="default"
                  leftSection={<IconUnlink size={12} />}
                  onClick={() =>
                    onSetRowOverride({
                      csvRowIndex: csvRow.rowIndex,
                      decision: "unmatch",
                    })
                  }
                >
                  Unmatch
                </Button>
              </Group>
            ) : null}

            {item.hasCategoryConflict ? (
              <Select
                aria-label={`Category resolution for ${existingTx.transactionName}`}
                size="xs"
                w={220}
                searchable
                data={conflictSelectData}
                value={conflictSelectValue}
                onChange={(val) => {
                  if (!val || val === KEEP_EXISTING_VAL) {
                    onSetRowOverride({
                      csvRowIndex: csvRow.rowIndex,
                      decision: "keep_category",
                    });
                  } else if (val === USE_CSV_VAL) {
                    onSetRowOverride({
                      csvRowIndex: csvRow.rowIndex,
                      decision: "overwrite_category",
                    });
                  } else {
                    onSetRowOverride({
                      csvRowIndex: csvRow.rowIndex,
                      decision: "set_category",
                      overrideCategoryId: val,
                    });
                  }
                }}
                comboboxProps={{ withinPortal: true }}
              />
            ) : null}

            {item.manualPair ? (
              <Button
                size="compact-xs"
                variant="default"
                leftSection={<IconUnlink size={12} />}
                onClick={() => onClearRowOverride(csvRow.rowIndex)}
              >
                Unlink
              </Button>
            ) : null}

            <Menu position="bottom-end" withinPortal>
              <Menu.Target>
                <ActionIcon
                  variant="default"
                  size="sm"
                  aria-label={`Row actions for ${existingTx.transactionName}`}
                >
                  <IconDotsVertical size={14} />
                </ActionIcon>
              </Menu.Target>
              <Menu.Dropdown>
                {!item.manualPair ? (
                  <Menu.Item
                    leftSection={<IconUnlink size={14} />}
                    onClick={() =>
                      onSetRowOverride({
                        csvRowIndex: csvRow.rowIndex,
                        decision: "unmatch",
                      })
                    }
                  >
                    Unmatch pair
                  </Menu.Item>
                ) : null}
                <Menu.Item
                  leftSection={<IconCalendarEvent size={14} />}
                  onClick={() => onMoveCutoffHere(item.effectiveDate)}
                >
                  Move cutoff here ({item.effectiveDate})
                </Menu.Item>
              </Menu.Dropdown>
            </Menu>
          </Group>
        </Group>
      </Stack>
    </Paper>
  );
}
