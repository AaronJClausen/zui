## 26-profile:03-io-and-waits — I/O and waits

Every read, write, sleep and wait an application makes is in the trace,
and so is every moment the UI thread stood still waiting for work that
was meant to be asynchronous.

**Grounding** (at `9647de6`). `std.Io`'s calls all go through its
`vtable` (Zig 0.16's `lib/std/Io.zig:26`, `:51`), so an `Io` that wraps
another sees each operation. zui's sources and `zui_async` deliver
outside work to a frame (SPEC.md §14); `beginFrame`'s `wait_for_frame`
zone is the only wait the core makes (SPEC.md §16.5).

**Plan.** `zui_profile.Io(inner)`, an `Io` the application passes where
it passed its own, records each operation's kind, its bytes, the thread
and task it ran on, and when it began and ended. An await that finds its
future unfinished records a wait on the thread that awaited, with the
call site, so blocking is shown however asynchronous the code meant to
be. On Linux the scheduler's switches (`perf_event_open`'s
`context-switches` with call stacks) add the time a thread spent off the
processor and why. The analyzer joins them: each frame's waits on the UI
thread, the I/O each frame waited for, and work that ran in series
though nothing made it depend on the work before.

**Done when.**

- [x] a test application whose frame awaits a slow read shows the wait,
  its call site and the read in the trace, and the report names it
- [x] two reads started one after the other with no dependency are
  reported as able to overlap
- [x] with the wrapper, an application's results are unchanged

**Waits for** `26-profile:02-collector`.

**Spec.** The profiler's section of §19, §14.

**Status.** Done. `zui_profile.Io(inner)` wraps up to `max_wrapped_ios`
`Io`s, each a slot holding the inner `Io` behind one static
`std.Io.VTable`, and records every field of it, named by the field, as
`io_begin` and `io_end` with the task, the result and the bytes; the
same `inner` wrapped again, as `zui_app` does each frame, gives the same
`Io`. `async`, `concurrent`, `groupAsync` and `groupConcurrent` record a
`spawn` and copy the task's arguments behind a header into a stack
buffer of the nearest of eight sizes, 64 bytes to 1 MiB, so the task
records `task_begin` and `task_end` where it runs. An await finds its
task in a table from the inner `Io`'s future to the task id, added to
the spec with this item as `Config.max_pending_tasks`, row 9 of
§19.12.10, since `await` and `cancel` are given nothing else to name it
by; `groupAwait` and `groupCancel` are awaits of task 0. Each await
keeps up to `wait_frames` return addresses from a walk of frame
pointers, which Zig 0.16 keeps on x86-64 Linux in Debug, ReleaseSafe and
ReleaseFast alike, so the tests find the awaiting function's call site
in all three. On x86-64 Windows the frame pointer sits at an offset into
its frame rather than at the saved one, so the frames do not chain: CI
found the walk empty there, and an await there keeps no frames and is
counted as cut short. On Linux each thread opens `perf_event_open`'s
software `context-switches` with switch records as it claims its ring
(`core/zui_profile/perf_events.zig`), and the writer copies them into
`SAMP` sections of kinds 1 and 2, their times converted to the clock's
ticks. With `perf_event_paranoid` at 2 the kernel refuses a sample in
the kernel, so a switch off the processor has no call stack there; at 1
or below it is a sample with the thread's user stack. Eight tests in
`core/zui_profile/io_tests.zig` read the trace back: the wait on a slow
read with its spawn, task, read and call site; two reads in series on
one thread with no task or await between; the same bytes and errors
through the wrapper; `max_wrapped_ios` and `max_pending_tasks` counted;
a group followed; `Io(inner)` is `inner` without a run and without the
profiler; and a sleeping thread's switches. `zig build test` went from
895 to 903 tests. `zig build counts` is unchanged, every one of its 175
rows +0.00%. With the switches open on the calibrating thread, a zone
measured 13.8 ns in most runs of `zig build profile-zone-cost` and 15.1
to 17.7 ns in the rest, against 13.7 ns in every run before (normal
mode); opening the event and closing it again before calibrating
measured 13.8 ns every time, so the cost comes with the event open, and
the calibration, taken with it open, is the one the run pays.
`26-profile:05-analyzer`'s reports name the wait with the awaiting
function's call site and the read it waited for, and two reads in series
as able to overlap, which `profile/src/analyzer_tests.zig` checks.
