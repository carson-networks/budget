import {
  Alert,
  Badge,
  Box,
  Button,
  Checkbox,
  Collapse,
  FileButton,
  Group,
  NumberInput,
  Paper,
  SegmentedControl,
  Select,
  SimpleGrid,
  Stack,
  Text,
  Title,
} from "@mantine/core";
import {
  IconAlertTriangle,
  IconChevronDown,
  IconChevronUp,
  IconDownload,
  IconFileSpreadsheet,
  IconSettings,
  IconUpload,
} from "@tabler/icons-react";
import { useMemo, useState, type DragEvent } from "react";
import type {
  AmountMode,
  ColumnMapping,
  DateFormatOption,
  Delimiter,
} from "../../../models/csvImport.js";
import {
  buildSamplePreview,
  isColumnMappingReady,
  parseCsvTable,
} from "../csvParser.js";
import { SAMPLE_CSV_PRESETS, type SampleCsvPreset } from "../mock/sampleCsvPresets.js";
import { ColumnMappingGrid } from "./ColumnMappingGrid.js";
import { SamplePreviewTable } from "./SamplePreviewTable.js";

type UploadColumnsStepProps = {
  filename: string;
  fileSizeBytes: number;
  csvText: string;
  activePresetId: string | null;
  columnMapping: ColumnMapping;
  onLoadCsv: (payload: {
    filename: string;
    fileSizeBytes: number;
    csvText: string;
    presetId: string | null;
  }) => void;
  onUpdateColumnMapping: (patch: Partial<ColumnMapping>) => void;
  onReparseHeaders: (opts: {
    delimiter: Delimiter;
    skipRows: number;
    hasHeader: boolean;
  }) => void;
  onNext: () => void;
};

function formatFileSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function UploadColumnsStep({
  filename,
  fileSizeBytes,
  csvText,
  activePresetId,
  columnMapping,
  onLoadCsv,
  onUpdateColumnMapping,
  onReparseHeaders,
  onNext,
}: UploadColumnsStepProps) {
  const [isDragging, setIsDragging] = useState(false);
  const [uploadError, setUploadError] = useState<string | null>(null);
  const [formatOpen, setFormatOpen] = useState(false);

  const table = useMemo(
    () =>
      csvText
        ? parseCsvTable(csvText, {
            delimiter: columnMapping.delimiter,
            skipRows: columnMapping.skipRows,
            hasHeader: columnMapping.hasHeader,
          })
        : null,
    [
      csvText,
      columnMapping.delimiter,
      columnMapping.skipRows,
      columnMapping.hasHeader,
    ],
  );

  const preview = useMemo(
    () => (table ? buildSamplePreview(table, columnMapping, 5) : null),
    [table, columnMapping],
  );

  const canProceed =
    Boolean(csvText) &&
    (table?.totalDataRows ?? 0) > 0 &&
    isColumnMappingReady(columnMapping);

  const handleFile = (file: File | null) => {
    if (!file) return;
    if (file.size > 20 * 1024 * 1024) {
      setUploadError("CSV file exceeds the 20 MB maximum upload size.");
      return;
    }
    setUploadError(null);
    const reader = new FileReader();
    reader.onload = () => {
      const content = typeof reader.result === "string" ? reader.result : "";
      if (!content.trim()) {
        setUploadError("The selected CSV file is empty.");
        return;
      }
      onLoadCsv({
        filename: file.name,
        fileSizeBytes: file.size,
        csvText: content,
        presetId: null,
      });
    };
    reader.onerror = () => {
      setUploadError("Could not read the selected file.");
    };
    reader.readAsText(file);
  };

  const handleDrop = (e: DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    setIsDragging(false);
    const dropped = e.dataTransfer.files?.[0] ?? null;
    handleFile(dropped);
  };

  const handleLoadPreset = (preset: SampleCsvPreset) => {
    const content = preset.buildCsv();
    setUploadError(null);
    onLoadCsv({
      filename: preset.filename,
      fileSizeBytes: new Blob([content]).size,
      csvText: content,
      presetId: preset.id,
    });
  };

  const handleDownloadPreset = (preset: SampleCsvPreset) => {
    const content = preset.buildCsv();
    const blob = new Blob([content], { type: "text/csv;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = preset.filename;
    anchor.click();
    URL.revokeObjectURL(url);
  };

  return (
    <Stack gap="md">
      {uploadError ? (
        <Alert
          color="red"
          variant="outline"
          title="Could not load CSV"
          withCloseButton
          onClose={() => setUploadError(null)}
        >
          {uploadError}
        </Alert>
      ) : null}

      {/* File Drop Target */}
      <Paper
        withBorder
        radius="md"
        p="lg"
        onDragOver={(e) => {
          e.preventDefault();
          setIsDragging(true);
        }}
        onDragLeave={() => setIsDragging(false)}
        onDrop={handleDrop}
        style={{
          borderStyle: "dashed",
          borderWidth: 2,
          borderColor: isDragging
            ? "var(--mantine-color-brand-5)"
            : "var(--mantine-color-default-border)",
          transition: "border-color 120ms ease",
        }}
      >
        {csvText ? (
          <Group justify="space-between" align="center" wrap="wrap" gap="sm">
            <Group gap="sm" wrap="nowrap">
              <IconFileSpreadsheet size={28} />
              <div>
                <Group gap="xs" wrap="wrap">
                  <Text fw={600} size="sm">
                    {filename}
                  </Text>
                  {activePresetId ? (
                    <Badge variant="outline" size="xs">
                      Sample preset
                    </Badge>
                  ) : null}
                </Group>
                <Text size="xs">
                  {formatFileSize(fileSizeBytes)} ·{" "}
                  {(table?.totalDataRows ?? 0).toLocaleString()} data{" "}
                  {(table?.totalDataRows ?? 0) === 1 ? "row" : "rows"} ·{" "}
                  {table?.headers.length ?? 0} columns
                </Text>
              </div>
            </Group>

            <FileButton onChange={handleFile} accept=".csv,text/csv">
              {(props) => (
                <Button
                  {...props}
                  variant="default"
                  size="sm"
                  leftSection={<IconUpload size={15} />}
                >
                  Replace file
                </Button>
              )}
            </FileButton>
          </Group>
        ) : (
          <Stack align="center" gap="xs" py="sm">
            <IconUpload size={32} />
            <Title order={5}>Upload CSV file</Title>
            <Text size="sm" ta="center">
              Drag and drop any transaction CSV export here, or browse your
              computer (up to 20 MB).
            </Text>
            <FileButton onChange={handleFile} accept=".csv,text/csv">
              {(props) => (
                <Button
                  {...props}
                  variant="default"
                  mt="xs"
                  leftSection={<IconUpload size={16} />}
                >
                  Choose CSV file
                </Button>
              )}
            </FileButton>
          </Stack>
        )}
      </Paper>

      {/* Interactive Sample CSV Presets */}
      <Paper withBorder radius="md" p="md">
        <Stack gap="sm">
          <Group justify="space-between" align="center" wrap="wrap" gap="xs">
            <div>
              <Title order={5}>Sample datasets</Title>
              <Text size="sm">
                Load a sample CSV immediately to explore matching, splits,
                cutoffs, and rollbacks—or download one to edit and re-upload.
              </Text>
            </div>
          </Group>
          <SimpleGrid cols={{ base: 1, md: 3 }} spacing="sm">
            {SAMPLE_CSV_PRESETS.map((preset) => {
              const isSelected = activePresetId === preset.id;
              return (
                <Paper
                  key={preset.id}
                  withBorder
                  radius="md"
                  p="sm"
                  style={{
                    borderColor: isSelected
                      ? "var(--mantine-color-brand-5)"
                      : undefined,
                    display: "flex",
                    flexDirection: "column",
                    justifyContent: "space-between",
                    gap: "var(--mantine-spacing-xs)",
                  }}
                >
                  <Stack gap={4}>
                    <Group justify="space-between" align="flex-start" gap="xs">
                      <Text fw={600} size="sm">
                        {preset.title}
                      </Text>
                      <Badge
                        variant={isSelected ? "filled" : "outline"}
                        size="xs"
                      >
                        {preset.badge}
                      </Badge>
                    </Group>
                    <Text size="xs">{preset.description}</Text>
                  </Stack>
                  <Group gap="xs" mt="xs">
                    <Button
                      size="xs"
                      variant="default"
                      onClick={() => handleLoadPreset(preset)}
                    >
                      {isSelected ? "Reload sample" : "Load sample"}
                    </Button>
                    <Button
                      size="xs"
                      variant="default"
                      leftSection={<IconDownload size={13} />}
                      onClick={() => handleDownloadPreset(preset)}
                    >
                      Download
                    </Button>
                  </Group>
                </Paper>
              );
            })}
          </SimpleGrid>
        </Stack>
      </Paper>

      {table && preview ? (
        <>
          {/* Ambiguous date format warning */}
          {columnMapping.dateFormat === "auto" &&
          preview.detectedDate.ambiguous ? (
            <Alert
              color="yellow"
              variant="outline"
              icon={<IconAlertTriangle size={16} />}
              title="Date format is ambiguous"
            >
              <Group justify="space-between" align="center" wrap="wrap" gap="sm">
                <Text size="sm">
                  All sampled dates could be either MM/DD/YYYY or DD/MM/YYYY.
                  Defaulting to {preview.detectedDate.format}. Confirm your
                  file&apos;s format below.
                </Text>
                <Select
                  aria-label="Confirm date format"
                  size="xs"
                  w={170}
                  value={columnMapping.dateFormat}
                  onChange={(v) =>
                    onUpdateColumnMapping({
                      dateFormat: (v as DateFormatOption) ?? "auto",
                    })
                  }
                  data={[
                    {
                      value: "auto",
                      label: `Auto (${preview.detectedDate.format})`,
                    },
                    { value: "MM/DD/YYYY", label: "MM/DD/YYYY" },
                    { value: "DD/MM/YYYY", label: "DD/MM/YYYY" },
                    { value: "YYYY-MM-DD", label: "YYYY-MM-DD" },
                    { value: "YYYY/MM/DD", label: "YYYY/MM/DD" },
                    { value: "MMM D, YYYY", label: "MMM D, YYYY" },
                  ]}
                  comboboxProps={{ withinPortal: true }}
                />
              </Group>
            </Alert>
          ) : null}

          {/* Collapsible Format Controls */}
          <Paper withBorder radius="md" p="md">
            <Stack gap="sm">
              <Group justify="space-between" align="center" wrap="wrap" gap="xs">
                <Group gap="xs">
                  <IconSettings size={16} />
                  <Text fw={600} size="sm">
                    File format & amount mode
                  </Text>
                  <Badge variant="outline" size="xs">
                    {columnMapping.delimiter === ","
                      ? "Comma"
                      : columnMapping.delimiter === ";"
                        ? "Semicolon"
                        : "Tab"}
                  </Badge>
                  <Badge variant="outline" size="xs">
                    {columnMapping.dateFormat === "auto"
                      ? `Date: ${preview.detectedDate.format}`
                      : `Date: ${columnMapping.dateFormat}`}
                  </Badge>
                </Group>
                <Button
                  size="xs"
                  variant="default"
                  rightSection={
                    formatOpen ? (
                      <IconChevronUp size={14} />
                    ) : (
                      <IconChevronDown size={14} />
                    )
                  }
                  onClick={() => setFormatOpen((o) => !o)}
                >
                  {formatOpen ? "Hide options" : "Format options"}
                </Button>
              </Group>

              <Box>
                <Text size="xs" fw={500} mb={6}>
                  Amount mode
                </Text>
                <SegmentedControl
                  value={columnMapping.amountMode}
                  onChange={(v) =>
                    onUpdateColumnMapping({ amountMode: v as AmountMode })
                  }
                  data={[
                    {
                      value: "single_signed",
                      label: "Single amount column",
                    },
                    {
                      value: "debit_credit",
                      label: "Separate debit & credit",
                    },
                  ]}
                />
              </Box>

              <Collapse in={formatOpen}>
                <SimpleGrid cols={{ base: 1, sm: 3 }} spacing="md" pt="xs">
                  <Select
                    label="Delimiter"
                    value={columnMapping.delimiter}
                    onChange={(v) => {
                      const next = (v as Delimiter) ?? ",";
                      onReparseHeaders({
                        delimiter: next,
                        skipRows: columnMapping.skipRows,
                        hasHeader: columnMapping.hasHeader,
                      });
                    }}
                    data={[
                      { value: ",", label: "Comma (,)" },
                      { value: ";", label: "Semicolon (;)" },
                      { value: "\t", label: "Tab (\\t)" },
                    ]}
                    comboboxProps={{ withinPortal: true }}
                  />

                  <NumberInput
                    label="Skip preamble rows"
                    placeholder="0"
                    min={0}
                    max={50}
                    value={columnMapping.skipRows}
                    onChange={(v) => {
                      const next = typeof v === "number" ? v : 0;
                      onReparseHeaders({
                        delimiter: columnMapping.delimiter,
                        skipRows: Math.max(0, next),
                        hasHeader: columnMapping.hasHeader,
                      });
                    }}
                  />

                  <Select
                    label="Date format"
                    value={columnMapping.dateFormat}
                    onChange={(v) =>
                      onUpdateColumnMapping({
                        dateFormat: (v as DateFormatOption) ?? "auto",
                      })
                    }
                    data={[
                      {
                        value: "auto",
                        label: `Auto-detect (${preview.detectedDate.format})`,
                      },
                      { value: "YYYY-MM-DD", label: "YYYY-MM-DD" },
                      { value: "MM/DD/YYYY", label: "MM/DD/YYYY" },
                      { value: "DD/MM/YYYY", label: "DD/MM/YYYY" },
                      { value: "YYYY/MM/DD", label: "YYYY/MM/DD" },
                      { value: "MMM D, YYYY", label: "MMM D, YYYY" },
                    ]}
                    comboboxProps={{ withinPortal: true }}
                  />
                </SimpleGrid>

                <Checkbox
                  mt="sm"
                  label="First row after preamble contains column headers"
                  checked={columnMapping.hasHeader}
                  onChange={(e) =>
                    onReparseHeaders({
                      delimiter: columnMapping.delimiter,
                      skipRows: columnMapping.skipRows,
                      hasHeader: e.currentTarget.checked,
                    })
                  }
                />
              </Collapse>
            </Stack>
          </Paper>

          <ColumnMappingGrid
            headers={table.headers}
            mapping={columnMapping}
            onChange={onUpdateColumnMapping}
          />

          <SamplePreviewTable
            samples={preview.samples}
            totalRows={table.totalDataRows}
            warnings={preview.warnings}
          />
        </>
      ) : null}

      <Group justify="flex-end">
        <Button onClick={onNext} disabled={!canProceed}>
          Continue to map accounts
        </Button>
      </Group>
    </Stack>
  );
}
