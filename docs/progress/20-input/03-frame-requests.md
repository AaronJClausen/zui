## 20-input:03-frame-requests — Requests declaration can make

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
`docs/roadmap/decisions.md`.

**Plan.** A request recorded in the frame, as demand already is, which
the host carries out after the frame. Its id is made at run time. Its
answer still arrives through a sink, so a replay sees the answer and
repeats no work.

**Done when.**

- [x] a button copies text and opens a link from declaration, with no
  loader
- [x] two requests of one kind in flight get their own answers
- [x] a replayed session carries out no request
- [x] an answer a full sink refuses is reported

**Waits for** `20-input:02-core-modules-adopt`.

**Spec.** §7.3, §14; requests in the frame are to be written by
`20-input:01-contract`.

**Status.** Done. `ui.call` records a `zui.ServiceCall` in
`HostRequests.services`, with a request counted from 1 and what it
points to copied against `max_text_bytes`, up to the new
`limits.max_service_calls`, 0 by default, which compiles it out.
`zui_app` carries the calls out after `zuiApply`, answers a refusal or a
missing service as `unavailable`, reports each kind's first as
`.service_call_refused`, and publishes answers one at a time, since the
Windows host answers on its window's thread. The wire leaves the calls
out, and its version is unchanged. `plugins/zui/` tells agents to ask in
declaration. `hosts/native/`'s services example still calls from its
loader: moving only copying and opening a link would leave it two ways
to match an answer. The most any scenario of `zig build counts` grew is
1.18%, 4,096 static-styled boxes' declaration.
