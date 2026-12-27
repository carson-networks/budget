import {
  Badge,
  Box,
  Button,
  Group,
  Paper,
  SegmentedControl,
  Select,
  Stack,
  Tabs,
  Text,
} from "@mantine/core";
import { useMemo, useState } from "react";
import type { Category } from "../../../models";
import type {
  ImportPreview,
  NormalizedCsvRow,
  RowOverride,
  SignPolarity,
  SplitOverride,
} from "../../../models/csvImport.js";
import { buildTransactionCategorySelectData } from "../../TransactionsView/transactionCategorySelectData.js";
import type { DerivedAccountDiff } from "../buildDiffView.js";
import type { DiffFilter } from "../importDraft.js";
import { AccountDiffHeader } from "./AccountDiffHeader.js";
import { DiffTimelineList } from "./DiffTimelineList.js";
import { ManualPairModal } from "./ManualPairModal.js";

type ReviewDiffStepProps = {
  preview: ImportPreview;
  derivedAccounts: readonly DerivedAccountDiff[];
  activeAccountId: string | null;
  diffFilter: DiffFilter;
  overwriteExistingCategories: boolean;
  categories: readonly Category[];
  onSelectAccount: (accountId: string) => void;
  onSetFilter: (filter: DiffFilter) => void;
  onSetOverwriteCategories: (overwrite: boolean) => void;
  onFlipPolarity: (accountId: string, nextPolarity: SignPolarity) => void;
  onSetCutoff: (accountId: string, cutoffDate: string | null) => void;
  onResetCutoff: (accountId: string) => void;
  onSetRowOverride: (override: RowOverride) => void;
  onClearRowOverride: (csvRowIndex: number) => void;
  onSetSplitOverride: (override: SplitOverride) => void;
  onBack: () => void;
  onNext: () => void;
};

export function ReviewDiffStep({
  preview,
  derivedAccounts,
  activeAccountId,
  diffFilter,
  overwriteExistingCategories,
  categories,
  onSelectAccount,
  onSetFilter,
  onSetOverwriteCategories,
  onFlipPolarity,
  onSetCutoff,
  onResetCutoff,
  onSetRowOverride,
  onClearRowOverride,
  onSetSplitOverride,
  onBack,
  onNext,
}: ReviewDiffStepProps) {
  const [manualPairRow, setManualPairRow] = useState<NormalizedCsvRow | null>(
    null,
  );

  const categoryNameById = useMemo(
    () => new Map(categories.map((c) => [c.id, c.name])),
    [categories],
  );
  const categorySelectData = useMemo(
    () => buildTransactionCategorySelectData(categories),
    [categories],
  );

  const selectedAccountId =
    activeAccountId ?? derivedAccounts[0]?.accountId ?? null;
  const activePreview = preview.accounts.find(
    (a) => a.accountId === selectedAccountId,
  );
  const activeDerived = derivedAccounts.find(
    (a) => a.accountId === selectedAccountId,
  );

  const filterChips: {
    value: DiffFilter;
    label: string;
    count: number;
  }[] = activeDerived
    ? [
        { value: "all", label: "All", count: activeDerived.counts.all },
        {
          value: "needs_attention",
          label: "Needs attention",
          count: activeDerived.counts.needsAttention,
        },
        {
          value: "matched",
          label: "Matched",
          count: activeDerived.counts.matched + activeDerived.counts.splitGroups,
        },
        {
          value: "history_import",
          label: "+ Import",
          count: activeDerived.counts.toInsert,
        },
        {
          value: "skipped",
          label: "Skipped",
          count: activeDerived.counts.skipped,
        },
        {
          value: "existing_only",
          label: "Existing only",
          count: activeDerived.counts.existingOnly,
        },
      ]
    : [];

  return (
    <Stack gap="md">
      {/* Top control bar */}
      <Paper withBorder radius="md" p="md">
        <Stack gap="sm">
          <Group justify="space-between" align="center" wrap="wrap" gap="sm">
            {derivedAccounts.length <= 5 ? (
              <Tabs
                value={selectedAccountId}
                onChange={(val) => {
                  if (val) onSelectAccount(val);
                }}
              >
                <Tabs.List>
                  {derivedAccounts.map((acc) => (
                    <Tabs.Tab key={acc.accountId} value={acc.accountId}>
                      <Group gap={6} wrap="nowrap">
                        <span>{acc.accountName}</span>
                        {acc.counts.needsAttention > 0 ? (
                          <Badge color="yellow" variant="outline" size="xs">
                            {acc.counts.needsAttention}
                          </Badge>
                        ) : null}
                      </Group>
                    </Tabs.Tab>
                  ))}
                </Tabs.List>
              </Tabs>
            ) : (
              <Select
                aria-label="Select account to review"
                w={280}
                value={selectedAccountId}
                onChange={(val) => {
                  if (val) onSelectAccount(val);
                }}
                data={derivedAccounts.map((acc) => ({
                  value: acc.accountId,
                  label:
                    acc.counts.needsAttention > 0
                      ? `${acc.accountName} (${acc.counts.needsAttention} attention)`
                      : acc.accountName,
                }))}
                comboboxProps={{ withinPortal: true }}
              />
            )}

            <Box>
              <Text size="xs" fw={500} mb={4}>
                Already-categorized transactions
              </Text>
              <SegmentedControl
                size="xs"
                value={overwriteExistingCategories ? "overwrite" : "keep"}
                onChange={(v) => onSetOverwriteCategories(v === "overwrite")}
                data={[
                  { value: "keep", label: "Keep existing" },
                  { value: "overwrite", label: "Overwrite from CSV" },
                ]}
              />
            </Box>
          </Group>

          {/* Filter chips */}
          <Group gap="xs" wrap="wrap">
            {filterChips.map((chip) => (
              <Button
                key={chip.value}
                size="xs"
                variant={diffFilter === chip.value ? "filled" : "default"}
                onClick={() => onSetFilter(chip.value)}
              >
                {chip.label} ({chip.count})
              </Button>
            ))}
          </Group>
        </Stack>
      </Paper>

      {activePreview && activeDerived ? (
        <>
          <AccountDiffHeader
            accountPreview={activePreview}
            derived={activeDerived}
            onFlipPolarity={onFlipPolarity}
            onSetCutoff={onSetCutoff}
            onResetCutoff={onResetCutoff}
          />

          <DiffTimelineList
            key={activeDerived.accountId}
            derived={activeDerived}
            filter={diffFilter}
            categoryNameById={categoryNameById}
            categorySelectData={categorySelectData}
            onSetRowOverride={onSetRowOverride}
            onClearRowOverride={onClearRowOverride}
            onSetSplitOverride={onSetSplitOverride}
            onOpenManualPair={setManualPairRow}
            onMoveCutoffHere={(dateUtc) =>
              onSetCutoff(activeDerived.accountId, dateUtc)
            }
            onResetCutoff={() => onResetCutoff(activeDerived.accountId)}
          />

          <ManualPairModal
            open={manualPairRow !== null}
            csvRow={manualPairRow}
            unmatchedDbPool={activeDerived.unmatchedDbPool}
            categoryNameById={categoryNameById}
            onClose={() => setManualPairRow(null)}
            onSelectTarget={(csvRowIndex, targetTxId) =>
              onSetRowOverride({
                csvRowIndex,
                decision: "manual_pair",
                manualTargetTxId: targetTxId,
              })
            }
          />
        </>
      ) : null}

      <Group justify="space-between">
        <Button variant="default" onClick={onBack}>
          Back
        </Button>
        <Button onClick={onNext}>Continue to summary & commit</Button>
      </Group>
    </Stack>
  );
}
