import {
  Badge,
  Drawer,
  Group,
  Paper,
  ScrollArea,
  Select,
  Stack,
  Table,
  Text,
  Title,
} from "@mantine/core";
import { IconListDetails } from "@tabler/icons-react";
import { useMemo, useState } from "react";
import {
  AccountIntegration,
  formatCurrency,
  formatSignedCurrency,
  type Account,
  type Category,
  type Transaction,
} from "../../models";
import { formatUtcYmd } from "./mock/mockSeedData.js";

type MockLedgerDrawerProps = {
  open: boolean;
  accounts: readonly Account[];
  categories: readonly Category[];
  transactions: readonly Transaction[];
  onClose: () => void;
};

function integrationTag(integration: AccountIntegration): string {
  switch (integration) {
    case AccountIntegration.Plaid:
      return "Plaid";
    case AccountIntegration.FinanceKit:
      return "Apple Wallet";
    case AccountIntegration.Manual:
      return "Manual";
    default:
      return "Account";
  }
}

export function MockLedgerDrawer({
  open,
  accounts,
  categories,
  transactions,
  onClose,
}: MockLedgerDrawerProps) {
  const [accountFilter, setAccountFilter] = useState<string>("all");

  const accountNameById = useMemo(
    () => new Map(accounts.map((a) => [a.id, a.name])),
    [accounts],
  );
  const categoryNameById = useMemo(
    () => new Map(categories.map((c) => [c.id, c.name])),
    [categories],
  );

  const filteredTransactions = useMemo(() => {
    const list =
      accountFilter === "all"
        ? transactions
        : transactions.filter((t) => t.accountId === accountFilter);
    return [...list].sort((a, b) => {
      const da = a.transactionDate?.getTime() ?? 0;
      const db = b.transactionDate?.getTime() ?? 0;
      return db - da;
    });
  }, [transactions, accountFilter]);

  return (
    <Drawer
      opened={open}
      onClose={onClose}
      position="right"
      size="xl"
      title={
        <Group gap="xs">
          <IconListDetails size={18} />
          <Title order={4} component="span" fw={600}>
            Interactive mock ledger
          </Title>
        </Group>
      }
    >
      <Stack gap="md">
        <div>
          <Text size="sm" fw={600} mb="xs">
            Accounts ({accounts.length})
          </Text>
          <Stack gap="xs">
            {accounts.map((acc) => (
              <Paper key={acc.id} withBorder radius="md" p="xs">
                <Group justify="space-between" wrap="wrap" gap="xs">
                  <Group gap="xs">
                    <Text size="sm" fw={600}>
                      {acc.name}
                    </Text>
                    <Badge variant="outline" size="xs">
                      {integrationTag(acc.integration)}
                    </Badge>
                  </Group>
                  <Text
                    size="sm"
                    fw={600}
                    style={{ fontVariantNumeric: "tabular-nums" }}
                  >
                    {formatCurrency(acc.balance)}
                  </Text>
                </Group>
              </Paper>
            ))}
          </Stack>
        </div>

        <Group justify="space-between" align="center" wrap="wrap" gap="xs">
          <Text size="sm" fw={600}>
            Transactions ({filteredTransactions.length})
          </Text>
          <Select
            aria-label="Filter mock ledger by account"
            size="xs"
            w={220}
            value={accountFilter}
            onChange={(v) => setAccountFilter(v ?? "all")}
            data={[
              { value: "all", label: "All accounts" },
              ...accounts.map((a) => ({ value: a.id, label: a.name })),
            ]}
            comboboxProps={{ withinPortal: true }}
          />
        </Group>

        <ScrollArea h={420}>
          <Table horizontalSpacing="xs" verticalSpacing="xs" style={{ minWidth: 560 }}>
            <Table.Thead>
              <Table.Tr>
                <Table.Th>Date</Table.Th>
                <Table.Th>Transaction</Table.Th>
                <Table.Th>Account</Table.Th>
                <Table.Th>Category</Table.Th>
                <Table.Th ta="right">Amount</Table.Th>
              </Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {filteredTransactions.slice(0, 120).map((tx) => (
                <Table.Tr key={tx.id}>
                  <Table.Td>
                    <Text size="xs" style={{ whiteSpace: "nowrap" }}>
                      {tx.transactionDate ? formatUtcYmd(tx.transactionDate) : "—"}
                    </Text>
                  </Table.Td>
                  <Table.Td>
                    <Text size="xs" fw={500} lineClamp={1}>
                      {tx.merchantName || tx.transactionName}
                    </Text>
                    <Group gap={4}>
                      {tx.pending ? (
                        <Badge variant="outline" color="yellow" size="xs">
                          Pending
                        </Badge>
                      ) : null}
                      {tx.needsReview ? (
                        <Badge variant="outline" color="orange" size="xs">
                          Needs review
                        </Badge>
                      ) : null}
                    </Group>
                  </Table.Td>
                  <Table.Td>
                    <Text size="xs">
                      {accountNameById.get(tx.accountId) ?? tx.accountId}
                    </Text>
                  </Table.Td>
                  <Table.Td>
                    <Text size="xs">
                      {tx.categoryId
                        ? (categoryNameById.get(tx.categoryId) ?? "Unknown")
                        : "Uncategorized"}
                    </Text>
                  </Table.Td>
                  <Table.Td ta="right">
                    <Text
                      size="xs"
                      fw={600}
                      style={{
                        whiteSpace: "nowrap",
                        fontVariantNumeric: "tabular-nums",
                      }}
                    >
                      {formatSignedCurrency(tx.amount)}
                    </Text>
                  </Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        </ScrollArea>
      </Stack>
    </Drawer>
  );
}
