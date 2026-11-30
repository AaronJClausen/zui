# 20-input: Input

Stage 20 of SPEC.md §21, in wave 4, the second breaking change, made
once of the platform plan (`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.8):
the larger vocabulary, designed once: modifiers and every button on a
pointer, the wheel's unit and phase, composition, a text-input session,
a physical key beside the logical one, gamepads, redraw, insets, window
operations, popup surfaces, pointer lock, requests recorded in the
frame, the semantics accessibility needs; the core, the modules, the
wire and every host adopting it. Everything that changes the record, the
events, the requests and the wire, designed once and landed together.

**Done when:** the spec maps every event, request and semantic node to
its facility on Windows, Wayland, X11, the web, Android and iOS; a
recorded session replays to the same commands; text composed in an IME
is shown at the caret on every desktop host and the web.

**Status.** In progress: the vocabulary is in the spec
(`20-input:01-contract`); the core, the wire and the hosts do not carry
it yet.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `20-input:01-contract` The larger vocabulary, in the spec | done |
| `20-input:02-core-and-modules-adopt` The core, the modules and the wire adopt it | not started |
| `20-input:03-requests-in-the-frame` Requests declaration can make | not started |
| `20-input:04-hosts-adopt` The hosts report it | not started |
| `20-input:05-system-settings` The interaction settings the system gives | not started |

---

## 20-input:01-contract — The larger vocabulary, in the spec

SPEC.md §7 and §13 describe every input a host can report and everything
a frame can ask of a host, for desktop, web, mobile and games.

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
- **F-18: A frame can ask the host for a cursor and a caret, and nothing
  else.** `HostRequests` is `cursor` and `text_input.caret`
  (`core/src/record.zig:250`). A window's title, size and state are
  fixed when it opens (`core/src/host.zig:35`). No host makes a popup:
  every window is top-level, at most four of them
  (`hosts/native/windows/host.zig:53`,
  `hosts/native/linux/x11_host.zig:99`), and the Wayland host binds no
  popup: the positioner request sits in its tables, untyped and unused
  (`hosts/native/linux/wayland.zig:150`).
- **F-19: Lifecycle and environment stop short of mobile.** `Lifecycle`
  is sleep, wake, a terminate request and low memory
  (`core/src/input.zig:267`). The environment has no safe-area insets,
  no keyboard occlusion, and no word for whether the pointer is coarse
  or can hover. A renderer's `init` needs a surface, so an application
  cannot start before its first surface exists
  (`core/src/host.zig:202`). Dialogs, drops and file watching speak
  paths, not grants (`core/src/services.zig:57`). The Windows host never
  reports `text_scale`, `locale` or `direction`.
- **F-20: Accessibility is bridged on one host.** Only the Windows host
  declares `zuiSemantics`. It copies every node and its text each frame,
  client or no client (`hosts/native/windows/accessibility.zig:79`),
  finds an element by a linear scan under a lock (`:250`), and has no
  text, grid, table or tree pattern, no live regions and refuses
  `SetValue` (`:1133`). `zui.SemanticRole` has no tab, grid, row, tree
  or spin button (`core/src/semantics.zig:6`), so widgets report the
  nearest wrong role (ARCHITECTURE.md §7). The Linux host has no bridge,
  and the web page is one canvas (`hosts/web/web/index.html:12`).

It carries D-06 (*A second breaking change*) and D-12 (*Physical keys*),
under *Made* in `roadmap/decisions.md`.

**Plan.** One design, reviewed whole. Events: modifiers and every button
on a pointer; the wheel's unit, phase and modifiers; composition; a
text-input session in which the application publishes the text around
the caret and what the field is for, and the host sends edits; a
physical key beside the logical one; gamepads; redraw; foreground and
background. Environment: insets, what the on-screen keyboard covers, how
the user points, and the interaction settings the OS gives, which
`20-input:05-system-settings` lists, so that none of them needs a later
change to the record. Frame: each content stream's placement, which
`28-embed:01-embedding-in-spec` needs reported to its producer and host.
Every event's origin, as SPEC.md §19.14.10 states it: the host, the
application or an agent, set by the record builder as `zui_app` hands it
to each, kept by relay, replay, the wire and a session's recording, and
named by an interaction query, which `29-agents` and `30-assist` need so
that an agent's input is told apart from a person's. Requests: window
operations, popup surfaces, pointer lock, the text-input session.
Semantics: the roles, text and live regions `23-accessibility` needs,
sent as changes; a concealed text field's `state.concealed`; and, behind
`features.assist`, each node's exposure to an agent and its area,
resolved by inheritance, with `person_only`, as SPEC.md §19.15.2 and
§19.15.4 state them for `30-assist`. The wire's version changes once.

**Done when.**

- [x] SPEC.md states every event, environment field, request and
  semantic node, each with the platform facility it maps to on Windows,
  Wayland, X11, the web, Android and iOS
- [x] nothing in the design needs a later change to the record's shape
  for mobile or games
- [x] the environment holds every setting `20-input:05-system-settings`
  lists, and the frame the placement `28-embed:01-embedding-in-spec`
  needs
- [x] an event carries its origin, the host, the application or an
  agent, set by the record builder alone and kept through relay, replay,
  the wire and a recording, as SPEC.md §19.14.10 asks, which
  `30-assist:03-a-person-first` refuses on what only a person answers
- [x] the notes say what an application and a host change to move to it

**Waits for** `19-present:01-contract`.

**Spec.** §7, §13, §19.6, which this item rewrites; §19.14.10, the
origin it gives each event; §19.15.2 and §19.15.4, the semantics' fields
for agents.

**Status.** Done. SPEC.md §7 states every event (§7.1: each button and
the modifiers on a pointer, relative motion, the wheel's unit, phase and
device, OS gestures, the logical and the physical key, composition, the
host's edits, gamepads, drag over and drop as data, popups placed and
closed, background and foreground, redraw), every environment field
(§7.2: insets, the on-screen keyboard's area, how the user points,
whether an assistive technology listens, the window's state, popups and
the pointer lock, and every setting `20-input:05-system-settings`
lists), every host request (§7.3: the cursor, the text-input session,
window operations, popup surfaces, pointer lock, the drop answer,
rumble, haptics, service calls in the frame and each content stream's
placement), the text-input session (§7.4), each event's origin (§7.5)
and what an application and a host change (§7.6), each part with a table
of its facility on Windows, Wayland, X11, the web, Android and iOS.
§13.5 states the semantics: more roles, descriptions, text and its
selection, live regions and announcements, sets, grids and relations,
`state.concealed`, the agents' fields, and updates sent as changes only
while an assistive technology listens, with their own table. §6.2, §6.5,
§8.4, §11, §16.3, §17.1, §19.6 and §19.14.10 follow; the wire's version
becomes 2. Two new compile errors are stated (`announce()` and
`semanticsUpdate()` without semantics) and `zuiSemantics`' new type has
its message. What the design settled is under *Made* in
`roadmap/decisions.md`, "What the input contract settled"; the bounds of
a character for accessibility is SPEC.md §22's question 2. Nothing is in
code: ARCHITECTURE.md §7 lists each difference, for
`20-input:02-core-and-modules-adopt` and the items after it.

## 20-input:02-core-and-modules-adopt — The core, the modules and the wire adopt it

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

## 20-input:03-requests-in-the-frame — Requests declaration can make

Declaration can ask for a service without doing work, and tell two
requests apart.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-30: Declaration cannot ask the host for anything.** A service is
  called only between frames, so a click sets a flag for `zuiLoader` to
  act on (`core/zui_app/zui_app.zig:189`). A request is named at
  comptime, so two instances of one request cannot be told apart, and a
  full sink drops its answer silently (`core/src/services.zig:12`,
  `:174`).

It carries D-09 (*Requests from declaration*), under *Made* in
`roadmap/decisions.md`.

**Plan.** A request recorded in the frame, as demand already is, which
the host carries out after the frame. Its id is made at run time. Its
answer still arrives through a sink, so a replay sees the answer and
repeats no work.

**Done when.**

- [ ] a button copies text and opens a link from declaration, with no
  loader
- [ ] two requests of one kind in flight get their own answers
- [ ] a replayed session carries out no request
- [ ] an answer a full sink refuses is reported

**Waits for** `20-input:02-core-and-modules-adopt`.

**Spec.** §7.3, §14; requests in the frame are to be written by
`20-input:01-contract`.

**Status.** Not started.

## 20-input:04-hosts-adopt — The hosts report it

Each existing host sends everything of the new vocabulary its platform
already gives it.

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
- **F-19: Lifecycle and environment stop short of mobile.** `Lifecycle`
  is sleep, wake, a terminate request and low memory
  (`core/src/input.zig:267`). The environment has no safe-area insets,
  no keyboard occlusion, and no word for whether the pointer is coarse
  or can hover. A renderer's `init` needs a surface, so an application
  cannot start before its first surface exists
  (`core/src/host.zig:202`). Dialogs, drops and file watching speak
  paths, not grants (`core/src/services.zig:57`). The Windows host never
  reports `text_scale`, `locale` or `direction`.

**Plan.** Modifiers, buttons, the wheel's unit and phase, physical keys,
composition and the text-input session, on Windows, Wayland, X11, the
web and the terminal. What needs a new protocol or device, touch and
gamepads, is `21-windowing`'s. It takes IME composition on Linux from
`10-reach:01-linux-host`'s remainder.

**Done when.**

- [ ] each host's conformance checks every event it can report
- [ ] text composed in an IME is shown at the caret on Windows, Wayland,
  X11 and the web
- [ ] `11-polish:06-text-editing` can resume

**Waits for** `20-input:02-core-and-modules-adopt`.

**Spec.** §7, §16.3, as `20-input:01-contract` writes them.

**Status.** Not started.

## 20-input:05-system-settings — The interaction settings the system gives

The core and the widgets follow the user's settings for timing and
distance, where the OS has them, in place of constants of zui's own.

**Grounding** (at `9647de6`). Gestures use constants: a touch slop of 8
units, a long press of 0.5 s and a double tap within 0.3 s
(`core/src/interaction.zig:88` to `:91`), whatever the user set. The
environment (SPEC.md §7.2) has no double-click interval, drag distance,
caret blink rate, wheel scroll amount, key repeat, scroll bar
preference, UI font, clock or first day of the week. Adding a field
changes the record, which happens once, in `20-input:01-contract`.

**Plan.** The environment gains, in `20-input:01-contract`: the
double-click interval and distance, the drag threshold, the long-press
time, the caret's blink rate (or none), the lines or pages a wheel step
scrolls, key repeat's delay and rate, whether scroll bars overlay or
stay, the system's UI font and size, a 12- or 24-hour clock, and the
first day of the week. Each host reports what its platform gives
(`GetDoubleClickTime`, `SPI_GETWHEELSCROLLLINES` and their kin on
Windows; the settings portal and `org.gnome.desktop.peripherals` on
Linux; what a browser exposes), and the defaults are today's constants.
The core's gestures and the widgets read them, and
`11-polish:51-follow-the-system` lets the user fix any of them.

**Done when.**

- [ ] a double-click interval set in the host suite changes what the
  core counts as a double tap
- [ ] each host's conformance reports each setting its platform gives,
  and its `README.md` lists the rest
- [ ] `zig build counts` is unchanged for frames that use none of them

**Waits for** `20-input:04-hosts-adopt`.

**Spec.** §7.2, §11.4, as `20-input:01-contract` writes them.

**Status.** Not started.
