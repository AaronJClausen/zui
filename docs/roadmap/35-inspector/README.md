# 35-inspector: The inspector

Stage 35 of SPEC.md §21, added at the owner's request of 2026-12-23:
`zui_debug`'s overlay, which covers the application it inspects and is
hard to read, becomes a window of its own, drawn with zui's own
components, with marks over the application's window and a way to hand
an element to a person or an agent.

**Done when:** F12 opens the inspector in its own window for any
application on `zui_app` in development, its tree closed; the element
under the pointer is described in one place that never moves; a right
click on the application finds its element in the tree; and an agent
given what was copied finds the code that declared it.

**Status.** SPEC.md §19.7 is written and waits for the owner's reading;
nothing is built.

## Items

| Item | Status |
|---|---|
| `35-inspector:01-inspector-in-spec` The inspector, in the spec | waiting on the owner's reading |
| `35-inspector:02-snapshot-and-picker` A snapshot of the frame, and the element under the pointer | not started; waits on `35-inspector:01-inspector-in-spec` |
| `35-inspector:03-inspector-view` The inspector, built from zui's own components | not started; waits on `35-inspector:02-snapshot-and-picker` |
| `35-inspector:04-own-window` The inspector in a window of its own | not started; waits on `35-inspector:03-inspector-view` |
| `35-inspector:05-marks-on-the-page` Marks over the application, and finding an element from it | not started; waits on `35-inspector:04-own-window` |
| `35-inspector:06-copy-elements` Elements copied for a person or an agent | not started; waits on `35-inspector:05-marks-on-the-page` |
| `35-inspector:07-source-locations` Research: the line of code that declared an element | not started; waits on `35-inspector:02-snapshot-and-picker` |
| `35-inspector:08-stream-capture` Research: the application's streams in the inspector | not started; waits on `35-inspector:04-own-window` |

How it divides from its neighbours:

- **`zui_stats`** (stage 32) shows how long frames take, in another
  process. The inspector shows no times.
- **`zui_agent`** (stage 29) lets an agent read and drive an application
  by itself. The inspector is for a person, and what it copies uses the
  agent's names for things, so the two meet there. Why an element has
  its size is `29-agents:07-explanations`'s to work out, and the
  inspector shows that answer once it exists.
- **`13-later:03-remote-inspector`** stays the inspector of another
  process. The snapshot is made so that it could be sent.
