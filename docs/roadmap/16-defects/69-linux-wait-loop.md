## 16-defects:69-linux-wait-loop — The Linux hosts end a wait by one loop

The Wayland and X11 hosts write the same wait around `frame_pacing`,
building the facts three times a turn, and only X11 resets compose state
when the focused window closes.

**Grounding** (at `a61d5d3a`, from `SEAM-AUDIT-2026-12-13-a61d5d3a.md`,
finding 8: read in the code, not reproduced).

- The twins, every difference between them and the decisions the owner
  made on 2026-12-13 are in the audit's finding 8.

**Plan.** Item 19 of `SEAM-PLAN-2026-12-13-a61d5d3a.md`, as one commit
or more.

**Done when.**

- [ ] a test that closing the focused window mid-compose leaves no
  compose state passes on both
- [ ] `frame_pacing.waitStep` serves both hosts
- [ ] `zig build test` and `smoke` pass in `hosts/native/`, and the tour
  idles at 0% CPU

**Waits for** nothing.

**Spec.** §16.4.

**Status.** In progress. Opened 2026-12-13. Plan item 19 is built: a
conformance test on each backend closes the focused window mid-compose,
which caught Wayland keeping its compose state (now reset in
`zuiCloseWindow`, as X11 does); `frame_pacing.waitStep` ends both hosts'
waits, the facts gathered once per turn and again only after
`waitForEvents` dispatches queued events; `awaitsPollAtOnce`, `factsOf`,
`takesFrame`, `OpenWindowFacts` and `soonestRefreshAfter` are shared in
`frame_pacing`. Next: `zig build test` and `smoke` in `hosts/native/`,
and the idle measurement, at the end of the orchestrated run. Baseline
(item 01 of the plan, 2026-12-13, at `e924cd7`):
`zig build tour -- --measure-idle` in `hosts/native/` under Wayland on
Vulkan: 15.1 ms of CPU over 10 s (0.151% of one core), 6 frames, 5
wakes.
