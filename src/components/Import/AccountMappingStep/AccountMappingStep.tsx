import {
  Alert,
  Badge,
  Button,
  Group,
  Paper,
  Select,
  Stack,
  Text,
  Title,
} from "@mantine/core";
import { IconInfoCircle, IconPlus } from "@tabler/icons-react";
import { useMemo, useState } from "react";
import {
  AccountIntegration,
  AccountKind,
  type Account,
} from "../../../models";
import type {
  AccountMapping,
  ColumnMapping,
  ManualBalanceMode,
} from "../../../models/csvImport.js";
import { extractDistinctAccounts, parseCsvTable } from "../csvParser.js";
import { InlineCreateAccountModal } from "./InlineCreateAccountModal.js";

const SKIP_ACCOUNT_VALUE = "__skip__";

type AccountMappingStepProps = {
  csvText: string;
  columnMapping: ColumnMapping;
  accountMappings: readonly AccountMapping[];
  accounts: readonly Account[];
  onUpdateAccountMapping: (
    csvAccountName: string,
    patch: Partial<AccountMapping>,
  ) => void;
  onCreateAccount: (input: {
    name: string;
    accountKind: AccountKind;
    subType: string;
    startingBalance: string;
  }) => Account;
  onBack: () => void;
  onNext: () => void;
  hasCategoryStep: boolean;
};

