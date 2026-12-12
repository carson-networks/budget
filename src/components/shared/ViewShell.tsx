import { Box, Group, Title, type TitleProps } from "@mantine/core";
import type { ReactNode } from "react";

type ViewShellProps = {
  title: string;
  actions?: ReactNode;
  children: ReactNode;
  titleProps?: Partial<TitleProps>;
};

export function ViewShell({
  title,
  actions,
  children,
  titleProps,
}: ViewShellProps) {
  return (
    <Box
      style={{
        flex: 1,
        minHeight: 0,
        display: "flex",
        flexDirection: "column",
      }}
    >
      <Group justify="space-between" align="center" mb="md" wrap="nowrap">
        <Title order={4} c="dimmed" {...titleProps}>
          {title}
        </Title>
        {actions}
      </Group>
      {children}
    </Box>
  );
}
