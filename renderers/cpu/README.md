# zui_cpu_renderer

The CPU renderer: zui's CPU reference, `zui_draw.CpuRendererOf`, drawing
every frame and presenting it into a window with the platform's own 2D
call, for a machine where no GPU backend starts (SPEC.md §16.2, §16.4).
Its pixels are the reference's, the same on every machine and in every
optimize mode, so a window shows exactly what the test card's approved
images hold. It presents into Win32 windows through GDI, Wayland windows
through `wl_shm` buffers and X11 windows through MIT-SHM where the
server offers it and `PutImage` otherwise. The GPU renderer
(`renderers/gpu/`) draws through it when none of its backends starts.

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
MiB), and its `streams`, the same (8, and 32 MiB, which hold one 1920 by
1080 stream with its ring of 4). It draws what the CPU reference draws:
every optional command but materials, every corner shape, gradients,
shadows, backdrop blurs, transforms and extended colors, its text on the
pixel grid in the fonts `init` is given. Its surfaces are `win32`
windows on Windows, `wayland` and `x11` windows on Linux, and
`offscreen` images of its own, read with `pixel` and `drawnTexels`.

On a `win32` window, `zuiSubmit` draws the frame into pixels reserved at
`init` and writes them into the window's client area with GDI's
`SetDIBitsToDevice`, which copies them before it returns and so commits
the frame: no swapchain, and nothing for the host to present. GDI reads
the pixels where the reference drew them: their red and blue are swapped
in place for GDI's byte order and back after, so the window receives the
alpha drawn too, which a bitmap described by channel masks would have
zeroed. A window whose frame DWM has not extended into its client area
shows them opaque.

On a `wayland` window, `zuiSubmit` copies the drawn pixels into one of
two `wl_buffer`s of a `wl_shm` pool the compositor does not hold, in
`ARGB8888` for a `transparent` window and `XRGB8888` otherwise, and
attaches, damages and commits it on the host's `wl_surface`. The
renderer binds `wl_shm` on an event queue of its own, so it never
dispatches the host's, and learns that a buffer is free from its
`release` event on that queue.

On an `x11` window, `zuiSubmit` copies them into memory the X server
maps too, attached as an MIT-SHM segment by its descriptor (MIT-SHM
1.2), and puts them with `ShmPutImage`; where the server has no MIT-SHM,
or `x11_shared_memory` is false when the window is attached, it sends
them in `PutImage` requests, as many rows to a request as the server
takes. It speaks to the server through the XCB connection under the
host's `Display`, and draws into the window's depth and visual, so a
32-bit window keeps the alpha drawn. Before it writes a frame, the
server has answered a request sent after the last one, so the memory is
never written while the server may still read it.

`zuiAttachSurface` prepares a Wayland or X11 window: its memory, mapped
for `target_size_limit` rather than taken from the allocator, and only
committed where written, and its pool or GC. `zuiSubmit` attaches a
window it has not seen, and `zuiDetachSurface` frees what a window kept.
A Win32 window needs nothing. `presented(window)` reads back what a
Wayland or X11 window was last given, from that memory.

`ImageHandle` is `zui_gpu.Image`, the GPU renderer's, so an application
that names the GPU renderer, which falls back to this one, names no
other handle. `makeImage`, `updateImage` and `destroyImage` keep an
image's pixels, sRGB-encoded with straight alpha, in a table reserved at
`init`: a slot each, and the first run of the table's texels that fits.
A frame that names an image destroyed draws nothing there.

It shows content streams (SPEC.md §16.9) by `pixels_copied` alone: a
producer on any one thread of this process writes SDR pixels into a ring
reserved at `init`, and each frame draws the newest it finished, without
either waiting for the other. `zuiMakeStream`, `zuiDestroyStream` and
`zuiStreamReport` are called on the thread that submits. Under
`zui_app`, `Start(App).streams` calls them there:

```zig
const Ui = zui.Context(zui_app.contextConfig(zui_cpu_renderer.Renderer, .{ .Text = MyText }));
const meter = try start.streams.make(.{ .producer = .cpu, .max_pixel_size = .{ 256, 64 } });
// meter.handle for ui.stream, meter.producer for the thread that draws it
```

## What it needs at run time

Nothing of GDI or user32 is linked: `init` opens `gdi32.dll` and
`user32.dll` with `LoadLibraryW` and finds `SetDIBitsToDevice`, `GetDC`,
`ReleaseDC` and `IsWindow` with `GetProcAddress`, so the module calls
only kernel32. On Linux it links libc alone, and opens the client
libraries the host has loaded the first time a window of their kind is
attached: `libwayland-client.so.0` for Wayland, and `libX11-xcb.so.1`,
`libxcb.so.1` and, where it loads, `libxcb-shm.so.0` for X11. A library
or entry point missing is `error.LibraryMissing`, and `missing_library`
says which. On any other system it draws `offscreen` surfaces alone.

## Limits

