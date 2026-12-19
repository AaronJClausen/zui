## 16-defects:97-window-sized-streams — A window-sized stream works with the defaults

A `.cpu` stream the size of a desktop window fails with `error.TooLarge`
on the default GPU renderer, saying nothing of which limit it passed,
and a frame drawn smaller than its placement is stretched, which an
application relies on but no document says.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`)).

- `StreamCapacities.copied_texels` is `1 << 20` for every `.cpu` ring
  together (`renderers/gpu/src/streams.zig:21`), and
  `Options.staging_bytes` 16 MiB (`renderers/gpu/src/renderer.zig:45`);
  `make` returns `error.TooLarge` when one frame passes what staging
  leaves (`renderers/gpu/src/streams.zig:136`), so a 1280×800 stream,
  about 1 M texels a frame and a ring of 4, fails. The CPU renderer
  holds `1 << 22` texels (`renderers/cpu/src/renderer.zig:26`).
- The application had to declare its own
  `Renderer(.{ .streams = .{ .copied_texels = … }, .staging_bytes = … })`,
  and its `look` a CPU renderer with `.streams = .{ .texels = … }`.
- A frame finished smaller than its placement is drawn scaled to it
  (`drawn_part`, `renderers/gpu/src/streams.zig:36`); the app draws at
  most one pixel per layout unit on a scale of 1.25 to afford its
  per-pixel work. SPEC.md §16.9.4 (`SPEC.md:5743`) says only how the
  edges of a frame smaller than its texture are blended, not that a
  producer may draw below the placement's `pixel_size`, and no guide
  says it.

**Plan.**

- The defaults hold one full-HD `.cpu` stream with its ring, in the GPU
  and the CPU renderers, the cost stated beside each default.
- `error.TooLarge` is reported with the limit it passed and the value
  that would have fitted, in the renderer's report, as a backend's
  refusals are.
- SPEC.md §16.9 says that a frame smaller than its placement is drawn
  stretched to it, so a producer may draw below the device's scale, and
  the live-data guide shows it.

**Done when.**

- [ ] a 1920×1080 `.cpu` stream is made and shown by `Default` and by
  the CPU renderer with their default options, in tests
- [ ] a stream too large for the options names the option in its report
- [ ] a frame half its placement's size is drawn stretched, pinned by a
  test, and the spec and `plugins/zui/guides/live-data.md` say so

**Waits for** nothing.

**Spec.** §16.9.

**Status.** Not started.
