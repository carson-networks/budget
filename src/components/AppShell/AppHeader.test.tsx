import { MantineProvider } from "@mantine/core";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter } from "react-router-dom";
import { beforeEach, describe, expect, it } from "vitest";
import { useShellStore } from "../../stores/shell/useShellStore";
import { theme } from "../../theme.js";
import { AppHeader } from "./AppHeader.js";

function renderHeader(isMobile: boolean) {
  return render(
    <MemoryRouter>
      <MantineProvider theme={theme} forceColorScheme="dark">
        <AppHeader isMobile={isMobile} />
      </MantineProvider>
    </MemoryRouter>,
  );
}

describe("AppHeader", () => {
  beforeEach(async () => {
    await useShellStore.persist.clearStorage();
    await useShellStore.persist.rehydrate();
    useShellStore.setState({ sidebarOpen: true });
  });

  it("renders brand title and desktop sidebar control", () => {
    renderHeader(false);
    expect(
      screen.getByRole("heading", { level: 3, name: "OpenPersonalFinance" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Collapse sidebar" }),
    ).toBeInTheDocument();
  });

  it("uses the mobile burger aria-label when isMobile", () => {
    renderHeader(true);
    expect(
      screen.getByRole("button", { name: "Toggle navigation menu" }),
    ).toBeInTheDocument();
  });

  it("toggles the shell store when the desktop burger is clicked", async () => {
    const user = userEvent.setup();
    useShellStore.setState({ sidebarOpen: true });
    renderHeader(false);

    await user.click(
      screen.getByRole("button", { name: "Collapse sidebar" }),
    );
    expect(useShellStore.getState().sidebarOpen).toBe(false);
  });

  it("toggles the shell store when the mobile burger is clicked", async () => {
    const user = userEvent.setup();
    useShellStore.setState({ sidebarOpen: false });
    renderHeader(true);

    expect(useShellStore.getState().sidebarOpen).toBe(false);
    await user.click(
      screen.getByRole("button", { name: "Toggle navigation menu" }),
    );
    expect(useShellStore.getState().sidebarOpen).toBe(true);
  });
});
