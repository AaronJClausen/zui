## 28-embed:03-across-processes — GPU memory shared between processes

A producer in another process draws into a stream's textures, shared by
handle, and zui shows them as it shows a stream of its own.

**Grounding** (at `9647de6`). As `28-embed:01-embedding-in-spec`'s. The
wire carries frames between native processes (D-13 under *Made* in
`docs/roadmap/decisions.md`), not pixels.

**Plan.** The ring's textures and fences exported and imported by
handle: DXGI shared NT handles and shared fences on Direct3D 12;
`VK_KHR_external_memory` and `VK_KHR_external_semaphore` with dma-buf
and sync files on Linux, and the same through `EXT_memory_object` and
`EXT_semaphore` on OpenGL; IOSurface for Metal, when macOS is taken up.
A small library the producer links opens the handles of
`zuiExportStream` that the application passes over a socket or pipe of
its own, and the stream reports a producer that went away.
`Capabilities.adapter` is compared before anything is imported. Where
the adapters differ, the stream falls back to pixels in shared memory,
reported. A ring's memory is taken and freed by the rule of
`28-embed:07-cpu-producers`.

**Done when.**

- [ ] a producer process draws into an element on Windows and on Linux,
  and killing it leaves the element on its last frame and reports the
  loss
- [ ] two processes on different adapters fall back and say so

**Waits for** `28-embed:02-shared-textures`, `18-gpu:06-vulkan`.

**Spec.** The content stream's section, §16.

**Status.** Not started.
