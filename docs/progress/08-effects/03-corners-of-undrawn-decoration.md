## 08-effects:03-corners-of-undrawn-decoration — Effects in the corners of a decoration that draws nothing

**Plan.** Keep the decoration of an element that declares effects even
when it draws nothing itself, declared or through a static style, and
every other decoration as before. **Done when:** a test finds the radius
on each effect's command and its lowered form, both ways; `counts` moves
no scene by more than the noise; the sokol renderer's tour, on the fix,
shows the card and the pane rounded.

Declaration stored a decoration only when it had a background or a
border, so an element with a corner radius and effects alone drew them
square; `08-effects:02-backdrop-blur` found it on the sokol renderer's
tour. It now keeps the decoration whenever the element declares effects
(`keepsDecoration`, `62a21d2`), and emission draws nothing for it but
the effects' corners. Two tests in `core/src/tests/effects.zig` find the
radius on the `shadow`, `backdrop_blur` and `gradient` commands and on
the lowered rectangles, declared and static, and fail without the fix.
The sokol renderer (`6dbf06d`) draws the Light & Depth card's gradient
and shadow and the frosted pane rounded.

Measured: `counts` against the parent moved one scene, which declares no
effects: the documents view's declaration ran 40 fewer instructions
(30,567 to 30,527, −0.13%), the code generated for declaration having
changed; every other scene and phase was unchanged.

**Spec.** §13.1.