Everything is reserved at `init`, and nothing is allocated after it, a
window's resize included.

- **A window larger than `target_size_limit`** is drawn from its
  top-left as far as the limit reaches, the frame laid out at the
  window's whole size, and counted in `presentation.cropped_frames`. An
  `offscreen` surface larger is refused with `error.TargetTooLarge`, as
  the reference refuses it. A window of no size is not drawn.
- **Eight windows.** `max_surfaces` Wayland and X11 windows are kept at
  once; one more is `error.TooManySurfaces`.
- **Bounded waits.** A frame waits at most 100 ms for the compositor to
  release a buffer or the X server to read the last frame; past it the
  frame is drawn, not presented, and counted in
  `presentation.skipped_frames`. Attaching waits at most 5 s for the
  compositor's or server's answers.
- **SDR alone.** GDI, `wl_shm` and the X server show 8 bits a channel,
  so the renderer declares no `zui_output_formats` and a host opens its
  windows in SDR. A `.scrgb_fp16` window it is handed anyway, as a GPU
  renderer that falls back would hand it one, is drawn in SDR and
  counted in `presentation.scrgb_frames_drawn_in_sdr`; an `offscreen`
  surface of that format is refused with
  `error.OutputFormatNotReserved`.
- **The system's material is not tested.** A host that shows Mica or
  Acrylic extends the window's frame into its client area, where DWM
  composes the alpha a window holds. The renderer writes the alpha it
  draws, premultiplied, as DWM composes it, but its tests draw into a
  window that is never shown, so nothing yet checks how such a window
  looks; no layered window (`UpdateLayeredWindow`) is used.
- **A window gone** is `error.SurfaceLost`: at once for a Win32 window,
  at the frame after for an X11 window, as the server answers the frame
  put into it, and for a Wayland window only when the connection fails,
  as the host detaches a surface before destroying it. A failed write is
  `error.PresentFailed`.
- **Images.** Every slot taken, or no run of free texels long enough, is
  `error.CapacityExceeded` from `makeImage`; an image destroyed is
  `error.UnknownImage` from `updateImage`.
- **Streams.** A producer that is not `.cpu`, or a format other than
  `.sdr`, is `error.Unsupported` from `zuiMakeStream`, and so is every
  `zuiExportStream`; a ring larger than all the pixels reserved is
  `error.TooLarge`, and one larger than other streams leave
  `error.OutOfMemory`. `lastStreamRefusal()` names the limit a
  `TooLarge` stream passed, `texels` or `side_length`, what it was and
  the least that would have fitted.
- **Diagnostics.** `diagnostics` is what building the last frame left
  out, culled and lowered (`zui_draw.Diagnostics`); `presentation`
  counts the frames presented, cropped, skipped and drawn in SDR in
  place of scRGB; `glyphOverflows()` the glyphs the atlas could not
  hold, rasterize or fit. `presentsAlpha(surface)` says whether a window
  is given the alpha drawn: every Win32 window, and a Wayland or X11
  window attached whose surface asked to be `transparent`.

## Development

Run from `renderers/cpu/`:

| Command | What it does |
|---|---|
| `zig build test` | the image table making, updating, reusing and refusing images; frames drawn offscreen through the renderer, with an image and its clear color, with an allocator that fails after `init`; a content stream whose producer's thread stalls, left on its last frame; the surfaces it refuses and the windows it presents into; a window's pixels written in the layout its channel masks and byte order say and read back; an X server's setup read for a visual's layout; and, on Windows, GDI writing the reference's pixels into a bitmap, read back with their alpha, at a size below the one reserved, and leaving them as they were |
| `zig build conformance` | in a window that is never shown, a Win32 window, a Wayland surface with no role or, with `ZUI_HOST_BACKEND=x11`, an X11 window never mapped: every scene of the test card presented into it, each identical to its approved image, `apps/test_card/snapshots/<scene>.reference.png`, pixel for pixel, read back on Linux from the memory the compositor or X server reads, on X11 through MIT-SHM and `PutImage` both, with each way's time a frame; `zui_testing.expectRendererConforms` through the window, resized to each size the suite draws, compared with the CPU reference at scales of 1, 1.25, 1.5 and 2; the window resized smaller, past the size reserved and back, and an scRGB surface, each drawn as the approved image's top-left, with an allocator that fails after `init`; every scene of the test card drawn offscreen at those four scales, compared with the CPU reference's drawing and, at a scale of 1, its approved image, the images of a scene that differs written to the directory `ZUI_TEST_CARD_FAILURES` names; on Linux, a second window attached, presented into and detached, and one past `max_surfaces` refused; and a Win32 or X11 window destroyed, `error.SurfaceLost`. Skipped, saying why, without a display server, and on macOS. It reruns every time, as its outcome is the display server's |
| `zig build check` | compiles the tests and the conformance harness, with `-Dtarget` for another system's |
| `zig build fmt` | formats the package |
