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
- [ ] the tour and the test card run on the Windows host with every GPU
  backend made to fail, saying so
- [ ] the same on Wayland and X11, a machine without EGL among them
- [ ] no allocation after `init`, a window's resize included

**Waits for** `17-draw:03-cpu-reference`, `19-present:01-contract`, and
the owner's choice of how it reaches a window, made on 2026-12-03; the
second **Done when** for `18-gpu:09-gpu-renderer`'s slice 5, the
fallback.

**Spec.** §13.6, §16.2, §16.4.

**Status.** In progress: Windows is done; next, Wayland and X11 on a
Linux machine. The package `renderers/cpu/`, `zui_cpu_renderer`:
`Renderer` (`RendererWith(options)`) is `zui_draw.CpuRendererOf` on
`win32` and `offscreen` surfaces, presenting a window's frame with GDI's
`SetDIBitsToDevice` straight from the pixels the reference drew,
`gdi32.dll` and `user32.dll` opened at `init` and only kernel32 linked;
its images are `zui_gpu.Image`s in an image table reserved at `init`,
with `makeImage`, `updateImage` and `destroyImage`. Measured: in its
`conformance` step, all six scenes of the test card presented into a
Win32 window never shown are identical to their approved images, pixel
for pixel, and `zui_testing.expectRendererConforms` passes through the
window at scales of 1, 1.25, 1.5 and 2; with an allocator that fails
after `init`, every scene, a resize to 320 by 200, one past the 640 by
384 reserved (drawn from the top-left as far as it reaches, counted in
`presentation.cropped_frames`) and back, and an scRGB surface (drawn in
SDR, counted) allocate nothing, each drawing the approved image's
top-left exactly. Two departures from the Plan: no layered window. GDI
writes the alpha drawn when the bitmap is in its own byte order (the red
and blue of the reference's pixels are swapped in place and back), while
a bitmap described by masks has its alpha zeroed, which a test shows; so
a window whose frame the host extended for the system's material gets
the premultiplied alpha DWM composes, but no test sees a shown window
yet. And no `zuiAttachSurface`: GDI copies the pixels before it returns,
so one set of pixels serves every window and a window keeps nothing.
Remaining: Wayland (`wl_shm`) and X11 (`XPutImage`, MIT-SHM where
offered), waiting on Linux; the tour and the test card with every GPU
backend made to fail, waiting on `18-gpu:09-gpu-renderer`'s slice 5.
