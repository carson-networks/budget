import {
  Alert,
  Badge,
  Button,
  Group,
  Modal,
  Paper,
  ScrollArea,
  SimpleGrid,
  Stack,
  Table,
  Text,
  Title,
} from "@mantine/core";
import {
  IconAlertTriangle,
  IconArrowBackUp,
  IconBolt,
  IconCheck,
  IconListDetails,
  IconRefresh,
} from "@tabler/icons-react";
import { useState } from "react";
import { Link } from "react-router-dom";
import { formatSignedCurrency } from "../../../models";
import type { ImportBatch } from "../../../models/csvImport.js";
import type { DerivedAccountDiff } from "../buildDiffView.js";
import { centsToDecimalString } from "../csvParser.js";
import type { PlannedAccountCommit } from "../mock/useImportSandboxStore.js";

type CommitSummaryStepProps = {
  filename: string;
  derivedAccounts: readonly DerivedAccountDiff[];
  plans: readonly PlannedAccountCommit[];
  commitConflictError: string | null;
  committedBatch: ImportBatch | null;
  onCommit: () => void;
  onRefreshPreview: () => void;
  onSimulateConcurrentSync: () => void;
  onRollbackBatch: (batchId: string) => void;
  onStartAnother: () => void;
  onOpenLedger: () => void;
  onBack: () => void;
};

