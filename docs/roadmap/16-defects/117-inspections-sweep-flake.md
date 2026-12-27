## 16-defects:117-inspections-sweep-flake — The tour's placement sweep passes every time

The tour's test that no part is drawn a device pixel off its place gives
the same answer on every run.

**Grounding** (at `7d2d5cfb`).

- On 2026-12-26 the test "no screen's parts designed equal or aligned
  are drawn a device pixel apart, at every spacing, text size and
  direction and at scales 1 to 2" failed once, in a run of every
  package's tests, with `error.FramesDiffer`: `inspections`, spacing
  `roomy`, text size `smaller`, text scale 1, left to right, at scale 2,
  "no two frames laid out alike". The three runs after it passed.
- `settledFrames` (`apps/tour/src/misplacement_tests.zig:38`) settles a
  frame, draws the same one with its lengths unrounded, and fails when
  their element counts differ in each of four window sizes.
- The lead held: Inspections' photos are decoded by tasks that sleep 120
  to 600 ms (`decodePhoto` in `apps/tour/src/screens/inspections.zig`),
  and the harness's `settledFrame` shows four frames without waiting for
  them.

**Plan.** Make it fail on demand, running the one test with every core
busy, and print which elements the two frames do not share. Mend the
cause where it lies: if it is the photos, the harness settles only once
every load has landed. No retry is added.

**Done when.**

- [x] the failure reproduced and its cause written here
- [x] 50 runs of the test with every core busy pass

**Waits for** nothing.

**Spec.** None.

**Cause.** A photo landed between the settled frame and the unrounded
one. With 24 busy loops on this machine the test failed in 12 of 70
runs. Printing the first element at which the two frames' ids differ
gave, every time, a tile's `picture` (a skeleton or a progress bar, with
its few children) in the settled frame and the decoded photo's boxes in
the unrounded one, with counts such as 875 against 883, in `inspections`
at a different setting each run, since each of the tile's photos lands
at its own time between 120 and 600 ms after it is first shown. No
window size tried in `settledFrames` helps when a photo lands in the
frame pair of each of its four attempts. A list that declares a row more
in one frame, which the four sizes are for, is a different difference,
and was printed on other screens in passing runs.

**Status.** Done, but for the owner's look. `Harness.awaitDecodes`
(`apps/tour/src/tests.zig`) runs frames, sleeping 10 ms between, until
no slot of `gate_photos` is wanted, loading or abandoned, and fails with
`error.DecodesNeverFinished` after 2000 waits; `settledFrames` calls it
after its first settling, so the frame pair that is compared sees every
photo landed. `settledFrame` itself is unchanged, so the tests that look
at loading states keep what they see. No retry was added and
`areLaidOutAlike` is as it was. Measured: before, 12 of 70 runs failed
under 24 busy loops; after, 57 of 57 passed in three batches of under 5
minutes each (18, 19 and 20 runs); an unloaded run takes about 10 s
against 7 s. `zig build check` in `apps/tour/` and the root passes. The
orchestrator still moves the item to `docs/progress/` and edits the
queue.
