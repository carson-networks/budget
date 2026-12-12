import { useInfiniteQuery } from "@tanstack/react-query";
import { useMemo, useState } from "react";
import { Box, Text } from "@mantine/core";
import { categoryQueries } from "../../../queries/categories.js";
import type { Category } from "../../../models";
import { SectionCard } from "../../shared/SectionCard.js";
import { HeaderCreateButton } from "../../shared/HeaderCreateButton.js";
import { ViewShell } from "../../shared/ViewShell.js";
import CreateCategoryModal from "../CreateCategoryModal/Modal.js";
import EditCategoryModal from "../EditCategoryModal/Modal.js";
import {
  buildCategorySegments,
  sortCategorySegmentsForDisplay,
} from "./categorySegments.js";
import { EmptySubcategoriesMessage } from "./EmptySubcategoriesMessage.js";
import { SegmentHeader } from "./SegmentHeader.js";
import { SubcategoriesTable } from "./SubcategoriesTable.js";
import { LoadingState } from "../../shared/LoadingState.js";
import { ErrorAlert } from "../../shared/ErrorAlert.js";

export default function CategoriesView() {
  const {
    data: categories = [],
    isLoading,
    error,
  } = useInfiniteQuery(categoryQueries.list());
  const [createOpen, setCreateOpen] = useState(false);
  const [settingsCategory, setSettingsCategory] = useState<Category | null>(
    null,
  );

  const segments = useMemo(
    () => sortCategorySegmentsForDisplay(buildCategorySegments(categories)),
    [categories],
  );

  if (isLoading) {
    return <LoadingState />;
  }

  if (error) {
    return <ErrorAlert error={error} />;
  }

  return (
    <ViewShell
      title="Categories"
      actions={
        <HeaderCreateButton
          label="New category"
          onClick={() => setCreateOpen(true)}
        />
      }
    >
      <Box style={{ flex: 1, minHeight: 0, overflow: "auto", paddingRight: 2 }}>
        {categories.length === 0 ? (
          <Text size="sm" c="dimmed">
            No categories yet.
          </Text>
        ) : null}
        {segments.map((segment) => (
          <SectionCard
            key={segment.root.id}
            header={
              <SegmentHeader
                root={segment.root}
                onRootSettings={() => setSettingsCategory(segment.root)}
              />
            }
          >
            {segment.children.length === 0 ? (
              <EmptySubcategoriesMessage />
            ) : (
              <SubcategoriesTable
                categories={segment.children}
                onRowSettings={setSettingsCategory}
              />
            )}
          </SectionCard>
        ))}
      </Box>

      <CreateCategoryModal
        open={createOpen}
        onClose={() => setCreateOpen(false)}
      />

      <EditCategoryModal
        category={settingsCategory}
        open={settingsCategory !== null}
        onClose={() => setSettingsCategory(null)}
      />
    </ViewShell>
  );
}
