## 19-present:07-pushed-host-pacing — A pushed host's frame clock is checked

The suite for a pushed host checks its frame clock, as the pulled host's
does.

**Grounding** (at `525d876`, from slice 4 of
`19-present:03-hosts-keep-time`).

- `zui_testing.findPacingViolation` plays the application loop for a
  pulled host: it calls `host.zuiWait(.next_display_frame)` between
  frames (`core/zui_testing/host_conformance.zig:316`, `:357`), so it
  does not compile for a host that declares `zuiRun` and no `zuiWait`,
  which `zui.checkHost` requires of a pushed host
  (`core/src/contracts.zig:278`).
- `zui_testing.expectPushedHostConforms` runs `zuiRun` with a driver of
  its own and checks how the host schedules its steps, never a frame
  clock (`core/zui_testing/loop_conformance.zig:36`, `:44`).
- The web host keeps a frame clock (`hosts/web/src/host.zig`,
  `zuiFrameClock`, `zuiPresenting`) and is the only pushed host that
  does. Its tests pass `findPacingViolation` through
  `PulledScriptedHost`, a wrapper that gives the host a `zuiWait` which
  waits for the animation frame the host scheduled, on a
  `ScriptedPlatform` with a display of its own (`display_refresh_ns`).

**Plan.** `expectPushedHostConforms` gains a pacing check, with a
`pacing` option as `expectHostConforms` has, for a pushed host that
declares `zuiFrameClock` and `zuiPresenting`: its driver presents frames
as `zui_app` does, each step asking `.next_display_frame` while the
clock is ready, and the suite checks what `findPacingViolation` checks
of a pulled host, with the host's own loop in the place of the wait:
that a record predicts when its frame is shown and the clock knows the
refresh, that frames each followed by the next display frame come no
faster than half a refresh and no slower than a refresh and a moment,
that the last is reported shown, and that no frame is declared while the
clock is not ready. The harness gives the suite a display it can wait
on, as the web host's scripted platform does. The web host's wrapper in
`hosts/web/src/host.zig`, `PulledScriptedHost` and `PacingHarness`, is
replaced by the suite's check, and the web host's `zig build test` runs
it at 60 and 144 Hz.

**Done when.**

- [ ] `expectPushedHostConforms` checks a pushed host's frame clock when
  its harness asks, and a host that holds a frame past its display's
  next, or declares one the clock is not ready for, fails with a named
  violation
- [ ] the web host passes it, and the wrapper in
  `hosts/web/src/host.zig` is gone
- [ ] SPEC.md §19.4 says the pushed host's suite checks the clock, and
  the row of ARCHITECTURE.md §7 about it is closed

**Waits for** nothing open: the wrapper it replaces was written by
`19-present:03-hosts-keep-time`'s web slice.

**Spec.** §16.3, §19.4.

**Status.** Not started.
