## 11-polish:44-test-card-on-the-web — The test card in the web checks

T7 of `docs/plans/test-card.md`: the card in the two web checks that
already compare the browser with native drawing, storing nothing.

**Grounding** (at `cddd4a1`). `hosts/web: test-demo` runs the tour in a
worker under Node and checks every frame is the one
`tools/tour_frames.zig` draws natively (`web/check_worker.mjs`, wired at
`hosts/web/build.zig:110`). `test-draw` draws the frames
`tools/demo_stream.zig` streams, one per screen (`compared_frames`,
`hosts/web/build.zig:205`), with the sokol renderer
(`tools/draw_reference.zig`) and in headless Chromium, and compares them
in `web/check_draw.mjs`. `hosts/web/` names `apps/tour/` by path.

**Plan.** `hosts/web/` names `apps/test_card/` by path. A worker that
declares the card's scenes for `zui_webgl.Renderer`, checked by
`test-demo` against the scenes drawn natively, frame for frame; and the
card's scenes in `test-draw`'s stream, after the tour's, compared as the
tour's are, a failing pixel named by the card's region that holds it.
Both compile for `wasm32-freestanding` in `check`. `hosts/web/README.md`
and `docs/development.md` say what each check now covers.

**Done when.** `test-demo` and `test-draw` pass with the card's scenes,
here and in CI; moving a region in the WebAssembly build alone fails
`test-demo` naming that scene, and a WebGL change to one region's corner
fails `test-draw` naming that region.

**Waits for** `11-polish:39-frame-snapshots`.

**Spec.** §20.1.

**Status.** Retired: folded into `18-gpu:05-webgl2`, where the page's
drawer is checked against the CPU reference and the test card's scenes
are among what it draws (D-15, D-16; the platform audit's §8). The
WebAssembly half, the card laid out by the worker as natively, goes with
`test-demo` into `18-gpu:05-webgl2` as well.
