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

**Status.** Done: a 1920 by 1080 `.cpu` stream is made and shown with
default options by `Default` and the CPU renderer, each refusal names
its option, and a half-size frame is drawn stretched, all pinned by
tests. The GPU renderer's `copied_texels` and the CPU renderer's
`texels` default to `1 << 23` (32 MiB held from `init`, up from 4 MiB
and 16 MiB), which holds one 1920 by 1080 stream with its ring of 4.
`staging_bytes` stays 16 MiB: it already leaves 8 MiB for a 1920 by 1080
frame beside a scene's uploads, so the 1280 by 800 failure of the
Grounding was `copied_texels` alone. Both renderers have
`lastStreamRefusal()`, with `StreamRefusal { limit, held, needed }`
(`copied_texels`, `staging_bytes` or `side_length` for the GPU renderer,
`texels` or `side_length` for the CPU renderer), and the GPU renderer
logs it as a warning; a stream's `error.TooLarge` itself is core's and
unchanged. Tests: a 1920 by 1080 stream made and shown with default
options on the recording backend and through the CPU fallback, and by
the CPU renderer's `Renderer`; each refusal pinned; a frame half its
placement's size drawn stretched in the CPU renderer's pixels, and
sampled by its drawn part in the GPU renderer. SPEC.md §16.9.3 and the
live-data guide say a smaller frame is stretched, and both renderers'
READMEs state the new defaults.
