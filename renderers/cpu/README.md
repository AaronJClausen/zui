# zui_cpu_renderer

The CPU renderer: zui's CPU reference, `zui_draw.CpuRendererOf`, drawing
every frame and presenting it into a window with the platform's own 2D
call, for a machine where no GPU backend starts (SPEC.md §16.2, §16.4).
Its pixels are the reference's, the same on every machine and in every
optimize mode, so a window shows exactly what the test card's approved
images hold. Windows is done; X11 (`XPutImage`, MIT-SHM where offered)
and Wayland (`wl_shm`) come with `17-draw:17-cpu-renderer`'s next slice.

```zig
const zui_cpu_renderer = @import("zui_cpu_renderer");

const App = struct {
    pub const Host = zui_host.Host;
    pub const Renderer = zui_cpu_renderer.Renderer;
    pub const Text = zui_truetype.Text;
};

// Or by hand, with an image:
var renderer: zui_cpu_renderer.Renderer = undefined;
try renderer.init(.{ .gpa = gpa, .io = io, .surface = host.zuiSurface(.main) }, &text);
defer renderer.deinit();
const logo = try renderer.makeImage(.{ .size = .{ 64, 64 }, .rgba = &logo_rgba });
defer renderer.destroyImage(logo);
try renderer.zuiSubmit(host.zuiSurface(.main), frame);
```

## What it draws

`Renderer` is `RendererWith(.{})`; `RendererWith(options)` sets, at
compile time, the largest surface it draws (`target_size_limit`, 3840 by
2160 pixels by default), the scene builder's `capacities`, and its
`images`: how many it keeps (64) and the pixels they hold together (4
MiB). It draws what the CPU reference draws: every optional command,
every corner shape, gradients, shadows, transforms and extended colors,
its text on the pixel grid in the fonts `init` is given. Its surfaces
are `win32` windows and `offscreen` images of its own, read with `pixel`
and `drawnTexels`.

On a `win32` window, `zuiSubmit` draws the frame into pixels reserved at
`init` and writes them into the window's client area with GDI's
`SetDIBitsToDevice`, which copies them before it returns and so commits
the frame: no swapchain, and nothing for the host to present. GDI reads
the pixels where the reference drew them: their red and blue are swapped
in place for GDI's byte order and back after, so the window receives the
alpha drawn too, which a bitmap described by channel masks would have
zeroed. A window whose frame DWM has not extended into its client area
shows them opaque.

`ImageHandle` is `zui_gpu.Image`, the GPU renderer's, so an application
that names the GPU renderer, which falls back to this one, names no
other handle. `makeImage`, `updateImage` and `destroyImage` keep an
image's pixels, sRGB-encoded with straight alpha, in a table reserved at
`init`: a slot each, and the first run of the table's texels that fits.
A frame that names an image destroyed draws nothing there.

## What it needs at run time

Nothing of GDI or user32 is linked: `init` opens `gdi32.dll` and
`user32.dll` with `LoadLibraryW` and finds `SetDIBitsToDevice`, `GetDC`,
`ReleaseDC` and `IsWindow` with `GetProcAddress`, so the module calls
only kernel32. A library or entry point missing is
`error.LibraryMissing`, and `missing_library` says which. On any system
but Windows it draws `offscreen` surfaces alone.

## Limits

Everything is reserved at `init`, and nothing is allocated after it, a
window's resize included.

- **A window larger than `target_size_limit`** is drawn from its
  top-left as far as the limit reaches, the frame laid out at the
  window's whole size, and counted in `presentation.cropped_frames`. An
  `offscreen` surface larger is refused with `error.TargetTooLarge`, as
  the reference refuses it. A window of no size is not drawn.
- **SDR alone.** GDI shows 8 bits a channel, so the renderer declares no
  `zui_output_formats` and a host opens its windows in SDR. A
  `.scrgb_fp16` window it is handed anyway, as a GPU renderer that falls
  back would hand it one, is drawn in SDR and counted in
  `presentation.sdr_in_place_of_scrgb`; an `offscreen` surface of that
  format is refused with `error.OutputFormatNotReserved`.
- **The system's material is not tested.** A host that shows Mica or
  Acrylic extends the window's frame into its client area, where DWM
  composes the alpha a window holds. The renderer writes the alpha it
  draws, premultiplied, as DWM composes it, but its tests draw into a
  window that is never shown, so nothing yet checks how such a window
  looks; no layered window (`UpdateLayeredWindow`) is used.
- **A window gone** is `error.SurfaceLost`. A failed write is
  `error.PresentFailed`.
- **Images.** Every slot taken, or no run of free texels long enough, is
  `error.CapacityExceeded` from `makeImage`; an image destroyed is
  `error.UnknownImage` from `updateImage`.
- **Diagnostics.** `diagnostics` is what building the last frame left
  out, culled and lowered (`zui_draw.Diagnostics`); `presentation`
  counts the frames presented, cropped and drawn in SDR in place of
  scRGB.

## Development

Run from `renderers/cpu/`:

| Command | What it does |
|---|---|
| `zig build test` | the image table making, updating, reusing and refusing images; frames drawn offscreen through the renderer, with an image and its clear color, with an allocator that fails after `init`; the surfaces it refuses; and, on Windows, GDI writing the reference's pixels into a bitmap, read back with their alpha, at a size below the one reserved, and leaving them as they were |
| `zig build conformance` | in a Win32 window that is never shown: every scene of the test card presented into it, each identical to its approved image, `apps/test_card/snapshots/<scene>.reference.png`, pixel for pixel; `zui_testing.expectRendererConforms` through the window, resized to each size the suite draws, compared with the CPU reference at scales of 1, 1.25, 1.5 and 2; the window resized smaller, past the size reserved and back, and an scRGB surface, each drawn as the approved image's top-left, with an allocator that fails after `init`; and a window destroyed, `error.SurfaceLost`. Skipped on any system but Windows |
| `zig build check` | compiles the tests and the conformance harness; on Linux and macOS, where the window's tests would skip |
| `zig build fmt` | formats the package |
