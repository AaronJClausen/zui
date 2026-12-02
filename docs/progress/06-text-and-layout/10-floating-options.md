## 06-text-and-layout:10-floating-options — Floating options

**Grounding.** Every floating element got a hit region, so a tooltip
blocked what was under it; floating elements always escaped their
ancestors' clip; a target declared after the floating element fell back
to the parent. **Plan.** `Floating.capture`, `Floating.clip`, and later
targets placed after pass 6. **Done when:** interaction, layer and
golden tests for each. **Spec.** §8.4.

`Floating.capture` (true) and `Floating.clip` (`.none`, or `.target`).
With `capture = false` a floating element has no hit region of its own,
so the pointer reaches what it covers, while interactive elements inside
it still take it. `.clip = .target` cuts it off where its target's
children are: as a child in the flow for `.parent`, by the element's own
clip within its ancestors' for an element (found by walking up from it,
bounded, since it is not on the stack of open levels), and by the
viewport for `.root`. That clip, merged with the element's own, is one
`clip_begin` pushed in its layer before it draws, since sorting moves
the layer away from its ancestors' clips; its region is cut off with it.
To end that one clip after the border, every border is now emitted
before its element's own `clip_end`: it lies in the element's box, so
its own clip leaves it whole, and SPEC.md §13.2 says so.

A floating element whose target is declared later is placed against its
parent in pass 6, then placed again with its subtree once the pass is
over, in declaration order, so nested floating elements, `.root` ones
included, end up against their own targets. A target inside the floating
element's own subtree, or an id no element has, falls back to the
parent. `capture` and `clip == .target` are copied into the element's
flags at declaration, so emission reads them without the floating
config.

Tests: a menu attached to a later element, its child moved with it and a
`.root`-attached element inside it left in the corner; a later target in
a scrolled list followed where the scroll put it; a target inside the
subtree falling back to the parent; a floating element clipped to its
parent's clip, to a row of a scrolled list (with its own clip and border
in one clip pair) and to a target outside every clip; a tooltip with
`capture = false` passing the pointer to the button under it while a
chip inside it is hovered; a flyout clipped to its pane taking the
pointer only inside the pane; a button attached to a later target
clicked where it is drawn. The randomized trees float elements with
random `capture` and `clip`, attached to earlier, later, inner and
missing targets.

`zig build counts` against `96cbb40`, in a local Docker container: every
declaration unchanged; the box tree's `endFrame` −0.41% (1,256,130 to
1,251,001), depth 64's −1.96%, 4,000 children's +1.39%, warm text's
+0.51%, the documents view's +0.38%. The first versions cost up to +21%:
emission reading the floating config for every element, a `Level` field
for the target's clip, and a call to place floating elements that kept
the passes' hot loops from staying in registers. Testing whether an
element draws anything in emission's loop, before `enter`, is what
brought the box tree and depth 64 below their old counts.
`zig build bench-compare -- 96cbb40` (6 rounds): the box tree's
`endFrame` −0.4%, the static-styled tree's −1.4%, depth 64's −4.5%;
called slower: warm text's `endFrame` +8.1% (92.5 to 99.7 µs),
single-line text's +2.7% and 4,000 children's +3.6%. Callgrind's branch
and cache simulation of warm text gives the same mispredictions and
misses as `96cbb40`, and 0.5% more instructions, so this is where the
code lands, as `06-text-and-layout:06-line-break-segmentation` found,
and not work added. `zig build bench -- --check-targets` meets every
budget: the box tree declares in 50.7 µs and lays out and emits in 91.2
µs, warm text in 99.8 µs.
