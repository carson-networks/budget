import { MantineProvider } from "@mantine/core";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter, Route, Routes } from "react-router-dom";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { useShellStore } from "../../stores/shell/useShellStore";
import { theme } from "../../theme.js";
import { AccountMenu } from "./AccountMenu.js";

function renderAccountMenu() {
  return render(
    <MemoryRouter initialEntries={["/"]}>
      <MantineProvider theme={theme} forceColorScheme="dark">
        <Routes>
          <Route path="/" element={<AccountMenu />} />
          <Route path="/settings" element={<div>Settings page</div>} />
        </Routes>
      </MantineProvider>
    </MemoryRouter>,
  );
}

describe("AccountMenu", () => {
  beforeEach(async () => {
    await useShellStore.persist.clearStorage();
    await useShellStore.persist.rehydrate();
  });

  it("renders the account menu trigger", () => {
    renderAccountMenu();
    expect(screen.getByRole("button", { name: "Account" })).toBeInTheDocument();
  });

  it("lists appearance options under an Appearance submenu", async () => {
    const user = userEvent.setup();
    renderAccountMenu();

    await user.click(screen.getByRole("button", { name: "Account" }));

    // Mantine keeps the portaled dropdown at display:none in jsdom until
    // layout runs; include hidden nodes so menu items are queryable.
    const menuOpts = { hidden: true } as const;

    const appearance = await screen.findByRole("menuitem", {
      name: "Appearance",
      ...menuOpts,
    });
    expect(appearance).toBeInTheDocument();
    await user.hover(appearance);

    expect(
      await screen.findByRole("menuitem", { name: "Light", ...menuOpts }),
    ).toBeInTheDocument();
    expect(
      await screen.findByRole("menuitem", { name: "Dark", ...menuOpts }),
    ).toBeInTheDocument();
    expect(
      await screen.findByRole("menuitem", { name: "System", ...menuOpts }),
    ).toBeInTheDocument();
  });

  it("invokes setColorSchemePreference from the Appearance submenu", async () => {
    const user = userEvent.setup();
    const setColorSchemePreference = vi.spyOn(
      useShellStore.getState(),
      "setColorSchemePreference",
    );
    renderAccountMenu();

    await user.click(screen.getByRole("button", { name: "Account" }));
    const appearance = await screen.findByRole("menuitem", {
      name: "Appearance",
      hidden: true,
    });
    await user.hover(appearance);
    await user.click(
      await screen.findByRole("menuitem", {
        name: "Dark",
        hidden: true,
      }),
    );

    expect(setColorSchemePreference).toHaveBeenCalledWith("dark");
  });

  it("renders Settings above API keys and navigates to /settings", async () => {
    const user = userEvent.setup();
    renderAccountMenu();

    await user.click(screen.getByRole("button", { name: "Account" }));

    const menuItems = await screen.findAllByRole("menuitem", { hidden: true });
    const names = menuItems.map((item) => item.textContent?.trim());
    expect(names.indexOf("Settings")).toBeGreaterThanOrEqual(0);
    expect(names.indexOf("Settings")).toBeLessThan(names.indexOf("API keys"));

    await user.click(
      screen.getByRole("menuitem", { name: "Settings", hidden: true }),
    );
    expect(await screen.findByText("Settings page")).toBeInTheDocument();
  });
});
