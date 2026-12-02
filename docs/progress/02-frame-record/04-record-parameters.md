## 02-frame-record:04-record-parameters — The frame record's parameters: time, scale and zoom

**Grounding.** `Platform.scale` only snaps command bounds
(`core/src/emission.zig:32`). Nothing lets an application zoom its UI.
Time arrives as `dt_seconds`, so deadlines and velocities cannot be
expressed in the host's clock.

**Plan.** `FrameRecord.params = .{ now, viewport, scale, zoom }`.
`ui.dt()` is derived from two records. Layout stays in logical units;
text is measured at `size × zoom`; snapping uses `scale × zoom`.

**Done when:** golden tests at three zoom levels, and a replayed record
reproduces the frame exactly with any scale.

**Status.** Done but for replay, which waits for `05-wire:01-relay` and
`05-wire:03-replay-in-testing`.

**Spec.** §6.2.
