## 11-polish:49-more-designs-from-tokens — More designs from tokens

The rest of the owner's list of 2026-11-27 that seeds, type and shape
can express.

**Grounding** (at `9647de6`). As
`11-polish:48-designs-for-kinds-of-application`'s.

**Plan.** As `11-polish:48-designs-for-kinds-of-application`'s, for:
**angular**, **fun**, **maximalist**, **boring**, **hobby** and
**niche** for applications and websites; **futuristic**, **dystopian**
and **alien** for games, as far as color, type and shape carry them. A
design that turns out to need drawing the vocabulary lacks moves to
`11-polish:50-decorated-designs`.

**Done when.** As `11-polish:48-designs-for-kinds-of-application`'s, for
each.

**Waits for** `11-polish:48-designs-for-kinds-of-application`.

**Spec.** §18, §19.9.

**Status.** Done. `themes/src/` adds nine designs, each a file with its
choices and their reasons in its doc comment and a `<name>_tests.zig`
that resolves it at comptime with nothing repaired, meets every contrast
target in every scheme, density and color vision with no contrast
repair, keeps the default's tones, follows the system's accent and tests
its own claim. For applications: **angular** (every corner chamfered,
none square, chips and indicators cut to hexagons and diamonds; a hot
vermilion #E4572E on a grey with no chroma; a perfect-fourth scale of
1.333; linear tweens), **boring** (an accent of chroma 0.028 on a grey;
a flat 1.125 scale; the default's shapes and spacing; every tween
landing at once and stiff springs) and **hobby** (walnut #8A5A2B on
linen, one warm family; earth-toned categories at a chroma of 0.1 or
less; unhurried tweens). For websites: **fun** (orange #FF7A1A on a pale
sky 203 degrees away; a 1.333 scale; controls pressed to 90%, the most
of any design, on loose springs), **maximalist** (an ultraviolet accent
at a chroma of 0.28 on a rose-lilac neutral of 0.019; eight vivid
categories 45 degrees apart; a 1.5 scale whose display is over five
times its body; every spacing tier at least the default's; pill controls
on sharp cards, shapes that do not agree) and **niche** (chartreuse
#9ACD00 on mauve; danger, warning and success moved to 350, 55 and 185,
each 20 degrees or more from the resolver's and 40 from the accent; 14
on a 1.5 scale; square boxes beside round tags and pictures). For games:
**futuristic** (electric cyan #00A8E8 on a cold white of one cool family
in every scheme; continuous corners; no tween over 200 ms and stiffer
springs than the default's), **dystopian** (sulfur #A39A3B on concrete,
both of chroma 0.12 or less; monospace throughout; square or sharp
corners but the indicators'; every tween at least 1.5 times the
default's and eased in, every spring at most half as stiff) and
**alien** (acid green #7DDF3A on a violet neutral 171 degrees away;
danger, warning and success moved to 350, 45 and 190; continuous corners
soft or pill on every role; swaying tweens eased at both ends and a
pressed control that swells to 103%). The bundled faces serve them all:
no font is added, and `Face` and the tour's `fontsOfFace` are unchanged,
as dystopian is `monospace`. `design_checks.zig` gains `hueDistance`,
`tweensOf` and `springsOf`, which colourful's test and the new ones
share. The tour lists them by kind, the applications', then the
websites', then the games' (`designs.zig` is unchanged and its test
names them), and each passes the tour's every-screen audit and the
review's `glance` test. Nothing moves to
`11-polish:50-decorated-designs`: each of the nine is a look that
colors, type and corners carry as far as the owner's list needs, but
what only drawing can add stays that item's: a game's HUD glow, an
alien's ornament, a dystopian's grime. Measured: the themes' 76 tests
and the tour's 149 and the review's 13 pass in Debug, and
`--dump --every-screen` cuts no text short in any of the 19 designs.
