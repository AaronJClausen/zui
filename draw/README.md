# zui_draw

The drawing stage (SPEC.md §13.6): a frame's commands built into
primitives, in paint order and cut into batches, with the clip,
transform and texture tables they index. It is the one consumer of a
frame's commands for every output that draws pixels: a GPU backend
executes the primitives through the GPU contract, and the CPU reference
on the processor. Pure Zig, importing only `zui` and `zui_glyphs`, for
every target the core builds for, `wasm32-freestanding` among them. No
renderer draws through it yet: the scene builder is here, and the CPU
reference and the GPU contract come next (`17-draw:03-cpu-reference`,
`18-gpu:01-contract`).

```zig
const zui_draw = @import("zui_draw");

var builder: zui_draw.SceneBuilder(Ui.RenderCommand) = try .init(gpa, .{});
defer builder.deinit(gpa);

// Each frame, with what this device cannot draw:
builder.build(frame.commands(), frame.params, &text, .{ .corner_shapes = .initOne(.round), .extended_range = false });
const scene = builder.scene();
if (scene.glyph_atlas.changed) upload(&scene.glyph_atlas.texels);
for (scene.batches) |batch| {
    bind(scene.textures, batch.textures());
    draw(scene.primitives[batch.first_primitive..][0..batch.primitive_count], scene.clips, scene.transforms);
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
| `primitives` | one record per shape, 64 bytes, or 72 with `zui.ExtendedColor`: a `rectangle` (a fill and its border, or a linear gradient), a `glyph`, an `image` or a `shadow`, each with its clip and transform as indices; every byte a kind does not name is zero |
| `clips` | each `[4]f32` in device pixels, entry 0 the whole target |
| `transforms` | `to_device` and `to_local`, each an affine `[6]f32`, entry 0 the identity |
| `textures` | the glyph atlas's page and each image handle, in the order first drawn |
| `batches` | runs of primitives one draw executes, each binding up to 8 textures, and `then`, a custom command to hand to the renderer before the next |
| `glyph_atlas` | the `zui_glyphs.Atlas(.rg8)` the glyphs sample, kept between frames; whoever uploads it clears its `changed` |
| `diagnostics` | what was left out, culled and lowered |

Each command becomes primitives as SPEC.md §13.6.2's table says. The
builder guarantees what an executor then checks none of: every `f32` is
finite and within ±2²⁴, a radius is at most half its bounds' shorter
side, nothing has no area, every index names its table's entry, and a
primitive that touches no pixel or is transparent is not made.
`Scene.touchedPixels` gives the pixels a primitive may cover, the same
for every executor. `zui_draw.testing.expectGuarantees` checks a scene.

A frame with one atlas page and no image, material, backdrop blur or
custom command is one batch. A batch ends only where a primitive needs a
ninth texture or at a custom command; a clip, a transform, a kind or a
color never ends one.

## What it reports

`Scene.diagnostics` follows SPEC.md §17.2. Each capacity, by name
(`primitives`, `clips`, `transforms`, `textures`, `batches`), has the
commands it left out, what the frame asked of it and the id of the first
command left out; `check()` returns `error.CapacityExceeded` when any
was. A full glyph atlas is a failure too. `lowered` counts, by name,
what was drawn another way: a `backdrop_blur` as a rectangle in its tint
and a `material` as one in its fallback, always, until their items; and,
for what `zui_draw.Device` says this device cannot draw at run time, a
`corner_shape` drawn round and an `extended_color` clamped to 0 and 1.
`culled`, `texts_without_font` and `commands_consumed` are counts, not
failures.

## Limits

`init` reserves everything, `zui_draw.Capacities`: by default 65,536
primitives (4 MiB), 4,096 clips, 1,024 transforms, 256 textures and
1,024 batches, and the 1,024 × 1,024 glyph atlas; nothing is allocated
after it. A command whose primitives do not all fit is left out whole, a
line of text with all its glyphs, and the commands after it are still
built if they fit; a clip or transform that does not fit leaves out
everything inside it. A target is at most 16,384 pixels on a side. Text
is laid out on the pixel grid alone; the terminal's cells are not
pixels.

## Development

Run from `draw/`:

| Command | What it does |
|---|---|
| `zig build test` | the builder's own tests, and every scene of the test card and screen of the tour built on renderers that draw every optional command and none; the frames fetch stb, for `zui_truetype` |
| `zig build check` | compiles the tests, natively and the builder's own for `wasm32-freestanding` |
| `zig build bench` | times building SPEC.md §20.2's frames into primitives, in ReleaseFast, failing on any allocation after `init`; `-- --check-targets` also fails on a missed budget or a frame of more than one batch, `-- --core <n>` pins it to one core, `-- --json <path>` saves each scenario's fastest build |
| `zig build counts` | counts the same phase's instructions per frame under Callgrind (x86_64 Linux with Valgrind), with simulated cache and branch misses; `-- --json <path>` saves them, `-- --compare <path>` fails on more than 2% growth in instructions |
| `zig build fmt` | formats the package |
