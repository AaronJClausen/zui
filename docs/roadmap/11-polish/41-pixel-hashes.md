## 11-polish:41-pixel-hashes — The test card's pixels against the reference

T4 of `docs/plans/test-card.md`, redone on the CPU reference: each
scene's pixels compared with the reference's, so nothing is approved for
each rasterizer. It was *Pixel hashes per rasterizer*, each scene's
pixels hashed per rasterizer, with the approved image rebuilt from its
commit on a mismatch; D-15 (*Approved images*,
`docs/roadmap/decisions.md`) replaces that plan, since the reference's
pixels are exact on every machine.

**Grounding** (at `cddd4a1`; confirmed at `b04c6c0`, and changed by
`17-draw:04-conformance-on-the-reference`). GPUs and llvmpipe round
blends differently, so `hosts/web/web/check_draw.mjs:30` and `:36`
allowed 2 levels a channel and 5; that allowance is gone, and
`test-draw` compares with the CPU reference. `ReadBack`
(`core/zui_testing/harness.zig:26`) reads a renderer's frame back, at
`renderer_viewport`'s size alone. `zui_testing.reference_tolerances`
(`core/zui_testing/reference_comparison.zig`) is the tolerance for each
kind of primitive, and `zui_draw.reference.markKinds` says what drew
each pixel. `test-draw` writes failing frames to
`ZUI_WEB_DRAW_FAILURES`, which CI uploads.

**Plan.** The approved image of each scene is the one
`17-draw:03-cpu-reference` draws and commits,
`apps/test_card/snapshots/<scene>.reference.png`, compared exactly with
the reference's own drawing. Each renderer's `test-card -- --check`
reads its frame back, has the reference draw the same frame with
`zui_draw.reference.markKinds`, or reads the approved image and a kind
map written beside it by `zig build approve`, and compares each pixel
within `zui_testing.reference_tolerances` for the kinds that drew it, at
the scales of `zui_testing.reference_scales`, as the renderer suite
does. On a mismatch: the drawn image, the approved one and a diff image,
to `ZUI_TEST_CARD_FAILURES`, with each differing region named, its kind,
count, largest difference and bounds; CI uploads them. No table of
rasterizers, no reference cache and no worktree builds of an approved
commit: a new GPU or Mesa needs no approval.

**Done when.** Every renderer's `test-card -- --check` passes against
the reference's images within `reference_tolerances`, here and in CI; a
one-pixel change to the reference's corner fails its exact check; a
change to a GPU renderer's corner past the tolerance fails naming a
rectangle's edge and writes the three images.

**Waits for** `11-polish:39-frame-snapshots`,
`17-draw:03-cpu-reference`, `17-draw:04-conformance-on-the-reference`,
and, for the GPU renderers to pass, `17-draw:05-renderers-on-draw`.

**Spec.** §20.1.

**Status.** Built and passing here; CI has yet to run it. The comparison
is `zui_testing.compareImages`
(`core/zui_testing/image_comparison.zig`): two images by the kind map of
the reference's drawing, within `reference_tolerances`, the differing
pixels gathered by the card's region and kind with their count, largest
difference and bounds, and a diff image. `zui_card_check`
(`draw/src/card_check.zig`, a module of `zui_draw`) holds every scene
until it settles, at each scale of `reference_scales`, has the reference
draw it, compares it with what a renderer drew and, at a scale of 1,
with the approved PNG too, and writes the drawn, reference (or approved)
and diff images to `ZUI_TEST_CARD_FAILURES` when it is set. The three
GPU backends' card tests and the GPU renderer's test now compare through
`compareImages`, accepting what they did.
`zig build test-card -- --check` in `hosts/native/` draws every scene
offscreen at the four scales and in its window, and `zig build smoke`
there runs it, with `ZUI_TEST_CARD_FAILURES` and an upload of the images
set in the `native-linux` job of `ci.yml`; the CPU renderer's
`zig build conformance` draws every scene offscreen at the four scales
through the same check. It passed on Vulkan and on OpenGL, on Wayland
and on X11, with no tolerance changed and no approved image. A window is
compared at the pixel size the host gave it (640 by 385 on this
machine's Xwayland), after the run, since the X11 host holds its next
frame for 100 ms of an unanswered one and the reference's drawing is
slow. The faults: a card drawn with rounder corners than the reference
fails naming a rectangle's edge and writes the three images
(`draw/src/card_check.zig`), and a corner a level off passes the
tolerance and fails the exact check against the approved image. Left to
the orchestrator: the row in `ROADMAP.md`, and moving this item once CI
has run `native-linux`.
