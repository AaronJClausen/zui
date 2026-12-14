## 16-defects:51-card-settling-frames — The test card settles in the frames its reason gives

The card holds each scene for three frames, but the reason it gives
accounts for two.

**Grounding** (at `75d75df0`, from the comment audit of `apps/`: read in
the code, not reproduced).

- `settling_frames = 3` (`apps/test_card/src/card.zig:81`), whose doc
  says "the first frame places what the second's input aims at".
- It paces the script (`script.zig:140`, `:206`, `:258`), the headless
  snapshots (`headless.zig:71`), the native host's scenes
  (`hosts/native/examples/test_card.zig:164`, `:169`) and
  `root.zig:216`.
- A test note says a context's first frame has no layout to place a
  scrollbar from (`apps/test_card/src/tests.zig:99`), which may be the
  third frame's reason. `git log -S` shows only the commit that added
  it.

**Plan.** First confirm it: set it to 2 and run the test card's tests,
`smoke` in renderers/terminal and hosts/native, and `test-draw` in
hosts/web. If all pass, keep 2 and its doc; if one fails, keep 3 and
write the third frame's reason into the doc.

**Done when.**

- [ ] `settling_frames` is the fewest frames every check passes with
- [ ] its doc names the reason for each frame

**Waits for** nothing.

**Spec.** §17.2.

**Status.** Done: `settling_frames` stays 3. At 2 the test card's script
fails at step 8 of 16, "close the dialog with Escape", its frame
differing from the `focused` scene's at command 156 of 180, so the third
frame draws what the input left behind, such as the focus a closing
dialog gives back to its opener; the doc names a reason for each frame.
The Grounding's `tests.zig:99` note, a first frame with no layout to
place a scrollbar from, is not that reason. The native host's uses are
now at `hosts/native/examples/test_card.zig:158` and `:163`.
