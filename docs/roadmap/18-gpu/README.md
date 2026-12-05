# 18-gpu: The GPU

Stage 18 of SPEC.md §21, in waves 2 and 3 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.6): `zui_gpu`: the contract,
one set of shaders in every language a backend needs, and zui's own
backends for Direct3D, OpenGL and OpenGL ES, WebGL 2, Vulkan and WebGPU;
sokol retired. The contract is only as wide as the drawing stage needs.
Each backend is small because the stage has already done the work.

**Done when:** each backend passes the suite against the reference; a
renderer built with two backends starts the second when the first fails;
no sokol anywhere in the repository.

**Status.** In progress: `18-gpu:01-contract` is done; the shaders are
in GLSL, GLSL ES, SPIR-V, HLSL (DXBC), WGSL and MSL; OpenGL 3.3 and
OpenGL ES 3.0 draw them offscreen and in windows (`18-gpu:04-opengl`)
and Direct3D 12 offscreen and in Win32 windows through DirectComposition
(`18-gpu:03-direct3d`, slice 2); WebGL 2 draws them offscreen and into
the page's canvas, drawing the page (`18-gpu:05-webgl2`, slice 3), and
Vulkan 1.3 offscreen and in Wayland, X11 and Win32 windows, first in the
GPU renderer's backends on Linux and after Direct3D 12 on Windows
(`18-gpu:06-vulkan`, slice 4); the other backends are next.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `18-gpu:02-shaders` The shaders | in progress, waiting on CI |
| `18-gpu:03-direct3d` Direct3D | in progress: *Done when* met here, the renderer suite in SDR and scRGB through `18-gpu:09-gpu-renderer`; waiting on CI's WARP run |
| `18-gpu:05-webgl2` WebGL 2 | in progress: slices 1 to 4, the backend offscreen in a page and on a `.web` canvas's swapchain, passing the contract's suite in headless Chromium, the page drawn through it by `zui_gpu`'s shaders, and images, the pattern material and the blur on the page, compared with the CPU reference; the pattern material's DXBC compiled and in `Variant.all`, Direct3D 12 drawing it; next the test card on the page |
| `18-gpu:06-vulkan` Vulkan | in progress: slices 1 to 4, offscreen and in Wayland, X11 and Win32 windows, passing the contract and the test card on Linux and Windows, first in the GPU renderer's backends on Linux and after Direct3D 12 on Windows; waiting on `19-present:04-loss-and-resize` for a lost device recovered |
| `18-gpu:07-webgpu` WebGPU | not started |
| `18-gpu:08-retire-sokol` sokol, retired | not started |
