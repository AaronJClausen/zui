## 11-polish:99-audit-over-streams — The audit measures text over a stream or an image

The audit cannot see a content stream's or an image's pixels. Text over
an image is not measured, and text over a stream is measured as if the
stream were not there, against whatever lies beneath it.

**Grounding** (at `b8259117`, a capability test of 2026-12-16 that
rebuilt a web page's animated sign-in in zui
(`zui-effect-capability-test`, `notes/zui-friction.md`)).

- `checkContrasts` measures each text against what is painted beneath
  its middle (`core/zui_design/audit.zig:206`); `paintOf` (`:331`) gives
  an image, a material or a custom payload unknown paint, so the text is
  skipped (`:309`), and a stream no paint at all (`:347`), so it is
  measured against the page or the stand-in beneath.

**Plan.** A stream is unknown paint, as an image is. A stream, an image
or a material element may declare the color it stands for, as one color
or a darkest and a lightest; the audit measures text over it against
each, and lists elements it could not measure, so "nothing failed" is
not mistaken for "everything was measured".

**Done when.**

- [x] text over a stream declared dark and light is measured against
  both, and fails where either fails, in a test
- [x] text over an undeclared stream is listed as unmeasured

**Waits for** nothing.

**Spec.** §16.9, §18.8.

**Status.** Done. `stands_for` (a `zui.ColorRange`, `.only(color)` for
one) is declared on `Image`, `zui.Stream` and, as `material_stands_for`,
on a decoration with a material; none is a render command, so the wire
and the commands are unchanged and a frame without it emits the same
ones (the decoration's field is `void` without a `MaterialHandle`). The
audit reads it from the frame, measures text and focus rings over it
against the darkest and the lightest, and a stream is now unknown paint
when undeclared. `zui_design.auditListingUnmeasured` lists each text or
ring over an undeclared image, stream, material or custom command as
`Unmeasured`, which `audit` does not carry, so `Check` and the review's
switch are unchanged. Pinned in `core/zui_design/audit_tests.zig`:
declared dark and light against both and failing where either fails, one
color alone, undeclared listed unmeasured and not found, each for a
stream, an image and a material. SPEC.md §16.9.2 and §18.8 say so. Left
for the review: `apps/review` does not yet show the unmeasured list.
