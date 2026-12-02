## 11-polish:24-the-tour — The tour, redone

Taken out of the queue at the owner's request.

**Grounding.** The tour had twelve screens, one per feature
(`apps/tour/src/screens/` at f6051f4), which the owner found too wacky
to show zui in its best light, and a Classic screen that declared
`zui_showcase`.

**Plan.** Replace every screen with four lanes: an overview; Harbor, an
operations console that uses every feature with restraint, and its
X-ray, the same console with nodes that explain each feature with live
proof; field cases, each a real problem solved plainly; and spectacles,
each one claim proved live. Use what zui does today, and leave what it
cannot do yet to later items.

**Done when:** every screen declares within its limits and fits the
default window in pixels and in cells; the tour's cycle, the terminal's
`--every-screen` dump, `test-demo`, `test-draw`, `test-input` and
`test-site` pass; and the tour idles on its first screen.

**Spec.** §6.6, §6.8, §8, §11, §13.5, §14, §17.2, §18, §19.

**Status.** Done: fourteen screens in four lanes, described in
`apps/tour/README.md`. On raylib the overview idles at 0.055% of one
core with 1 frame in 10 s, and on the Linux host at 0.046%. Not shown
yet: HDR white in the Light Lab, since the tour's `Ui` declares
`zui.Color`; wheel zoom in the Gesture Arena, since `Manipulation` does
not say a wheel moved it; custom semantic actions on Kanban's cards,
which zui lacks. Break It keeps its render-command load below the limit
until the emitter keeps room for open clips (ARCHITECTURE.md §7). Since
`11-polish:16-corner-shapes`, cards and Harbor's panels declare
continuous corners, which the raylib and terminal tours draw round and
report; Harbor's X-ray has a fourteenth node for them, and the Light Lab
shows all three shapes. The tour's palette moves to `zui_design`'s
tokens in `11-polish:19-default-design`.
