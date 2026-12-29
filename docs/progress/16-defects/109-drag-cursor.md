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

- [x] a core test presses a `grab` element, drags it over one with its
  own cursor and over nothing, and finds `grabbing` until the release
- [x] the same for a slider and a divider with their own shapes
- [x] each host's test finds the two hands distinct
- [x] the owner drags the map, a card and a node past their edges and
  past the window's

**Waits for** nothing.

**Spec.** §7.3, §11.4, §11.5.

**Status.** Done: built, and accepted by the owner on 2026-12-28.

- **What holds.** A contact remembers its press as a `Grip`
  (`core/src/interaction.zig`): the hit regions the press went through,
  innermost first, and the cursor each has declared since. The held
  cursor is looked up in it from the holder outwards, so it needs no
  element to be declared still, and it is right when the holder changes
  during the press, as from a marker to the map that pans. It is fixed
  in size, one entry per level of `max_depth`.
- **Choices.** The hand closes at the press, and stays closed over any
  target. The cursor follows a change its holder declares, so the
  harbour map's cross still shows once a lasso begins. A long press goes
  on holding what it pressed until the release; Escape lets go of a
  press, though not of a drag or a pan under way. A held element with no
  cursor around it shows the default one. Any button holds, not only the
  primary. An element that came under the press after it, and is then
  dragged or panned, starts the grip anew.
- **Call sites.** Schedule's cards and Inspections' photos declare
  `grab` alone. The other draggables were gone over and keep theirs: the
  map, the Handbook's pad and the node graph `grab`, the minimap `move`,
  dividers and column edges their resize arrows, sliders and the
  timeline `pointer`. The samples drag nothing.
- **Hosts.** The shapes moved to `hosts/native/shared/cursor_shapes.zig`
  with an open and a closed hand of zui's own. Windows makes a cursor of
  each with `CreateCursor`, once for the host, at the system's cursor
  size for its DPI when it starts, and shows its old substitutes if that
  fails.
- **Tests.** Core: the drag over another element, over nothing and out
  of the window; a slider and a divider; the element no longer declared;
  the nearest cursor around it and a change of it; a pan's owner and a
  recognizer; another button after a pan; a press on nothing and Escape;
  touch; a card that came under the press later. Hosts: the hands differ
  in the shapes, in the Wayland protocol's numbers, in X11's two sets of
  names, and as Windows' cursors; the masks Windows is given hold the
  shapes' pixels from 32 to 128 pixels a side.
- **Measured.** `counts` against `6f429546`: two instructions more in
  `endFrame` where nothing is pressed, at most +0.26% (762 to 764 in an
  almost empty frame) and +0.01% or less elsewhere; `declare` within
  0.01%, and with a press -1.20% and -1.10%.
- **Windows.** The test of its own cursors
  (`hosts/native/windows/conformance.zig`) runs only there. The owner
  was asked to run it, and answered that everything was checked.
