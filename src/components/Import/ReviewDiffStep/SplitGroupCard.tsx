import {
  Alert,
  Badge,
  Box,
  Group,
  Paper,
  Radio,
  Select,
  Stack,
  Text,
  type ComboboxItemGroup,
} from "@mantine/core";
import { IconAlertTriangle, IconBolt } from "@tabler/icons-react";
import { formatSignedCurrency } from "../../../models";
import type { SplitOverride, SplitResolution } from "../../../models/csvImport.js";
import type { EffectiveSplitItem } from "../buildDiffView.js";

type SplitGroupCardProps = {
  item: EffectiveSplitItem;
  categoryNameById: ReadonlyMap<string, string>;
  categorySelectData: ComboboxItemGroup[];
  onChangeOverride: (override: SplitOverride) => void;
};

export function SplitGroupCard({
  item,
  categoryNameById,
  categorySelectData,
  onChangeOverride,
}: SplitGroupCardProps) {
  const existingCatLabel = item.existingTx.categoryId
    ? (categoryNameById.get(item.existingTx.categoryId) ?? "Unknown")
    : "Uncategorized";

  const handleResolutionChange = (val: string) => {
    const resolution = val as SplitResolution;
    onChangeOverride({
      groupId: item.groupId,
      resolution,
      chosenCategoryId: item.chosenCategoryId,
    });
  };

  return (
    <Paper
      withBorder
      radius="md"
      p="sm"
      style={{
        borderLeft: "4px solid var(--mantine-color-orange-6)",
      }}
    >
      <Stack gap="sm">
        <Group justify="space-between" align="flex-start" wrap="wrap" gap="xs">
          <Group gap="xs" wrap="wrap">
            <Badge
              color="orange"
              variant="outline"
              leftSection={<IconBolt size={12} />}
            >
              Split group ({item.csvRows.length} → 1)
            </Badge>
            <Text size="xs" fw={600} style={{ whiteSpace: "nowrap" }}>
              {item.effectiveDate}
            </Text>
            <Text size="sm" fw={600}>
              {item.existingTx.transactionName}
            </Text>
          </Group>

          <Text
            size="sm"
            fw={700}
            style={{
              whiteSpace: "nowrap",
              fontVariantNumeric: "tabular-nums",
            }}
          >
            {formatSignedCurrency(item.existingTx.amount)}
          </Text>
        </Group>

        {/* Side-by-side DB vs CSV split lines */}
        <Box
          style={{
            display: "grid",
            gridTemplateColumns: "repeat(auto-fit, minmax(220px, 1fr))",
            gap: "var(--mantine-spacing-xs)",
          }}
        >
          <Paper withBorder radius="sm" p="xs">
            <Text size="xs" fw={600} mb={4}>
              Existing transaction ({item.isSyncedAccount ? "Synced" : "Manual"})
            </Text>
            <Group justify="space-between" gap="xs" wrap="nowrap">
              <Text size="xs" lineClamp={1}>
                {item.existingTx.merchantName || item.existingTx.transactionName} ·{" "}
                {existingCatLabel}
              </Text>
              <Text
                size="xs"
                fw={600}
                style={{
                  whiteSpace: "nowrap",
                  fontVariantNumeric: "tabular-nums",
                }}
              >
                {formatSignedCurrency(item.existingTx.amount)}
              </Text>
            </Group>
          </Paper>

          <Paper withBorder radius="sm" p="xs">
            <Text size="xs" fw={600} mb={4}>
              CSV split rows (sum matches exact total)
            </Text>
            <Stack gap={2}>
              {item.csvRows.map((row) => {
                const catName = row.mappedCategoryId
                  ? (categoryNameById.get(row.mappedCategoryId) ??
                    row.csvCategoryName)
                  : row.csvCategoryName || "Uncategorized";
                return (
                  <Group
                    key={row.rowIndex}
                    justify="space-between"
                    gap="xs"
                    wrap="nowrap"
                  >
                    <Text size="xs" lineClamp={1}>
                      {row.merchant || row.name} · {catName}
                    </Text>
                    <Text
                      size="xs"
                      fw={600}
                      style={{
                        whiteSpace: "nowrap",
                        fontVariantNumeric: "tabular-nums",
                      }}
                    >
                      {formatSignedCurrency(row.normalizedAmount)}
                    </Text>
                  </Group>
                );
              })}
            </Stack>
          </Paper>
        </Box>

        {/* Resolution choices */}
        <Radio.Group
          aria-label={`Split resolution for ${item.existingTx.transactionName}`}
          value={item.resolution}
          onChange={handleResolutionChange}
        >
          <Stack gap="xs">
            <Group align="center" wrap="wrap" gap="sm">
              <Radio
                value="keep_existing"
                label="Keep existing transaction and apply category"
              />
              {item.resolution === "keep_existing" ? (
                <Select
                  aria-label="Category for split transaction"
                  size="xs"
                  w={220}
                  searchable
                  clearable
                  placeholder="Pick category..."
                  data={categorySelectData}
                  value={item.chosenCategoryId ?? null}
                  onChange={(val) =>
                    onChangeOverride({
                      groupId: item.groupId,
                      resolution: "keep_existing",
                      chosenCategoryId: val ?? undefined,
                    })
                  }
                  comboboxProps={{ withinPortal: true }}
                />
              ) : null}
            </Group>

            <Radio
              value="skip_all"
              label="Skip all CSV split rows (leave existing transaction unchanged)"
            />

            <Radio
              value="import_splits"
              label={`Import all ${item.csvRows.length} CSV split rows anyway`}
            />
          </Stack>
        </Radio.Group>

        {item.resolution === "import_splits" && item.isSyncedAccount ? (
          <Alert
            color="red"
            variant="outline"
            icon={<IconAlertTriangle size={16} />}
            title="Synced transaction cannot be auto-deleted"
          >
            <Text size="xs">
              Because this account is synced, importing the {item.csvRows.length}{" "}
              split rows keeps the original{" "}
              {formatSignedCurrency(item.existingTx.amount)} synced transaction
              in place—your spending totals will double-count unless you handle
              the original row manually.
            </Text>
          </Alert>
        ) : null}
      </Stack>
    </Paper>
  );
}
