## 16-defects:50-stale-source-readings — A telemetry source wanted again shows no reading from before it stopped

A source the pages stop reading may leave readings in its mailbox,
published late when a page reads it again.

**Grounding** (at `75d75df0`, from the comment audit of `apps/`: read in
the code, not reproduced).

- `followTelemetryDemand` (`apps/tour/src/port_feed.zig:412`) stops a
  source no page reads by swapping its route to `.unread` and releasing
  its task; it does not empty the source's mailbox.
- `produceSource` (`port_feed.zig:642`) publishes whatever
  `producer.take()` returns when it runs again.
- `publishReading` (`port_feed.zig:632`) drops a reading only when the
  stream is full. Readings carry the run, so a restart filters them, but
  not a source that stopped and started again within one run.

**Plan.** First confirm it: a test with the feed stepped on frames: read
a source, stop reading it for some ticks, read it again, and check
whether the first reading published is older than the stop. If it is,
empty the mailbox when the source stops, or drop readings older than the
stop.

**Done when.**

- [ ] the test shows what happens, and passes after any fix
- [ ] a page that returns to telemetry sees no reading from before it
  left

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done: confirmed first, a test failing on the old code: a
source read again after the pages stopped reading it published readings
posted before the stop. Each source now counts its stops, the stepper
tags each mailbox reading with the count it saw before reading the
route, and the source's task skips readings tagged before the last stop.
The test, in `apps/tour/src/port_feed_tests.zig`, posts readings while
the task is stopped, restarts the source and sees only readings posted
since; it fails with the check removed.
