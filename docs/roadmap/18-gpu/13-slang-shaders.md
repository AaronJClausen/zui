## 18-gpu:13-slang-shaders — Every shader of zui's in Slang

zui's shaders are written once.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`)). `gpu/src/shaders/` holds each stage
four times: 662 lines of GLSL, 748 of HLSL, 792 of WGSL and 739 of MSL,
kept alike by hand and by the tests.

**Plan.** The stages left after `18-gpu:12-slang-proof`: the cover, the
blurs, the backdrop's reduction and enlargement, the present pass and
the materials. `zui_gpu.shader_sources` loses its dialects, the checks
of each language check the generated code, and the hand-written sources
go. The CPU reference stays written by hand in Zig: it shares no source
with the shaders, so it finds a mistake in them.

**Done when.**

- [ ] `gpu/src/shaders/` holds one source of each stage, and
  `shaders-check` fails when committed output is older than its source
- [ ] every backend passes what it passes today, within today's
  tolerances and no slower, as `18-gpu:12-slang-proof` measures
- [ ] CLAUDE.md, `gpu/README.md`, `docs/development.md` and CI name the
  new tools

**Waits for** `18-gpu:12-slang-proof`.

**Spec.** §13.6, §16.8.

**Status.** Not started.
