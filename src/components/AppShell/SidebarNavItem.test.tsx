import { MantineProvider } from "@mantine/core";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter } from "react-router-dom";
import { describe, expect, it, vi } from "vitest";
import { theme } from "../../theme.js";
import { SidebarNavItem } from "./SidebarNavItem.js";

describe("SidebarNavItem", () => {
  it("renders a real link with href and invokes onClick when activated", async () => {
    const user = userEvent.setup();
    const onClick = vi.fn();
    render(
      <MantineProvider theme={theme} forceColorScheme="dark">
        <MemoryRouter>
          <SidebarNavItem
            to="/budget"
            label="Budget"
            icon={<span aria-hidden>*</span>}
            active={false}
            onClick={onClick}
            showLabels
          />
        </MemoryRouter>
      </MantineProvider>,
    );

    const link = screen.getByRole("link", { name: "Budget" });
    expect(link).toHaveAttribute("href", "/budget");
    await user.click(link);

    expect(onClick).toHaveBeenCalledTimes(1);
  });

  it("exposes an accessible link name when labels are hidden for icon-only mode", () => {
    render(
      <MantineProvider theme={theme} forceColorScheme="dark">
        <MemoryRouter>
          <SidebarNavItem
            to="/budget"
            label="Budget"
            icon={<span aria-hidden>*</span>}
            active={false}
            showLabels={false}
          />
        </MemoryRouter>
      </MantineProvider>,
    );
    expect(screen.getByRole("link", { name: "Budget" })).toHaveAttribute(
      "href",
      "/budget",
    );
  });
});
