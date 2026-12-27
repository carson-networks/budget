import { useLocation } from "react-router-dom";
import { AppShell as MantineAppShell } from "@mantine/core";
import {
  IconLayoutSidebarLeftCollapse,
  IconLayoutSidebarLeftExpand,
} from "@tabler/icons-react";
import { useShellStore } from "../../stores/shell/useShellStore";
import { NAV_ITEMS } from "./navItems";
import { SidebarNavItem } from "./SidebarNavItem";

function isRouteActive(pathname: string, navPath: string): boolean {
  if (navPath === "/") {
    return pathname === "/";
  }
  return pathname === navPath || pathname.startsWith(`${navPath}/`);
}

type AppSidebarProps = {
  showNavLabels: boolean;
  isMobile: boolean;
};

export function AppSidebar({ showNavLabels, isMobile }: AppSidebarProps) {
  const location = useLocation();
  const sidebarOpen = useShellStore((s) => s.sidebarOpen);
  const setSidebarOpen = useShellStore((s) => s.setSidebarOpen);
  const toggleSidebar = useShellStore((s) => s.toggleSidebar);

  return (
    <>
      <MantineAppShell.Section grow>
        {NAV_ITEMS.map(({ path, label, icon: Icon }) => (
          <SidebarNavItem
            key={path}
            to={path}
            label={label}
            icon={<Icon size={20} />}
            active={isRouteActive(location.pathname, path)}
            onClick={isMobile ? () => setSidebarOpen(false) : undefined}
            showLabels={showNavLabels}
          />
        ))}
      </MantineAppShell.Section>
      {!isMobile ? (
        <MantineAppShell.Section>
          <SidebarNavItem
            asButton
            label={sidebarOpen ? "Collapse sidepanel" : "Expand sidepanel"}
            icon={
              sidebarOpen ? (
                <IconLayoutSidebarLeftCollapse size={20} />
              ) : (
                <IconLayoutSidebarLeftExpand size={20} />
              )
            }
            active={false}
            onClick={toggleSidebar}
            showLabels={showNavLabels}
          />
        </MantineAppShell.Section>
      ) : null}
    </>
  );
}
