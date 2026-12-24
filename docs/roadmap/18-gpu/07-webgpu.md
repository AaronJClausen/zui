## 18-gpu:07-webgpu — WebGPU

The page uses WebGPU where the browser has it.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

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

**Plan.** A second executor on the page, chosen at run time, with WebGL
2 as its fallback, and WebGL 1 after it once `18-gpu:11-webgl1` is
built. Like WebGL 2 it shares nothing: a content stream takes
`pixels_copied`, by `writeTexture` or `copyExternalImageToTexture`, or a
layer over the canvas (SPEC.md §16.9.6).

**Done when.**

- [ ] the page passes `17-draw:04-conformance-on-the-reference`'s suite
  through WebGPU
- [ ] a browser without WebGPU draws through WebGL 2 with no change to
  the application

**Waits for** `18-gpu:05-webgl2`.

**Spec.** §16.4; the GPU contract, to be written by
`18-gpu:01-contract`.

**Status.** Not started.
