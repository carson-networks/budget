import {
  ActionIcon,
  Box,
  Group,
  Stack,
  Table,
  Text,
  rem,
} from "@mantine/core";
import { IconAlertTriangle, IconSettings } from "@tabler/icons-react";
import {
  AccountIntegration,
  AccountKind,
  availableCredit,
  formatCurrency,
  type Account,
} from "../../../models";
import {
  accountSyncLabel,
  formatLastSyncedAt,
  isFinanceKitSyncStale,
} from "./accountSyncLabel.js";

type AccountTableProps = {
  accounts: Account[];
  onRowNavigate: (account: Account) => void;
  onOpenEdit: (account: Account) => void;
};

const COLUMN_WIDTHS = {
  settings: rem(48),
  name: undefined,
  integration: rem(190),
  subType: rem(140),
  balance: rem(210),
  startingBalance: rem(165),
} as const;

export function AccountTable({
  accounts,
  onRowNavigate,
  onOpenEdit,
}: AccountTableProps) {
  return (
    <Table.ScrollContainer minWidth={rem(840)}>
      <Table
        highlightOnHover
        horizontalSpacing="md"
        verticalSpacing="xs"
        style={{ tableLayout: "fixed", width: "100%" }}
      >
        <colgroup>
          <col style={{ width: COLUMN_WIDTHS.settings }} />
          <col style={{ width: COLUMN_WIDTHS.name }} />
          <col style={{ width: COLUMN_WIDTHS.integration }} />
          <col style={{ width: COLUMN_WIDTHS.subType }} />
          <col style={{ width: COLUMN_WIDTHS.balance }} />
          <col style={{ width: COLUMN_WIDTHS.startingBalance }} />
        </colgroup>
        <Table.Thead>
          <Table.Tr>
            <Table.Th />
            <Table.Th>Name</Table.Th>
            <Table.Th>Integration</Table.Th>
            <Table.Th>Type</Table.Th>
            <Table.Th>Balance</Table.Th>
            <Table.Th>Starting Balance</Table.Th>
          </Table.Tr>
        </Table.Thead>
        <Table.Tbody>
          {accounts.map((row) => {
            const isFinanceKit =
              row.integration === AccountIntegration.FinanceKit;
            const isStale =
              isFinanceKit && isFinanceKitSyncStale(row.lastSyncedAt);
            const availCredit =
              row.accountKind === AccountKind.CreditCards
                ? availableCredit(row.creditLimit, row.balance)
                : undefined;

            return (
              <Table.Tr
                key={row.id}
                style={{ cursor: "pointer" }}
                onClick={() => onRowNavigate(row)}
              >
                <Table.Td
                  style={{ verticalAlign: "middle", textAlign: "center" }}
                  onClick={(e) => e.stopPropagation()}
                >
                  <Box
                    style={{
                      display: "flex",
                      justifyContent: "center",
                      alignItems: "center",
                    }}
                  >
                    <ActionIcon
                      variant="subtle"
                      color="gray"
                      size="md"
                      aria-label={`Settings for ${row.name}`}
                      onClick={() => onOpenEdit(row)}
                    >
                      <IconSettings size={18} />
                    </ActionIcon>
                  </Box>
                </Table.Td>
                <Table.Td style={{ verticalAlign: "middle" }}>
                  {row.name}
                </Table.Td>
                <Table.Td style={{ verticalAlign: "middle" }}>
                  <Stack gap={2}>
                    <Text size="sm">{accountSyncLabel(row)}</Text>
                    {isFinanceKit ? (
                      <Text size="xs" c="dimmed">
                        Last synced: {formatLastSyncedAt(row.lastSyncedAt)}
                      </Text>
                    ) : null}
                    {isStale ? (
                      <Group gap={4} wrap="nowrap">
                        <IconAlertTriangle
                          size={14}
                          color="var(--mantine-color-orange-6)"
                          style={{ flexShrink: 0 }}
                        />
                        <Text size="xs" c="orange">
                          Stale — open the iPhone app to sync
                        </Text>
                      </Group>
                    ) : null}
                  </Stack>
                </Table.Td>
                <Table.Td style={{ verticalAlign: "middle" }}>
                  {row.subType || "—"}
                </Table.Td>
                <Table.Td fw={500} style={{ verticalAlign: "middle" }}>
                  <Stack gap={2}>
                    <Text size="sm" fw={500}>
                      {formatCurrency(row.balance)}
                    </Text>
                    {availCredit !== undefined && row.creditLimit ? (
                      <>
                        <Text size="xs" c="dimmed" fw={400}>
                          Available: {formatCurrency(availCredit)}
                        </Text>
                        <Text size="xs" c="dimmed" fw={400}>
                          Limit: {formatCurrency(row.creditLimit)}
                        </Text>
                      </>
                    ) : null}
                  </Stack>
                </Table.Td>
                <Table.Td style={{ verticalAlign: "middle" }}>
                  {formatCurrency(row.startingBalance)}
                </Table.Td>
              </Table.Tr>
            );
          })}
        </Table.Tbody>
      </Table>
    </Table.ScrollContainer>
  );
}
