## 20-input:02-core-modules-adopt — The core, the modules and the wire adopt it

The engine applies and answers the new record; the modules use it.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-15: IME composition is specified and absent.** SPEC.md §7.1 lists
  a `composition` event and an `os_gesture` event, and §11.1 a
  `ui.composition()` query. `core/src/input.zig:224`'s `Event` has
  neither, and ARCHITECTURE.md §7 does not list the difference. The
  Linux host keeps the preedit text and cannot report it, though it
  tells IBus that the client draws it
  (`hosts/native/linux/text_input.zig:10`,
  `hosts/native/linux/ibus.zig:25`). The Windows host handles no
  `WM_IME_*` message. The web host sends only committed text
  (`hosts/web/web/page_text_field.mjs:28`). No host is told the text
  around the caret or what a field is for.
- **F-16: Pointer, wheel and key events carry too little.** A pointer
  event has no modifiers and three buttons (`core/src/input.zig:14`,
  `:27`), so a table cannot add to a selection with a click
  (ARCHITECTURE.md §7). `Wheel` is a position and a delta: no unit, no
  phase, no modifiers (`:94`), though SPEC.md §7.1 says "precise or in
  lines". A key is a logical key and an opaque scancode (`:203`), with
  no keypad, media or keys past F12; physical keys are open question 1
  (SPEC.md §22). There are no gamepad events, no relative pointer motion
  and no pointer lock.

**Plan.** The core applies the new events and emits the new requests.
`zui_wire` encodes them, `zui_testing`'s driver makes them, and the
widgets use what was missing: a click with a modifier, text shown while
it is composed, a text field's session. Since the wire's version changes
once, the chrome regions join it here, which ARCHITECTURE.md §7 lists as
a difference.

**Done when.**

- [ ] every suite passes on the new record, and a recorded session
  replays to the same commands
- [ ] a table adds to its selection with a modified click, and selects a
  range
- [ ] a text field draws the text being composed
- [ ] the instruction counts of a frame without the new events do not
  grow past CI's gate
- [ ] a frame on the wire carries its chrome regions, and the wire host
  declares `zuiChromeRegions`, so a remote window can draw its own title
  bar

**Waits for** `20-input:01-contract`.

**Spec.** §7, §11.1, §19.4, §19.6, as `20-input:01-contract` writes
them.

**Status.** Not started.
