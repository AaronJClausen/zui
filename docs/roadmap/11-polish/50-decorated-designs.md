## 11-polish:50-decorated-designs — Designs that need more than tokens

Designs whose look is in their drawing: bevels, textures, ornaments and
pixels.

**Grounding** (at `9647de6`). A border has one color, an image has no
source rectangle, and there are no paths (`17-draw:07-vocabulary`'s
Grounding, `core/src/commands.zig:61-133`); `17-draw:07-vocabulary` adds
image source rectangles, more gradients and paths, not a border's color
per side. A design cannot name images of its own (SPEC.md §18).

**Plan.** What the designs need, each as an optional command or field
with its lowering: a border's color per side, for bevels; images cut in
nine by a source rectangle, for frames; a repeated texture, for paper,
stone or grime; and snapping to a coarse pixel grid with nearest
sampling, for pixel art. A design may then carry images and a typeface
of its own. Then the designs: **retro**, **pixelated**, **fantasy**,
**ancient times**, **cartoon**, **dirty**, **wild nature**, **cute** for
games; **flourished**, **showy** and **over the top** for applications;
a **classic bevelled** design and a **glossy** one in the manner of the
desktop of the late 1990s and early 2000s, drawn from scratch with no
vendor's assets; and **the unstyled web page** and **the 1990s message
board** for websites. Each typeface and image is original or under a
licence that allows it, with its licence beside it. None of
`11-polish:49-more-designs-from-tokens`'s nine moved here, so this item
has the designs of its own list alone; the looks its nine stop short of,
for it to add to them, are a game's HUD glow and panels (futuristic), a
creature's ornament and an organic texture (alien) and grime and worn
paint (dystopian). Each design gives its factors, its presets of the
look, and its bases, its pages in light and in dark (SPEC.md §18.1,
§18.4), as every design does once `11-polish:65-factors-and-presets` and
`11-polish:66-colors-from-bases` land, so a user still sets its spacing,
text size, corners and border width, and its colors follow the contrast
and transparency dials; what its drawing adds is checked as its tokens
are.

**Done when.**

- [ ] each addition is in SPEC.md with its lowering, drawn by the
  reference and every backend
- [ ] each design passes the checks and the review as
  `11-polish:48-designs-for-kinds-of-application`'s do, and is in the
  tour's switcher

**Waits for** `11-polish:49-more-designs-from-tokens`,
`17-draw:07-vocabulary`.

**Spec.** §13.1, §13.3, §18.

**Status.** Not started.
