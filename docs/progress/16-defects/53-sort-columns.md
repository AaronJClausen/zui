## 16-defects:53-sort-columns — The profile viewer's sort columns follow their tables

The viewer reads a sorted column by its index, so reordering a table
silently sorts by the wrong column.

**Grounding** (at `75d75df0`, from the comment audit of `apps/`: read in
the code, not reproduced).

- `ZoneColumn` and `FunctionColumn` (`apps/profile/src/root.zig:804`,
  `:896`) are cast from the table's column index
  (`@enumFromInt(chosen)`, `:877`, `:956`).
- `zone_columns` and `function_columns` (`:806`, `:898`) list the
  columns; only a comment ties their order to the enums.

**Plan.** First confirm it: check today's order matches, then make it
impossible to break: derive each enum from its table's column names at
comptime, or check at comptime that they match, and delete the comment.

**Done when.**

- [ ] reordering a table either keeps sorting right or fails to compile
- [ ] the comment on each enum is gone

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done: `ZoneColumn` and `FunctionColumn` and their comments
are gone; the sorts find their columns by the function that draws the
column's cells, at comptime (`columnOf`), so a reordered table keeps
sorting right and a column no longer drawn fails to compile with "no
column draws its cells with that function". The two orders matched the
tables, so no sort was wrong.
