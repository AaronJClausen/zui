# 19-present: Presentation

Stage 19 of SPEC.md §21, in waves 2 and 3 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.7): the present contract: a
surface as an id, a pixel size, a scale, a format and a present path; a
frame clock for each surface; `zui_app` running frames by it; every host
keeping time and owning its commit; loss and resize as ordinary events;
damage; a scale for each axis, so a terminal snaps to cells. Who shows a
frame, when, and what happens when the surface changes under it.

**Done when:** an animation draws one frame for each display refresh on
each host, two windows on displays of different rates each run at their
own, and an idle application uses no CPU; a removed device is recovered
with its state; a blinking caret redraws its own rectangle.

**Status.** In progress: the present contract is in the spec and the
host contract (`19-present:01-contract`), and `zui_app` runs each window
by its frame clock (`19-present:02-the-app-loop`); the Linux host keeps
time on Wayland and X11, the terminal host at a fixed rate, the web host
from the animation frame's timestamp and the Windows host from the
compositor's refresh (`19-present:03-hosts-keep-time`).

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `19-present:03-hosts-keep-time` Every host keeps time | in progress: slices 1 to 5 done (Wayland, X11, the terminal, the web and Windows); remaining: a resize acknowledged, two displays at different rates, real Xorg and the jitter |
| `19-present:04-loss-and-resize` Loss and resize | not started |
| `19-present:05-damage` Damage | not started |
| `19-present:08-fewer-frame-writes` A frame written once or twice, not three times | not started |
| `19-present:09-submit-off-thread` The GPU's waits leave the interface's thread | not started |
