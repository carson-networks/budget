import {
  Alert,
  Badge,
  Box,
  Button,
  Code,
  CopyButton,
  Group,
  Loader,
  Stack,
  Table,
  Text,
  TextInput,
} from "@mantine/core";
import { IconCheck, IconCopy } from "@tabler/icons-react";
import { useMutation, useQuery } from "@tanstack/react-query";
import { useState, type FormEvent } from "react";
import type { ApiKey } from "../../models";
import { apiKeyMutations, apiKeyQueries } from "../../queries/apiKeys.js";
import { DeleteConfirmModal } from "../shared/DeleteConfirmModal.js";
import { ErrorAlert } from "../shared/ErrorAlert.js";
import { LoadingState } from "../shared/LoadingState.js";
import { SectionCard } from "../shared/SectionCard.js";
import { ViewShell } from "../shared/ViewShell.js";

function formatDate(date?: Date): string {
  if (!date) return "—";
  return date.toLocaleDateString();
}

export default function ApiKeysView() {
  const { data: keys = [], isLoading, error } = useQuery(apiKeyQueries.list());
  const createKey = useMutation(apiKeyMutations.create);
  const revokeKey = useMutation(apiKeyMutations.revoke);

  const [name, setName] = useState("");
  const [createdToken, setCreatedToken] = useState<string | null>(null);
  const [revokeTarget, setRevokeTarget] = useState<ApiKey | null>(null);

  const handleCreate = (e: FormEvent) => {
    e.preventDefault();
    const trimmed = name.trim();
    if (!trimmed) return;
    createKey.mutate(trimmed, {
      onSuccess: (created) => {
        setCreatedToken(created.token);
        setName("");
      },
    });
  };

  const handleConfirmRevoke = () => {
    if (!revokeTarget) return;
    revokeKey.mutate(revokeTarget.id, {
      onSuccess: () => setRevokeTarget(null),
    });
  };

  if (isLoading) {
    return <LoadingState />;
  }

  if (error) {
    return <ErrorAlert error={error} />;
  }

  return (
    <ViewShell title="API keys">
      <Stack gap="md" style={{ flex: 1, minHeight: 0, overflow: "auto" }}>
        <SectionCard
          header={
            <Text fw={700} size="sm">
              Create API key
            </Text>
          }
        >
          <Box p="md">
            <Stack gap="sm">
              <Box component="form" onSubmit={handleCreate}>
                <Group gap="sm" align="flex-end" wrap="nowrap">
                  <TextInput
                    label="Key name"
                    placeholder="e.g. Carson's iPhone"
                    style={{ flex: 1 }}
                    value={name}
                    onChange={(e) => setName(e.target.value)}
                    disabled={createKey.isPending}
                  />
                  <Button
                    type="submit"
                    disabled={!name.trim() || createKey.isPending}
                    leftSection={
                      createKey.isPending ? <Loader size={14} /> : null
                    }
                  >
                    Create key
                  </Button>
                </Group>
              </Box>

              {createKey.isError ? (
                <Alert color="red" title="Error">
                  {createKey.error.message}
                </Alert>
              ) : null}

              {createdToken ? (
                <Alert
                  color="brand"
                  title="API key created"
                  withCloseButton
                  onClose={() => setCreatedToken(null)}
                >
                  <Stack gap="xs">
                    <Text size="sm">
                      Copy this key now — it won&apos;t be shown again.
                    </Text>
                    <Group justify="space-between" wrap="nowrap" gap="xs">
                      <Code
                        style={{
                          flex: 1,
                          overflowX: "auto",
                          padding: "6px 10px",
                        }}
                      >
                        {createdToken}
                      </Code>
                      <CopyButton value={createdToken}>
                        {({ copied, copy }) => (
                          <Button
                            variant="light"
                            size="xs"
                            leftSection={
                              copied ? (
                                <IconCheck size={14} />
                              ) : (
                                <IconCopy size={14} />
                              )
                            }
                            onClick={copy}
                          >
                            {copied ? "Copied" : "Copy"}
                          </Button>
                        )}
                      </CopyButton>
                    </Group>
                  </Stack>
                </Alert>
              ) : null}
            </Stack>
          </Box>
        </SectionCard>

        <SectionCard
          header={
            <Text fw={700} size="sm">
              Existing keys
            </Text>
          }
        >
          {revokeKey.isError ? (
            <Box p="md" pb={0}>
              <Alert color="red" title="Error">
                {revokeKey.error.message}
              </Alert>
            </Box>
          ) : null}

          {keys.length === 0 ? (
            <Box p="md">
              <Text size="sm" c="dimmed">
                No API keys yet.
              </Text>
            </Box>
          ) : (
            <Table horizontalSpacing="md" verticalSpacing="xs">
              <Table.Thead>
                <Table.Tr>
                  <Table.Th>Name</Table.Th>
                  <Table.Th>Created</Table.Th>
                  <Table.Th>Last used</Table.Th>
                  <Table.Th>Status</Table.Th>
                  <Table.Th />
                </Table.Tr>
              </Table.Thead>
              <Table.Tbody>
                {keys.map((key) => {
                  const revoked = Boolean(key.revokedAt);
                  return (
                    <Table.Tr key={key.id}>
                      <Table.Td fw={500}>{key.name}</Table.Td>
                      <Table.Td>{formatDate(key.createdAt)}</Table.Td>
                      <Table.Td>
                        {key.lastUsedAt ? formatDate(key.lastUsedAt) : "Never"}
                      </Table.Td>
                      <Table.Td>
                        <Badge
                          color={revoked ? "gray" : "green"}
                          variant="light"
                          size="sm"
                        >
                          {revoked ? "Revoked" : "Active"}
                        </Badge>
                      </Table.Td>
                      <Table.Td style={{ textAlign: "right" }}>
                        {!revoked ? (
                          <Button
                            variant="subtle"
                            color="red"
                            size="xs"
                            onClick={() => setRevokeTarget(key)}
                          >
                            Revoke
                          </Button>
                        ) : null}
                      </Table.Td>
                    </Table.Tr>
                  );
                })}
              </Table.Tbody>
            </Table>
          )}
        </SectionCard>
      </Stack>

      <DeleteConfirmModal
        open={revokeTarget !== null}
        onClose={() => setRevokeTarget(null)}
        title="Revoke API key"
        message={
          revokeTarget
            ? `Revoke “${revokeTarget.name}”? Any device using this key will no longer be able to sync.`
            : ""
        }
        confirmLabel="Revoke"
        onConfirm={handleConfirmRevoke}
        deletePending={revokeKey.isPending}
      />
    </ViewShell>
  );
}
