import type { ReactNode } from "react";
import { Link } from "react-router-dom";
import { NavLink, rem, Tooltip } from "@mantine/core";

type SidebarNavItemBaseProps = {
  label: string;
  icon: ReactNode;
  active: boolean;
  onClick?: () => void;
  showLabels: boolean;
};

type SidebarNavItemProps =
  | (SidebarNavItemBaseProps & { asButton: true; to?: never })
  | (SidebarNavItemBaseProps & { asButton?: false; to: string });

export function SidebarNavItem(props: SidebarNavItemProps) {
  const { label, icon, active, onClick, showLabels } = props;
  const navLinkProps = {
    "aria-label": !showLabels ? label : undefined,
    label,
    leftSection: icon,
    active,
    onClick,
    variant: "light" as const,
    color: "brand" as const,
    styles: {
      root: {
        justifyContent: "center",
        borderRadius: rem(8),
      },
      body: {
        maxWidth: showLabels ? rem(260) : 0,
        whiteSpace: "nowrap" as const,
        textOverflow: "clip" as const,
        transition:
          "max-width var(--app-shell-transition-duration) var(--app-shell-transition-timing-function)",
      },
      section: {
        flexShrink: 0,
        marginInlineEnd: showLabels ? "var(--mantine-spacing-sm)" : 0,
        transition:
          "margin-inline-end var(--app-shell-transition-duration) var(--app-shell-transition-timing-function)",
      },
    },
  };

  return (
    <Tooltip label={label} position="right" offset={8} disabled={showLabels}>
      {props.asButton ? (
        <NavLink component="button" type="button" {...navLinkProps} />
      ) : (
        <NavLink component={Link} to={props.to} {...navLinkProps} />
      )}
    </Tooltip>
  );
}
