# zui_draw

The drawing stage (SPEC.md §13.6): a frame's commands built into
primitives, in paint order and cut into batches, with the clip,
transform and texture tables they index. It is the one consumer of a
frame's commands for every output that draws pixels: a GPU backend
executes the primitives through the GPU contract, and the CPU reference
on the processor. Pure Zig, importing only `zui`, `zui_async` and
`zui_glyphs`, for every target the core builds for,
`wasm32-freestanding` among them. The scene builder and the CPU
reference, with its renderer for `offscreen` surfaces, are here; the GPU
contract is `zui_gpu` (`gpu/`), and the GPU renderer (`renderers/gpu/`)
and the CPU renderer (`renderers/cpu/`) draw windows through the scene
builder.

```zig
const zui_draw = @import("zui_draw");

var builder: zui_draw.SceneBuilder(Ui.RenderCommand) = try .init(gpa, .{});
defer builder.deinit(gpa);

// Each frame, with what this device cannot draw:
builder.build(frame.commands(), frame.textDecorations(), frame.params, &text, .{ .corner_shapes = .initOne(.round), .extended_range = false });
// or, when the commands draw paths, with their columns:
builder.buildWithPaths(frame.commands(), frame.textDecorations(), frame.paths(), frame.params, &text, .{ .paths = true });
const scene = builder.scene();
if (scene.glyph_atlas.texels_need_upload) upload(&scene.glyph_atlas.texels);
for (scene.batches) |batch| {
    bind(scene.textures, batch.textures());
    const pipeline = if (batch.material_command) |index| materialPipeline(frame.commands()[index]) else drawing_pipeline;
    draw(pipeline, scene.primitives[batch.first_primitive..][0..batch.primitive_count], scene.clips, scene.transforms);
    switch (batch.then) {
        .none => {},
        .custom => |custom| drawCustom(frame.commands()[custom.command], scene.clips[custom.clip], scene.transforms[custom.transform]),
    }
}
```

## The scene

`SceneBuilder(Ui.RenderCommand).scene()` is read without copying, and
holds until the next `build`:

| Field | Holds |
|---|---|
| `primitives` | one record per shape, 64 bytes, or 72 with `zui.ExtendedColor`: a `rectangle` (a fill and its border, or a linear gradient), a `glyph`, an `image`, a `shadow`, a `segment` (one straight piece of a stroke, with the points before and after it, its ends and its half widths) or a `fill` (a band of a filled path 8 device rows tall), each with its clip and transform as indices; every byte a kind does not name is zero |
| `edges` | each a `FillEdge`, `[4]f32` x0, y0, x1, y1 on the device, cut to its band's rows; each band reads its run of them |
| `clips` | each `[4]f32` in device pixels, entry 0 the whole target |
| `transforms` | `to_device` and `to_local`, each an affine `[6]f32`, entry 0 the identity |
| `textures` | the glyph atlas's page, each image handle and each content stream, in the order first drawn |
| `batches` | runs of primitives one draw executes, each binding up to 8 textures, and `then`, a custom command to hand to the renderer before the next; a batch whose `material_command` is set holds one solid rectangle and binds no texture, and that command's material pipeline draws it in place of its fallback; one that `replaces` holds the hole of a stream's layer below, drawn with `replace` blending |
| `glyph_atlas` | the `zui_glyphs.Atlas(.rg8)` the glyphs sample, kept between frames; whoever uploads it clears its `texels_need_upload` |
| `diagnostics` | what was left out, culled and lowered |

Each command becomes primitives as SPEC.md §13.6.2's table says. A line
of text that is struck is its glyphs and one solid `rectangle` after
them; one that is underlined, a solid `rectangle` before them for each
piece of the line between the letters that cross it, or one for the
whole line when none does, the font system does not say where its ink is
or the style's `skips_ink` is off. Without room for all of them the
glyphs are drawn alone and the decoration counted in
`Diagnostics.left_out`. The builder guarantees what an executor then
checks none of: every `f32` is finite and within ±2²⁴, a radius is at
most half its bounds' shorter side, nothing has no area, every index
names its table's entry, and a primitive that touches no pixel or is
transparent is not made. `Scene.touchedPixels` gives the pixels a
primitive may cover, the same for every executor.
`zui_draw.testing.expectGuarantees` checks a scene.

A frame with one atlas page and no image, material, backdrop blur or
custom command is one batch. A batch ends only where a primitive needs a
ninth texture, at a custom command, or at a material or a blurred
backdrop blur, whose rectangle is a batch alone naming its command
(`Batch.material_command`, `Batch.backdrop_blur_command`), or at a
content stream's hole (`Batch.replaces`); a clip, a transform, a kind or
a color never ends one.

