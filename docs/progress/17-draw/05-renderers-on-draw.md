## 17-draw:05-renderers-on-draw — The renderers on the drawing stage

Every pixel on every target comes through `zui_draw`; the copies,
sokol_gl and raylib are gone.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-02: Geometry is tessellated on the CPU every frame.** Every shape
  goes through sokol_gl's immediate mode, at about 120 call sites. A
  rounded rectangle is an outline of 4 × (8 + 1) points filled as a fan,
  108 vertices; a border is 216; a blurred shadow about 1,400
  (`renderers/sokol/src/renderer.zig:95`, `:716`, `:798`, `:933`).
  Anti-aliasing is 4× multisampling alone
  (`renderers/sokol/src/egl.zig:118`). Nothing is kept between frames.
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

It carries D-14 (*The raylib adapter*), under *Made* in
`docs/roadmap/decisions.md`.

**Plan.** A bridge, not the destination, which is the GPU renderer
(`18-gpu:09-gpu-renderer`) and the CPU renderer
(`17-draw:17-cpu-renderer`). The sokol renderer draws the primitives
through sokol_gfx alone, and the page's drawer draws the same primitives
through WebGL 2. The raylib renderer and its adapter host are removed
with their package, CI legs and documents. Every target keeps running.

**Done when.**

- [x] no file calls sokol_gl, and `renderers/raylib/` is gone
- [x] one outline, one gradient, one shadow and one set of blur taps
  exist in the repository
- [x] the tour and the test card run on Windows, Wayland, X11 and the
  web, and pass `17-draw:04-conformance-on-the-reference`'s suite
- [x] bytes uploaded and draw calls for the tour's frames are measured
  before and after

**Waits for** `17-draw:04-conformance-on-the-reference`.

**Spec.** §3.2, §16.2.

**Status.** Done: slices 1 to 4, raylib removed, the sokol renderer and
the page's drawer on `zui_draw`'s primitives, and the sokol renderer run
on Windows. Direct3D's pixels against the reference wait on
`18-gpu:03-direct3d`. The outline tracers and the taps' copies are gone;
each shape's coverage is the CPU reference's and a GLSL port of it in
each renderer, until `18-gpu:02-shaders` writes the one shader set.

Slice 1 removed `renderers/raylib/` with its adapter host, its
conformance harness, its `tour`, `test-card` and `review` targets, its
CI legs (`raylib-linux`, `raylib-idle` and its share of the Windows and
macOS job) and its documents. What only raylib ran moved to the native
host: `hosts/native/examples/review.zig`, the `review` step, runs the
appearance review on the sokol renderer with the same flags, its
workbench images uploaded as sokol_gfx images and its `--images` drawn
by the CPU reference from each permutation's examined frame
(`App.paintEachPermutation`), so the review's window no longer needs to
be the stage's size; its `--frames 30` run is in `hosts/native/`'s
`smoke`. The workbench there restyles within 16 ms of a save in Debug
and 5 ms in ReleaseFast. The check of the Tracy client linked moved to
`renderers/sokol/`'s Linux job. Not moved: `--screenshot` on Linux (the
native host captures its window on Windows alone), and the tour's
`--measure-startup`, which read raylib's first present and is the
profiler's to do (`26-profile:08-startup-and-close`).

Slice 2 draws the sokol renderer through `zui_draw` and sokol_gfx alone;
nothing in `renderers/` or `hosts/` calls sokol_gl. Each frame is built
into a scene by a `zui_draw.SceneBuilder` over a `zui_draw.SceneMemory`
reserved at `init`, and its primitives are uploaded as they are, 64 or
72 bytes each, and drawn as instanced quads, one draw per batch, by one
primitive shader (`renderers/sokol/src/primitives.glsl`, with
`include/primitive.glsl`), whose fragment stage is the CPU reference's
coverage, gradient, shadow and sampling line for line. Clips and
transforms are two float tables the vertex stage reads; the glyph atlas
is `zui_draw.GlyphAtlas`, RG8. A material's batch is drawn by the
material shader over the same shape, and a backdrop blur, at its batch,
by two passes of `zui_draw.BlurTaps`, the taps' one copy, before the
blurred pixels are drawn inside its shape beneath its tint
(`zui_draw.Device.backdrop_blurs`, the owner's decision of 2026-11-30 in
`docs/roadmap/decisions.md`). `zig build conformance` in
`renderers/sokol/` passes the suite as before and, compared with the CPU
reference within `zui_testing.reference_tolerances` at scales of 1,
1.25, 1.5 and 2, into `.sdr` images with one and four samples (without
the blur or the material, which the reference draws as their tint and
fallback). `hosts/native/`'s `conformance`, `smoke`, the tour's
`--frames 300 --cycle 30` and the test card's `--frames 6` pass on
Wayland and on X11. Windows is compiled by `zig build check` alone.

