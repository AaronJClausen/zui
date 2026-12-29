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

- [x] a test finds neighbouring rows ordered by the text shown, both
  ways, for a hold, a bay and an imported manifest
- [x] the chosen rows stay chosen through a change of sort
- [x] no frame is late while a million rows sort
- [ ] the contrast audit passes, and the owner has looked at the table
  in both schemes

**Waits for** nothing.

**Spec.** §19.2.1.

**Status.** Built; the owner's look at the table in both schemes
remains.

- **Order.** The table opens on a new first column, *Order*, a
  container's place in the ship's loading order, which is the default
  sort. It leads because at 900 units wide the columns scroll sideways,
  and a last column would open out of sight with its arrow.
- **Sort.** `TextSort` in `manifests.zig` radix-sorts four-byte line
  numbers by a 39-bit key, the owner's code then the number; the check
  digit follows from both. It keeps three buffers of 1.2 million rows,
  14.4 MB, reserved at `init`: the order shown, and two to sort in. If
  they cannot be reserved, *ID* does not sort. The sort runs as a task,
  or a step a frame where the `Io` has none to give. The arrow answers
  the click at once and the rows follow when the sort lands; a hold or
  vessel newly chosen shows its loading order until then. Equal texts
  keep their loading order. The page holds the task's state itself
  rather than in `Sources`.
- **Selection and keyboard.** The chosen containers stay chosen by key.
  The keyboard keeps its place in the table, not its container: the
  table knows rows by index, and finding a container's new one would
  search the whole order.
- **Header.** It has no fill in the default parts, and its text and
  arrow are solved against the page. No design in `themes/` gives it
  one.
- **Spacing.** The pane pads its start by the `m` step while the holds
  are shown. It is not an option of `splitPane`: the harbour map's
  second pane is a card with its own border and padding.
- **Vessels.** Name, IMO, length and draft sort by what they show.
  *Type* sorts by the kinds' declared order, Container, Bulk, Reefer,
  Ro-ro, not by the word shown; it is not fixed here.
- **Tests.** `manifests_tests.zig` covers the key against the text, the
  order both ways in a hold, a bay and an imported manifest, the
  selection, a dropped sort, the sort with and without a task, the
  memory's capacity over a week of the port, and the gap at the divider
  at every reference scale in both directions. `vessels_tests.zig`
  covers the register's sort, and `zui_widgets_data`'s tests the header.
- **Measured** on 1,100,000 rows: the sort takes 275 ms in Debug and 30
  ms in ReleaseFast, while the longest frame took 1.9 ms and 0.24 ms.
