## 17-draw:20-css-shadows — A shadow is CSS's

A shadow's values from the web or a design file look the same in zui.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`), whose *The options, measured* has the
numbers). Today's shadow is solid to its shape's edge and fades outward
by a smoothstep (SPEC.md §13.6.4), where CSS's is a Gaussian of sigma
blur/2, at half on the edge; they differ by up to 0.72 of the shadow's
alpha. A zui shadow also paints under a translucent element, where CSS
clips it to outside.

**Plan.** `Shadow.blur` is a Gaussian of sigma blur/2, clipped to
outside the element, in closed form across a row and four samples down,
in the reference and every backend. Continuous and chamfered corners
take an approximation, stated in SPEC.md. The elevations of §18.7 are
tuned again so that each design keeps its depth.

**Done when.**

- [ ] the reference is within 5% of the exact Gaussian, CSS's own
  allowance, at every corner shape, and every backend within its
  tolerance of the reference
- [ ] a shadow filling a 2560×1600 window takes no more than 0.25 ms on
  the RTX 2060 SUPER
- [ ] the owner approves the elevations and the images that changed, the
  test card's `dialog` and `focused` among them

**Waits for** `18-gpu:12-slang-proof`, so that it is written once.

**Spec.** §9.1, §13.6.4, §18.7.

**Status.** Not started.
