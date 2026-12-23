## 16-defects:109-drag-cursor — The cursor follows the drag, not what is under it

While something is dragged the open hand never closes, and as soon as
the pointer leaves the element the cursor becomes whatever lies beneath.
A held pointer keeps the cursor of what it holds, and an open hand
closes.

**Where it is wrong.** At the source, in the core, for both; then two
hosts have no closed hand to show.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- `offerCursor` takes a cursor only from the elements under the pointer
  (`core/src/context.zig:2412`), found again each frame from its
  position, though the gesture itself stays with its element
  (`drag_source`, `:3334`; `pan_owner`, `:3044`). SPEC.md §7.3 says the
  same, so it changes first.
- `Cursor` has both `grab` and `grabbing` (`core/src/record.zig:324`),
  and nothing turns one into the other. The harbour map
  (`harbour_map.zig:597`), the Handbook's pad (`handbook.zig:305`) and
  the node graph (`core/zui_widgets_views/zui_widgets_views.zig:904`)
  never close; the Schedule's cards and Inspections' photos do it by
  hand.
- Sliders and dividers lose their cursors the same way.
- **Hosts.** Wayland's shape protocol, X11 and the web have both hands.
  Windows shows a pointing hand and a four-way arrow
  (`hosts/native/windows/host.zig:1846`), and Wayland without the
  protocol one hand for both (`hosts/native/linux/cursor.zig:117`).

**Plan.**

- While a button is down, the cursor is that of the element holding the
  pointer: a drag's source, else the pan's owner, else a recognizer that
  claimed it, else what was pressed. It is kept if that element stops
  being declared.
- While held, `grab` is shown as `grabbing`, so no call site chooses;
  the hand-written ones go.
- A closed hand drawn for zui, for Windows and the Wayland fallback.
- Every draggable is gone over, and the photos take `grab`.

**To settle.** When the hand closes: planned, at the press. Over a
target that refuses the drop: planned, still `grabbing`, since targets
cannot yet say they refuse.

**Done when.**

- [ ] a core test presses a `grab` element, drags it over one with its
  own cursor and over nothing, and finds `grabbing` until the release
- [ ] the same for a slider and a divider with their own shapes
- [ ] each host's test finds the two hands distinct
- [ ] the owner drags the map, a card and a node past their edges and
  past the window's

**Waits for** nothing.

**Spec.** §7.3, §11.4, §11.5.

**Status.** Not started.
