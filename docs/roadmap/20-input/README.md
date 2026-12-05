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
| `20-input:02-core-modules-adopt` The core, the modules and the wire adopt it | in progress: slices 1 to 5 of 7, pointers, the wheel, keys, each event's origin, the new buttons, keys, modifiers and events, the text-input session, and the widgets on it |
| `20-input:03-frame-requests` Requests declaration can make | not started |
| `20-input:04-hosts-adopt` The hosts report it | not started |
| `20-input:05-system-settings` The interaction settings the system gives | not started |
