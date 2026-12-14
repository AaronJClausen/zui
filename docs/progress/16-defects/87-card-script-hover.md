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

**Status.** Done: cause found and fixed on 2026-12-14. The failure
reproduced at once with the pointer resting over the window (2 of 5 runs
failed at step 1, "hover the button", with the same rectangle at command
161), and also with the pointer away (5 of 15) or moving across it (9 of
15), failing at other steps too (the Tab step, the click that clears
focus, the typing step): the host took the real pointer's and keyboard's
events as well as the script's, so a real `wl_pointer` enter or motion,
or a keyboard leave from focus moving with the pointer, undid what the
script had set. The Wayland host (`ignores_compositor_input`) and the
X11 host (`ignores_server_input`) now drop the pointer and keyboard
events the display server sends, set by a new `begin` on the test card's
`ScriptDriver` when the script starts. After the fix: 50 of 50 passes
with the pointer resting over the window, moving across it, over the
button and away, each with all 20 threads busy, and 50 of 50 without
load for the first, second and third; none failed. Not run:
`ZUI_HOST_BACKEND=x11`, whose filter compiles but was not exercised. The
Grounding's `root.zig:262` is now the `outcome.fails()` line in `run`,
which still holds.
