## 26-profile:08-startup-and-close — Startup and closing

The report shows how long the application took to show its first frame
and to go away, and what of it could be done later or sooner.

**Grounding** (at `9647de6`). `01-measure:02-startup-benchmarks`
measures the core's `init`; stage 3 timed the demo's first frame at 288
ms after the process started (ROADMAP.md, *Where we are*). The record
carries no instant a frame is shown until D-10
(`19-present:01-contract`), and a host keeps time only from
`19-present:03-hosts-keep-time`. Closing is the `Lifecycle` terminate
request (`core/src/input.zig:267`).

**Plan.** Startup from the process's creation (`/proc/self/stat`,
`GetProcessTimes`) to the instant the first frame is shown, in phases:
before `main`, the host and renderer's `init`, the application's `init`,
the first record, the first frame, and its presentation. Work on the UI
thread before the first frame that the first frame does not read (a load
whose result is first delivered later) is reported as a candidate for
after the window opens or for the background, and work the first frame
waits on as what to start earliest. The application may name phases of
its own. Closing from the close request to the process's end: the last
frame, each `deinit`, flushes, and I/O, with what could be done after
the window is hidden, and what should be done before the user asks to
close.

**Done when.**

- [ ] a test application that loads a file it shows only later has the
  load reported as able to wait, and its startup time with and without
  it compared
- [ ] a test application that writes a large file at close is reported
  with the time after its window could have been hidden

**Waits for** `26-profile:05-analyzer`, `19-present:03-hosts-keep-time`.

**Spec.** The profiler's section of §19, §6.2, §7.1.

**Status.** Not started.
