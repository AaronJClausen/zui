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

The slices, each a commit:

1. **Pointer, wheel and keys, where nothing breaks.** Every pointer
   event's buttons held and modifiers, a pen's twist, a touch's contact
   size and the eraser; relative motion; the wheel's unit, phase, device
   and modifiers, scaled by the core with `Environment.wheel_scroll`;
   the physical key by HID usage and `physicalKeyPressed`; background
   and foreground; `ui.click(id)` with its button, count, modifiers and
   kind, counted by `double_click_seconds` and `double_click_distance`;
   the driver making them.
2. **Origins and a builder that copies.** `EventOrigin`, a record's
   `origin_starts` and `originOf`, `RecordBuilder.handTo`, the origin
   kept by relay, `Recording` and replay, `Click.origin` and
   `ui.inputOrigins(id)`; `append` copying what an event points to;
   `zui_app` handing the builder from the host to the application.
3. **The vocabulary that breaks an exhaustive `switch`.** `Button`'s
   back, forward and numbered buttons; `Key`'s keypad, locks, F13 to
   F24, media and browser keys; `Modifiers` in a byte with AltGr and the
   locks; every new `Event` case (`os_gesture`, `composition`,
   `text_edit`, `gamepad`, `drag_over`, `data_dropped` for
   `files_dropped`, `popup_placed`, `popup_closed`) with its query;
   `window_state` for `window_maximized`. Each is a compile error in a
   host or an app until handled (SPEC.md §7.6), so this slice edits
   `hosts/` and `apps/` where they switch.
4. **Composition, edits and the text-input session** (SPEC.md §7.4):
   `requestTextInput(TextInputRequest)`, `HostRequests.text_input` as a
   `TextInputSession` with the surrounding text, `ui.composition()` and
   `ui.textEdits()`.
5. **The widgets.** A table adds to its selection with a modified click
   and selects a range; a text field requests the session, applies the
   host's edits and draws the text being composed.
6. **The wire.** Its next version, with origins, the new events and
   requests, and chrome regions, with `zuiChromeRegions` on the wire
   host. The code is at version 2 already (`0bc7eda`, the scale on each
   axis), so this is version 3, and SPEC.md §19.6 says so.
