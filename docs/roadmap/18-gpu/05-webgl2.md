## 18-gpu:05-webgl2 — WebGL 2

The page executes the same primitives with the same shaders as OpenGL
ES.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-03: The drawing code exists three times.**
  `renderers/webgl/src/draw_list.zig:496-895` copies
  `renderers/sokol/src/renderer.zig:588-988`: the outline tracer, the
  subpixel grid, the clip and transform stacks, the gradient, the shadow
  and the border. The blur's taps are copied too
  (`renderers/webgl/src/backdrop_blur.zig:6` and
  `renderers/sokol/src/backdrop_blur.zig:345`).
  `renderers/raylib/src/root.zig:699` has a third tracer. The WebGL copy
  is bent to match sokol_gl: tap weights split for 8-bit vertex colors,
  gradients in bands.
- **F-26: The web path.** The host needs cross-origin isolation and
  throws without it (`hosts/web/web/host_page.mjs:30`), though its
  workers take turns one at a time (`hosts/web/src/stepped_io.zig:128`);
  there is no single-threaded build. Every `keydown` on the canvas is
  cancelled (`hosts/web/web/input_recorder.mjs:136`), which traps Tab
  and the browser's shortcuts. Two ways of running exist, a thin client
  over `zui_wire` and the host in a worker, and only the second is
  published (`hosts/web/build.zig:259`). The client is fixed to one
  context's shape (`hosts/web/src/browser.zig:9`), the package exports
  no module (`hosts/web/build.zig:160`), and the drawer's constants are
  copied by hand between Zig and JavaScript
  (`renderers/webgl/web/frame_drawer.mjs:1`). There is no URL, history,
  file dialog or fullscreen, and text entry on a phone is unproven.

**Plan.** The page's JavaScript becomes a thin executor of batches. The
layout of every record it reads is generated from Zig, not copied by
hand. It draws images. It takes in `11-polish:44-test-card-on-the-web`,
retired into it: the test card's scenes are among what the page draws
and is compared on. WebGL 2 shares nothing between contexts, so a
content stream on the page takes `pixels_copied` from a worker's
`ArrayBuffer`, `SharedArrayBuffer` or `ImageBitmap`, or a layer the host
places over the canvas (SPEC.md §16.9.6), and declares no `zui_sharing`.

**Done when.**

- [ ] the page's drawer passes
  `17-draw:04-conformance-on-the-reference`'s suite in a browser
- [ ] no constant is written twice, in Zig and in JavaScript
- [ ] an image declared in a frame is drawn on the page
- [ ] the test card's scenes are drawn on the page and compared with the
  reference's, a failing pixel named by the card's region that holds it,
  as `11-polish:44-test-card-on-the-web` planned
- [ ] `test-demo` declares the test card's scenes in the worker and
  checks each against the scene the native build lays out, frame for
  frame

**Waits for** `18-gpu:04-opengl`.

**Spec.** §16.4, §20.1; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.
