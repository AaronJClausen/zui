## 31-compute:10-program-device — An application hands zui its device

An application on `zui_app` gives zui the device it made, and knows
beforehand all that the device must have.

**Grounding** (at `7e3d9207`).

- The Direct3D 12 and Vulkan backends draw on a program's device
  (`31-compute:02-adopt-a-device`, done), but `zui_app` makes its
  `RendererSetup` without one (`core/zui_app/zui_app.zig:893`). So only
  a program that drives the renderer itself can share its device.
  SPEC.md §16.10.1 and §16.10.9 have the call, `zuiDevice`; it had been
  left to `31-compute:08-adopted-loss`, whose plan names only a lost
  device, and which waits for `19-present:04-loss-and-resize`.
- A device that will not do is refused for one missing thing at a time
  (`adoptDevice`, `gpu/vulkan/src/vulkan.zig:416`): a version, then a
  feature, then an extension. A program learns the list by failing
  through it.

**Plan.**

1. `zui_app` asks for `zuiDevice` with `.start` before the renderer
   starts, and passes the device on. An application without the
   declaration pays nothing.
2. Each backend that adopts publishes what it needs of a device before
   there is one: version, features, extensions, and the queue. SPEC.md
   §16.10.1 names the declaration first. A program joins it with its own
   needs and makes one device that suits both. The check at the start
   reads the same list, so the two cannot part.
3. A refusal names everything that is missing.

**Done when.**

- [ ] an application on `zui_app` draws on a device it made, on Direct3D
  12 and on Vulkan, shown by a test on each
- [ ] a device made from the published list alone is accepted by each
  backend
- [ ] a device that lacks three things is refused once, naming the three

**Waits for** `31-compute:02-adopt-a-device`, done.

**Spec.** §16.10.1, §16.10.9, §19.5.

**Status.** Not started.
