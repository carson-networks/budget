import { Select, type ComboboxData } from "@mantine/core";

type ParentCategoryFieldProps = {
  parentOptions: ComboboxData;
  parentCategoryId: string | null;
  onParentChange: (value: string | null) => void;
  disabled?: boolean;
  description?: string;
};

export function ParentCategoryField({
  parentOptions,
  parentCategoryId,
  onParentChange,
  disabled,
  description,
}: ParentCategoryFieldProps) {
  return (
    <Select
      label="Parent category"
      placeholder="None (top level)"
      description={description}
      disabled={disabled}
      clearable
      data={parentOptions}
      value={parentCategoryId}
      onChange={onParentChange}
      comboboxProps={{ withinPortal: true }}
    />
  );
}