`zui_draw.Device` says what the device a scene is built for draws, known
only once it has started: its `corner_shapes`, whether its target has
`extended_range`, whether it has `materials`, pipelines of the
application's own, whether it blurs `backdrop_blurs`, beneath which the
renderer draws what lies there blurred before the tint's rectangle, and
whether it draws `paths` as segments and bands; without, each path is
drawn as rectangles, a fill's runs a pixel tall and a stroke's dots,
listed in `Diagnostics.lowered` as `path`. The defaults draw everything
but blurs and paths. The GPU renderer asks for blurs where its device
renders `rgba16_float`, and not for paths, which it does not declare;
the CPU reference builds with `materials` false and `paths` true.

**Paths.** `buildWithPaths` flattens each `path` command through the
core's `zui.paths.Flattening`, so a path is drawn where the core hits
and lowers it: a stroke's pieces are segments, each holding its
neighbours, so the pixels of a joint are drawn once, by the piece whose
side of the joint's line they lie on; dashes split them; a fill is bands
8 device rows tall, its edges in `Scene.edges`. A path is left out whole
when its segments, bands or edges do not all fit (`Capacities.edges`,
65,536, reserved only by a builder whose commands draw paths), and
`Diagnostics` counts the `segments` and `bands` made and keeps
`peak_needed`, the most each capacity was asked of by any frame since
`init`, to size the capacities by. `zui_draw.BlurTaps` are a blur's
taps, the Gaussian every renderer that blurs takes, and
`zui_draw.BackdropReduction` says how far what lies beneath a wide blur
is reduced first: not at all under a radius of 8 pixels, and from there
by the power of 2 that leaves 4 to 8 reduced pixels of radius, up to 64,
so no blur takes more than 25 taps. The widest radius drawn is 512
pixels.

`zui_draw.SceneMemory(ImageHandle)` reserves a builder's memory before
the commands it builds are known, for a renderer that takes any
context's frames: `memory.builder(SceneBuilder(RenderCommand))` gives
the builder over it, which keeps its texts and its glyph atlas from one
frame to the next. It reserves no edge table, so its builders draw no
paths; `zui_draw.SceneMemoryOf(ImageHandle, true)` reserves one for a
renderer that declares the `path` command, as `CpuRenderer` does.

## The CPU reference

`zui_draw.reference` executes a scene's primitives on the processor,
computing each pixel exactly as SPEC.md §13.6.4 and §13.6.5 write it:
IEEE binary32 in the order written, never fused, so its pixels are the
same on every machine and in every optimize mode, and are what every
other drawing is compared with.

```zig
var texels: [640 * 384][4]u8 = undefined;
const target: zui_draw.reference.SdrTarget = .{ .texels = &texels, .width = 640, .height = 384 };
zui_draw.reference.clear(target, zui.Color.black);
zui_draw.reference.drawScene(builder.scene(), target, {});
```

