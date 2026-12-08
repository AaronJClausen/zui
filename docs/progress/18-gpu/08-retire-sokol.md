## 18-gpu:08-retire-sokol — sokol, retired

No sokol anywhere in the repository.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-01: One call owns the device, the swapchain, presentation and the
  drawing.** The renderer contract is `zuiSubmit(surface, frame)` and
  `zui_surfaces` (SPEC.md §16.2). `renderers/sokol/src/renderer.zig` is
  one struct that makes the device, keeps a swapchain per window,
  tessellates, draws text and presents. An image handle is a sokol id,
  so an application calls sokol_gfx to make one
  (`renderers/sokol/src/root.zig:21`).
- **F-09: `Surface` is a union of native handles.** `zui.Surface` is a
  closed union in the core: `win32`, `cocoa`, `wayland` (libwayland's
  display and surface), `x11` (an Xlib display), `web`, `offscreen`,
  `terminal`, `wire`, and `library` for a window raylib or sokol_app
  owns (`core/src/surface.zig:45`). The renderer is given no pixel size,
  which it derives as `round(viewport × scale × zoom)`
  (`renderers/sokol/src/renderer.zig:669`), and no window id, so it
  matches windows by raw handle.

It carries D-05 (*What a surface is*), under *Made* in
`docs/roadmap/decisions.md`.

**Plan.** Remove `renderers/sokol/`, its dependency, its CI legs and its
documents, and the `library` surface with the last harness that used it.
Look again at the Linux link workaround, LLVM and LLD for the system's
`crt1.o`, in each package that carried it for sokol.

**Done when.**

- [x] `renderers/sokol/` and every mention of sokol in a `build.zig.zon`
  are gone
- [x] `zui.Surface` has no `library`
- [x] `composition.c` is gone, and the repository's only C is what
  `12-font-system:02-own-face` removes
- [x] an empty-cache build of every package fetches nothing of sokol's
- [x] README.md, ARCHITECTURE.md §8 and `docs/development.md` describe
  the renderers that exist

**Waits for** `18-gpu:03-direct3d`, `18-gpu:04-opengl`,
`18-gpu:05-webgl2`, `18-gpu:09-gpu-renderer`, `19-present:01-contract`.

**Spec.** §3.2, §16.4.

**Status.** Done. The template, the last user of `zui_sokol`, opens
`zui_gpu_renderer.Default` directly through `zui_app`, with no wrapper,
and its `smoke` and `test` pass on this machine's Vulkan device.
`renderers/sokol/`, `composition.c`,
`hosts/native/examples/sokol_renderer.zig`, the root's `zui_sokol`
dependency and generated-file exclusions, sokol's CI jobs and the
pre-commit check of its shaders are gone. The check of Tracy's client
linked, which sokol's Linux job ran, is a step of the template's job.
The gate and local CI no longer skip a package for macOS, since none
needs its SDK. `zui.Surface` had no `library` already, and `embedded`
stays as a stepped host's target. The link workaround (`use_llvm`,
`use_lld`) is still needed in `examples/template`, `gpu/gl`,
`gpu/vulkan`, `hosts/native`, `hosts/web`, `renderers/cpu`,
`renderers/gpu` and `renderers/webgl`: without it each fails on GCC 16's
`crt1.o` (`R_X86_64_PC64` in `.sframe`), whatever links libc, so none of
it was sokol's.
