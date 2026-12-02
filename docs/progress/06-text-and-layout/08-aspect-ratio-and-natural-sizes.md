## 06-text-and-layout:08-aspect-ratio-and-natural-sizes — Aspect ratio and natural sizes

**Plan.** `Layout.aspect_ratio`, deriving height from the settled width;
`Image.natural_size` for `fit` images. **Done when:** golden tests cover
aspect ratio under every rule on the other axis, and a `fit` image takes
its natural size. **Spec.** §8.1, §10.1.

The aspect ratio is a height rule, `Sizing.Rule.aspect_ratio`, written
`.height = .aspectRatio(16.0 / 9.0)`, rather than a `Layout` field, as
the grow basis is a rule (`06-text-and-layout:07-grow-basis`):
`aspect_ratio: ?f32` made every `Layout` eight bytes larger (56 to 64),
and the box tree's declaration 0.94% more instructions and 6.6% slower
on the wall clock (49.1 to 52.7 µs, of a 55 µs budget); a plain `f32`
made it 60 bytes, and the box tree's `endFrame` 6.7% slower. SPEC.md
§8.1 now says so. The fit pass of the heights derives it from the
settled width, `width / ratio` within `min` and `max`, so no pass is
added; a parent neither stretches nor grows it, and children overflow
it. On a width, or with a ratio that is not positive, it takes the
content's size.

`Ui.Image` is now the declaration's own type, `handle` and
`natural_size`, apart from the `image` command, which keeps only the
handle until `06-text-and-layout:09-dividers-and-decorated-images` adds
`tint` and `corner_radius`; image storage is reserved only when
`ImageHandle` is not `void`. A natural size is the image's content,
inside its padding; its width may shrink below it, as a leaf's does in a
narrower parent, and its height then keeps the natural proportions
unless its own rule is `aspect_ratio`, `fixed` or `percent`. The natural
size is read only when `ImageHandle` is not `void`.

Where the rule sits in the fit pass decided its cost. In an arm of its
own, LLVM either summed the content before the `switch`, for `fixed`
elements too (4,000 fixed-height children +4.2% instructions), or turned
the `switch` into a jump table whose mispredictions doubled the box
tree's indirect branches and made its `endFrame` 5.5% slower. It shares
the content-based arm instead, as the fourth of one range of rules.

Tests: golden layouts for an aspect ratio under every width rule
(`fixed`, `grow`, `grow_equal`, `percent`, `fit`), within `min` and
`max`, with padding inside it, neither stretched across a row nor grown
down a column beside a `grow` sibling, wrapped by a `fit` parent,
overflowed by a child, and on a width or with a zero ratio. Images: a
natural size with and without padding and none at all, the command's
bounds and handle; a growing and a squeezed image keeping their
proportions; `aspectRatio`, fixed sizes and a zero natural width taking
precedence.

`zig build counts` against `075fbbd`, in a local Docker container: every
declaration unchanged; the box tree's `endFrame` +1.36% (1,239,211 to
1,256,115), depth 64's +1.65%, 4,000 children's +0.47%, every text
scenario within +0.11%; branch mispredictions in the box tree's
`endFrame` unchanged (137,390 to 137,270).
`zig build bench-compare -- 075fbbd` (8 rounds) called no frame slower:
the box tree's `endFrame` +1.5% (0.0% to +1.7%), its declaration +1.0%;
only the first frame of the documents view, a startup time, came out
+4.4% (+3.1% to +6.0%).
