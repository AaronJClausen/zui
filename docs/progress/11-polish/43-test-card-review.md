## 11-polish:43-test-card-review — The test card's review mode

T6 of `docs/plans/test-card.md`: approving a scene by looking at it, in
the card itself.

**Grounding** (at `cddd4a1`). Until this item, `--approve` writes the
snapshots, dumps and hashes, and the images go to
`ZUI_TEST_CARD_FAILURES` for any viewer.

**Plan,** redone on the reference (D-15). `--review` shows each scene
that differs: the frame the reference draws now and the approved image
it drew before, side by side, the diff over them, and the snapshot's
text diff; a key approves it, rewriting the scene's reference image and
snapshots. Approval is of the reference's drawing alone, since every
other renderer is compared with it by `11-polish:41-pixel-hashes`. Built
on the card's own renderer and host, so it runs wherever the card does.

**Done when.** Changing a region, reviewing and approving it leaves
every check green, the files changed only for that scene.

**Waits for** `11-polish:41-pixel-hashes`, `17-draw:03-cpu-reference`.

**Spec.** §20.1.

**Status.** Done. The screen is `zui_test_card.review`
(`apps/test_card/src/review.zig`): `Screen(Ui)` and `App(...)`, handed a
`SceneDifference` for each scene that differs (its pixels by region, the
differing lines of its snapshots from `differingLines`, whether the
terminal's snapshot will go stale) and, on a renderer with images, three
images for each, the approved one, the drawn one and red marks over the
pixels that differ. It imports no renderer, host, font system or `draw/`
and still compiles for `wasm32-freestanding`. Keys and buttons walk the
scenes, toggle the difference over both images, scroll the lines (a list
that declares only the rows in view, so a scene that moved everything
still fits the context's text budget) and ask for the approval; with
nothing to review it says so. The target is
`zig build test-card -- --review` in `hosts/native/`, which passes the
card's `snapshots/` (`--snapshots <dir>` names another,
`--frames <count>` quits): `zui_card_images`, a new module of `zui_draw`
(`draw/src/test_card_images.zig`), has the CPU reference draw the scenes
in the order the approved images were drawn in, compares them and the
two snapshots with the directory at run time, and approves a scene
through `approveImage` and `headless.approveSnapshot`, which
`zig build approve` in `draw/` and in `apps/test_card/` now call,
writing no file that already holds what is drawn. `<scene>.terminal.txt`
stays the terminal's; the screen says so under a scene whose cells
snapshot changed. A scene is drawn after the ones before it, since the
card's frames depend on them, so the review draws every scene once, in
order, and keeps the drawings. Verified: in a temporary directory,
`draw/` approves every scene, changes two scenes' image and snapshots,
finds each in the card's regions, and after approving one finds its
files as they were and the other's still changed, then every comparison
passing (`zui-draw-card-images`, 2 tests, the second on a directory with
no file); `apps/test_card/` runs the screen on all four renderers with
no, one and several scenes, by keys alone, walking, toggling, scrolling
and asking, every frame's diagnostics clean, and tests the lines that
differ (4 tests); a real window on this machine, on a copy of
`snapshots/` with a replaced image and two changed snapshots, shown by
`-- --review`, walked, toggled and approved by key, ended with every
file as the committed one and "Nothing to review"; against the committed
files it reports no scene that differs; and `zig build smoke` in
`hosts/native/` passes.
