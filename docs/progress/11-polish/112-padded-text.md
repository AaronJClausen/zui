## 11-polish:112-padded-text — A label centered by its ink costs no element of its own

`zui_widgets.centeredText` and `textOnBaseline` pad a text by a few
pixels, and each wraps it in an element to do so. A text that carries
its own padding would need none.

**Grounding** (at `837688b9`, from `11-polish:77-alignment-pass`,
measured on 2026-12-23).

- `padded` (`core/zui_widgets/ink.zig`) opens an element with the
  padding, declares the text and closes it. `ui.text` takes a style and
  no layout, so there was no other way.
- A settled frame of the tour's screens holds 81 to 203 more elements
  for it, and takes 8% to 33% more instructions than before the pass
  (`11-polish:77-alignment-pass`, *What it costs*). In a profile of all
  the screens, the helper's own functions are a few percent.
- The elements also count against an application's `max_elements`.

**Plan.** Weigh, by `counts`, a text record that holds an inset above
and below its lines and before and after them, against a padding in the
layout the text's element already has; either way a text declared
without one must cost what it does today. Then `centeredText` and
`textOnBaseline` declare one element, and `findMisplacements` reads the
inset where it now looks for the wrapping element.

**Done when.**

- [x] a centered label is one element
- [x] the review's images are what they were
- [x] `counts` within 2% for the texts that declare no inset, and the
  tour's frames measured again beside the table of
  `11-polish:77-alignment-pass`

**Waits for** nothing.

**Spec.** §8.1, §9.1.

**What was weighed.** `counts` on 2026-12-27, instructions of `endFrame`
for texts that declare no padding, at `03e8907d` and with each way of
holding one:

| Scenario | Before | In the element's layout | In the text's record |
|---|---|---|---|
| 1000 texts, warm cache | 666,627 | 668,326, +0.25% | 706,556, +5.99% |
| 1000 single-line texts, warm | 529,041 | 530,968, +0.36% | 589,202, +11.37% |
| 1000 texts, cold cache | 2,345,610 | 2,365,812, +0.86% | 2,403,046, +2.45% |
| 1000 new strings, warm words | 2,525,893 | 2,544,921, +0.75% | 2,582,155, +2.23% |
| 1000 labels, rendered | 550,282 | 551,282, +0.18% | 609,332, +10.73% |
| documents view | 56,903 | 57,033, +0.23% | 59,871, +5.22% |

Declaring those texts costs one instruction a frame more in the first
way, and 0.4% to 2.1% more in the second, whose record is 76 bytes
rather than 60. With padding declared, the tour's frames were within
0.7% of each other either way, so the padding is in the layout. A first
version of it tested each text's flag as it wrapped the lines, which
cost single-line texts 1.88%; the pass is now compiled once for frames
with a padded text and once for those without.

**What it costs.** Instructions of a whole settled frame of the tour,
declared, laid out and emitted in ReleaseFast for `x86_64_v3` with the
bundled font, under Callgrind. The first two columns are the table of
`11-polish:77-alignment-pass`, before the pass and as it left them:

| Screen | Before the pass | After it | At `03e8907d` | Now | Now, against before the pass | Elements |
|---|---|---|---|---|---|---|
| dashboard | 981,528 | 1,072,235 | 1,075,713 | 1,032,572 | +5% | 1,262 to 1,161 |
| cargo flow | 1,602,905 | 1,737,032 | 1,733,739 | 1,679,233 | +5% | 1,498 to 1,364 |
| berth request | 855,814 | 962,943 | 957,447 | 911,601 | +7% | 1,066 to 963 |
| vessels | 534,337 | 702,356 | 698,388 | 607,472 | +14% | 663 to 460 |
| handbook | 274,984 | 365,441 | 362,226 | 325,897 | +19% | 281 to 200 |

Each screen has as many elements as before the pass, and takes 3% to 13%
fewer instructions than at `03e8907d`. What is left of the pass's cost
is finding where the ink is, and the padding itself.

**Status.** Done: built, and accepted by the owner on 2026-12-27.
`ui.paddedText` declares a text with its own padding, `centeredText` and
`textOnBaseline` use it, and `findMisplacements` reads it. Tests compare
its lines with those of a text in a padded element at scales 1, 1.25,
1.5 and 2, among cells, mirrored, wrapped and cut. Every command of the
tour's 14 screens at those four scales, in both directions, has the same
bounds, to the bit, as at `03e8907d`, and `findMisplacements` finds
nothing in any of them before or after. Of the review's 559 images, no
button, chip or divider changed; the 49 that did show the new scrollbar,
the checkbox's check and today's number, which other items changed.
