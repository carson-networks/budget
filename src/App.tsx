import { ColorSchemeScript, MantineProvider } from "@mantine/core";
import { Route, Routes } from "react-router-dom";
import AppShell from "./components/AppShell/AppShell";
import AccountsView from "./components/Account/AccountsView/AccountsView";
import AccountTransactionsView from "./components/Account/AccountTransactionsView/AccountTransactionsView";
import BudgetCategoryTransactionsView from "./components/BudgetView/BudgetMonthView/BudgetCategoryTransactionsView";
import BudgetView from "./components/BudgetView/BudgetView";
import CategoriesView from "./components/Category/CategoriesView/CategoriesView";
import ApiKeysView from "./components/ApiKeys/ApiKeysView";
import ImportView from "./components/Import/ImportView";
import SettingsView from "./components/Settings/SettingsView";
import TransactionsView from "./components/TransactionsView/TransactionsView";
import { getStyleNonce } from "./cspNonce";
import { HomePage } from "./pages/HomePage";
import {
  preferenceToRootColorSchemeProps,
  useShellStore,
} from "./stores/shell/useShellStore";
import { theme } from "./theme";

function App() {
  const colorSchemePreference = useShellStore((s) => s.colorSchemePreference);
  const colorProps = preferenceToRootColorSchemeProps(colorSchemePreference);

  return (
    <>
      <ColorSchemeScript {...colorProps} />
      <MantineProvider
        theme={theme}
        getStyleNonce={getStyleNonce}
        {...colorProps}
      >
        <Routes>
          <Route path="/" element={<AppShell />}>
            <Route index element={<HomePage />} />
            <Route path="budget" element={<BudgetView />} />
            <Route
              path="budget/categories/:categoryId"
              element={<BudgetCategoryTransactionsView />}
            />
            <Route path="transactions" element={<TransactionsView />} />
            <Route path="accounts" element={<AccountsView />} />
            <Route
              path="accounts/:accountId"
              element={<AccountTransactionsView />}
            />
            <Route path="categories" element={<CategoriesView />} />
            <Route path="import" element={<ImportView />} />
            <Route path="api-keys" element={<ApiKeysView />} />
            <Route path="settings" element={<SettingsView />} />
          </Route>
        </Routes>
      </MantineProvider>
    </>
  );
}

export default App;
