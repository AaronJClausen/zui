## 02-frame-record:05-input-event-log — Input as an ordered event log

**Grounding.**

- `Input.buttons` is the state at poll time
  (`core/src/context.zig:902`), so a press and release between two polls
  is never a click. zui sleeps until input arrives, which makes that
  likely, and a touch tap usually vanishes.
- There is one pointer: one `press_target` and one `hover_chain`
  (`core/src/interaction.zig:181`).
- `Key` has no letters (`core/src/interaction.zig:8`), so Ctrl+S cannot
  be expressed, and modifiers are sampled once per frame rather than per
  key.

An item that was to settle this format before the host contract is
merged here: the format is SPEC.md §7.

**Plan.** `FrameRecord.events` as SPEC.md §7.1; a pointer table of
`max_input_contacts`; moves coalesced per pointer; `Key` with letters,
digits, punctuation and function keys, plus the opaque scancode;
`chordPressed`; `zui.InputSampler` for backends that report only state;
`zui_testing.Driver` emitting events, with `tap`, `pinch` and
multi-pointer `drag`. First rebuild `resolveInput` over the log with
`max_input_contacts = 1` behind today's queries, then widen.

**Done when:**

- the interaction, widget and `zui_testing` tests pass on events;
- a press and release inside one frame is a click;
- 133 moves in one frame cost at most one hover hit test per pointer;
- two pointers press two buttons at once;
- `01-measure:03-instruction-counts-in-ci`'s counts on the mouse-only
  scenarios are no higher than before.

**Status.** Done (`pinch` came with
`07-gestures:01-gesture-arbitration`) but for
`01-measure:03-instruction-counts-in-ci`'s counts: `zig build counts`
has no scenario with input yet, and commits from before
`02-frame-record:05-input-event-log` cannot be counted by today's
scenarios, so the mouse-only check becomes a counted input scenario that
later changes must not grow. Every hovering pointer is hit-tested once a
frame even without a move, so hover follows a layout that moved under a
still mouse. A lifted touch stays readable until the next frame, so the
frame that sees a tap can ask where it was.
