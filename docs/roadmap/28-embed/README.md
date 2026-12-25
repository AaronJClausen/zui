# 28-embed: Content drawn elsewhere

Stage 28 of SPEC.md §21, added after the platform plan at the owner's
request of 2026-11-27: an element whose pixels another thread, process
or GPU queue draws, placed by zui's layout and composited without either
side waiting for the other, such as a game's minimap drawn on its own
schedule over the game's own frame. All three ways of compositing it are
supported, chosen by what the platform offers: a texture shared on one
GPU device, GPU memory shared between processes, and a layer the
system's compositor combines.

**Done when:** a sample draws a minimap from a producer on another
thread and from another process, in an element of a zui layout over a
game's frame, each through every path its platform has; the UI's frame
time is unchanged while the producer stalls or runs at another rate; and
which path each element took is reported in `Diagnostics`.

**Status.** In progress: the spec is written
(`28-embed:01-embedding-in-spec`, SPEC.md §16.9), and streams of a
producer in this process are shown, by a texture on zui's device or by
copied pixels (`28-embed:02-shared-textures`).

## Items

| Item | Status |
|---|---|
| `28-embed:03-across-processes` GPU memory shared between processes | not started |
| `28-embed:04-compositor-layers` Layers the system composites | not started |
| `28-embed:05-minimap-sample` The minimap sample | not started |
| `28-embed:07-cpu-producers` Pictures a program computes itself | not started: decision 8 made on 2026-12-25; next, slice 1 |
| `28-embed:08-memory-on-demand` Memory reserved when it is first needed | not started; open decision 11, streams no longer part of it; taken late |

The three paths, and what each costs:

- **A texture on the same device.** The producer draws into a ring of
  textures it owns and marks each finished one with a fence; the
  renderer samples the newest finished texture when it draws, and the
  one before when none is newer. One copy-free sample in zui's frame;
  clips, rounded corners, transforms and effects apply as to an image.
  Needs the producer on zui's GPU device.
- **GPU memory shared between processes.** The same ring, its textures
  and fences exported by the producer's process and imported by zui's:
  DXGI shared handles on Direct3D, external memory and semaphores
  (dma-buf and sync files on Linux) on Vulkan and OpenGL, IOSurface on
  Metal. Composited as the first path. Needs both processes on one
  adapter.
- **A layer the system composites.** The producer presents to a surface
  of its own, which the host places in the window as a Wayland
  subsurface, a DirectComposition visual, a sublayer of a
  `CAMetalLayer`'s, or an element over the canvas in a browser. Neither
  side waits for the other and the producer keeps its own rate, and a
  layer can go to a hardware plane. It lies wholly above or below zui's
  surface, so zui's clips, corners and effects do not apply to it; the
  host keeps its position in step with the layout's.
