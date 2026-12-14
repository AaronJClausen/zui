## 16-defects:49-tick-speed — A vessel moves by its speed whatever the tick

The port model moves a vessel its speed in cm/s as decimetres each tick,
which is right only while a tick is 10 s.

**Grounding** (at `75d75df0`, from the comment audit of `apps/`: read in
the code, not reproduced).

- `tick_seconds = 10` (`apps/tour/src/port/port.zig:10`).
- `sail` (`port.zig:1115`) takes `speed`, in cm/s, from
  `distance_to_pilot_station_decimetres` once a tick.
- `moveToward` (`port.zig:1426`) uses the speed as `step_decimetres`.
- 10 s at 1 cm/s is 1 dm, so both are right today; nothing ties them to
  `tick_seconds`.

**Plan.** First confirm it: a test that shows the distance a vessel
covers in one tick equals its speed × `tick_seconds`, in decimetres.
Then derive both steps from `tick_seconds` in one place, so the run, and
every checksum, stays the same at 10 s.

**Done when.**

- [ ] `sail` and `moveToward` step by speed × `tick_seconds`, converted
  to decimetres, in one place
- [ ] the port's tests and checksums are unchanged

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done: `decimetresPerTick(speed)`, speed × `tick_seconds` in
decimetres, is the port's one conversion: `sail`, `moveToward`, the
delay's distance, the starting distance and both estimates of arrival
use it, and a test pins it. The port's 47 tests and checksums are
unchanged at 10 s. The Grounding's `sail` computes its speed from the
planned speed, weather and swell, not from the distance to the pilot
station.
