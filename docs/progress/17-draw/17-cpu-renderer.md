## 17-draw:17-cpu-renderer — The CPU renderer

The CPU reference drawing into a window, for a machine where no GPU
backend starts.

**Grounding** (at `29389bd`).

- **The reference draws into memory alone.** `zui_draw.CpuRenderer`
  builds each frame into a scene and executes it into targets reserved
  at `init`, which the caller reads back (`draw/src/cpu_renderer.zig:9`,
  `:90`); its `zui_surfaces` is `offscreen` alone (`:54`). Its pixels
  are the approved images every backend is compared with.
- **Two items wait for it and none builds it.** `18-gpu:04-opengl`'s
  last **Done when** is a machine without EGL starting the CPU renderer
  and saying so (`docs/roadmap/18-gpu/04-opengl.md:38`), which the owner
  left on 2026-12-02 to "the CPU renderer of
  `17-draw:05-renderers-on-draw`" (`:194`); `18-gpu:06-vulkan` asks the
  same with Vulkan and OpenGL both failing. SPEC.md §16.8 says a
  renderer with no backend started turns to the CPU reference
  (SPEC.md:4855). `17-draw:05-renderers-on-draw`'s **Plan** is the sokol
  renderer and the page on `zui_draw`, and says nothing of it
  (`docs/roadmap/17-draw/05-renderers-on-draw.md:30`).
- **No host lends buffers.** SPEC.md §16.4 gives the `host_buffers` path
  to pixels a host lends, its own example a Wayland host lending buffers
  to a CPU renderer (SPEC.md:4494), but no host declares
  `zui_present_paths` (`hosts/native/` has no mention of it), and
  `21-windowing:04-wayland-wire` brings shared memory only with zui's
  own Wayland client. On the `native_window` path the renderer "makes a
  swapchain on the window's handle (§16.8)" (SPEC.md §16.4's table),
  which a CPU renderer has none of.

**Plan.** The package `renderers/cpu/`, the module `zui_cpu_renderer`:
`zui_draw.CpuRendererOf` presenting each frame into a window, and the
fallback `18-gpu:09-gpu-renderer` turns to when no backend starts. Its
images are `zui_gpu.Image`'s pixels kept in memory, so an application
that names the GPU renderer names no other handle. Windows first: the
window's pixels written through GDI, `gdi32.dll` loaded at run time, a
transparent window through `UpdateLayeredWindow`; then X11 by
`XPutImage` (MIT-SHM where offered) and Wayland by `wl_shm` buffers,
each through the library the host already opened.

**Settled** by the owner on 2026-12-03, taking the default (*Made* in
`docs/roadmap/decisions.md`). How a CPU renderer reaches a native
window. Default: on the `native_window` path, the renderer writing the
window's pixels with the platform's own 2D call and committing them
itself, as a GPU renderer's present does, which needs a line in SPEC.md
§16.4's table and keeps the present paths a GPU renderer and its
fallback share the same. The other option: each host offers
`host_buffers` beside `native_window`, and the GPU renderer that falls
back asks its host for buffers instead, which needs a way for a renderer
to change a window's path after `init`, a change to the host contract.

**Done when.**

- [x] the test card's scenes drawn into a window on Windows read back
  identical to their approved images
- [x] the tour and the test card run on the Windows host with every GPU
  backend made to fail, saying so
- [x] the same on Wayland and X11, a machine without EGL among them
- [x] no allocation after `init`, a window's resize included

**Waits for** `17-draw:03-cpu-reference`, `19-present:01-contract`, and
the owner's choice of how it reaches a window, made on 2026-12-03; the
second **Done when** for `18-gpu:09-gpu-renderer`'s slice 5, the
fallback.

**Spec.** §13.6, §16.2, §16.4.

