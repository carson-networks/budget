import {
  Button,
  Group,
  Paper,
  Stack,
  Text,
  type ComboboxItemGroup,
} from "@mantine/core";
import { IconChevronDown, IconChevronUp } from "@tabler/icons-react";
import { useState } from "react";
import type {
  NormalizedCsvRow,
  RowOverride,
  SplitOverride,
} from "../../../models/csvImport.js";
import {
  matchesDiffFilter,
  type DerivedAccountDiff,
  type EffectiveTimelineItem,
} from "../buildDiffView.js";
import type { DiffFilter } from "../importDraft.js";
import { CutoffDivider } from "./CutoffDivider.js";
import { DiffRow } from "./DiffRow.js";
import { SplitGroupCard } from "./SplitGroupCard.js";

const COLLAPSE_THRESHOLD = 25;
const COLLAPSED_PREVIEW_COUNT = 10;
const EXPAND_PAGE_SIZE = 50;

type DiffTimelineListProps = {
  derived: DerivedAccountDiff;
  filter: DiffFilter;
  categoryNameById: ReadonlyMap<string, string>;
  categorySelectData: ComboboxItemGroup[];
  onSetRowOverride: (override: RowOverride) => void;
  onClearRowOverride: (csvRowIndex: number) => void;
  onSetSplitOverride: (override: SplitOverride) => void;
  onOpenManualPair: (csvRow: NormalizedCsvRow) => void;
  onMoveCutoffHere: (dateUtc: string) => void;
  onResetCutoff: () => void;
};

export function DiffTimelineList({
  derived,
  filter,
  categoryNameById,
  categorySelectData,
  onSetRowOverride,
  onClearRowOverride,
  onSetSplitOverride,
  onOpenManualPair,
  onMoveCutoffHere,
  onResetCutoff,
}: DiffTimelineListProps) {
  const [historyVisibleCount, setHistoryVisibleCount] = useState(
    COLLAPSED_PREVIEW_COUNT,
  );

  const aboveFiltered = derived.aboveCutoffItems.filter((item) =>
    matchesDiffFilter(item, filter),
  );
  const belowFiltered = derived.belowCutoffItems.filter((item) =>
    matchesDiffFilter(item, filter),
  );

  const shouldCollapseBelow =
    belowFiltered.length > COLLAPSE_THRESHOLD &&
    historyVisibleCount < belowFiltered.length;
  const visibleBelow = shouldCollapseBelow
    ? belowFiltered.slice(0, historyVisibleCount)
    : belowFiltered;
  const hiddenBelowCount = belowFiltered.length - visibleBelow.length;

  const hiddenRange =
    hiddenBelowCount > 0
      ? `${belowFiltered[belowFiltered.length - 1]?.effectiveDate ?? ""} – ${belowFiltered[visibleBelow.length]?.effectiveDate ?? ""}`
      : "";

  const renderItem = (item: EffectiveTimelineItem) => {
    if (item.kind === "split_group") {
      return (
        <SplitGroupCard
          key={item.id}
          item={item}
          categoryNameById={categoryNameById}
          categorySelectData={categorySelectData}
          onChangeOverride={onSetSplitOverride}
        />
      );
    }
    return (
      <DiffRow
        key={item.id}
        item={item}
        categoryNameById={categoryNameById}
        categorySelectData={categorySelectData}
        onSetRowOverride={onSetRowOverride}
        onClearRowOverride={onClearRowOverride}
        onOpenManualPair={onOpenManualPair}
        onMoveCutoffHere={onMoveCutoffHere}
      />
    );
  };

  const totalShown = aboveFiltered.length + belowFiltered.length;

  if (totalShown === 0) {
    return (
      <Paper withBorder radius="md" p="lg">
        <Text size="sm" ta="center">
          No timeline rows match the current filter for {derived.accountName}.
        </Text>
      </Paper>
    );
  }

  return (
    <Stack gap="xs">
      {aboveFiltered.map(renderItem)}

      {derived.activeCutoffDate ? (
        <CutoffDivider
          cutoffDate={derived.activeCutoffDate}
          historyImportCount={derived.counts.historyImport}
          isCustom={derived.isCutoffCustom}
          onReset={onResetCutoff}
        />
      ) : null}

      {visibleBelow.map(renderItem)}

      {belowFiltered.length > COLLAPSE_THRESHOLD ? (
        <Paper withBorder radius="md" p="sm">
          <Group justify="space-between" align="center" wrap="wrap" gap="xs">
            <Text size="xs">
              {hiddenBelowCount > 0
                ? `${hiddenBelowCount.toLocaleString()} more historical rows (${hiddenRange})`
                : `Showing all ${belowFiltered.length.toLocaleString()} historical rows`}
            </Text>
            <Group gap="xs">
              {hiddenBelowCount > 0 ? (
                <>
                  <Button
                    size="xs"
                    variant="default"
                    leftSection={<IconChevronDown size={14} />}
                    onClick={() =>
                      setHistoryVisibleCount((c) => c + EXPAND_PAGE_SIZE)
                    }
                  >
                    Show {Math.min(EXPAND_PAGE_SIZE, hiddenBelowCount)} more
                  </Button>
                  <Button
                    size="xs"
                    variant="default"
                    onClick={() => setHistoryVisibleCount(belowFiltered.length)}
                  >
                    Show all {belowFiltered.length.toLocaleString()}
                  </Button>
                </>
              ) : (
                <Button
                  size="xs"
                  variant="default"
                  leftSection={<IconChevronUp size={14} />}
                  onClick={() =>
                    setHistoryVisibleCount(COLLAPSED_PREVIEW_COUNT)
                  }
                >
                  Collapse history
                </Button>
              )}
            </Group>
          </Group>
        </Paper>
      ) : null}
    </Stack>
  );
}
