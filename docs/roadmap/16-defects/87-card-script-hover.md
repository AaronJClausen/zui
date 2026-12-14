## 16-defects:87-card-script-hover — The test card's script passes its hover step every run

`zig build smoke` in `hosts/native/` once failed the test card's script
at its first step, and passed when run again.

**Grounding** (at `e9467fb3`, from the run of 2026-12-14: seen once, not
reproduced).

- The failure: "the script failed at step 1 of 16, "hover the button":
  its frame differs from the `hovered` scene's at command 161 of 180", a
  rectangle with the same bounds and id, `(328, 304) 64 × 28`, so its
  color, the hover's, differed (`apps/test_card/src/root.zig:262`).
- It ran after a long series of builds and tests on this machine, with
  Hyprland's pointer wherever it was left.
  `zig build test-card -- --script` passed three times alone on the same
  commit, and `smoke` passed when run again.
- Two causes fit: the real pointer, entering or leaving the window,
  moves the hover the script set; or the frame was compared before the
  hover had settled, which `settling_frames`
  (`apps/test_card/src/card.zig`) exists to prevent.

**Plan.** First reproduce it: run the script many times, with the
pointer resting over the window, moving across it, and away, and with
every core busy. If the real pointer is the cause, have the host ignore
pointer events the script did not make while it runs, or place the
window where no pointer reaches; if timing is, find the frame the hover
lands on. If 50 runs under each condition pass, record that it was not
reproduced and retire the item.

**Done when.**

- [ ] the cause is found, or the item says it was not reproduced in 50
  runs under each condition
- [ ] `zig build test-card -- --script` in `hosts/native/` passes 50
  runs in 50 with the pointer over the window and every core busy

**Waits for** nothing; it needs a Wayland session.

**Spec.** §17.2.

**Status.** Not started. Opened 2026-12-14.
