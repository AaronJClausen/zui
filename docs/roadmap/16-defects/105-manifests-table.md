## 16-defects:105-manifests-table — The manifests' table sorts by what it shows, and sits clear of the tree

On the Manifests page the containers do not sort by the text of their
first column, the header sits on a fill of its own for no reason, and
the table touches the tree that holds Marram Dawn and Corran Light.

**Where it is wrong.** The sort and the spacing at the call site,
`apps/tour/src/screens/manifests.zig`; the header's fill at the source,
`zui_widgets`.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- **Sort.** The table reports the sort asked for and the application
  sorts (`core/zui_widgets_data/zui_widgets_data.zig:103`). The page
  passes only `descending`, which reverses the row's index
  (`manifests.zig:597`), while the text shown is hashed from that index
  (`:235`, `:256`). Ascending is therefore the loading order, whatever
  the arrow says.
- **Header.** It is filled with `surface`
  (`core/zui_widgets/zui_widgets.zig:2808`) on a page painted
  `background` (`apps/tour/src/kit.zig:281`), and rows have no fill
  (`zui_widgets.zig:2819`). The header and the rows are siblings
  (`zui_widgets_data.zig:218`), so nothing scrolls beneath it for a fill
  to hide.
- **Spacing.** The pane opens with no padding (`manifests.zig:902`), so
  the header, the rows' lines and the caption start at the divider.

**Plan.**

- Sort a permutation of the rows by the text shown, rebuilt only when
  the vessel, the scope, the import or the run changes, and read
  backwards for descending. A large ship has a million rows, so its
  memory is reserved at `init` and the sort runs as a task, the table
  keeping its order until it lands.
- Every sortable column of the tour's tables is checked for the same
  fault.
- The header keeps its line and loses its fill, its text and sort icon
  solved against the page.
- The pane takes a start padding from the spacing tokens, as an option
  of `splitPane` if the harbour map's use of it wants the same.

**To settle.** Loading order is worth keeping: planned, as a column of
its own, which is the default sort.

**Done when.**

- [ ] a test finds neighbouring rows ordered by the text shown, both
  ways, for a hold, a bay and an imported manifest
- [ ] the chosen rows stay chosen through a change of sort
- [ ] no frame is late while a million rows sort
- [ ] the contrast audit passes, and the owner has looked at the table
  in both schemes

**Waits for** nothing.

**Spec.** §19.2.1.

**Status.** Not started.
