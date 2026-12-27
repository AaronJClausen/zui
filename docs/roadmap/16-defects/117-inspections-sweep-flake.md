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
- A lead, not checked: Inspections shows photos that load over 120 to
  600 ms (`apps/tour/src/screens/inspections.zig:109`), so one that
  arrives between the two frames would change what the second declares.
  A busy machine would make that likelier.

**Plan.** Make it fail on demand, running the one test with every core
busy, and print which elements the two frames do not share. Mend the
cause where it lies: if it is the photos, the harness settles only once
every load has landed. No retry is added.

**Done when.**

- [ ] the failure reproduced and its cause written here
- [ ] 50 runs of the test with every core busy pass

**Waits for** nothing.

**Spec.** None.

**Status.** Not started.
