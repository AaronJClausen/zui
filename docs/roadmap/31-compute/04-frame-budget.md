## 31-compute:04-frame-budget — Each frame's budget

The program learns, each frame, how much of each device zui left it.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** `zuiFrameBudget` in `zui_app`, from the frame clock, the
pacing, zui's own CPU time from declaration to submission, and the
newest `zuiTimings`; `FrameClock` gains whether the display's refresh is
variable and its range, from each host.

**Done when.**

- [ ] on the Windows and Linux hosts, a frame's budget is reported each
  frame, with a variable refresh where the display has one

**Waits for** `31-compute:03-gpu-timing`,
`19-present:03-hosts-keep-time`.

**Spec.** §16.3, §19.5.

**Status.** Not started.
