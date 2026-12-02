## 02-frame-record:08-next-frame — `nextFrame()`

**Grounding.** `needsFrame` is yes or no. A blinking caret needs "a
frame at this instant", and a frame-rate cap needs to know it.

**Plan.** `NextFrame = union { immediately, at: Instant, on_event }`,
from requested frames, pending sources, `requestFrameAt`, momentum and
gesture timers. `needsFrame` goes.

**Done when:** a test's caret blinks with frames only at its instants,
and an idle context reports `.on_event`.

**Status.** `requestFrame`, `requestFrameAt` and pending sources
(`02-frame-record:11-sources-in-core`) are done; so are long-press and
double-tap timers and momentum (`07-gestures:01-gesture-arbitration`).

**Spec.** §6.6.