The tour, `--frames 300 --cycle 30` in Debug on Wayland at 1440 × 900,
counted by sokol_gfx's frame statistics (draws, and uniform bytes) and
the renderer's writes (buffers and images), `Renderer.last_frame`:

| | draws, in all | most in a frame | bytes uploaded, in all | most in a frame |
|---|---|---|---|---|
| before, sokol_gl | 49,544 (165 a frame) | 946 | 293.4 MB (978 KB a frame) | 8.4 MB |
| after, `zui_draw` | 480 (1.6 a frame) | 7 | 50.1 MB (167 KB a frame) | 2.2 MB, the frame the atlas is uploaded |

Slice 3 draws the page through `zui_draw`:
`renderers/webgl/src/draw_list.zig` and `backdrop_blur.zig` are gone.
`zui_webgl.RendererOn(Page)` builds each frame into a scene over a
`zui_draw.SceneMemory` reserved at `init`, with `Device.backdrop_blurs`
the page's answer whether its canvas can blur, and hands the page a
`DrawnFrame` that points at the scene's primitives, clips, transforms
and batches, each batch's material, and each blur's region and
`zui_draw.BlurTaps`. `web/frame_drawer.mjs` uploads the primitives once
a frame, its clips and transforms into a float texture, and draws them
as instanced quads, the fragment stage a GLSL ES 3.00 port of the CPU
reference's coverage, gradient, shadow and glyph sampling; a blur's
batch draws its tint over the blurred backdrop inside its shape, a
material's batch its pattern. `test-draw` now fails any pixel beyond its
kind's tolerance: over the tour's 13 frames the largest difference is 1
level, at a rectangle's interior, a border or a glyph, with one sample
or four, where it was 105 to 190 at edges and borders before.
`test-demo`, `test-input`, `test-host` and `test-site` pass. Headless
Chromium draws with SwiftShader: one program for every kind drew a tour
frame in about 300 ms there, so each batch is drawn in runs of one
variant of the program, by kind, corners, border and transform, each run
one instanced draw, which takes about 75 ms, against 35 ms for the
triangles before; on a GPU one program and one draw a batch would do.
That was too slow for CI's runner: the host drew Telemetry on its timer
faster than SwiftShader finished the frames, which queued until the
worker's animation frames stopped, and `test-site` saw no frame for 10
s. So each vertex now reads its primitive from an integer texture, six
to a primitive and no instancing, a pixel inside a shape skips its
edges' and corners' coverage, and a turn on a timer waits for the GPU to
finish the last frame (`FrameDrawer.isBehind`): a Telemetry frame fell
from about 89 ms to 47 ms, against 41 ms for the triangles (median of
nine, Debug, 20 threads). Counted by the drawer, `FrameDrawer.drawn`,
over `test-draw`'s 13 frames of the tour at 1440 × 900 (the glyph
atlas's 2 MB uploads aside; times the fastest of five, in Debug, as
indications only):

| | bytes uploaded a frame, mean | most | draw calls a frame, mean | most |
|---|---|---|---|---|
| before, one sample, text | 1,348,738 | 5,670,252 | 28.9 | 143 |
| after, one sample, text | 78,959 | 144,976 | 91.9 | 183 |
| before, four samples, no text | 1,013,938 | 5,334,560 | 9.0 | 18 |
| after, four samples, no text | 15,372 | 81,040 | 44.5 | 119 |

