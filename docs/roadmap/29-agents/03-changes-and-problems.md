## 29-agents:03-changes-and-problems — What changed, the other views, and problems

Every reply says what the action changed, the other views are there when
the outline does not answer, and problems arrive without being asked.

**Grounding** (at `46e0842`). `zui_wire` already writes a frame as a
delta from the one before (`core/zui_wire/zui_wire.zig:1`); the snapshot
format (`core/zui_testing/snapshot.zig:18`); `zui_design.audit`
(`core/zui_design/audit.zig:173`).

**Plan.** The semantic difference of two frames, by id: appeared, gone,
moved, changed, focus; the `layout`, `commands` and `picture` views; the
problems footer.

**Done when.**

- [ ] closing the test card's dialog is reported as the dialog and its
  nodes gone and focus moved, in fewer bytes than the outline after it
- [ ] `picture` of one region is the CPU reference's pixels of that
  region alone
- [ ] a label cut short, a layer overflow and a contrast failure each
  appear in the next reply's problems, and a frame with none adds no
  bytes

**Waits for** `29-agents:02-attach-and-outline`.

**Spec.** As `29-agents:02-attach-and-outline`.

**Status.** Not started.
