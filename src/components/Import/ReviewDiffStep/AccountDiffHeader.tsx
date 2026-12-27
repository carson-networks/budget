import {
  Alert,
  Badge,
  Button,
  Group,
  Paper,
  Stack,
  Text,
  TextInput,
} from "@mantine/core";
import {
  IconAlertTriangle,
  IconArrowsSort,
  IconCalendarEvent,
  IconRotate,
} from "@tabler/icons-react";
import type {
  AccountImportPreview,
  SignPolarity,
} from "../../../models/csvImport.js";
import type { DerivedAccountDiff } from "../buildDiffView.js";

type AccountDiffHeaderProps = {
  accountPreview: AccountImportPreview;
  derived: DerivedAccountDiff;
  onFlipPolarity: (accountId: string, nextPolarity: SignPolarity) => void;
  onSetCutoff: (accountId: string, cutoffDate: string | null) => void;
  onResetCutoff: (accountId: string) => void;
};

export function AccountDiffHeader({
  accountPreview,
  derived,
  onFlipPolarity,
  onSetCutoff,
  onResetCutoff,
}: AccountDiffHeaderProps) {
  const isInverted = accountPreview.resolvedPolarity === "inverted";
  const nextPolarity: SignPolarity = isInverted ? "normal" : "inverted";

  return (
    <Stack gap="xs">
      <Paper withBorder radius="md" p="sm">
        <Group justify="space-between" align="center" wrap="wrap" gap="sm">
          <Group gap="xs" wrap="wrap">
            <Badge
              variant="outline"
              color={isInverted ? "orange" : "teal"}
            >
              {isInverted
                ? "Signs inverted (expenses positive in CSV)"
                : "Standard signs (expenses negative)"}
            </Badge>
            <Badge
              variant="outline"
              color={
                accountPreview.polarityConfidence === "high" ? "teal" : "yellow"
              }
            >
              {accountPreview.polarityConfidence === "high"
                ? "High confidence"
                : "Verify signs"}
            </Badge>
            <Button
              size="xs"
              variant="default"
              leftSection={<IconArrowsSort size={14} />}
              onClick={() =>
                onFlipPolarity(accountPreview.accountId, nextPolarity)
              }
            >
              Flip signs
            </Button>
          </Group>

          <Group gap="xs" align="center" wrap="wrap">
            <Group gap={6} align="center" wrap="nowrap">
              <IconCalendarEvent size={15} />
              <Text size="xs" fw={500} style={{ whiteSpace: "nowrap" }}>
                Cutoff date:
              </Text>
            </Group>
            <TextInput
              aria-label={`Cutoff date for ${accountPreview.accountName}`}
              type="date"
              size="xs"
              w={150}
              value={derived.activeCutoffDate ?? ""}
              onChange={(e) =>
                onSetCutoff(
                  accountPreview.accountId,
                  e.currentTarget.value || null,
                )
              }
            />
            {derived.isCutoffCustom ? (
              <Button
                size="xs"
                variant="default"
                leftSection={<IconRotate size={13} />}
                onClick={() => onResetCutoff(accountPreview.accountId)}
              >
                Reset cutoff
              </Button>
            ) : null}
          </Group>
        </Group>
      </Paper>

      {accountPreview.signMismatchWarning ? (
        <Alert
          color="yellow"
          variant="outline"
          icon={<IconAlertTriangle size={16} />}
          title="Possible sign mismatch detected"
        >
          <Group justify="space-between" align="center" wrap="wrap" gap="xs">
            <Text size="sm">
              Several unmatched rows in {accountPreview.accountName} match
              existing transactions with the opposite sign. Try flipping signs
              to re-run matching.
            </Text>
            <Button
              size="xs"
              variant="default"
              leftSection={<IconArrowsSort size={14} />}
              onClick={() =>
                onFlipPolarity(accountPreview.accountId, nextPolarity)
              }
            >
              Flip signs & re-match
            </Button>
          </Group>
        </Alert>
      ) : accountPreview.polarityConfidence === "low" ? (
        <Alert
          color="yellow"
          variant="outline"
          icon={<IconAlertTriangle size={16} />}
          title="Verify sign convention"
        >
          <Text size="sm">
            Few or no overlapping transactions were available to confirm signs
            for {accountPreview.accountName}. Check the amounts below and click{" "}
            <strong>Flip signs</strong> if expenses appear positive.
          </Text>
        </Alert>
      ) : null}

      {derived.isCutoffCustom && derived.existingBelowCutoffCount > 0 ? (
        <Alert
          color="yellow"
          variant="outline"
          icon={<IconAlertTriangle size={16} />}
          title="Existing transactions exist below the custom cutoff"
        >
          <Text size="sm">
            {derived.existingBelowCutoffCount} existing{" "}
            {derived.existingBelowCutoffCount === 1
              ? "transaction is"
              : "transactions are"}{" "}
            dated earlier than {derived.activeCutoffDate}. Unmatched CSV rows
            below the cutoff default to Import—verify they won&apos;t duplicate
            existing records.
          </Text>
        </Alert>
      ) : null}
    </Stack>
  );
}