function integrationLabel(integration: AccountIntegration): string {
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

export function AccountMappingStep({
  csvText,
  columnMapping,
  accountMappings,
  accounts,
  onUpdateAccountMapping,
  onCreateAccount,
  onBack,
  onNext,
  hasCategoryStep,
}: AccountMappingStepProps) {
  const [creatingForCsvAccount, setCreatingForCsvAccount] = useState<
    string | null
  >(null);

  const distinctSummaries = useMemo(() => {
    const table = parseCsvTable(csvText, {
      delimiter: columnMapping.delimiter,
      skipRows: columnMapping.skipRows,
      hasHeader: columnMapping.hasHeader,
    });
    return extractDistinctAccounts(table, columnMapping);
  }, [csvText, columnMapping]);

  const summaryByCsvName = useMemo(
    () => new Map(distinctSummaries.map((s) => [s.csvName, s])),
    [distinctSummaries],
  );
  const accountById = useMemo(
    () => new Map(accounts.map((a) => [a.id, a])),
    [accounts],
  );

  const isMultiAccount = Boolean(columnMapping.accountColumn);

  const selectOptions = useMemo(() => {
    const accountItems = accounts.map((acc) => ({
      value: acc.id,
      label: `${acc.name} (${integrationLabel(acc.integration)})`,
    }));
    if (!isMultiAccount) {
      return accountItems;
    }
    return [
      { value: SKIP_ACCOUNT_VALUE, label: "Skip account (do not import)" },
      ...accountItems,
    ];
  }, [accounts, isMultiAccount]);

  const mappedActiveCount = accountMappings.filter(
    (m) => m.action === "map_existing" && m.targetAccountId.length > 0,
  ).length;
  const unresolvedCount = accountMappings.filter(
    (m) => m.action === "map_existing" && !m.targetAccountId,
  ).length;
  const canProceed = mappedActiveCount > 0 && unresolvedCount === 0;

  return (
    <Stack gap="md">
      <Paper withBorder radius="md" p="md">
        <Stack gap="md">
          <div>
            <Title order={5}>
              {isMultiAccount ? "Map CSV accounts" : "Select target account"}
            </Title>
            <Text size="sm">
              {isMultiAccount
                ? "Match each account found in your CSV to an existing account, create a new manual account, or skip it."
                : "This CSV does not include an Account column. Choose which account these transactions belong to."}
            </Text>
          </div>

          <Stack gap="sm">
            {accountMappings.map((mapping) => {
              const summary = summaryByCsvName.get(mapping.csvAccountName);
              const selectedValue =
                mapping.action === "skip"
                  ? SKIP_ACCOUNT_VALUE
                  : mapping.targetAccountId || null;
              const targetAccount = mapping.targetAccountId
                ? accountById.get(mapping.targetAccountId)
                : undefined;
              const isSynced =
                targetAccount?.integration === AccountIntegration.Plaid ||
                targetAccount?.integration === AccountIntegration.FinanceKit;

              return (
                <Paper
                  key={mapping.csvAccountName || "__single__"}
                  withBorder
                  radius="md"
                  p="sm"
                >
                  <Stack gap="sm">
                    <Group
                      justify="space-between"
                      align="flex-start"
                      wrap="wrap"
                      gap="sm"
                    >
                      <Stack gap={2} style={{ minWidth: 180, flex: "1 1 200px" }}>
                        <Group gap="xs" wrap="wrap">
                          <Text fw={600} size="sm">
                            {isMultiAccount
                              ? mapping.csvAccountName
                              : "All imported rows"}
                          </Text>
                          {summary ? (
                            <Badge variant="outline" size="xs">
                              {summary.rowCount.toLocaleString()}{" "}
                              {summary.rowCount === 1 ? "row" : "rows"}
                            </Badge>
                          ) : null}
                        </Group>
                        {summary?.minDate && summary?.maxDate ? (
                          <Text size="xs" style={{ whiteSpace: "nowrap" }}>
                            {summary.minDate} – {summary.maxDate}
                          </Text>
                        ) : null}
                      </Stack>

                      <Group
                        gap="xs"
                        align="flex-end"
                        wrap="wrap"
                        style={{ flex: "2 1 320px" }}
                      >
                        <Select
                          aria-label={
                            isMultiAccount
                              ? `Target account for ${mapping.csvAccountName}`
                              : "Target account"
                          }
                          placeholder="Choose an account..."
                          searchable
                          data={selectOptions}
                          value={selectedValue}
                          onChange={(val) => {
                            if (val === SKIP_ACCOUNT_VALUE) {
                              onUpdateAccountMapping(mapping.csvAccountName, {
                                action: "skip",
                                targetAccountId: "",
                              });
                            } else {
                              onUpdateAccountMapping(mapping.csvAccountName, {
                                action: "map_existing",
                                targetAccountId: val ?? "",
                              });
                            }
                          }}
                          style={{ flex: 1, minWidth: 220 }}
                          comboboxProps={{ withinPortal: true }}
                        />

                        <Button
                          variant="default"
                          leftSection={<IconPlus size={15} />}
                          onClick={() =>
                            setCreatingForCsvAccount(mapping.csvAccountName)
                          }
                        >
                          New account
                        </Button>
                      </Group>
                    </Group>

                    {mapping.action === "map_existing" && targetAccount ? (
                      isSynced ? (
                        <Group gap={6} wrap="nowrap">
                          <IconInfoCircle size={14} />
                          <Text size="xs">
                            Live synced balance ({integrationLabel(targetAccount.integration)})
                            is preserved automatically—CSV imports never alter synced
                            balances.
                          </Text>
                        </Group>
                      ) : (
                        <Group
                          justify="space-between"
                          align="center"
                          wrap="wrap"
                          gap="xs"
                        >
                          <Text size="xs">
                            Manual account balance handling on commit:
                          </Text>
                          <Select
                            aria-label={`Balance mode for ${targetAccount.name}`}
                            size="xs"
                            w={260}
                            value={mapping.manualBalanceMode}
                            onChange={(v) =>
                              onUpdateAccountMapping(mapping.csvAccountName, {
                                manualBalanceMode:
                                  (v as ManualBalanceMode) ?? "keep_balance",
                              })
                            }
                            data={[
                              {
                                value: "keep_balance",
                                label: "Keep current balance (default)",
                              },
                              {
                                value: "adjust_balance",
                                label: "Update balance by imported total",
                              },
                            ]}
                            comboboxProps={{ withinPortal: true }}
                          />
                        </Group>
                      )
                    ) : null}
                  </Stack>
                </Paper>
              );
            })}
          </Stack>

          {unresolvedCount > 0 ? (
            <Alert color="yellow" variant="outline" title="Unmapped accounts remaining">
              Assign an account or choose &ldquo;Skip account&rdquo; for{" "}
              {unresolvedCount}{" "}
              {unresolvedCount === 1 ? "remaining CSV account" : "remaining CSV accounts"}{" "}
              before continuing.
            </Alert>
          ) : mappedActiveCount === 0 ? (
            <Alert color="yellow" variant="outline" title="No accounts selected">
              Map at least one account to continue.
            </Alert>
          ) : null}
        </Stack>
      </Paper>

      <Group justify="space-between">
        <Button variant="default" onClick={onBack}>
          Back
        </Button>
        <Button onClick={onNext} disabled={!canProceed}>
          {hasCategoryStep
            ? "Continue to map categories"
            : "Continue to review & cutoff"}
        </Button>
      </Group>

      {creatingForCsvAccount !== null ? (
        <InlineCreateAccountModal
          key={creatingForCsvAccount}
          open
          initialName={creatingForCsvAccount}
          onClose={() => setCreatingForCsvAccount(null)}
          onCreate={(input) => {
            const created = onCreateAccount(input);
            onUpdateAccountMapping(creatingForCsvAccount, {
              action: "map_existing",
              targetAccountId: created.id,
            });
            return created;
          }}
        />
      ) : null}
    </Stack>
  );
}
