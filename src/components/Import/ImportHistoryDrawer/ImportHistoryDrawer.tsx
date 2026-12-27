import {
  Badge,
  Button,
  Drawer,
  Group,
  Modal,
  Paper,
  Stack,
  Text,
  Title,
} from "@mantine/core";
import { IconArrowBackUp, IconHistory } from "@tabler/icons-react";
import { useState } from "react";
import type { ImportBatch } from "../../../models/csvImport.js";

type ImportHistoryDrawerProps = {
  open: boolean;
  batches: readonly ImportBatch[];
  onClose: () => void;
  onRollbackBatch: (batchId: string) => void;
};

function formatDateTime(date: Date): string {
  return new Intl.DateTimeFormat(undefined, {
    dateStyle: "medium",
    timeStyle: "short",
  }).format(date);
}

export function ImportHistoryDrawer({
  open,
  batches,
  onClose,
  onRollbackBatch,
}: ImportHistoryDrawerProps) {
  const [confirmBatch, setConfirmBatch] = useState<ImportBatch | null>(null);

  return (
    <>
      <Drawer
        opened={open}
        onClose={onClose}
        position="right"
        size="md"
        title={
          <Group gap="xs">
            <IconHistory size={18} />
            <Title order={4} component="span" fw={600}>
              Import history
            </Title>
          </Group>
        }
      >
        <Stack gap="sm">
          {batches.length === 0 ? (
            <Paper withBorder radius="md" p="md">
              <Text size="sm" ta="center">
                No CSV imports recorded yet.
              </Text>
            </Paper>
          ) : (
            batches.map((batch) => {
              const isRolledBack = batch.status === "rolled_back";
              return (
                <Paper key={batch.id} withBorder radius="md" p="sm">
                  <Stack gap="xs">
                    <Group
                      justify="space-between"
                      align="flex-start"
                      wrap="wrap"
                      gap="xs"
                    >
                      <Stack gap={2}>
                        <Text size="sm" fw={600}>
                          {batch.filename}
                        </Text>
                        <Text size="xs">
                          Imported {formatDateTime(batch.createdAt)}
                        </Text>
                        {batch.rolledBackAt ? (
                          <Text size="xs">
                            Rolled back {formatDateTime(batch.rolledBackAt)}
                          </Text>
                        ) : null}
                      </Stack>
                      <Badge
                        variant="outline"
                        color={isRolledBack ? "gray" : "teal"}
                        size="sm"
                      >
                        {isRolledBack ? "Rolled back" : "Committed"}
                      </Badge>
                    </Group>

                    <Group gap="xs" wrap="wrap">
                      <Badge variant="outline" size="xs" color="teal">
                        +{batch.insertedCount} inserted
                      </Badge>
                      <Badge variant="outline" size="xs" color="brand">
                        ~{batch.updatedCount} updated
                      </Badge>
                      <Badge variant="outline" size="xs" color="gray">
                        {batch.skippedCount} skipped
                      </Badge>
                    </Group>

                    {batch.accountSummaries.length > 0 ? (
                      <Stack gap={2}>
                        {batch.accountSummaries.map((acc) => (
                          <Group
                            key={acc.accountId}
                            justify="space-between"
                            gap="xs"
                          >
                            <Text size="xs">{acc.accountName}</Text>
                            <Text
                              size="xs"
                              style={{ fontVariantNumeric: "tabular-nums" }}
                            >
                              +{acc.insertedCount} / ~{acc.updatedCount}
                            </Text>
                          </Group>
                        ))}
                      </Stack>
                    ) : null}

                    {!isRolledBack ? (
                      <Group justify="flex-end">
                        <Button
                          size="xs"
                          variant="default"
                          color="red"
                          leftSection={<IconArrowBackUp size={13} />}
                          onClick={() => setConfirmBatch(batch)}
                        >
                          Undo import
                        </Button>
                      </Group>
                    ) : null}
                  </Stack>
                </Paper>
              );
            })
          )}
        </Stack>
      </Drawer>

      <Modal
        opened={confirmBatch !== null}
        onClose={() => setConfirmBatch(null)}
        title={
          <Title order={4} component="span" fw={600}>
            Undo import batch?
          </Title>
        }
        centered
      >
        {confirmBatch ? (
          <Stack gap="md">
            <Text size="sm">
              Roll back <strong>{confirmBatch.filename}</strong>? This deletes{" "}
              {confirmBatch.insertedCount} inserted rows, restores{" "}
              {confirmBatch.updatedCount} matched rows to their previous
              categories, and releases row links so you can re-import cleanly.
            </Text>
            <Group justify="flex-end" gap="xs">
              <Button
                variant="default"
                onClick={() => setConfirmBatch(null)}
              >
                Cancel
              </Button>
              <Button
                color="red"
                onClick={() => {
                  onRollbackBatch(confirmBatch.id);
                  setConfirmBatch(null);
                }}
              >
                Confirm undo
              </Button>
            </Group>
          </Stack>
        ) : null}
      </Modal>
    </>
  );
}