**Status.** Done: Windows, Wayland and X11, and the fallback with them,
the tour and the test card run on all three with every GPU backend made
to fail. The package `renderers/cpu/`, `zui_cpu_renderer`: `Renderer`
(`RendererWith(options)`) is `zui_draw.CpuRendererOf` on `win32`,
`wayland`, `x11` and `offscreen` surfaces. On Windows it presents a
window's frame with GDI's `SetDIBitsToDevice` straight from the pixels
the reference drew, `gdi32.dll` and `user32.dll` opened at `init` and
only kernel32 linked. On Wayland it copies them into one of two
`wl_buffer`s of a `wl_shm` pool (`ARGB8888` for a transparent window,
`XRGB8888` otherwise) and attaches, damages and commits it on the host's
`wl_surface`, binding `wl_shm` on an event queue of its own and taking a
buffer only after its `release`. On X11 it copies them into memory the
server maps as an MIT-SHM 1.2 segment by descriptor and puts them with
`ShmPutImage`, or sends them in `PutImage` requests where the server has
no MIT-SHM, in the window's depth and visual. Linux links libc alone:
`libwayland-client.so.0`, `libX11-xcb.so.1`, `libxcb.so.1` and
`libxcb-shm.so.0` are opened at the first window of their kind. A
window's memory is mapped for `target_size_limit` at `zuiAttachSurface`,
which the renderer now has on every system, its windows kept in a table
of `max_surfaces` (8), and `zuiDetachSurface` frees it; every wait on
the compositor or server is bounded (100 ms a frame, counted in
`presentation.skipped_frames` when it passes; 5 s to attach). Its images
are `zui_gpu.Image`s in an image table reserved at `init`. Measured: in
its `conformance` step, all six scenes of the test card are identical to
their approved images, pixel for pixel, presented into a Win32 window
never shown, into a Wayland surface with no role on Hyprland, and into
an X11 window never mapped on Xwayland through both MIT-SHM (which
Xwayland offers, and the renderer uses) and `PutImage`, each read back
on Linux from the memory the compositor or server reads;
`zui_testing.expectRendererConforms` passes through each window at
scales of 1, 1.25, 1.5 and 2; with an allocator that fails after `init`,
every scene, a resize to 320 by 200, one past the 640 by 384 reserved
(drawn from the top-left, counted in `presentation.cropped_frames`) and
back, an scRGB surface (drawn in SDR, counted), and on Linux a second
window attached, presented into and detached, allocate nothing; a ninth
window is `error.TooManySurfaces`; a destroyed Win32 or X11 window is
`error.SurfaceLost`. On this machine (an i9-10900K, Hyprland, other
builds running), in ReleaseFast, the test card's rest scene at 640 by
384 takes 21.1 ms a frame into the Wayland window against 20.8 ms
offscreen, and 21.5 ms (MIT-SHM) and 22.1 ms (`PutImage`) into the X11
window against 21.3 and 21.8 ms offscreen: presenting costs under 0.4
ms, and no frame was skipped. The conformance binary needs only libc and
the loader. Departures from the Plan: on Windows no layered window, as
GDI writes the alpha drawn when the bitmap is in its own byte order (the
red and blue of the reference's pixels are swapped in place and back),
so a window whose frame the host extended for the system's material gets
the premultiplied alpha DWM composes, though no test sees a shown
window; and on X11, the XCB connection under the host's `Display` in
place of Xlib's `XPutImage`, since the native host gives XCB the event
queue and only XCB's replies can be waited on with a bound, which
SPEC.md §16.4's table now says. `18-gpu:09-gpu-renderer`'s slice 5 made
it the GPU renderer's fallback: with no backend starting, or with
`ZUI_GPU_BACKENDS=none`, the GPU renderer draws through it, logging that
it does and why each backend failed. On Hyprland and on Xwayland, in
Debug and ReleaseSafe, with `ZUI_GPU_BACKENDS=none`, the native host's
tour (`--frames 300 --cycle 30` and `--visit-every-screen 30`) and test
card (`--frames 6`) say so and end with 0 layer overflows, 0 glyph atlas
overflows and their diagnostics ok; with EGL given no vendor
(`__EGL_VENDOR_LIBRARY_FILENAMES=/nonexistent/vendor.json`), the machine
without EGL, the test card on both falls back by itself, OpenGL and
OpenGL ES failing with `error.NoSuitableAdapter`, and ends the same. The
renderer gained `presentsAlpha` and `glyphOverflows`, which the GPU
renderer forwards. On the Windows host (an i9-10900K, Windows 11), in
Debug and ReleaseSafe, with `ZUI_GPU_BACKENDS=none`, the same three runs
of the native host's tour and test card say
`drawing through the CPU renderer: no backend started: direct3d12 switched off by ZUI_GPU_BACKENDS`,
end with the CPU renderer having drawn every frame (300, 420 and 6) and
with 0 layer overflows, 0 glyph atlas overflows and their diagnostics
ok, and the GPU renderer's `conformance`, with the variable set,
presents every scene of the test card through the CPU renderer; the
package's `test` and `conformance` pass on Windows, and the host's
`smoke`, without the variable, still starts Direct3D 12. Windows has no
counterpart of a machine without EGL that costs nothing to make:
Direct3D 12 starts on WARP where no hardware adapter does, and
`ZUI_DIRECT3D12_ADAPTER` only forces WARP, so the variable is the way a
Windows run falls back, and the fallback after a real start failure
(`error.DriverMissing` or `error.NoSuitableAdapter`) is what the Linux
EGL run showed. The window was shown and the frames not looked at, so a
Win32 window that shows the system's material is still unchecked on
screen.
