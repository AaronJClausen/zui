## 29-agents:12-time-travel — Going back, branching and bisecting

An agent returns to any frame of a session, looks at it, acts from
there, and finds the frame where something began.

**Grounding** (at `46e0842`). A frame is a pure function of the records
before it (SPEC.md §6.8), and `Driver.replay` replays one
(`core/zui_testing/zui_testing.zig:350`); an application's own state is
not in the records, which is why a replay starts from a fresh
application.

**Plan.** `goto <frame>`, by replaying into a fresh application;
`branch`, a new session from that frame; `bisect <condition>`, the first
frame where it holds; `watch <selector>`, a report whenever its value or
bounds change.

**Done when.**

- [ ] a toast's first frame is found by `bisect` in a session of 600
  frames, and a branch from the frame before it takes another action

**Waits for** `29-agents:06-scripts`.

**Spec.** As `29-agents:02-attach-and-outline`, §6.8.

**Status.** Not started.
