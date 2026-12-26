## 11-polish:114-contrast-balance — Contrast that serves the user and frees the designer

zui's defaults are readable, a developer is free to make something of
their own, and a user who needs more than the developer gave can always
take it.

**How to take it.** This item settles open decision 18 in
`docs/roadmap/decisions.md` with the owner, then files the work that was
chosen. Its slices 1 to 3 need no decision: they research, prototype and
write the options into this file. Then stop and put them to the owner.
Nothing in zui's rules changes before the choice.

**Why.** The owner, on 2026-12-26, while settling an application's brand
(open decision 10): zui set out to be readable for every user, but
enforcing contrast as it does is somewhat harmful to what an
application's developers can make. Three duties are weighed together,
and none is given up for another:

1. **The best defaults, and a higher floor.** An application whose
   developer never thinks of contrast is comfortable for most people.
2. **High creative freedom.** A developer can choose a look zui would
   not have, without arguing with the build.
3. **The user has the last word.** Whatever a developer thinks is
   pretty, a user can override it for their own need.

**Grounding** (at `20465e5c`): what is enforced today, and by what.

| Where | What happens | Serves |
|---|---|---|
| a design resolved at comptime | a pair of roles short of its target is a compile error with the lightness that passes (`failOnRepairsTheDesignNeeds`, `core/zui_design/zui_design.zig`) | 1, at 2's cost |
| any resolve | the solver moves a color until it passes; an accent at the capability test's lightness was darkened at each of 720 hues tried (`11-polish:100-brand-over-design`) | 1, at 2's cost |
| a component's or a design's `.unchecked` color | drawn as given, with its reason, at high contrast too (SPEC.md §18.4) | 2, at 3's cost |
| a color written in an element | drawn as given; only the audit sees it | 2, at 3's cost |
| the audit, in an application's own tests and the review | text short of its target is a finding, and the template's tests fail on it | 1, at 2's cost |
| the user's contrast dial | from the normal targets up to the high ones, over the design's roles alone; no value asks for less than normal (SPEC.md §18.4) | 3, in part |

- **The targets** are one table for every application
  (`core/zui_design/contrast.zig:60`): body text at APCA's Lc 75 and
  WCAG 2's 4.5:1, or Lc 90 and 7:1 at high contrast; large text and
  icons less. A pair must meet both measures.
- **What it cost once.** The sign-in page of the capability test, its
  colors approved by its designer, had 228 `text_contrast` findings in
  ten views and no others. Its muted text is 6.6:1 or better, past WCAG
  2 AA, and fails at Lc 50; its placeholders are 4:1 and fail both.
- **So the third duty is the weakest today:** a user who asks for high
  contrast does not get it on the colors a developer marked or wrote by
  hand, which are those most likely to need it.

**The questions.** Each is answered from primary sources, cited here, or
by measuring, and what could not be found is said to be so.

*People*

1. What contrast do people choose and read best at, by size and weight
   of text, by age, on a light and on a dark page, in a bright room and
   a dark one? Where does more contrast stop helping, and for whom does
   it hurt (glare, astigmatism, light sensitivity, migraine, dyslexia)?
2. What range covers most people without a setting, and what does each
   step below it cost, in people and in reading speed?
3. How many people with low vision turn on a system's high contrast, and
   how many do not know of it? The default must carry those who do not,
   so this bounds how much can be left to that mode.
4. What do people with low vision change, when they can: contrast, size,
   weight, colors of their own, or the whole palette?

*Standards and the law*

5. What do WCAG 2 AA and AAA, WCAG 3's draft and APCA ask, on what
   evidence, how settled is each, and where do they disagree? Whether
   both measures should be required at once, as today.
6. What do the rules that bind an application's maker ask of native and
   web software in the markets zui's users sell to? What can zui give a
   maker who must show it, and what must it not claim?

*Practice*

7. What do the systems do: Windows' contrast themes, macOS's and iOS's
   increased contrast, GNOME, Android, a browser's forced colors? Which
   override an application's own colors, and how do people take it?
8. What contrast do well-liked applications ship, for body, secondary,
   placeholder and disabled text and for the main button? Measured from
   their screens, with zui's targets beside them.
9. What do other toolkits and design systems do about it: refuse, warn,
   lint, solve or nothing? What do their developers say, and what do
   they switch off?

*Developers and agents*

10. What should each strength of enforcement be for: a compile error, a
    failing test, a warning, a report, a repair made silently, nothing?
    Which faults, if any, are never a choice, such as text on its own
    color?
11. How do agents answer each? An error is always obeyed, perhaps by
    dulling a design it should not have touched; a warning may never be
    read.
12. What is asked of whom: an application's text, its logo, art,
    disabled text, a placeholder, a chart, a game?

*The user's last word*

13. Can zui promise a floor the user chooses over everything it draws,
    raw and `.unchecked` colors among them? The core knows each text's
    color and what is beneath it as the audit does, so a color could be
    moved as it is drawn. What does that cost a frame, on and off?
14. What about what zui cannot see into: images, materials, streams, a
    translucent window? A plate behind the text, an outline, or nothing?
15. Which settings, in what words, and where: the dial, a palette of the
    user's own, more weight as well as more contrast, one application or
    all of them? May a user ask for less than the default?
16. How does this meet the color adjustments
    (`11-polish:110-adjust-every-color`, open decision 15) and the
    filter over all pixels (`17-draw:09-color-filter`)?

**A lead to test, not a choice.** Three levels that each serve one duty:
zui's own designs held to a standard at comptime; an application's
colors kept as given, and measured and reported rather than refused; and
the user's setting kept by zui at run time over every color, whoever
chose it. The more surely the last holds, the less the second needs
forbidding. It fails if too few of the people who need the setting find
it (question 3), which is the first thing to try to prove.

**Plan.**

1. **Research** questions 1 to 9, and measure 8. Write the findings
   here, each with its source and how sure it is.
2. **Prototype** 13 and 14 outside `main`: a floor held over a frame's
   text, its cost by `bench-compare`, and what it does to the tour, the
   themes and the capability test's sign-in, in images.
3. **The options,** at least three that differ in kind, today's rules
   among them, each judged by the three duties: what a developer sees at
   each fault, in code and messages; the defaults in numbers; what a
   user can set and what it then promises; what it costs a frame and a
   build; what it changes in SPEC.md, the audit, the solver,
   `.unchecked` and the guides. The same three designs, a plain one, a
   branded one and a deliberately low one, drawn under each at the
   default and with the user's setting on.
4. **The owner chooses** from those images and a recommendation, and the
   work is filed.

**Done when.**

- [ ] every question above has an answer with its source, or says that
  none was found
- [ ] the options are written here with their costs, and the owner has
  compared them in images
- [ ] open decision 18 is settled by the owner and recorded under *Made*
- [ ] SPEC.md says what was chosen, its §22 entry is gone, and the items
  that build it are filed and named here

**Waits for** nothing. `16-defects:114-unchecked-in-audit` makes today's
rule true meanwhile, and what is chosen here may replace it.

**Spec.** §18.2 to §18.4, §18.8, §18.11, §22.

**Status.** Not started. Next, slice 1, the research.
