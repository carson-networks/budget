import {
  Alert,
  Anchor,
  Box,
  Button,
  Code,
  CopyButton,
  Group,
  List,
  Loader,
  Modal,
  Stack,
  Text,
  TextInput,
  Title,
} from "@mantine/core";
import { IconCheck, IconCopy } from "@tabler/icons-react";
import { useMutation } from "@tanstack/react-query";
import { useState, type FormEvent } from "react";
import { useNavigate } from "react-router-dom";
import { apiKeyMutations } from "../../../queries/apiKeys.js";

type AppleWalletCalloutModalProps = {
  open: boolean;
  onClose: () => void;
};

export default function AppleWalletCalloutModal({
  open,
  onClose,
}: AppleWalletCalloutModalProps) {
  const navigate = useNavigate();
  const [keyName, setKeyName] = useState("");
  const [createdToken, setCreatedToken] = useState<string | null>(null);
  const createKey = useMutation(apiKeyMutations.create);

  const apiAddress =
    typeof window !== "undefined" ? `${window.location.origin}/api` : "/api";

  const handleClose = () => {
    setKeyName("");
    setCreatedToken(null);
    createKey.reset();
    onClose();
  };

  const handleGenerate = (e: FormEvent) => {
    e.preventDefault();
    const trimmed = keyName.trim();
    if (!trimmed) return;
    createKey.mutate(trimmed, {
      onSuccess: (created) => {
        setCreatedToken(created.token);
        setKeyName("");
      },
    });
  };

  return (
    <Modal
      opened={open}
      onClose={handleClose}
      title={
        <Title order={4} component="span" c="brand.7" fw={600}>
          Apple Card, Cash or Savings
        </Title>
      }
      centered
      size={540}
    >
      <Stack gap="md">
        <Text size="sm">
          Apple Wallet accounts are added from the{" "}
          <Text span fw={600}>
            OpenPersonalFinance
          </Text>{" "}
          iPhone app.
        </Text>

        <List type="ordered" size="sm" spacing="xs">
          <List.Item>
            Install <Text span fw={500}>OpenPersonalFinance</Text> from
            TestFlight.
          </List.Item>
          <List.Item>
            Enter this site&apos;s address with <Code>/api</Code>:
            <Group justify="space-between" wrap="nowrap" gap="xs" mt={6}>
              <Code style={{ flex: 1, overflowX: "auto", padding: "6px 10px" }}>
                {apiAddress}
              </Code>
              <CopyButton value={apiAddress}>
                {({ copied, copy }) => (
                  <Button
                    variant="light"
                    size="xs"
                    leftSection={
                      copied ? <IconCheck size={14} /> : <IconCopy size={14} />
                    }
                    onClick={copy}
                  >
                    {copied ? "Copied" : "Copy"}
                  </Button>
                )}
              </CopyButton>
            </Group>
          </List.Item>
          <List.Item>
            Paste an API key. You can generate one right here or{" "}
            <Anchor
              component="button"
              type="button"
              size="sm"
              onClick={() => {
                handleClose();
                navigate("/api-keys");
              }}
            >
              manage existing keys
            </Anchor>
            .
            <Box component="form" onSubmit={handleGenerate} mt={8}>
              <Group gap="xs" align="flex-end" wrap="nowrap">
                <TextInput
                  aria-label="API key name"
                  placeholder="Key name (e.g. Carson's iPhone)"
                  size="xs"
                  style={{ flex: 1 }}
                  value={keyName}
                  onChange={(e) => setKeyName(e.target.value)}
                  disabled={createKey.isPending}
                />
                <Button
                  type="submit"
                  size="xs"
                  disabled={!keyName.trim() || createKey.isPending}
                  leftSection={
                    createKey.isPending ? <Loader size={12} /> : null
                  }
                >
                  Generate key
                </Button>
              </Group>
            </Box>
            {createKey.isError ? (
              <Alert color="red" mt={8} title="Could not generate key">
                {createKey.error.message}
              </Alert>
            ) : null}
            {createdToken ? (
              <Alert color="brand" mt={8} title="API key created">
                <Stack gap={6}>
                  <Text size="xs">
                    Copy this key now — it won&apos;t be shown again.
                  </Text>
                  <Group justify="space-between" wrap="nowrap" gap="xs">
                    <Code
                      style={{ flex: 1, overflowX: "auto", padding: "6px 10px" }}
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
                          {copied ? "Copied" : "Copy key"}
                        </Button>
                      )}
                    </CopyButton>
                  </Group>
                </Stack>
              </Alert>
            ) : null}
          </List.Item>
          <List.Item>Grant Wallet access.</List.Item>
          <List.Item>
            Tap <Text span fw={500}>Add to Budget</Text>.
          </List.Item>
        </List>

        <Group justify="flex-end">
          <Button variant="default" onClick={handleClose}>
            Close
          </Button>
        </Group>
      </Stack>
    </Modal>
  );
}
