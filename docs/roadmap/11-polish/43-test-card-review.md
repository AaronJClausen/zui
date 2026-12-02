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

**Status.** Not started; held for `11-polish:41-pixel-hashes`.