Slice 4 ran the sokol renderer on Windows 11. `zig build test` and
`zig build conformance` in `renderers/sokol/` pass: the suite and the
comparison with the CPU reference at scales of 1, 1.25, 1.5 and 2, with
one sample and four, through the sokol renderer on OpenGL (WGL), since
sokol_gfx cannot read a frame back from Direct3D 11; Direct3D's pixels
against the reference wait on `18-gpu:03-direct3d`. On Direct3D 11,
`hosts/native/`'s `conformance` passes 61 of 61, the tour's
`--frames 300 --cycle 30` in Debug and in ReleaseSafe and its
`--visit-every-screen 30` (420 frames), the test card's `--frames 6` in
both modes and the review's `--frames 30` end with 0 layer overflows, 0
glyph atlas overflows and their diagnostics ok. `smoke`'s theme check
crashed reading the text scale, a fault of the host's fixed by
`16-defects:02` (`Host.setFieldsToDefaults`). The tour reports no draws
or bytes uploaded, so none were counted on Windows. Three warnings every
window logged are gone: the device asked for feature level 11_0 alone,
and asks for 11_1 before 11_0; Direct3D's compiler warned of a division
by zero in `edgeCoverage`, whose divisions by `b` run only when `b` is
at least 1/4096, so dividing by `max(b, 1/4096)` changes no coverage;
and, that warning gone, of an uninitialized result in `deviceEdge`,
which now calls `edgeCoverage` once, last, with the same arguments as
before. The shaders were regenerated.

Since then sokol has left (`18-gpu:08-retire-sokol`), and the GPU
renderer draws the tour and the test card. Checked against it on
2026-12-08, at `794b92ae`:

One outline, gradient, shadow and set of blur taps: a search of `draw/`,
`gpu/`, `renderers/`, `hosts/` and `apps/` (Zig, shaders, `.mjs`) finds
the coverage, gradient and shadow in `draw/src/reference.zig` and, once
per language, in `gpu/src/shaders/`, and the taps in
`draw/src/blur_taps.zig`, which `reference.zig` and the GPU renderer's
blur both read. `renderers/gpu/src/solid_material.frag.*` repeat the
coverage but are generated from the shader set by
`pipelines.materialHlslSource` and `materialVulkanSource`, and a test
compares them with the committed files. `renderers/webgl/` and
`gpu/webgl/` hold no copy. Nothing was removed.

The tour and the test card on the four targets, still open. On this
machine, Debug: `zig build test` in `renderers/gpu/` and
`renderers/cpu/` pass; `zig build conformance` passes in both on Wayland
and with `ZUI_HOST_BACKEND=x11`, the GPU renderer's largest difference
from the reference 2 levels at scales of 1, 1.25, 1.5 and 2;
`zig build smoke` in `hosts/native/` passes on Wayland and on X11, the
GPU renderer drawing 70 frames of the viewer with diagnostics ok;
`zig build test-draw` and `zig build test-gpu` in `hosts/web/` pass. On
Windows, CI run 47981155978 (`45761270`) passed
`renderers/gpu: the GPU renderer on Direct3D 12 on WARP, tests, suite and checks`
(job 147190586670), `hosts/native: test and check (windows-latest)`
(147190586409) and `renderers/cpu: the CPU renderer through GDI`
(147190586171); run 47985666461 (`794b92ae`) skipped them as nothing
they cover changed, and `full.yml`'s Windows jobs (run 47278699133) are
`hosts/native`'s and core's unit tests. No CI job runs the tour or the
test card in a window on Windows, and the last run by hand there was on
sokol (slice 4). To close the box, on a Windows desktop run, in
`hosts/native/`, the tour's `--frames 300 --cycle 30`, its
`--visit-every-screen 30` and the test card's `--frames 6` (the `smoke`
step runs them) on the GPU renderer's Direct3D 12, and
`zig build conformance` in `renderers/gpu/` with
`ZUI_DIRECT3D12_ADAPTER=warp` and without it, each ending with 0
overflows and diagnostics ok.

The box is closed. On 2026-12-22, on Windows 11 on Direct3D 12 in an HDR
window, the tour's `--frames 300 --cycle 30` (720 draws, 6 at most in a
frame) and `--visit-every-screen 30` (420 frames) and the test card's
`--frames 6` end with 0 layer overflows, 0 glyph atlas overflows and
diagnostics ok, the test card's `--check` matches the reference in six
scenes in the window and at four scales offscreen, and
`zig build conformance` in `renderers/gpu/` passes with
`ZUI_DIRECT3D12_ADAPTER=warp` and without it.
