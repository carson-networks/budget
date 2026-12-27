import { Menu } from "@mantine/core";
import { HeaderCreateButton } from "../../shared/HeaderCreateButton.js";

type AddAccountMenuProps = {
  onManualOpen: () => void;
  /** Fires when the + control is pressed (menu opening). Use to prefetch Plaid link token. */
  onAddAccountMenuOpen?: () => void;
  onConnectBankOpen?: () => void;
  onAppleWalletOpen?: () => void;
  onImportCsvOpen?: () => void;
};

export function AddAccountMenu({
  onManualOpen,
  onAddAccountMenuOpen,
  onConnectBankOpen,
  onAppleWalletOpen,
  onImportCsvOpen,
}: AddAccountMenuProps) {
  return (
    <Menu shadow="md" width={260} position="bottom-end" withinPortal>
      <Menu.Target>
        <HeaderCreateButton
          label="Add account"
          onClick={() => onAddAccountMenuOpen?.()}
        />
      </Menu.Target>
      <Menu.Dropdown>
        <Menu.Item onClick={onManualOpen}>Add manual account</Menu.Item>
        <Menu.Item onClick={() => onConnectBankOpen?.()}>
          Connect bank (Plaid)
        </Menu.Item>
        <Menu.Item onClick={() => onAppleWalletOpen?.()}>
          Apple Card, Cash or Savings
        </Menu.Item>
        <Menu.Item onClick={() => onImportCsvOpen?.()}>
          Import CSV
        </Menu.Item>
      </Menu.Dropdown>
    </Menu>
  );
}
