# The sokol renderer

`zui_sokol` is a [sokol](https://github.com/floooh/sokol) renderer,
through [sokol-zig](https://github.com/floooh/sokol-zig): it measures
text through zui's text contract, and draws zui's frames as a renderer:
each frame is built into a `zui_draw` scene and its primitives drawn
through sokol_gfx alone, with shaders of its own, on D3D11 (Windows),
Metal (macOS) or OpenGL (Linux), its text in the fonts of the text
contract it is given, from `zui_draw`'s glyph atlas where `zui_glyphs`
laid it out. It draws every optional command, gradients, shadows,
backdrop blurs, transforms and materials, and extended colors. sokol-zig
is fetched the first time it is built; on Linux it needs
`libx11-dev libxi-dev libxcursor-dev libgl1-mesa-dev libpulse-dev libegl-dev libwayland-dev`.

```zig
// build.zig, with `zui` the dependency from the main README; `.gl = true` renders with OpenGL instead of D3D11 or Metal
const zui_sokol = zui.builder.dependency("zui_sokol", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("zui_sokol", zui_sokol.module("zui_sokol"));
```

```zig
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_sokol = @import("zui_sokol");
const zui_truetype = @import("zui_truetype");
const Ui = zui.Context(zui_app.contextConfig(zui_sokol.Renderer, .{ .Text = zui_truetype.Text }));

// before the first frame; given no fonts, font 0 is Atkinson Hyperlegible:
var text: zui_truetype.Text = .{};
const bold_font = try text.addFont(zui_fonts.atkinson_hyperlegible_bold);

// in sokol_app's init callback, after sg.setup:
renderer = try .init(&text);
renderer.clear_color = background;

// in the frame callback, with the record your event callback built:
ui.beginFrame(&record);
// ... declare your UI ...
const frame = ui.endFrame();
try renderer.zuiSubmit(.embedded(.{ .pixel_size = .{ @intCast(sapp.width()), @intCast(sapp.height()) } }), frame); // one swapchain pass, cleared to clear_color
ui.release(frame);
```

zui has no host on sokol_app: `zui_app` runs the renderer on
`zui_host`'s native hosts (see
[the tour on a native host](../../hosts/native/README.md#the-tour-on-a-native-host)).

`zui_sokol.Renderer` implements zui's renderer contract. Its surfaces
are `.embedded`, sokol_app's swapchain; `.offscreen`, an image of the
renderer's own in the surface's size and format (`.sdr` or
`.scrgb_fp16`), which `renderer.offscreenImage()` returns after
`zuiSubmit`, drawn with `renderer.offscreen_sample_count` samples per
pixel (1 by default, whose edges are already smooth) and resolved to
one; and on Windows `.win32`: a native host's window, such as
`zui_host`'s (in [hosts/native/](../../hosts/native/README.md)), which
the renderer draws into without sokol_app, setting sokol_gfx up on a
context of its own and presenting with vsync. With D3D11 (the default)
that is a swapchain DirectComposition composes into the window with its
alpha, so where the frame draws nothing a system backdrop (Mica,
Acrylic) shows. With D3D11 the renderer declares `zui_output_formats`
with `.scrgb_fp16`, so a host on an HDR monitor can open the window in
it: the swapchain then holds half-float scRGB, the frame is drawn as
into an `.scrgb_fp16` offscreen image, and one pass copies it into the
swapchain, multiplied by the monitor's SDR white over 80 nits (read
again at most twice a second), so that SDR white shows as other windows'
white does and a color above it shows brighter. With D3D11 it draws into
many windows: `zuiAttachSurface` makes a swapchain for each window after
the first on the first one's device, which the renderer holds until
`deinit`, so any window may close first, and each window keeps its own
scRGB and backdrop-blur targets; `zuiDetachSurface` frees them before
the window closes, and `zui_app` calls both. With `-Dgl=true` it is an
OpenGL 4.3 context, whose alpha Windows ignores, and SDR only. On Linux
the native surface is `.wayland`, a native host's Wayland surface, which
the renderer draws into with an OpenGL 4.3 context made through EGL on a
`wl_egl_window`, sized to each frame's viewport in physical pixels, with
a swap interval of 0: a swap never waits for the compositor, which for a
window it hides, as on another workspace, would block the thread until
the window is shown, so the host paces frames by the compositor's frame
callbacks, as the native host does, and a surface the compositor never
shows can be drawn too. An X11 window presents with vsync. A surface the
host made `transparent` (a window showing the system's material) gets a
configuration with 8 bits of alpha, which the compositor blends over the
blur behind the window: the renderer then clears to `clear_color` and
keeps the alpha it draws, premultiplied, since its blending adds alpha
as the source over the destination. Every other surface gets one without
alpha, so the compositor shows it opaque whatever alpha the frame draws.
Both kinds are drawn by one context, made without a configuration
through `EGL_KHR_no_config_context`; on a display without that extension
or an alpha configuration, a transparent surface is drawn opaque, and
`presentsAlpha(surface)` says which it got. It draws an `.x11` surface,
a native host's X11 window, through the same EGL device on Xlib's
display (`EGL_PLATFORM_X11_KHR`), its EGL surface made on the window
itself, which the X server sizes, so the host's reported size is the
frame's. A `transparent` `.x11` surface, a window the host made with a
32-bit visual, gets the alpha configuration whose `EGL_NATIVE_VISUAL_ID`
is the window's visual, which the renderer asks Xlib for, since EGL
refuses a window surface of another visual; where none matches it is
drawn in the opaque configuration, and `presentsAlpha` says so. The
renderer links libX11 on Linux for it. Every native window is drawn with
four samples per pixel, which smooths the edges of shapes, wherever the
GPU offers them, and with one otherwise: on Linux a multisampled EGL
configuration; with D3D11 a multisampled target resolved into the
swapchain's buffer each frame (an scRGB window's offscreen image is
multisampled too); with `-Dgl=true` a multisampled pixel format chosen
through `wglChoosePixelFormatARB`. It draws into many Wayland surfaces
too: `zuiAttachSurface` makes a `wl_egl_window` and an EGL surface for
each surface after the first (or, for an X11 window, an EGL surface on
it), on the first one's EGL display and context, which the renderer
holds until `deinit`, so any window may close first; the context moves
to the surface each frame is drawn into, and each window keeps its own
backdrop-blur and offscreen targets:

```zig
var renderer: zui_sokol.Renderer = try .initForSurface(&text, host.zuiSurface(.main));
defer renderer.deinit(); // also shuts sokol_gfx down
renderer.clear_color = .{ .r = 0, .g = 0, .b = 0, .a = 0 }; // let the backdrop show
try renderer.zuiSubmit(host.zuiSurface(.main), frame);
```

`zui_host` runs the tour this way, through `zui_app`.
`zui_app.contextConfig(zui_sokol.Renderer, .{ .Text = … })` builds the
`Config` from the renderer's declarations: `ImageHandle` is
`zui_sokol.Image` (the ids of a view and a sampler, made by
`zui_sokol.imageOf(view, sampler)`), `MaterialHandle` is
`zui_sokol.Material`, the optional commands are `gradient`, `shadow`,
`backdrop_blur`, `transform` and `material`, the renderer draws extended
colors (`Config.Color` may be `zui.ExtendedColor` or `zui.Color`), and
there is no `CustomData`, so the renderer's `switch` over the commands
names exactly the base commands, `image`, `gradient`, `shadow`,
`backdrop_blur`, `transform_begin`, `transform_end` and `material`. A
context with a `MaterialHandle` has its own element types, so a helper
that builds an element names `Ui.Element` (or `Ui.Decoration`,
`Ui.Style`) rather than `zui.Element`:

```zig
fn panel(seconds: f32) Ui.Decoration {
    return .{
        .background = .rgb(0x10304a), // drawn by a renderer without .material
        .material = .{ .pattern = .aurora, .first = .rgb(0x10304a), .second = .rgb(0x40e0a0), .phase = seconds / 8 },
        .corner_radius = .all(12),
    };
}
```

Each frame is built by a `zui_draw.SceneBuilder` over a
`zui_draw.SceneMemory` that `init` reserves, so nothing is allocated
after it, and drawn with one shader, `src/primitives.glsl`: each
primitive, uploaded as the scene holds it (64 bytes, or 72 with
`zui.ExtendedColor`), is an instanced quad over the pixels it may touch,
and its fragment stage computes the pixel's coverage, gradient, shadow
and sampling as `zui_draw.reference` does, line for line. Clips and
transforms are two float tables the vertex stage reads, so neither ends
a batch, and each batch is one draw:

| zui | sokol |
|---|---|
| `rectangle`, `border` | a solid rectangle's coverage, its fill inside its inner shape and its border between the two, with per-edge widths and per-corner radii |
| corner shapes | every shape (`zui_corner_shapes` is `.initFull()`): `round`, `continuous` along the superellipse \|x\|⁴ + \|y\|⁴ = r⁴, and `chamfer`, each corner's coverage the exact area of the pixel inside its edge |
| `text` | laid out by `zui_glyphs` as it was measured, in the fonts of the text contract `init` was given, its glyphs rasterized at the text's size in physical pixels into `zui_draw.GlyphAtlas`, an RG8 image, and sampled bilinearly within each glyph's texels; text in a font id those fonts lack is not drawn |
| `image` | sampled bilinearly from its view, clamped to its edges, multiplied by the tint, inside its corners; the image's own sampler is not used |
| `gradient` | its color at each pixel, mixed in OKLab |
| `shadow` | its shape moved and spread, faded outward over its blur by a smoothstep of the distance from it |
| `backdrop_blur` | a batch of its own (`zui_draw.Device.backdrop_blurs`): the frame is drawn into an offscreen target like the destination, which stops at each blur for a Gaussian of `zui_draw.BlurTaps` along x, then along y, of what lies under its pixels, its edge pixels repeated, into two float targets the size of the frame: RGBA32F, or RGBA16F where the GPU cannot render and filter that; the frame resumes with the result drawn inside the blur's shape and its tint over it, and is copied to the destination at the end. A frame without one is drawn straight into the destination |
| `material` | `zui_sokol.Material`, a pattern between two colors (`solid`, `sheen`, `aurora`) moved by its phase: its batch, one rectangle, drawn by `src/material.glsl` with the same coverage and clip as any rectangle |
| colors | `zui.ExtendedColor` (the renderer declares `zui_extended_color`) or `zui.Color`, as the application declares them. An 8-bit target blends in sRGB's encoding, an extended color clamped into SDR and sRGB's gamut first. An `.scrgb_fp16` offscreen image (RGBA16F) is drawn in linear light: each color is decoded, past SDR white and outside sRGB's gamut, before it blends |
| `clip_begin` / `clip_end` | each primitive's clip, a rectangle of the table, cutting its coverage at each pixel; inside a transform, the box around the clip in the window |
| `transform_begin` / `transform_end` | each primitive's transform, of the table: the quad covers the box around its shape in the window, and each pixel is mapped back into the shape's own pixels |

The shaders, the primitives', the material's, the backdrop's, the blur's
and the scRGB present, are written in `src/*.glsl`, those of a primitive
sharing `src/include/primitive.glsl`, and checked in as their
`.glsl.zig`, translated by sokol-shdc to GLSL 410, HLSL 5 and Metal, so
building `zui_sokol` never runs sokol-shdc; after changing the GLSL, run
`zig build shaders`.

`Renderer.last_frame` counts the last frame's draws and the bytes it
sent the GPU: its primitives, its clip and transform tables, the glyph
atlas when it changed, and the uniforms. The tour, at 1440 × 900, takes
1.6 draws and 167 KB a frame.

Current limits:

- **A frame holds what `Renderer.capacities` reserves**, the defaults of
  `zui_draw.Capacities`: 65,536 primitives, 4,096 clips, 1,024
  transforms, 256 textures and 1,024 batches. A command that does not
  fit is left out whole, listed in `Renderer.diagnostics`, and
  `Renderer.frames_left_out` counts the frames that left one out.
- **A backdrop blur's standard deviation stops at about 42 physical
  pixels**, the widest `zui_draw.BlurTaps`' 129 taps per axis reach. On
  a GPU that cannot render and filter RGBA32F or RGBA16F every blur
  draws its tint alone, counted in `Renderer.backdrop_blurs.lowered`.
  Each blur adds two passes over its pixels and stops the frame's pass.
- **A material is drawn only where sokol-shdc built its shader** (GLSL
  410, HLSL 5, Metal); elsewhere, or where it does not compile, the
  scene draws its fallback background.
- **A turned clip cuts to the box around it**, as `zui_draw` builds it:
  a clip inside a rotated transform lets through what lies between it
  and the box around it in the window; moved or scaled, it cuts exactly.
- **An `.scrgb_fp16` target blends in linear light**, where an SDR one
  blends in sRGB's encoding, so an edge or a translucent color looks
  slightly different in HDR.
- **Text has no kerning or shaping.** Each codepoint is one glyph,
  advanced by its own width, so measuring a run split at any word gives
  the same width. The atlas is one 1024×1024 image, reserved by `init`
  and remade whenever a frame needs glyphs it lacks (sokol_gfx images
  cannot be updated once made); when a frame needs more than it holds,
  it starts over if it holds glyphs the frame does not use, and keeps
  what fit otherwise. `Renderer.glyphOverflows()` counts frames whose
  glyphs still did not fit, and glyphs too large for the atlas, which
  are left out alone. Text larger than 160 physical pixels is drawn from
  160-pixel glyphs.

`zig build conformance` runs zui's renderer suite
(`zui_testing.expectRendererConforms`) against the renderer, in the
first frame of a sokol_app window, four times: into the window's
swapchain, into an `.offscreen` surface in `.sdr` and in `.scrgb_fp16`,
and into an `.sdr` one with four samples per pixel.
`src/conformance.zig` reads each frame back, from the swapchain with
`glReadPixels` before the window presents it and from the offscreen
image with `glGetTexImage`, so the suite checks every clip and fill, the
image's tint and rounded corners, and a drawn gradient, shadow, backdrop
blur, transform and material, by their pixels. The harness's material is
`Material.solid`, drawn through the shader. The suite declares its scene
in `zui.ExtendedColor`, HDR white among it, measured with
`zui_truetype.Text`, and checks that each color is encoded as
`ExtendedColor.toColor` does in an 8-bit target, and that HDR white
reads back four times SDR white, with colors blended and blurs averaged
in linear light, in the FP16 one. Then it draws into `.sdr` offscreen
images, with one sample per pixel and with four, at every scale of the
suite, 1, 1.25, 1.5 and 2, and compares every pixel with the CPU
reference's (`zui_draw.ConformanceReferenceOf`, which resolves the
harness's images to their texels) within
`zui_testing.reference_tolerances`, text included; those frames have no
backdrop blur or material, which the reference draws as their tint and
fallback. sokol_gfx cannot read a frame back, so the suite always
renders with OpenGL, whatever `-Dgl` says. CI runs it on Linux under
`xvfb-run`, and it passes on Windows.

## Development

Run from `renderers/sokol/`; the first build fetches sokol-zig, and on
Linux needs
`libx11-dev libxi-dev libxcursor-dev libgl1-mesa-dev libpulse-dev libegl-dev libwayland-dev`:

| Command | What it does |
|---|---|
| `zig build test` | run the renderer's unit tests |
| `zig build conformance` | run zui's renderer suite against it in a window, always with OpenGL, printing that `zui_sokol.Renderer` passes it; needs a display |
| `zig build check` | compile the renderer, its tests and the conformance suite without running them; it also takes `-Dtarget=wasm32-freestanding` and `-Dtarget=x86_64-windows` |
| `zig build check -Dgl=true` | the same, rendering into a native host's window with OpenGL instead of D3D11 |
| `zig build shaders` | regenerate each `src/*.glsl.zig` from its GLSL with sokol-shdc, after the GLSL changes; commit what it writes |

Its `tour` and `test-card` targets are the native hosts' (see
[hosts/native/](../../hosts/native/README.md#the-tour-on-a-native-host)).
Its links on Linux print `warning(link): unexpected LLD stderr` and a
`failed command:` line and still succeed.

## The tour on sokol

[The tour](../../apps/tour/README.md) on the sokol renderer draws every
screen: the Light Lab's gradients, shadows, frosted pane and materials,
and Clickable Chaos, which is offered only to a renderer that draws
transforms.
