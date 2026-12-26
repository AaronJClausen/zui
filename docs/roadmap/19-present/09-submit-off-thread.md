## 19-present:09-submit-off-thread — The GPU's waits leave the interface's thread

On Vulkan and Direct3D 12, a frame is submitted from `zui_app`'s render
thread, so a wait for the GPU or the display does not hold up input.

**Grounding** (at `7e3d9207`). `zui_app` submits from a render thread
only where the renderer declares `zui_render_thread`
(`core/zui_app/zui_app.zig:1012`). The GPU renderer declares it only
when every backend it names does (`renderers/gpu/src/renderer.zig`), and
only the recording backend, made for tests, does
(`gpu/src/recording.zig:68`). OpenGL cannot, since its context belongs
to a thread. So in every real application the copies, the wait for a
free frame and the wait for the window's next image run on the thread
that takes input; the last two may each take up to 5 s before they fail.

**Plan.** The answer moves from comptime to the start, since which
backend draws is known only then: each backend says whether its calls
may come from another thread, and `zui_app` asks the renderer once it
has started. SPEC.md §16.2, §16.8 and §19.5 change first. An application
that names only backends of one kind keeps the answer at comptime and
compiles no path it cannot take. Vulkan and Direct3D 12 then declare it,
each with the queue, a resize and a stop under ThreadSanitizer.

**Done when.**

- [ ] on Vulkan and on Direct3D 12 frames are submitted from the render
  thread, and on OpenGL from the interface's, in one build
- [ ] with the display made to stall, input is still taken and declared,
  shown by a test
- [ ] input to submission is measured before and after, and is no worse
  where nothing stalls
- [ ] each backend passes its suite from the render thread, with resize,
  loss and stop, under ThreadSanitizer where it runs

**Waits for** nothing. Direct3D 12 needs a Windows machine.

**Spec.** §16.2, §16.8, §19.5.

**Status.** Not started.
