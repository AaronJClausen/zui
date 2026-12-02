## 21-windowing:09-games-input — Input for games

A game reads devices as devices.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-16: Pointer, wheel and key events carry too little.** A pointer
  event has no modifiers and three buttons (`core/src/input.zig:14`,
  `:27`), so a table cannot add to a selection with a click
  (ARCHITECTURE.md §7). `Wheel` is a position and a delta: no unit, no
  phase, no modifiers (`:94`), though SPEC.md §7.1 says "precise or in
  lines". A key is a logical key and an opaque scancode (`:203`), with
  no keypad, media or keys past F12; physical keys are open question 1
  (SPEC.md §22). There are no gamepad events, no relative pointer motion
  and no pointer lock.

**Plan.** Gamepads as events, with rumble as a request; pointer lock,
relative motion and a hidden cursor; keys by physical position.

**Done when.**

- [ ] a gamepad's sticks, triggers and buttons arrive on Windows, Linux
  and the web, and still navigate the widgets
- [ ] a locked pointer reports motion without limit and is released on
  Escape or loss of focus
- [ ] a binding by physical key holds across keyboard layouts

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.1, §7.3.

**Status.** Not started.
