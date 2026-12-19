## 11-polish:99-audit-over-streams — The audit measures text over a stream or an image

The audit cannot see a content stream's or an image's pixels. Text over
an image is not measured, and text over a stream is measured as if the
stream were not there, against whatever lies beneath it.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`)).

- `checkContrasts` measures each text against what is painted beneath
  its middle (`core/zui_design/audit.zig:205`, `:257`); `paintOf`
  (`:331`) gives an image, a material or a custom payload unknown paint,
  so the text is skipped (`:309`), and a stream no paint at all
  (`:347`), so it is measured against the page or the stand-in beneath.

**Plan.** A stream is unknown paint, as an image is. A stream, an image
or a material element may declare the color it stands for, as one color
or a darkest and a lightest; the audit measures text over it against
each, and lists elements it could not measure, so "nothing failed" is
not mistaken for "everything was measured".

**Done when.**

- [ ] text over a stream declared dark and light is measured against
  both, and fails where either fails, in a test
- [ ] text over an undeclared stream is listed as unmeasured

**Waits for** nothing.

**Spec.** §16.9, §18.8.

**Status.** Not started.
