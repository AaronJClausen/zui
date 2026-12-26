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
(`18-gpu:03-direct3d`, done); WebGL 2 draws them offscreen and into the
page's canvas, drawing the page (`18-gpu:05-webgl2`, done), and Vulkan
1.3 offscreen and in Wayland, X11 and Win32 windows, first in the GPU
renderer's backends on Linux and after Direct3D 12 on Windows
(`18-gpu:06-vulkan`, slice 4); the other backends are next.

**The direction for shaders** is Slang, settled on 2026-12-24
(`docs/roadmap/decisions.md`, *Layers and application shading*): one
source, compiled by slangc, with naga for GLSL and GLSL ES and dxc for
Direct3D 12's DXIL. The hand-written sources in each language stay until
`18-gpu:12-slang-proof` and `18-gpu:13-slang-shaders` replace them; no
new stage is to be planned in them alone.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `18-gpu:06-vulkan` Vulkan | in progress: slices 1 to 4, offscreen and in Wayland, X11 and Win32 windows, passing the contract and the test card on Linux and Windows, first in the GPU renderer's backends on Linux and after Direct3D 12 on Windows; waiting on `19-present:04-loss-and-resize` for a lost device recovered |
| `18-gpu:07-webgpu` WebGPU | not started |
| `18-gpu:12-slang-proof` Slang draws zui's main shader on every backend | not started |
| `18-gpu:13-slang-shaders` Every shader of zui's in Slang | not started |
| `18-gpu:14-application-shaders` An application's shaders, in Slang | not started |
