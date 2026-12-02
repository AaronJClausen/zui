## 16-defects:18-idle-check-and-the-minute-wake — The web page's idle check holds while the port's clock turns

`hosts/web`'s `test-site` passes every run, as it did before the port
model woke the frame.

**Grounding** (at `07a77ee`). `check_site.mjs` allows 3 frames in a 2 s
idle wait, `idleFramesMost`, sized for the tour's heartbeat, which
refreshes its status bar each whole second. The port feed also wakes the
frame when the shown minute turns: every 2 s of real time at 30×. A
minute's wake that misses a heartbeat's frame makes 4, and the check
fails, as "the tour drew 4 frames in 2 s idle on the Overview, under the
mouse". Measured with a fresh cache each run: 2 failures in 5 at
`f717bb6`, 1 in 5 at `a27fef5`, once in the container at `a27fef5`. A
gate that opens and shuts every simulated minute changes nothing, so the
yard's events are not the cause.

**Plan.** Either the feed's minute wake and the heartbeat share a frame,
so that the port's clock costs no frame of its own, or the check counts
the frames the page's state asks for and allows one for each minute
turned. Prefer the first: it is what an idle page should cost.

**Done when.**

- [x] `test-site` passes ten runs in a row, each with a fresh cache
- [x] a tour test shows a minute's turn and a heartbeat drawn in one
  frame

**Waits for** nothing.

**Spec.** §14, §20.2.

**Status.** Done. Found on 2026-11-29 by local CI's
`hosts/web: test-site`, with its cause measured by
`11-polish:62-port-model-gaps`'s worker, and seen in `test-host` too, as
"the worker took 4 turns in 2 s idle on Clickable Chaos, with reduced
motion". The first of the Plan's ways was taken, and it took two
changes. The port feed is told the heartbeat's phase
(`PortFeed.followHeartbeat`), and the shown minute's turn waits for the
first heartbeat at or after it, both where the frames step the model
(`nextChangeAt`) and where the producer does
(`nanosecondsUntilNextStep`, the web's way): the feed's clock starts at
the first frame, so without that its minutes turned a frame after a
heartbeat, or at any phase on the web, and cost a wake of their own. And
the web host clears a wake after it steps its tasks, not before, since
the frame that turn runs draws what they published; a producer's wake
inside a heartbeat's turn had cost a second turn on the next animation
frame. Measured here by running each check's Node script ten times on
one page built from this commit, the tour unchanged between runs:
`check_host.mjs` 10 passes in 10, from 2 and 5 failures in 10 with only
the frames' minute aligned, and `check_site.mjs` 10 in 10, from 2
failures in 5 at `f717bb6`. The tour's tests show the minute never
waking the frame on its own, on the frames and on the producer.
