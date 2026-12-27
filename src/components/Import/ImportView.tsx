import {
  Badge,
  Box,
  Button,
  Group,
  Paper,
  Stack,
  Stepper,
  Text,
} from "@mantine/core";
import {
  IconHistory,
  IconListDetails,
  IconRestore,
} from "@tabler/icons-react";
import { useMemo, useReducer, useState } from "react";
import type { SignPolarity } from "../../models/csvImport.js";
import { ViewShell } from "../shared/ViewShell.js";
import { AccountMappingStep } from "./AccountMappingStep/AccountMappingStep.js";
import { buildCommitPlans, deriveAccountDiff } from "./buildDiffView.js";
import { CategoryMappingStep } from "./CategoryMappingStep/CategoryMappingStep.js";
import { CommitSummaryStep } from "./CommitSummaryStep/CommitSummaryStep.js";
import { createInitialDraft, importDraftReducer } from "./importDraft.js";
import { ImportHistoryDrawer } from "./ImportHistoryDrawer/ImportHistoryDrawer.js";
import { computeImportPreview } from "./mock/mockMatcherEngine.js";
import { useImportSandboxStore } from "./mock/useImportSandboxStore.js";
import { MockLedgerDrawer } from "./MockLedgerDrawer.js";
import { ReviewDiffStep } from "./ReviewDiffStep/ReviewDiffStep.js";
import { UploadColumnsStep } from "./UploadColumnsStep/UploadColumnsStep.js";