| Part | What it is |
|---|---|
| `reference.SdrTarget`, `reference.HalfFloatTarget` | pixels the caller owns, the top row first: 8 bits a channel, or `f16` for `.scrgb_fp16`, each a working color (sRGB's encoding, extended past SDR white) premultiplied by its alpha |
| `reference.drawScene(scene, target, images)` | every primitive over what the target holds, only over its touched pixels; a custom command is not drawn. `images` is `{}` when the scene's image handles are `reference.Image`s, and otherwise has `fn imageOf(images, handle) reference.Image` |
| `reference.drawSceneBlurringBackdrops(scene, target, images, blurred_rows)` | `drawScene`, and beneath each backdrop blur's tint, in a scene built with `Device.backdrop_blurs`, what lies there blurred as a GPU renderer blurs it: a Gaussian of the blur's radius in pixels (`Batch.backdrop_blur_radius`) along rows into `blurred_rows`, then along columns, drawn times the tint's coverage; a radius of 8 or more on a copy reduced as `BackdropReduction` says, interpolated back. `blurred_rows` are `reference.BlurredTexel`s of half floats, `reference.blurredTexelCount(width, height)` of them, one a pixel for all but a small target |
| `reference.clear(target, color)` | every pixel set to a `zui.Color` or `zui.ExtendedColor` |
| `reference.Image` | an image's width, height and sRGB texels with straight alpha, made with no GPU |
| `reference.texelHash(target)` | a hash of every texel, for a test that holds pixels to a constant |
| `reference.encode`, `reference.decode` | sRGB's encoding extended by sign, and back: what an `ExtendedColor` becomes in a target, and what a display shows of it |

`zui_draw.CpuRenderer` is a renderer of the contract (SPEC.md §16.2) for
`offscreen` surfaces, on the reference. It declares gradients, shadows,
backdrop blurs, transforms, paths, every corner shape and
`zui_extended_color`, draws `.sdr` and `.scrgb_fp16` targets, places
text on the pixel grid, and its `ImageHandle` is a `reference.Image`. It
declares no `MaterialHandle`.

```zig
const Ui = zui.Context(zui_app.contextConfig(zui_draw.CpuRenderer, .{ .Text = MyText }));
var renderer: zui_draw.CpuRenderer = try .init(gpa, &text, .{ .target_size_limit = .{ 640, 384 } });
defer renderer.deinit(gpa);
renderer.clear_color = background;
try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 640, 384 } }), frame);
const drawn = renderer.sdrTarget(); // or renderer.pixel(x, y)
```

`init` reserves its targets (`target_size_limit`, by default 1440 × 900,
in the `output_formats` asked for, `.sdr` alone by default), 8 bytes a
pixel for its backdrop blurs, the scene builder's memory for frames of
either color and the glyph atlas; nothing is allocated after it. A
surface larger than the limit, of a format not reserved or not
`offscreen` is refused with an error. Its last frame's `diagnostics` are
the scene builder's.

**Content streams.** `CpuRenderer` shows streams whose producers write
SDR pixels on the processor (`pixels_copied`), kept in
`zui_draw.PixelStreams`: `Options.streams` reserves 8 of them and 4 MiB
of pixels at `init`, each stream taking its `max_pixel_size` times its
`ring`. A frame samples the newest finished frame where the producer
wrote it, held until the frame is drawn, and neither side ever waits for
the other. `drawScene` takes a stream's frame from its images'
`streamFrameOf`, when they have one, and draws nothing for it otherwise.

`zui_draw.ConformanceReference` is the reference as zui's renderer suite
takes it from a harness (SPEC.md §19.4): a `CpuRenderer` of both formats
that draws each frame the backend drew, and says what drew each pixel,
which `reference.markKinds` records in a `reference.KindMap` by running
the same executor with marks in place of blending. The suite then
compares the backend's pixels with it at scales of 1 to 2, within
`zui_testing.reference_tolerances` for each kind. Its frames' images are
`reference.Image`s; `zui_draw.ConformanceReferenceOf(Images)`, on
`CpuRendererOf(Images, …)`, takes a backend's own, which
`images.imageOf(handle)` resolves to texels.

```zig
pub fn reference(harness: *OffscreenHarness) *zui_draw.ConformanceReference {
    return &harness.cpu_reference;
}
try harness.cpu_reference.init(gpa, &fonts, zui_testing.largest_reference_target);
```

`reference.drawSceneWith(scene, target, images, .{ .mutation = … })`,
`drawSceneBlurringBackdropsWith` and
`zui_draw.testing.MutatedCpuRenderer(mutation)` draw with one kind's
drawing deliberately wrong, a `reference.Mutation`, for a test that
shows the suite names that kind; `.none`, which `drawScene` and
`CpuRenderer` use, is the reference itself and costs nothing.

`zui_draw.png` writes and reads the reference's snapshots: 8-bit RGBA
PNGs, filtered and compressed the same way on every machine, so the same
pixels write the same bytes.

**Exact on every target.** The reference's tests hold a scene of one of
every kind to hashes, in both colors, both formats and scales of 1 to 2,
and draw every scene of the test card and compare it with its approved
image, `apps/test_card/snapshots/<scene>.reference.png`, pixel for
pixel. They pass in every optimize mode and on x86-64, 32-bit x86, ARM64
and `wasm32`; `zig build approve` writes the approved images again where
a scene's pixels changed.

The module `zui_card_check` compares a renderer's drawing of the test
card with the reference's: every scene at each scale of
`zui_testing.reference_scales`, within the tolerance of the kinds that
drew each pixel, and at a scale of 1 with the approved image. A mismatch
prints each differing region and, when `ZUI_TEST_CARD_FAILURES` names a
directory, writes the drawn, reference and difference images there. The
CPU and GPU renderers' targets and `hosts/native/`'s
`test-card -- --check` run it; its tests show a corner a level off
passing and rounder corners failing. `pow` is `std.math.pow`, as
`zui.Color` mixes with, which reaches the platform's `expf` and `logf`
when a C library is linked; the tests link none.

## What it reports

`Scene.diagnostics` follows SPEC.md §17.2. Each capacity, by name
(`primitives`, `clips`, `transforms`, `textures`, `batches`), has the
commands it left out, what the frame asked of it and the id of the first
command left out; `check()` returns `error.CapacityExceeded` when any
was. A full glyph atlas is a failure too. `lowered` counts, by name,
what was drawn another way: a `backdrop_blur` as a rectangle in its
tint, on a device that does not blur; and, for what `zui_draw.Device`
says this device cannot draw at run time, a `material` as a rectangle in
its fallback among the others, a `corner_shape` drawn round and an
`extended_color` clamped to 0 and 1. `culled`, `texts_without_font`,
`texts_not_stored` and `commands_consumed` are counts, not failures.
`streams` lists up to 16 of the content streams drawn, each with its
path, why it is not a layer and, from a renderer, why its texture path
is not an earlier one.

## Limits

`init` reserves everything, `zui_draw.Capacities`: by default 65,536
primitives (4 MiB), 4,096 clips, 1,024 transforms, 256 textures and
1,024 batches, the 1,024 × 1,024 glyph atlas, and `text_store`, the
texts whose glyphs are kept from one frame to the next (4,096 texts,
65,536 glyphs and 128 KiB of their bytes, about 2.5 MiB), with what each
of those texts drew (about 450 KiB); nothing is allocated after it. A
text that has not changed is found there and not laid out again, and one
drawn in the same bounds, color, clip, transform and scale as in the
last frame, with the atlas not started over since, keeps the records it
made then where no record before it has moved them further on; one that
does not fit beside the frame's others is laid out as it is drawn, the
same, and counted in `texts_not_stored`. A command whose primitives do
not all fit is left out whole, a line of text with all its glyphs, and
the commands after it are still built if they fit; a clip or transform
that does not fit leaves out everything inside it. A target is at most
16,384 pixels on a side. Text is laid out on the pixel grid alone; the
terminal's cells are not pixels.

## Development

Run from `draw/`:

| Command | What it does |
|---|---|
| `zig build test` | the builder's and the reference's own tests, the reference's pixels held to hashes, zui's renderer suite on `CpuRenderer`, and every scene of the test card and screen of the tour built on renderers that draw every optional command and none, measured with `zui_truetype` |
| `zig build conformance` | zui's renderer suite alone, on `CpuRenderer` compared with `ConformanceReference` at every scale, in SDR and half floats, and on each `reference.Mutation`, which must fail naming its kind |
| `zig build test-exactness` | only the tests that hold the reference's pixels exactly, its hashes and the test card's approved images, for the target given: `-Dtarget=x86-linux`, or `-Dtarget=aarch64-linux -fqemu` with `qemu-aarch64` on the `PATH` |
| `zig build test-wasm` | the same, built for `wasm32-wasi` and run in Node |
| `zig build approve` | draws every scene of the test card with the reference and writes each whose pixels changed into `apps/test_card/snapshots/<scene>.reference.png` |
| `zig build bench-reference` | times the CPU reference drawing every screen of the tour at 1440 × 900, building and executing, in ReleaseFast, failing on any allocation after `init`; `-- --frames <n>` draws each screen n times |
| `zig build bench-vector` | builds the six scenes of lines, curves, shapes and trails in today's boxes and as paths, at scales of 1, 1.25, 1.5 and 2, in ReleaseFast: each one's points, primitives and their bytes, its build, the CPU reference drawing it, and the builder's memory fixed at `init`, and as paths its segments, bands, edges and batches and, at a scale of 1, its §20.2 budget met or not; failing on any allocation after `init`; `-- --frames <n>` times each build n times, `-- --scene <kind>` builds one scene, `-- --builds-only` builds the paths alone at a scale of 1, for a profiler |
| `zig build check` | compiles the tests, natively and the builder's own for `wasm32-freestanding` |
| `zig build bench` | times building SPEC.md §20.2's frames into primitives, in ReleaseFast, failing on any allocation after `init`; `-- --check-targets` also fails on a missed budget or a frame of more than one batch, `-- --core <n>` pins it to one core, `-- --json <path>` saves each scenario's fastest build |
| `zig build counts` | counts the same phase's instructions per frame under Callgrind (x86_64 Linux with Valgrind), with simulated cache and branch misses; `-- --json <path>` saves them, `-- --compare <path>` fails on more than 2% growth in instructions |
| `zig build fmt` | formats the package |
