import { Badge, Box, Button, Divider, Group, Text } from "@mantine/core";
import { IconRotate } from "@tabler/icons-react";

type CutoffDividerProps = {
  cutoffDate: string;
  historyImportCount: number;
  isCustom: boolean;
  onReset: () => void;
};

export function CutoffDivider({
  cutoffDate,
  historyImportCount,
  isCustom,
  onReset,
}: CutoffDividerProps) {
  return (
    <Box py="xs">
      <Divider
        size="sm"
        labelPosition="center"
        label={
          <Group gap="xs" wrap="wrap" justify="center">
            <Badge variant="filled" size="sm">
              Cutoff: {cutoffDate}
            </Badge>
            <Text size="xs" fw={600}>
              {historyImportCount.toLocaleString()} older{" "}
              {historyImportCount === 1 ? "transaction" : "transactions"} to
              import (+ History)
            </Text>
            {isCustom ? (
              <Button
                size="compact-xs"
                variant="default"
                leftSection={<IconRotate size={12} />}
                onClick={onReset}
              >
                Reset
              </Button>
            ) : null}
          </Group>
        }
      />
    </Box>
  );
}
