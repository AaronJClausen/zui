## 11-polish:52-port-model — The port the tour simulates

The model every page of the rebuilt tour reads: the Port of Saltmere's
tide, weather, vessels, berths, tugs, cranes, reefers and grid, stepped
by simulated time, deterministic, with no zui in it.

**Grounding** (at `34442b3`). Each screen makes up its own world: Harbor
publishes invented fleet metrics (`apps/tour/src/screens/harbor.zig:8`),
Kanban keeps its own cards, Log Tail its own lines, and Time Machine a
world of balls that is a pure function of its input log
(`apps/tour/src/screens/time_machine.zig`). Nothing one screen does is
seen by another. The tour compiles for `wasm32-freestanding`
(`apps/tour/src/freestanding.zig`), so the model may use no threads,
files or OS calls. `apps/tour/STORYBOARD.md` §2 is the model's design.

**Plan.** `apps/tour/src/port/`, importing only `std`: the tide, a
12.4-hour cycle; weather fronts; a traffic generator whose deep-draft
arrivals bunch around high water; vessels with length, draft, cargo,
position, heading, phase and ETA; six berths; tugs and pilots; cranes;
reefer stacks and a shore-power grid whose controller defers reefers
when crane load passes the soft cap; the port's rules (under-keel
clearance, wind limits, tugs by wind, grid cap); commands (accept,
queue, clear to approach, hold, release for discharge, customs hold,
reassign a crane, report a delay); and the events and telemetry the
pages read. `Port.step` advances by simulated seconds from a seed, a
scenario and the commands given, into storage fixed at `init`, and
`checksum` hashes the state. Four scenarios: *Spring tides*, *Night
gale* with its recorded allision at berth 4, *Peak season* and *Quiet
Sunday*. Its tests are `apps/tour/src/port/tests.zig`, imported from the
tour's.

**Done when.**

- [ ] a scenario stepped twice from one seed and one list of commands
  ends at the same checksum, in all three optimize modes and in the
  tour's `wasm32-freestanding` check
- [ ] in *Spring tides*, most deep-draft arrivals fall within the tide
  windows around high water, and the grid's load, once over its soft
  cap, is brought back under it by deferring reefers
- [ ] *Night gale* stepped as recorded reaches contact at berth 4, and
  the same run with two tugs does not
- [ ] nothing is allocated after `init`, and a command or vessel past
  the model's capacity is refused and counted

**Waits for** nothing.

**Spec.** §6.8, §17.2.

**Status.** Done. `apps/tour/src/port/` (`port.zig`, `tide.zig`,
`weather.zig`, `scenarios.zig`) is the model, `Port(Capacity)`, with no
allocator: every count is fixed by its `Capacity`, and a vessel, a
command or an incident past it is refused and counted. It keeps only
integers, its tide drawn from a sine table made at compile time, and
draws its randomness at fixed widths, so a day of *Spring tides* ends at
the checksum `0xae34f586afb83463` in all three optimize modes, natively
and on `x86-linux`; two draws of the width of `usize` had first made the
32-bit run differ. Events and telemetry are rings each reader keeps its
own place in, counting what it missed. With `Rules.automatic_planning`,
the model accepts, queues, clears and releases vessels itself, so the
port lives with no one at the board; the captain portal's vessel waits
for its master's request. In *Spring tides*, at least 80% of deep-draft
arrivals are within 90 minutes of a high water, and the grid is over its
soft cap for at most six ticks running; *Night gale* reaches contact at
berth 4 at 31 knots once a tug is cast off at 03:08, and not when both
are kept or under the rule of two tugs above 25 knots. The tour's `test`
runs `src/port/tests.zig`, and its `check` compiles the model for
`wasm32-freestanding` through `src/port/freestanding_check.zig`. Nothing
of the tour reads it yet: `11-polish:55-schedule-and-harbour` does.
