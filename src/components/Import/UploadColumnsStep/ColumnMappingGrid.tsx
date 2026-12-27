import {
  Paper,
  Select,
  SimpleGrid,
  Stack,
  Text,
  Title,
} from "@mantine/core";
import type { ColumnMapping } from "../../../models/csvImport.js";

type ColumnMappingGridProps = {
  headers: readonly string[];
  mapping: ColumnMapping;
  onChange: (patch: Partial<ColumnMapping>) => void;
};

export function ColumnMappingGrid({
  headers,
  mapping,
  onChange,
}: ColumnMappingGridProps) {
  const options = headers.map((header) => ({
    value: header,
    label: header,
  }));

  const unmappedCount = headers.filter(
    (h) =>
      h !== mapping.dateColumn &&
      h !== mapping.amountColumn &&
      h !== mapping.debitColumn &&
      h !== mapping.creditColumn &&
      h !== mapping.nameColumn &&
      h !== mapping.merchantColumn &&
      h !== mapping.accountColumn &&
      h !== mapping.categoryColumn &&
      h !== mapping.externalIdColumn,
  ).length;

  return (
    <Paper withBorder radius="md" p="md">
      <Stack gap="md">
        <div>
          <Title order={5}>Map columns</Title>
          <Text size="sm">
            Match your CSV columns to transaction fields.
            {unmappedCount > 0
              ? ` ${unmappedCount} unmapped ${unmappedCount === 1 ? "column" : "columns"} will be ignored.`
              : ""}
          </Text>
        </div>

        <SimpleGrid cols={{ base: 1, sm: 2 }} spacing="md">
          <Select
            label="Date"
            placeholder="Select date column"
            required
            searchable
            clearable
            data={options}
            value={mapping.dateColumn || null}
            onChange={(v) => onChange({ dateColumn: v ?? "" })}
            comboboxProps={{ withinPortal: true }}
          />

          {mapping.amountMode === "single_signed" ? (
            <Select
              label="Amount"
              placeholder="Select signed amount column"
              required
              searchable
              clearable
              data={options}
              value={mapping.amountColumn || null}
              onChange={(v) => onChange({ amountColumn: v ?? "" })}
              comboboxProps={{ withinPortal: true }}
            />
          ) : (
            <>
              <Select
                label="Debit (money out)"
                placeholder="Select debit column"
                required
                searchable
                clearable
                data={options}
                value={mapping.debitColumn || null}
                onChange={(v) => onChange({ debitColumn: v ?? "" })}
                comboboxProps={{ withinPortal: true }}
              />
              <Select
                label="Credit (money in)"
                placeholder="Select credit column"
                required
                searchable
                clearable
                data={options}
                value={mapping.creditColumn || null}
                onChange={(v) => onChange({ creditColumn: v ?? "" })}
                comboboxProps={{ withinPortal: true }}
              />
            </>
          )}

          <Select
            label="Original statement / Description"
            placeholder="Select description column"
            required={!mapping.merchantColumn}
            searchable
            clearable
            data={options}
            value={mapping.nameColumn || null}
            onChange={(v) => onChange({ nameColumn: v ?? "" })}
            comboboxProps={{ withinPortal: true }}
          />

          <Select
            label="Merchant"
            placeholder="Optional cleaned merchant column"
            searchable
            clearable
            data={options}
            value={mapping.merchantColumn || null}
            onChange={(v) => onChange({ merchantColumn: v ?? "" })}
            comboboxProps={{ withinPortal: true }}
          />

          <Select
            label="Account"
            placeholder="Optional — leave blank for single-account CSV"
            searchable
            clearable
            data={options}
            value={mapping.accountColumn || null}
            onChange={(v) => onChange({ accountColumn: v ?? "" })}
            comboboxProps={{ withinPortal: true }}
          />

          <Select
            label="Category"
            placeholder="Optional — leave blank to skip category mapping"
            searchable
            clearable
            data={options}
            value={mapping.categoryColumn || null}
            onChange={(v) => onChange({ categoryColumn: v ?? "" })}
            comboboxProps={{ withinPortal: true }}
          />

          <Select
            label="Reference ID"
            placeholder="Optional stable source transaction ID"
            searchable
            clearable
            data={options}
            value={mapping.externalIdColumn || null}
            onChange={(v) => onChange({ externalIdColumn: v ?? "" })}
            comboboxProps={{ withinPortal: true }}
          />
        </SimpleGrid>
      </Stack>
    </Paper>
  );
}
