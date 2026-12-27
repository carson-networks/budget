import {
  Badge,
  Button,
  Group,
  Modal,
  Paper,
  ScrollArea,
  Stack,
  Text,
  TextInput,
  Title,
} from "@mantine/core";
import { IconLink, IconSearch } from "@tabler/icons-react";
import { useMemo, useState } from "react";
import { formatSignedCurrency } from "../../../models";
import type {
  ExistingTransactionSummary,
  NormalizedCsvRow,
} from "../../../models/csvImport.js";
import { findManualPairCandidates } from "../buildDiffView.js";

type ManualPairModalProps = {
  open: boolean;
  csvRow: NormalizedCsvRow | null;
  unmatchedDbPool: readonly ExistingTransactionSummary[];
  categoryNameById: ReadonlyMap<string, string>;
  onClose: () => void;
  onSelectTarget: (csvRowIndex: number, targetTxId: string) => void;
};

export function ManualPairModal({
  open,
  csvRow,
  unmatchedDbPool,
  categoryNameById,
  onClose,
  onSelectTarget,
}: ManualPairModalProps) {
  const [query, setQuery] = useState("");

  const candidates = useMemo(() => {
    if (!csvRow) return [];
    const base = findManualPairCandidates(csvRow, unmatchedDbPool, 14);
    const trimmed = query.trim().toLowerCase();
    if (!trimmed) return base;
    return base.filter(
      (c) =>
        c.tx.transactionName.toLowerCase().includes(trimmed) ||
        (c.tx.merchantName ?? "").toLowerCase().includes(trimmed) ||
        c.tx.dateUtc.includes(trimmed) ||
        c.tx.amount.includes(trimmed),
    );
  }, [csvRow, unmatchedDbPool, query]);

  return (
    <Modal
      opened={open && csvRow !== null}
      onClose={() => {
        setQuery("");
        onClose();
      }}
      title={
        <Title order={4} component="span" fw={600}>
          Link to existing transaction
        </Title>
      }
      centered
      size="lg"
    >
      {csvRow ? (
        <Stack gap="md">
          <Paper withBorder radius="md" p="sm">
            <Text size="xs" fw={600} mb={4}>
              CSV row to link
            </Text>
            <Group justify="space-between" align="center" wrap="wrap" gap="xs">
              <div>
                <Text size="sm" fw={600}>
                  {csvRow.merchant || csvRow.name}
                </Text>
                <Text size="xs">
                  {csvRow.dateUtc} · {csvRow.name}
                </Text>
              </div>
              <Text
                size="sm"
                fw={700}
                style={{
                  whiteSpace: "nowrap",
                  fontVariantNumeric: "tabular-nums",
                }}
              >
                {formatSignedCurrency(csvRow.normalizedAmount)}
              </Text>
            </Group>
          </Paper>

          <TextInput
            placeholder="Filter unmatched transactions within ±14 days..."
            leftSection={<IconSearch size={15} />}
            value={query}
            onChange={(e) => setQuery(e.currentTarget.value)}
          />

          {candidates.length === 0 ? (
            <Paper withBorder radius="md" p="md">
              <Text size="sm" ta="center">
                No unmatched existing transactions found within ±14 days on this
                account.
              </Text>
            </Paper>
          ) : (
            <ScrollArea.Autosize mah={340}>
              <Stack gap="xs">
                {candidates.map((cand) => {
                  const catName = cand.tx.categoryId
                    ? (categoryNameById.get(cand.tx.categoryId) ?? "Unknown")
                    : "Uncategorized";
                  const deltaLabel =
                    cand.dateDeltaDays === 0
                      ? "Same day"
                      : cand.dateDeltaDays > 0
                        ? `+${cand.dateDeltaDays}d`
                        : `${cand.dateDeltaDays}d`;

                  return (
                    <Paper key={cand.tx.id} withBorder radius="md" p="sm">
                      <Group
                        justify="space-between"
                        align="center"
                        wrap="wrap"
                        gap="xs"
                      >
                        <Stack gap={2} style={{ flex: 1, minWidth: 200 }}>
                          <Group gap="xs" wrap="wrap">
                            <Text size="sm" fw={600}>
                              {cand.tx.transactionName}
                            </Text>
                            {cand.exactAmountMatch ? (
                              <Badge color="teal" variant="outline" size="xs">
                                Exact amount
                              </Badge>
                            ) : null}
                            {cand.tx.pending ? (
                              <Badge color="yellow" variant="outline" size="xs">
                                Pending
                              </Badge>
                            ) : null}
                          </Group>
                          <Text size="xs">
                            {cand.tx.dateUtc} ({deltaLabel}) · {catName}
                            {cand.tx.merchantName
                              ? ` · ${cand.tx.merchantName}`
                              : ""}
                          </Text>
                        </Stack>

                        <Group gap="sm" align="center" wrap="nowrap">
                          <Text
                            size="sm"
                            fw={600}
                            style={{
                              whiteSpace: "nowrap",
                              fontVariantNumeric: "tabular-nums",
                            }}
                          >
                            {formatSignedCurrency(cand.tx.amount)}
                          </Text>
                          <Button
                            size="xs"
                            variant="default"
                            leftSection={<IconLink size={13} />}
                            onClick={() => {
                              onSelectTarget(csvRow.rowIndex, cand.tx.id);
                              setQuery("");
                              onClose();
                            }}
                          >
                            Link
                          </Button>
                        </Group>
                      </Group>
                    </Paper>
                  );
                })}
              </Stack>
            </ScrollArea.Autosize>
          )}
        </Stack>
      ) : null}
    </Modal>
  );
}
