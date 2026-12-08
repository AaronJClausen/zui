## 33-adaptive:04-kept-panes — Hidden panes keep their state and know their room

Going back to a list finds it where it was left, and a pane's first
frame is already laid out for its size.

**Grounding** (at `cd746798`).

- An element that disappears loses its state after
  `state_frames_until_eviction` frames (`core/src/context.zig:1183`,
  SPEC.md §12). Ids are not mixed with their parent's (§10.2), so moving
  an element keeps its state, but hiding it does not.
- The tour adapts by `ui.viewport()` or by last frame's `rectOf` with a
  made-up size for the first frame
  (`apps/tour/src/screens/inspections.zig:586`, `telemetry.zig:515`).

**Plan.** A way to keep the state of a hidden subtree, its scroll
offsets, focus, selection, carets and the application's own slots, in
the fixed table and counted against its limit; reported by `Diagnostics`
when it does not fit. `zui_adaptive`'s module, with each pane's exact
width and height known before its content is declared.

**Done when.**

- [ ] a list hidden for 1,000 frames comes back with its scroll offset,
  focus and half-typed text
- [ ] a pane's content declared by its room is right in the first frame
  after a resize
- [ ] an application that keeps nothing runs no more instructions than
  before
- [ ] a full table keeps what fits and reports the rest

**Waits for** `33-adaptive:01-adaptive-in-spec`.

**Spec.** §5, §12, §17.2; the section on `zui_adaptive`.

**Status.** Not started.
