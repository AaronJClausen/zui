## 17-draw:13-gpu-paths — Paths in every backend

Every GPU backend draws paths, matching the reference.

**Grounding.** `17-draw:12-reference-paths`.

**Plan.** The shaders and pipelines the research chose, in every
language `18-gpu:02-shaders` writes, for Direct3D, OpenGL and WebGL 2; a
backend added later (`18-gpu:06-vulkan`, `18-gpu:07-webgpu`,
`14-macos:05-metal`) passes the same suite, so draws them too.

**Done when.**

- [ ] each backend passes the renderer suite's scene of paths against
  the reference at its four scales
- [ ] the research's GPU times are met on this machine

**Waits for** `17-draw:12-reference-paths`, `18-gpu:03-direct3d`,
`18-gpu:04-opengl`, `18-gpu:05-webgl2`.

**Spec.** §13.6, §16.8.

**Status.** Not started.
