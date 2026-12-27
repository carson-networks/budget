import {
  Alert,
  Badge,
  Group,
  Paper,
  ScrollArea,
  Stack,
  Table,
  Text,
  Title,
} from "@mantine/core";
import { IconAlertTriangle } from "@tabler/icons-react";
import type { RowWarning } from "../../../models/csvImport.js";
import { formatSignedCurrency } from "../../../models";
import type { SamplePreviewRow } from "../csvParser.js";

type SamplePreviewTableProps = {
  samples: readonly SamplePreviewRow[];
  totalRows: number;
  warnings: readonly RowWarning[];
};

export function SamplePreviewTable({
  samples,
  totalRows,
  warnings,
}: SamplePreviewTableProps) {
  return (
    <Paper withBorder radius="md" p="md">
      <Stack gap="sm">
        <Group justify="space-between" align="center" wrap="wrap" gap="xs">
          <div>
            <Title order={5}>Live sample preview</Title>
            <Text size="sm">
              Showing first {samples.length} of {totalRows.toLocaleString()}{" "}
              parsed rows with normalized values.
            </Text>
          </div>
          {warnings.length > 0 ? (
            <Badge color="yellow" variant="outline">
              {warnings.length} row {warnings.length === 1 ? "warning" : "warnings"}
            </Badge>
          ) : (
            <Badge color="teal" variant="outline">
              All {totalRows.toLocaleString()} rows valid
            </Badge>
          )}
        </Group>

        {warnings.length > 0 ? (
          <Alert
            color="yellow"
            variant="outline"
            icon={<IconAlertTriangle size={16} />}
            title={`${warnings.length} ${warnings.length === 1 ? "row has" : "rows have"} parse issues`}
          >
            <Text size="sm">
              Malformed rows will be skipped during import. First issue on line{" "}
              {warnings[0].lineNumber}: {warnings[0].message}
            </Text>
          </Alert>
        ) : null}

        <ScrollArea>
          <Table
            horizontalSpacing="sm"
            verticalSpacing="xs"
            highlightOnHover
            style={{ minWidth: 640 }}
          >
            <Table.Thead>
              <Table.Tr>
                <Table.Th>Line</Table.Th>
                <Table.Th>Date</Table.Th>
                <Table.Th>Description</Table.Th>
                <Table.Th>Merchant</Table.Th>
                <Table.Th>Account</Table.Th>
                <Table.Th>Category</Table.Th>
                <Table.Th ta="right">Amount</Table.Th>
              </Table.Tr>
            </Table.Thead>
            <Table.Tbody>
              {samples.map((row) => (
                <Table.Tr key={row.lineNumber}>
                  <Table.Td>
                    <Text size="xs" style={{ whiteSpace: "nowrap" }}>
                      #{row.lineNumber}
                    </Text>
                  </Table.Td>
                  <Table.Td>
                    <Text
                      size="sm"
                      c={row.dateValid ? undefined : "red"}
                      style={{ whiteSpace: "nowrap" }}
                    >
                      {row.date || "—"}
                    </Text>
                  </Table.Td>
                  <Table.Td>
                    <Text size="sm" lineClamp={1}>
                      {row.name || "—"}
                    </Text>
                  </Table.Td>
                  <Table.Td>
                    <Text size="sm" lineClamp={1}>
                      {row.merchant || "—"}
                    </Text>
                  </Table.Td>
                  <Table.Td>
                    <Text size="sm" lineClamp={1}>
                      {row.account || "—"}
                    </Text>
                  </Table.Td>
                  <Table.Td>
                    <Text size="sm" lineClamp={1}>
                      {row.category || "—"}
                    </Text>
                  </Table.Td>
                  <Table.Td ta="right">
                    <Text
                      size="sm"
                      fw={500}
                      c={
                        row.amountCents === null
                          ? "red"
                          : row.amountCents > 0
                            ? "teal"
                            : undefined
                      }
                      style={{
                        whiteSpace: "nowrap",
                        fontVariantNumeric: "tabular-nums",
                      }}
                    >
                      {row.amountCents !== null
                        ? formatSignedCurrency(row.amount)
                        : row.amount || "—"}
                    </Text>
                  </Table.Td>
                </Table.Tr>
              ))}
            </Table.Tbody>
          </Table>
        </ScrollArea>
      </Stack>
    </Paper>
  );
}
