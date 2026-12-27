import {
  Box,
  Button,
  Modal,
  Select,
  Stack,
  TextInput,
  Title,
} from "@mantine/core";
import { useMemo, useState, type FormEvent } from "react";
import { CategoryKind, type Category } from "../../../models";

type InlineCreateCategoryModalProps = {
  open: boolean;
  initialName: string;
  initialKind: CategoryKind;
  categories: readonly Category[];
  onClose: () => void;
  onCreate: (input: {
    name: string;
    categoryKind: CategoryKind;
    parentCategoryId?: string;
  }) => Category;
};

export function InlineCreateCategoryModal({
  open,
  initialName,
  initialKind,
  categories,
  onClose,
  onCreate,
}: InlineCreateCategoryModalProps) {
  const [name, setName] = useState(initialName);
  const [kind, setKind] = useState<string>(String(initialKind));
  const [parentId, setParentId] = useState<string | null>(null);
  const [submitted, setSubmitted] = useState(false);

  const parentOptions = useMemo(
    () =>
      categories
        .filter(
          (c) =>
            c.isParent &&
            !c.isDisabled &&
            String(c.categoryKind) === kind,
        )
        .sort((a, b) => a.name.localeCompare(b.name))
        .map((c) => ({ value: c.id, label: c.name })),
    [categories, kind],
  );

  const isNameValid = name.trim().length > 0;

  const handleSubmit = (e: FormEvent) => {
    e.preventDefault();
    setSubmitted(true);
    if (!isNameValid) return;

    onCreate({
      name: name.trim(),
      categoryKind: Number(kind) as CategoryKind,
      parentCategoryId: parentId ?? undefined,
    });
    onClose();
  };

  return (
    <Modal
      opened={open}
      onClose={onClose}
      title={
        <Title order={4} component="span" fw={600}>
          New category
        </Title>
      }
      centered
      size={440}
    >
      <Box component="form" onSubmit={handleSubmit}>
        <Stack gap="md">
          <TextInput
            label="Category name"
            placeholder="e.g. Auto Maintenance"
            value={name}
            onChange={(e) => setName(e.currentTarget.value)}
            error={
              submitted && !isNameValid ? "Category name is required" : null
            }
            required
            autoFocus
          />

          <Select
            label="Category type"
            placeholder="Select type"
            value={kind}
            onChange={(v) => {
              setKind(v ?? String(CategoryKind.Expense));
              setParentId(null);
            }}
            data={[
              { value: String(CategoryKind.Expense), label: "Expense" },
              { value: String(CategoryKind.Income), label: "Income" },
            ]}
            required
            comboboxProps={{ withinPortal: true }}
          />

          <Select
            label="Parent group"
            placeholder="Optional parent category"
            clearable
            searchable
            data={parentOptions}
            value={parentId}
            onChange={setParentId}
            comboboxProps={{ withinPortal: true }}
          />

          <Button type="submit" fullWidth>
            Create and select category
          </Button>
        </Stack>
      </Box>
    </Modal>
  );
}
