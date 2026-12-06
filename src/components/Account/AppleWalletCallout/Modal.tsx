import {
  Button,
  Code,
  CopyButton,
  Group,
  List,
  Modal,
  Stack,
  Text,
  Title,
} from "@mantine/core";
import { IconCheck, IconCopy } from "@tabler/icons-react";

type AppleWalletCalloutModalProps = {
  open: boolean;
  onClose: () => void;
};

export default function AppleWalletCalloutModal({
  open,
  onClose,
}: AppleWalletCalloutModalProps) {
  const apiAddress =
    typeof window !== "undefined" ? `${window.location.origin}/api` : "/api";

  return (
    <Modal
      opened={open}
      onClose={onClose}
      title={
        <Title order={4} component="span" c="brand.7" fw={600}>
          Apple Card, Cash or Savings
        </Title>
      }
      centered
      size={520}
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
            Enter this site&apos;s address with{" "}
            <Code>/api</Code>:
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
          <List.Item>Paste an API key.</List.Item>
          <List.Item>Grant Wallet access.</List.Item>
          <List.Item>
            Tap <Text span fw={500}>Add to Budget</Text>.
          </List.Item>
        </List>

        <Group justify="flex-end">
          <Button variant="default" onClick={onClose}>
            Close
          </Button>
        </Group>
      </Stack>
    </Modal>
  );
}
