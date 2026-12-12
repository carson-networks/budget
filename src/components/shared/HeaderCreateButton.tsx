import { ActionIcon, Button } from "@mantine/core";
import { useMediaQuery } from "@mantine/hooks";
import { IconPlus } from "@tabler/icons-react";
import { forwardRef, type ComponentPropsWithoutRef } from "react";

const MOBILE_MAX = "(max-width: 47.99em)";

type HeaderCreateButtonProps = {
  label: string;
} & Omit<ComponentPropsWithoutRef<"button">, "children" | "color">;

export const HeaderCreateButton = forwardRef<
  HTMLButtonElement,
  HeaderCreateButtonProps
>(function HeaderCreateButton({ label, ...rest }, ref) {
  const isMobile = useMediaQuery(MOBILE_MAX);

  if (isMobile) {
    return (
      <ActionIcon
        ref={ref}
        size="md"
        color="brand"
        aria-label={label}
        {...rest}
      >
        <IconPlus size={18} />
      </ActionIcon>
    );
  }

  return (
    <Button
      ref={ref}
      size="xs"
      color="brand"
      leftSection={<IconPlus size={15} />}
      {...rest}
    >
      {label}
    </Button>
  );
});