export default function ImportView() {
  const accounts = useImportSandboxStore((s) => s.accounts);
  const categories = useImportSandboxStore((s) => s.categories);
  const transactions = useImportSandboxStore((s) => s.transactions);
  const batches = useImportSandboxStore((s) => s.batches);
  const links = useImportSandboxStore((s) => s.links);
  const dbVersion = useImportSandboxStore((s) => s.dbVersion);
  const createManualAccount = useImportSandboxStore(
    (s) => s.createManualAccount,
  );
  const createCategory = useImportSandboxStore((s) => s.createCategory);
  const commitImport = useImportSandboxStore((s) => s.commitImport);
  const rollbackBatch = useImportSandboxStore((s) => s.rollbackBatch);
  const simulateBackgroundSync = useImportSandboxStore(
    (s) => s.simulateBackgroundSync,
  );
  const resetSandbox = useImportSandboxStore((s) => s.resetSandbox);

  const [draft, dispatch] = useReducer(
    importDraftReducer,
    undefined,
    createInitialDraft,
  );
  const [historyOpen, setHistoryOpen] = useState(false);
  const [ledgerOpen, setLedgerOpen] = useState(false);

  const hasCategoryStep = Boolean(draft.columnMapping.categoryColumn);

  const runPreview = (opts?: {
    preserveOverrides?: boolean;
    accountMappingsOverride?: typeof draft.accountMappings;
  }) => {
    const storeState = useImportSandboxStore.getState();
    const preview = computeImportPreview({
      csvText: draft.csvText,
      columnMapping: draft.columnMapping,
      accountMappings: opts?.accountMappingsOverride ?? draft.accountMappings,
      categoryMappings: draft.categoryMappings,
      options: {
        maxDateWindowDays: draft.maxDateWindowDays,
        overwriteExistingCategories: draft.overwriteExistingCategories,
      },
      accounts: storeState.accounts,
      transactions: storeState.transactions,
      links: storeState.links,
      dbVersion: storeState.dbVersion,
    });
    dispatch({
      type: "SET_PREVIEW",
      preview,
      preserveOverrides: opts?.preserveOverrides,
    });
  };

  const derivedAccounts = useMemo(() => {
    if (!draft.preview) return [];
    return draft.preview.accounts.map((accPreview) =>
      deriveAccountDiff(accPreview, {
        cutoffOverride: draft.cutoffOverrides[accPreview.accountId],
        overwriteExistingCategories: draft.overwriteExistingCategories,
        rowOverrides: draft.rowOverrides,
        splitOverrides: draft.splitOverrides,
      }),
    );
  }, [
    draft.preview,
    draft.cutoffOverrides,
    draft.overwriteExistingCategories,
    draft.rowOverrides,
    draft.splitOverrides,
  ]);

  const commitPlans = useMemo(
    () => buildCommitPlans(derivedAccounts, draft.accountMappings),
    [derivedAccounts, draft.accountMappings],
  );

  const handleFlipPolarity = (accountId: string, nextPolarity: SignPolarity) => {
    const updatedMappings = draft.accountMappings.map((m) =>
      m.targetAccountId === accountId
        ? { ...m, signPolarity: nextPolarity }
        : m,
    );
    dispatch({
      type: "SET_ACCOUNT_POLARITY",
      targetAccountId: accountId,
      polarity: nextPolarity,
    });
    runPreview({
      preserveOverrides: false,
      accountMappingsOverride: updatedMappings,
    });
  };

  const handleCommit = () => {
    if (!draft.preview) return;
    const result = commitImport({
      filename: draft.filename,
      expectedStateHash: draft.preview.stateHash,
      plans: commitPlans,
    });
    if (!result.ok) {
      dispatch({ type: "SET_COMMIT_CONFLICT", message: result.message });
      return;
    }
    dispatch({ type: "SET_COMMITTED_BATCH", batch: result.batch });
  };

  const handleRollback = (batchId: string) => {
    rollbackBatch(batchId);
    if (draft.committedBatch?.id === batchId) {
      dispatch({ type: "MARK_COMMITTED_ROLLED_BACK" });
    }
  };

  const handleResetDemo = () => {
    resetSandbox();
    dispatch({ type: "RESET_WIZARD" });
  };

  const goFromStep1ToStep2 = () => {
    dispatch({ type: "SYNC_ACCOUNTS", accounts });
    dispatch({ type: "SET_STEP", step: 1 });
  };

  const goFromStep2Next = () => {
    if (hasCategoryStep) {
      dispatch({ type: "SYNC_CATEGORIES", categories });
      dispatch({ type: "SET_STEP", step: 2 });
    } else {
      runPreview({ preserveOverrides: false });
      dispatch({ type: "SET_STEP", step: 3 });
    }
  };

  const goFromStep3ToStep4 = () => {
    runPreview({ preserveOverrides: false });
    dispatch({ type: "SET_STEP", step: 3 });
  };

  const goBackFromStep4 = () => {
    dispatch({ type: "SET_STEP", step: hasCategoryStep ? 2 : 1 });
  };

  const committedBatchCount = batches.filter(
    (b) => b.status === "committed",
  ).length;

  return (
    <ViewShell
      title="Import transactions"
      actions={
        <Group gap="xs" wrap="wrap">
          <Button
            size="xs"
            variant="default"
            leftSection={<IconListDetails size={15} />}
            onClick={() => setLedgerOpen(true)}
          >
            Mock ledger ({transactions.length})
          </Button>
          <Button
            size="xs"
            variant="default"
            leftSection={<IconHistory size={15} />}
            onClick={() => setHistoryOpen(true)}
          >
            Import history ({committedBatchCount})
          </Button>
          <Button
            size="xs"
            variant="default"
            leftSection={<IconRestore size={15} />}
            onClick={handleResetDemo}
          >
            Reset demo
          </Button>
        </Group>
      }
    >
      <Box style={{ flex: 1, minHeight: 0, overflow: "auto", paddingBottom: 24 }}>
        <Stack gap="md">
          <Paper withBorder radius="md" px="md" py="xs">
            <Group justify="space-between" align="center" wrap="wrap" gap="xs">
              <Group gap="xs" wrap="wrap">
                <Badge variant="outline" size="xs">
                  Interactive UI mock
                </Badge>
                <Text size="xs">
                  Running with in-memory accounts ({accounts.length}), categories
                  ({categories.filter((c) => !c.isParent).length}), and synced
                  transactions ({transactions.length}) — rev {dbVersion} ·{" "}
                  {links.length} CSV links.
                </Text>
              </Group>
            </Group>
          </Paper>

          <Paper withBorder radius="md" p="md">
            <Box visibleFrom="sm">
              <Stepper
                active={draft.step}
                size="sm"
                allowNextStepsSelect={false}
              >
                <Stepper.Step label="Upload & columns" description="Parse CSV" />
                <Stepper.Step label="Accounts" description="Map targets" />
                <Stepper.Step
                  label="Categories"
                  description={hasCategoryStep ? "Map categories" : "Skipped"}
                />
                <Stepper.Step label="Review & cutoff" description="Diff timeline" />
                <Stepper.Step label="Commit" description="Summary" />
              </Stepper>
            </Box>
            <Group hiddenFrom="sm" justify="space-between" align="center">
              <Text size="sm" fw={600}>
                {[
                  "Upload & map columns",
                  "Map accounts",
                  "Map categories",
                  "Review & cutoff",
                  "Summary & commit",
                ][draft.step]}
              </Text>
              <Badge variant="outline" size="sm">
                Step {draft.step + 1} of 5
              </Badge>
            </Group>
          </Paper>

          {draft.step === 0 ? (
            <UploadColumnsStep
              filename={draft.filename}
              fileSizeBytes={draft.fileSizeBytes}
              csvText={draft.csvText}
              activePresetId={draft.activePresetId}
              columnMapping={draft.columnMapping}
              onLoadCsv={(payload) => dispatch({ type: "LOAD_CSV", ...payload })}
              onUpdateColumnMapping={(patch) =>
                dispatch({ type: "UPDATE_COLUMN_MAPPING", patch })
              }
              onReparseHeaders={(opts) =>
                dispatch({ type: "REPARSE_HEADERS", ...opts })
              }
              onNext={goFromStep1ToStep2}
            />
          ) : null}

          {draft.step === 1 ? (
            <AccountMappingStep
              csvText={draft.csvText}
              columnMapping={draft.columnMapping}
              accountMappings={draft.accountMappings}
              accounts={accounts}
              onUpdateAccountMapping={(csvAccountName, patch) =>
                dispatch({
                  type: "UPDATE_ACCOUNT_MAPPING",
                  csvAccountName,
                  patch,
                })
              }
              onCreateAccount={createManualAccount}
              onBack={() => dispatch({ type: "SET_STEP", step: 0 })}
              onNext={goFromStep2Next}
              hasCategoryStep={hasCategoryStep}
            />
          ) : null}

          {draft.step === 2 ? (
            <CategoryMappingStep
              csvText={draft.csvText}
              columnMapping={draft.columnMapping}
              accountMappings={draft.accountMappings}
              accounts={accounts}
              categoryMappings={draft.categoryMappings}
              categories={categories}
              onUpdateCategoryMapping={(csvCategoryName, patch) =>
                dispatch({
                  type: "UPDATE_CATEGORY_MAPPING",
                  csvCategoryName,
                  patch,
                })
              }
              onBulkUnmapped={(action) =>
                dispatch({ type: "BULK_UNMAPPED_CATEGORIES", action })
              }
              onCreateCategory={createCategory}
              onBack={() => dispatch({ type: "SET_STEP", step: 1 })}
              onNext={goFromStep3ToStep4}
            />
          ) : null}

          {draft.step === 3 && draft.preview ? (
            <ReviewDiffStep
              preview={draft.preview}
              derivedAccounts={derivedAccounts}
              activeAccountId={draft.activeAccountId}
              diffFilter={draft.diffFilter}
              overwriteExistingCategories={draft.overwriteExistingCategories}
              categories={categories}
              onSelectAccount={(accountId) =>
                dispatch({ type: "SET_ACTIVE_ACCOUNT", accountId })
              }
              onSetFilter={(filter) =>
                dispatch({ type: "SET_DIFF_FILTER", filter })
              }
              onSetOverwriteCategories={(overwrite) =>
                dispatch({ type: "SET_OVERWRITE_CATEGORIES", overwrite })
              }
              onFlipPolarity={handleFlipPolarity}
              onSetCutoff={(accountId, cutoffDate) =>
                dispatch({
                  type: "SET_CUTOFF_OVERRIDE",
                  accountId,
                  cutoffDate,
                })
              }
              onResetCutoff={(accountId) =>
                dispatch({ type: "RESET_CUTOFF_OVERRIDE", accountId })
              }
              onSetRowOverride={(override) =>
                dispatch({ type: "SET_ROW_OVERRIDE", override })
              }
              onClearRowOverride={(csvRowIndex) =>
                dispatch({ type: "CLEAR_ROW_OVERRIDE", csvRowIndex })
              }
              onSetSplitOverride={(override) =>
                dispatch({ type: "SET_SPLIT_OVERRIDE", override })
              }
              onBack={goBackFromStep4}
              onNext={() => dispatch({ type: "SET_STEP", step: 4 })}
            />
          ) : null}

          {draft.step === 4 ? (
            <CommitSummaryStep
              filename={draft.filename}
              derivedAccounts={derivedAccounts}
              plans={commitPlans}
              commitConflictError={draft.commitConflictError}
              committedBatch={draft.committedBatch}
              onCommit={handleCommit}
              onRefreshPreview={() => runPreview({ preserveOverrides: true })}
              onSimulateConcurrentSync={() => {
                simulateBackgroundSync();
              }}
              onRollbackBatch={handleRollback}
              onStartAnother={() => dispatch({ type: "RESET_WIZARD" })}
              onOpenLedger={() => setLedgerOpen(true)}
              onBack={() => dispatch({ type: "SET_STEP", step: 3 })}
            />
          ) : null}
        </Stack>
      </Box>

      <ImportHistoryDrawer
        open={historyOpen}
        batches={batches}
        onClose={() => setHistoryOpen(false)}
        onRollbackBatch={handleRollback}
      />

      <MockLedgerDrawer
        open={ledgerOpen}
        accounts={accounts}
        categories={categories}
        transactions={transactions}
        onClose={() => setLedgerOpen(false)}
      />
    </ViewShell>
  );
}
