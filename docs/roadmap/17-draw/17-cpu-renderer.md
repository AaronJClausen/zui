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

**To settle.** How a CPU renderer reaches a native window. Default: on
the `native_window` path, the renderer writing the window's pixels with
the platform's own 2D call and committing them itself, as a GPU
renderer's present does, which needs a line in SPEC.md §16.4's table and
keeps the present paths a GPU renderer and its fallback share the same.
The other option: each host offers `host_buffers` beside
`native_window`, and the GPU renderer that falls back asks its host for
buffers instead, which needs a way for a renderer to change a window's
path after `init`, a change to the host contract.

**Done when.**

- [ ] the test card's scenes drawn into a window on Windows read back
  identical to their approved images
- [ ] the tour and the test card run on the Windows host with every GPU
  backend made to fail, saying so
- [ ] the same on Wayland and X11, a machine without EGL among them
- [ ] no allocation after `init`, a window's resize included

**Waits for** `17-draw:03-cpu-reference`, `19-present:01-contract`, and
the owner's choice of how it reaches a window, *Open* 5 in
`docs/roadmap/decisions.md`.

**Spec.** §13.6, §16.2, §16.4.

**Status.** Not started. Drafted on 2026-12-02 for the owner's approval.