export function CommitSummaryStep({
  filename,
  derivedAccounts,
  plans,
  commitConflictError,
  committedBatch,
  onCommit,
  onRefreshPreview,
  onSimulateConcurrentSync,
  onRollbackBatch,
  onStartAnother,
  onOpenLedger,
  onBack,
}: CommitSummaryStepProps) {
  const [confirmUndoOpen, setConfirmUndoOpen] = useState(false);

  const totalNeedsAttention = derivedAccounts.reduce(
    (sum, a) => sum + a.counts.needsAttention,
    0,
  );
  const totalInsert = plans.reduce((sum, p) => sum + p.inserts.length, 0);
  const totalUpdate = plans.reduce((sum, p) => sum + p.updates.length, 0);
  const totalUnchanged = plans.reduce((sum, p) => sum + p.unchangedCount, 0);
  const totalSkipped = plans.reduce((sum, p) => sum + p.skippedCount, 0);

  if (committedBatch) {
    const isRolledBack = committedBatch.status === "rolled_back";
    return (
      <Stack gap="md">
        <Paper withBorder radius="md" p="lg">
          <Stack gap="md">
            <Group justify="space-between" align="flex-start" wrap="wrap" gap="sm">
              <Group gap="sm">
                <Badge
                  color={isRolledBack ? "gray" : "teal"}
                  variant="filled"
                  size="lg"
                  leftSection={
                    isRolledBack ? (
                      <IconArrowBackUp size={14} />
                    ) : (
                      <IconCheck size={14} />
                    )
                  }
                >
                  {isRolledBack ? "Import rolled back" : "Import complete"}
                </Badge>
                <div>
                  <Title order={4}>{committedBatch.filename}</Title>
                  <Text size="xs">
                    {isRolledBack
                      ? "All inserted rows were removed and matched transactions were restored to their pre-import state."
                      : "Committed atomically with rollback snapshots saved."}
                  </Text>
                </div>
              </Group>
            </Group>

            <SimpleGrid cols={{ base: 2, sm: 4 }} spacing="sm">
              <Paper withBorder radius="md" p="sm">
                <Text size="xs">Inserted</Text>
                <Text size="xl" fw={700}>
                  {committedBatch.insertedCount.toLocaleString()}
                </Text>
              </Paper>
              <Paper withBorder radius="md" p="sm">
                <Text size="xs">Updated (Matched)</Text>
                <Text size="xl" fw={700}>
                  {committedBatch.updatedCount.toLocaleString()}
                </Text>
              </Paper>
              <Paper withBorder radius="md" p="sm">
                <Text size="xs">Unchanged</Text>
                <Text size="xl" fw={700}>
                  {committedBatch.unchangedCount.toLocaleString()}
                </Text>
              </Paper>
              <Paper withBorder radius="md" p="sm">
                <Text size="xs">Skipped</Text>
                <Text size="xl" fw={700}>
                  {committedBatch.skippedCount.toLocaleString()}
                </Text>
              </Paper>
            </SimpleGrid>

            <Group gap="xs" wrap="wrap">
              <Button onClick={onStartAnother}>Start another import</Button>
              <Button
                variant="default"
                leftSection={<IconListDetails size={15} />}
                onClick={onOpenLedger}
              >
                Inspect mock ledger
              </Button>
              <Button component={Link} to="/transactions" variant="default">
                View transactions
              </Button>
              <Button component={Link} to="/budget" variant="default">
                View budget
              </Button>
              {!isRolledBack ? (
                <Button
                  variant="default"
                  color="red"
                  leftSection={<IconArrowBackUp size={15} />}
                  onClick={() => setConfirmUndoOpen(true)}
                >
                  Undo this import
                </Button>
              ) : null}
            </Group>
          </Stack>
        </Paper>

        <Modal
          opened={confirmUndoOpen}
          onClose={() => setConfirmUndoOpen(false)}
          title={
            <Title order={4} component="span" fw={600}>
              Undo import batch?
            </Title>
          }
          centered
        >
          <Stack gap="md">
            <Text size="sm">
              This will delete {committedBatch.insertedCount} inserted{" "}
              {committedBatch.insertedCount === 1
                ? "transaction"
                : "transactions"}
              , restore {committedBatch.updatedCount} matched{" "}
              {committedBatch.updatedCount === 1
                ? "transaction"
                : "transactions"}{" "}
              to their previous category and review state, and reverse any
              manual account balance adjustments.
            </Text>
            <Group justify="flex-end" gap="xs">
              <Button
                variant="default"
                onClick={() => setConfirmUndoOpen(false)}
              >
                Cancel
              </Button>
              <Button
                color="red"
                onClick={() => {
                  onRollbackBatch(committedBatch.id);
                  setConfirmUndoOpen(false);
                }}
              >
                Confirm undo
              </Button>
            </Group>
          </Stack>
        </Modal>
      </Stack>
    );
  }

  return (
    <Stack gap="md">
      {commitConflictError ? (
        <Alert
          color="red"
          variant="outline"
          icon={<IconAlertTriangle size={16} />}
          title="Account state changed during review"
        >
          <Stack gap="xs">
            <Text size="sm">{commitConflictError}</Text>
            <Group>
              <Button
                size="xs"
                variant="default"
                leftSection={<IconRefresh size={14} />}
                onClick={onRefreshPreview}
              >
                Refresh preview (keep my overrides)
              </Button>
            </Group>
          </Stack>
        </Alert>
      ) : null}

      {totalNeedsAttention > 0 ? (
        <Alert
          color="yellow"
          variant="outline"
          icon={<IconAlertTriangle size={16} />}
          title={`${totalNeedsAttention} ${totalNeedsAttention === 1 ? "item still needs" : "items still need"} attention`}
        >
          <Text size="sm">
            You can still import now—unresolved medium-confidence matches,
            category conflicts, and split groups will use their displayed
            default actions (preserving existing categories and synced
            transactions).
          </Text>
        </Alert>
      ) : null}

      <Paper withBorder radius="md" p="md">
        <Stack gap="md">
          <div>
            <Title order={5}>Review commit summary</Title>
            <Text size="sm">
              Ready to commit <strong>{filename}</strong> atomically. You can
              roll back the entire batch from Import history at any time.
            </Text>
          </div>

          <ScrollArea>
            <Table
              horizontalSpacing="sm"
              verticalSpacing="xs"
              style={{ minWidth: 620 }}
            >
              <Table.Thead>
                <Table.Tr>
                  <Table.Th>Account</Table.Th>
                  <Table.Th ta="right">To Insert</Table.Th>
                  <Table.Th ta="right">To Update</Table.Th>
                  <Table.Th ta="right">Unchanged</Table.Th>
                  <Table.Th ta="right">Skipped</Table.Th>
                  <Table.Th ta="right">Balance Impact</Table.Th>
                </Table.Tr>
              </Table.Thead>
              <Table.Tbody>
                {plans.map((plan) => {
                  const deltaCents = plan.inserts.reduce(
                    (s, r) => s + r.amountCents,
                    0,
                  );
                  const balanceImpact = plan.isSyncedAccount
                    ? "Unchanged (Synced)"
                    : plan.adjustManualBalance
                      ? formatSignedCurrency(centsToDecimalString(deltaCents))
                      : "Unchanged (Manual)";

                  return (
                    <Table.Tr key={plan.accountId}>
                      <Table.Td>
                        <Text size="sm" fw={600}>
                          {plan.accountName}
                        </Text>
                      </Table.Td>
                      <Table.Td ta="right">
                        <Text
                          size="sm"
                          fw={600}
                          c={plan.inserts.length > 0 ? "teal" : undefined}
                          style={{ fontVariantNumeric: "tabular-nums" }}
                        >
                          +{plan.inserts.length}
                        </Text>
                      </Table.Td>
                      <Table.Td ta="right">
                        <Text
                          size="sm"
                          fw={600}
                          c={plan.updates.length > 0 ? "brand" : undefined}
                          style={{ fontVariantNumeric: "tabular-nums" }}
                        >
                          ~{plan.updates.length}
                        </Text>
                      </Table.Td>
                      <Table.Td ta="right">
                        <Text
                          size="sm"
                          style={{ fontVariantNumeric: "tabular-nums" }}
                        >
                          {plan.unchangedCount}
                        </Text>
                      </Table.Td>
                      <Table.Td ta="right">
                        <Text
                          size="sm"
                          style={{ fontVariantNumeric: "tabular-nums" }}
                        >
                          {plan.skippedCount}
                        </Text>
                      </Table.Td>
                      <Table.Td ta="right">
                        <Text
                          size="xs"
                          fw={500}
                          style={{
                            whiteSpace: "nowrap",
                            fontVariantNumeric: "tabular-nums",
                          }}
                        >
                          {balanceImpact}
                        </Text>
                      </Table.Td>
                    </Table.Tr>
                  );
                })}
                <Table.Tr>
                  <Table.Td>
                    <Text size="sm" fw={700}>
                      Total
                    </Text>
                  </Table.Td>
                  <Table.Td ta="right">
                    <Text
                      size="sm"
                      fw={700}
                      style={{ fontVariantNumeric: "tabular-nums" }}
                    >
                      +{totalInsert}
                    </Text>
                  </Table.Td>
                  <Table.Td ta="right">
                    <Text
                      size="sm"
                      fw={700}
                      style={{ fontVariantNumeric: "tabular-nums" }}
                    >
                      ~{totalUpdate}
                    </Text>
                  </Table.Td>
                  <Table.Td ta="right">
                    <Text
                      size="sm"
                      fw={700}
                      style={{ fontVariantNumeric: "tabular-nums" }}
                    >
                      {totalUnchanged}
                    </Text>
                  </Table.Td>
                  <Table.Td ta="right">
                    <Text
                      size="sm"
                      fw={700}
                      style={{ fontVariantNumeric: "tabular-nums" }}
                    >
                      {totalSkipped}
                    </Text>
                  </Table.Td>
                  <Table.Td />
                </Table.Tr>
              </Table.Tbody>
            </Table>
          </ScrollArea>

          {/* Demo control to test optimistic concurrency guard */}
          <Paper withBorder radius="sm" p="xs">
            <Group justify="space-between" align="center" wrap="wrap" gap="xs">
              <Text size="xs">
                Interactive mock test: simulate a background Plaid/FinanceKit
                sync arriving before you click Commit to see optimistic
                concurrency protection.
              </Text>
              <Button
                size="xs"
                variant="default"
                leftSection={<IconBolt size={13} />}
                onClick={onSimulateConcurrentSync}
              >
                Simulate concurrent sync
              </Button>
            </Group>
          </Paper>
        </Stack>
      </Paper>

      <Group justify="space-between">
        <Button variant="default" onClick={onBack}>
          Back to review
        </Button>
        <Button onClick={onCommit}>
          Import transactions ({totalInsert + totalUpdate} changes)
        </Button>
      </Group>
    </Stack>
  );
}
