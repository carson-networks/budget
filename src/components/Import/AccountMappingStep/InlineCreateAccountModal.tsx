import {
  Box,
  Button,
  Modal,
  Select,
  Stack,
  TextInput,
  Title,
} from "@mantine/core";
import { useState, type FormEvent } from "react";
import {
  AccountKind,
  truncateToTwoDecimals,
  type Account,
} from "../../../models";

type InlineCreateAccountModalProps = {
  open: boolean;
  initialName: string;
  onClose: () => void;
  onCreate: (input: {
    name: string;
    accountKind: AccountKind;
    subType: string;
    startingBalance: string;
  }) => Account;
};

export function InlineCreateAccountModal({
  open,
  initialName,
  onClose,
  onCreate,
}: InlineCreateAccountModalProps) {
  const [name, setName] = useState(initialName);
  const [kind, setKind] = useState<string>(String(AccountKind.Cash));
  const [subType, setSubType] = useState("Checking");
  const [startingBalance, setStartingBalance] = useState("0.00");
  const [submitted, setSubmitted] = useState(false);

  const isNameValid = name.trim().length > 0;
  const isSubTypeValid = subType.trim().length > 0;

  const handleSubmit = (e: FormEvent) => {
    e.preventDefault();
    setSubmitted(true);
    if (!isNameValid || !isSubTypeValid) return;

    onCreate({
      name: name.trim(),
      accountKind: Number(kind) as AccountKind,
      subType: subType.trim(),
      startingBalance: startingBalance.trim() || "0.00",
    });
    onClose();
  };

  return (
    <Modal
      opened={open}
      onClose={onClose}
      title={
        <Title order={4} component="span" fw={600}>
          New manual account
        </Title>
      }
      centered
      size={480}
    >
      <Box component="form" onSubmit={handleSubmit}>
        <Stack gap="md">
          <TextInput
            label="Account name"
            placeholder="e.g. Legacy Savings"
            value={name}
            onChange={(e) => setName(e.currentTarget.value)}
            error={submitted && !isNameValid ? "Account name is required" : null}
            required
            autoFocus
          />

          <Select
            label="Type"
            placeholder="Select account type"
            value={kind}
            onChange={(v) => setKind(v ?? String(AccountKind.Cash))}
            data={[
              { value: String(AccountKind.Cash), label: "Cash" },
              {
                value: String(AccountKind.CreditCards),
                label: "Credit Cards",
              },
            ]}
            required
            comboboxProps={{ withinPortal: true }}
          />

          <TextInput
            label="Sub type"
            placeholder="e.g. Checking, Savings, Credit Card"
            value={subType}
            onChange={(e) => setSubType(e.currentTarget.value)}
            error={
              submitted && !isSubTypeValid ? "Sub type is required" : null
            }
            required
          />

          <TextInput
            label="Starting balance"
            leftSection="$"
            placeholder="0.00"
            description="Current or starting balance (optional — defaults to 0.00)"
            value={startingBalance}
            onChange={(e) =>
              setStartingBalance(truncateToTwoDecimals(e.currentTarget.value))
            }
          />

          <Button type="submit" fullWidth>
            Create and select account
          </Button>
        </Stack>
      </Box>
    </Modal>
  );
}