7. **The environment of SPEC.md §7.2 that is this item's:** insets, the
   on-screen keyboard's area, pointing, assistive technology, popup
   surfaces, pointer lock, the UI font (a wheel's line), hour cycle,
   first weekday and the interaction settings, the gestures reading the
   drag threshold, long press and double tap from it; Control and the
   wheel zooming, and the OS gestures applied. Slices 6 and 7 also take
   what `33-adaptive:01-adaptive-in-spec` adds to the record.

**Done when.**

- [x] every suite passes on the new record, and a recorded session
  replays to the same commands: `core/zui_wire/tests.zig`, "a live
  session's records, with an application's and an agent's events, …
  replay to the same commands"
- [x] a table adds to its selection with a modified click, and selects a
  range
- [x] a text field draws the text being composed
- [x] the instruction counts of a frame without the new events do not
  grow past CI's gate
- [x] a frame on the wire carries its chrome regions, and the wire host
  declares `zuiChromeRegions`, so a remote window can draw its own title
  bar: `core/zui_wire/remote_tests.zig`, "an application runs in one
  place and draws in another, with input going back"

**Waits for** `20-input:01-contract`.

**Spec.** §7, §11.1, §19.4, §19.6, as `20-input:01-contract` writes
them.

**Status.** Done: slices 1 to 7.

Slice 1: every pointer event carries the buttons held and the modifiers,
a pen's twist and a touch's contact size, a move its relative motion,
the wheel its unit, phase, device and modifiers, which the core scales
(`lines` of 40/3 units until the environment has a UI font, `pages` of
the container's bounds, `steps` by `Environment.wheel_scroll`), and a
key its `PhysicalKey`; `Lifecycle` has background and foreground;
`ui.click(id)` reports a click of any button with its count, modifiers
and kind; the driver makes them (`clickButton`).

Slice 2: a record says where the application's and an agent's events
begin (`OriginStarts`, `originOf`); `RecordBuilder.handTo` moves only
forward, and `zui_app` hands the builder to the application before
`zuiRecord`; the core keeps the origin of what each event did,
`Click.origin` and `ui.inputOrigins(id)`; relay, `Recording` and replay
keep the origins; the driver acts as the application or an agent when
told (`Driver.origin`); `append` copies what an event points to, with
`appendText` and `appendFilesDropped` its shorthands until the hosts
move to it. Both slices only add, so no host or app changed.

Slice 3: `Button` has back, forward and numbered buttons; `Key` the
keypad, Num Lock, Scroll Lock, Print Screen, Pause, F13 to F24, the
media and browser keys; `Modifiers` is a byte with AltGr and the locks,
and a chord compares shift, control, alt and super alone
(`Modifiers.held`); `Event` has `os_gesture`, `composition`,
`text_edit`, `gamepad`, `drag_over`, `data_dropped`, `popup_placed` and
`popup_closed`, with `osGestures()`, `gamepadEvents()` and
`dataDropped()`; a standard pad's D-pad, `south` and `east` press the
arrows, Enter and Escape, once for each press; `append` and `Recording`
copy a composition's, an edit's and a drop's bytes;
`Environment.window_state`. Four switches changed, in
`hosts/native/linux/chrome.zig`, `hosts/native/windows/menu.zig`,
`hosts/web/src/browser_input.zig` and `apps/test_card/src/card.zig`, as
the owner allowed. `files_dropped`, `filesDropped()` and
`window_maximized` stay beside `data_dropped`, `dataDropped()` and
`window_state`, which the core keeps in step with it, since the hosts
and apps that make and read them beyond a switch are
`20-input:04-hosts-adopt`'s, which removes them once those have moved.
The core does not apply a composition, an edit, a drag over, a popup's
placement or an OS gesture yet: slices 4 and 7, and
`20-input:03-frame-requests`.

Counted (`zig build counts` against `525d876`), a frame without the new
events declares in fewer instructions, since the hover and press queries
visit only the occupied pointer slots: 4,096 interactive boxes 1,105,519
to 706,656 (−36%), pressed −23%, clicked every frame −22%, the documents
view −12%; the most any scenario grew is 4,000 children of one parent's
declare, +1.52%, under the gate's 2%.

Slice 4: `requestTextInput(TextInputRequest)` opens the focused
editable's session, which the frame carries as
`HostRequests.text_input`, a `TextInputSession` with the field's bounds,
up to 1,024 bytes of its text around the selection cut at characters
(`surroundingRange`), copied into the frame against `max_text_bytes`,
and none for a `password`, `pin` or concealed field; `ui.composition()`
keeps the focused field's preedit across frames until it ends, is
committed or focus moves; `ui.textEdits()` gives the host's edits of the
focused field, sharing `max_text_input_bytes` with the typed text and
dropped whole past it. The session's fields but the caret have defaults,
and `TextInputArea` names it still, so the hosts, which build one from a
caret, compile unchanged until `20-input:04-hosts-adopt`.

Slice 5: a table's Ctrl-click adds a row to its selection or takes it
away, Shift-click selects the rows from the last one clicked, with Ctrl
added to the selection, keeping the keys that fit, and a double click
activates a row; a text field holds the session while focused, telling
its text, caret, revision and `purpose` (`TextFieldOptions.purpose`, a
search field's `search`), applies the host's edits that name its
revision without advancing it, drops older ones, and draws the text
being composed, underlined, at the caret.

Counted after slice 3 against the same base, no scenario grew by more
than 0.48% (1,000 new strings with warm words, declare), and the gains
of slice 2 hold.

After slice 4, the most any scenario grew is 1.53%, 4,000 children of
one parent's declare, then 1.15%, 3,000 cells' endFrame, about one
instruction an element in code the slice did not touch; both under the
gate's 2%.

Slice 6: `zui_wire` is version 3, and refuses 1 and 2. A record carries
where the application's and an agent's events begin, at no cost to one
whose events are all the host's, and an environment setting is written
by its name, so slice 7 adds and removes settings without another
version. A frame carries its whole text-input session, its chrome
regions and the window operation, whose types the core now has
(`HostRequests.window`, `WindowOperation`, `FullscreenOn`,
`MonitorIndex`) and nothing yet requests or carries out
(`21-windowing:10-fullscreen`). The wire host declares
`zuiChromeRegions`, and the client hands the regions to its own host,
keeps the window operation of a frame it skips, and the moves the wire
host joins sum their relative motion. The surrounding text is copied on
both ends, which before was left pointing into a released frame or
overwritten by the commands' text, and a record cut short in its
deliveries no longer advances the decoder's clock. A locale's length, a
composition's offsets and a packed payload's enums are checked. No
scenario's instructions changed (`zig build counts` against `c8daf597`),
and the tour's 336 frames in `test-demo` are 608,050 bytes, 1,810 a
frame, from 607,997.

Slice 7: the environment has every field of SPEC.md §7.2 but
`stream_layers`, which is `28-embed`'s, each with a change that applies
before the declaration of the frame that carries it. `ui_font`'s change
is a `UiFontChange`, whose family name `append` and `Recording` copy and
whose length the wire refuses past 63 bytes; the wire's version stays 3.
The gestures read `drag_threshold`, `long_press_seconds` and
`double_click_seconds`, and `Gestures.touch_slop`, `long_press_seconds`
and `double_tap_seconds` are gone. A wheel's line is 4/3 of the UI
font's size. Control and the wheel zoom the innermost element that
accepts it, 1.2 a step, and a touchpad's pinch zooms and a hold stops
momentum. A composition cut to fit keeps its `target` inside what is
left, as its caret.

No widget adopted a setting, since none has the behavior with a
constant: no caret blinks, no widget repeats a held key, the skin names
the font, and the scrollbar's default fades as `overlay` does, where
`Environment.scroll_bars` defaults to `always`, so following it would
change every application. `20-input:05-system-settings` takes them, and
settles that default.

Counted (`zig build counts` against `1088d803`), no scenario's
instructions grew.
