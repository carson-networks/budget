import {
  useInfiniteQuery,
  useMutation,
  useQueryClient,
} from "@tanstack/react-query";
import { useMemo, useState } from "react";
import { Alert, Box, Button, Group, Stack, Text } from "@mantine/core";
import { IconRefresh } from "@tabler/icons-react";
import { useNavigate } from "react-router-dom";
import {
  AccountKind,
  hasSyncableAccounts,
  type Account,
} from "../../../models";
import { accountMutations, accountQueries } from "../../../queries/accounts.js";
import { useConnectedAccountFlow } from "../../../plaid/useConnectedAccountFlow.js";
import { prefetchPlaidLinkToken } from "../../../plaid/usePlaidLinkToken.js";
import CreateManualAccountModal from "../CreateManualAccountModal/Modal.js";
import EditAccountModal from "../EditAccountModal/Modal.js";
import AppleWalletCalloutModal from "../AppleWalletCallout/Modal.js";
import { SectionCard } from "../../shared/SectionCard.js";
import { ViewShell } from "../../shared/ViewShell.js";
import { AccountTable } from "./AccountTable.js";
import { AddAccountMenu } from "./AddAccountMenu.js";
import { groupAccountsByKind } from "./accountSegments.js";
import { LoadingState } from "../../shared/LoadingState.js";
import { ErrorAlert } from "../../shared/ErrorAlert.js";

const KIND_LABELS: Record<AccountKind, string> = {
  [AccountKind.Unspecified]: "Unspecified",
  [AccountKind.Cash]: "Cash",
  [AccountKind.CreditCards]: "Credit Cards",
};

export default function AccountsView() {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const {
    data: accounts = [],
    isLoading,
    error,
  } = useInfiniteQuery(accountQueries.list());
  const [manualModalOpen, setManualModalOpen] = useState(false);
  const [appleWalletModalOpen, setAppleWalletModalOpen] = useState(false);
  const [settingsAccount, setSettingsAccount] = useState<Account | null>(null);
  const syncMutation = useMutation(accountMutations.sync);

  const syncingAccountId =
    syncMutation.isPending && syncMutation.variables?.length === 1
      ? syncMutation.variables[0]
      : undefined;
  const isSyncingAll =
    syncMutation.isPending && (syncMutation.variables?.length ?? 0) === 0;

  const {
    startLink,
    tokenError,
    exchangeError,
    dismissTokenError,
    dismissExchangeError,
  } = useConnectedAccountFlow(() => navigate("/accounts"));

  const segments = useMemo(() => groupAccountsByKind(accounts), [accounts]);

  if (isLoading) {
    return <LoadingState />;
  }

  if (error) {
    return <ErrorAlert error={error} />;
  }

  return (
    <ViewShell
      title="Accounts"
      actions={
        <Group gap="xs">
          {hasSyncableAccounts(accounts) ? (
            <Button
              size="xs"
              variant="default"
              leftSection={<IconRefresh size={15} />}
              loading={isSyncingAll}
              disabled={syncMutation.isPending && !isSyncingAll}
              onClick={() => syncMutation.mutate([])}
            >
              Sync
            </Button>
          ) : null}
          <AddAccountMenu
            onManualOpen={() => setManualModalOpen(true)}
            onAddAccountMenuOpen={() => prefetchPlaidLinkToken(queryClient)}
            onConnectBankOpen={() => void startLink()}
            onAppleWalletOpen={() => setAppleWalletModalOpen(true)}
            onImportCsvOpen={() => navigate("/import")}
          />
        </Group>
      }
    >
      <Stack gap="sm" style={{ flex: 1, minHeight: 0 }}>
        {syncMutation.error ? (
          <Alert
            color="red"
            title="Could not sync accounts"
            onClose={syncMutation.reset}
            withCloseButton
          >
            {syncMutation.error.message}
          </Alert>
        ) : null}

        {tokenError ? (
          <Alert
            color="red"
            title="Could not start Plaid"
            onClose={dismissTokenError}
            withCloseButton
          >
            {tokenError}
          </Alert>
        ) : null}

        {exchangeError ? (
          <Alert
            color="red"
            title="Could not link accounts"
            onClose={dismissExchangeError}
            withCloseButton
          >
            {exchangeError}
          </Alert>
        ) : null}

        <Box
          style={{ flex: 1, minHeight: 0, overflow: "auto", paddingRight: 2 }}
        >
          {accounts.length === 0 ? (
            <Text size="sm" c="dimmed">
              No accounts yet. Use the Add account button to add one.
            </Text>
          ) : null}
          {segments.map((segment) => (
            <SectionCard
              key={segment.kind}
              header={
                <Text fw={700} size="sm">
                  {KIND_LABELS[segment.kind] ?? String(segment.kind)}
                </Text>
              }
            >
              <AccountTable
                accounts={segment.accounts}
                onRowNavigate={(a) => navigate(`/accounts/${a.id}`)}
                onOpenEdit={setSettingsAccount}
                onSyncAccount={(a) => syncMutation.mutate([a.id])}
                isSyncing={syncMutation.isPending}
                syncingAccountId={syncingAccountId}
              />
            </SectionCard>
          ))}
        </Box>
      </Stack>

      <CreateManualAccountModal
        open={manualModalOpen}
        onClose={() => setManualModalOpen(false)}
      />

      <AppleWalletCalloutModal
        open={appleWalletModalOpen}
        onClose={() => setAppleWalletModalOpen(false)}
      />

      <EditAccountModal
        account={settingsAccount}
        open={settingsAccount !== null}
        onClose={() => setSettingsAccount(null)}
      />
    </ViewShell>
  );
}
