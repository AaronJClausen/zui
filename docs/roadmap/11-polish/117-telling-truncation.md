## 11-polish:117-telling-truncation — Cut text keeps what tells it from its neighbours

A text with no room is cut where the least is lost: in the middle, or in
more than one place, dropping what it shares with its neighbours and
keeping what sets it apart.

**How to take it.** Research first, then build, in one item. Slices 1
and 2 choose the rule and the algorithm by measuring; their findings are
written here before anything lands in `main`.

**Why.** The owner, on 2026-12-28, on seeing a table's cells end in an
ellipsis (`16-defects:119-table-columns-line-up`): the ellipsis should
be able to fall inside the text, and be smart about where. Of file names
that begin alike, the part in common is what to drop, not blindly the
end or the middle. More than one cut in a text may help. What it costs a
frame matters as much as the look, so the item finds the fastest way to
do it.

An example, in room for about 16 characters:

| Whole | Cut at the end | Cut in the middle | Cut where they are alike |
|---|---|---|---|
| `quarterly-report-2026-north-final.pdf` | `quarterly-repor…` | `quarterl…nal.pdf` | `…north-final.pdf` |
| `quarterly-report-2026-south-final.pdf` | `quarterly-repor…` | `quarterl…nal.pdf` | `…south-final.pdf` |
| `quarterly-report-2027-north-final.pdf` | `quarterly-repor…` | `quarterl…nal.pdf` | `…2027-north….pdf` |

The first two of the last column are cut once, and yet do not say 2026
where the third says 2027: a rule must look at every neighbour, not only
at the nearest.

**Grounding** (at `89ed983f`).

- `TextWrap.ellipsis` is the only cut, and always at the end.
  `cutWithEllipsis` (`core/src/text.zig:766`) searches by halves for the
  longest start that fits, copying and measuring each try.
- **The cut is not kept between frames.** `appendCutLine`
  (`core/src/layout.zig`) searches again in every frame; only the widths
  of the tries are cached. In a table where many cells are cut, this
  made a warm frame 11.4% more instructions, and with none cut 0.80%
  (`16-defects:119-table-columns-line-up`). The lines of a wrapped text
  are kept, with the width they were wrapped at (SPEC.md §9.3).
- The layout sees each text alone. Nothing tells it which texts are
  neighbours, and a list or a table declares only the rows in view.
- The cut's bytes are written after the frame's text, against
  `max_text_bytes`; a second ellipsis adds three bytes to a cut.
- Used by a dropdown's label and by a table's cells and titles.

**The questions.**

*What to keep*

1. What do file managers, editors' tabs, browsers and shells do, and
   what is known of how people tell cut names apart? From primary
   sources, each cited here.
2. Which score of a cut serves best: neighbours that stay different, as
   much kept as fits, whole words and digits kept, an extension kept?
   What breaks a tie, so that the same texts always give the same cut?
3. When are two or more cuts worth the room their ellipses take, and
   what is the least a piece between two may hold?
4. What when no cut tells two texts apart, or they are the same text?
5. What about text whose end says most (a path), its start (a sentence),
   or both; and numbers, which mislead when cut inside?

*Who the neighbours are*

6. How are they declared: a style that names a group, the rows a table
   or a list already knows, or an analysis the application makes once
   and hands over? What does each cost those who do not use it, which
   must be nothing?
7. A cut must not change as its neighbours scroll in and out of view. Is
   the group then every row, a million of them too, or a summary that is
   made once and kept, and what may change it: a row added, a sort, a
   filter, the column's width?
8. Is one cut place for a whole column, so that rows still compare by
   eye, better than the best cut for each row?

*How fast*

9. What finds the shared parts of many texts soonest: neighbours in
   sorted order compared, shared starts and ends alone, tokens hashed
   and counted, a suffix structure? Measured on 100, 10,000 and
   1,000,000 names, by vectors where they help, in time and in memory
   fixed at `init`.
10. How is a cut's width found with the fewest measures: running widths
    of each character summed once, where the font system allows it,
    against a search by halves? Kerning, ligatures and shaped runs
    (`12-font-system:04-shaping`) make a sum only an estimate, so what
    corrects it?
11. What does keeping the cut with the string's cached lines save, for
    today's cut at the end too?

*What must hold*

12. Cuts fall between whole characters as a reader sees them, not
    between a letter and its accent or inside an emoji; and in text read
    from right to left, in either direction.
13. An assistive technology, a copy and a search are given the whole
    text. Should a pointer resting on a cut text show it whole?

**Plan.**

1. **Research** questions 1 to 5 and 12, and gather sets of names to
   judge by: photos from a camera, versions of a report, paths of
   source, container and flight numbers, sentences, and names in other
   scripts. Draw each rule's cuts of each set side by side, in images.
2. **Prototype** the algorithms of questions 7, 9 and 10 outside `main`,
   and measure them against today's cut: a frame in which nothing
   changed, one that scrolls, one in which the column is dragged
   narrower, and the first. Write the numbers here, those that lost too.
3. **Keep the cut between frames,** for the cut at the end first, since
   it speeds up what ships already and the rest builds on it.
4. **Build the cut inside a text,** then the cut that knows its
   neighbours, with as many cuts as slice 1 found worth it. SPEC.md §9.2
   and §9.3 first. What needs only the public API goes in a module, not
   in the core.
5. **Use it** where it helps: a table's column, a list and a tab, by an
   option of each; what is the default is chosen from slice 1's images.
   The tour shows it on names that are alike.

**Done when.**

- [ ] the questions are answered here, with their sources and
  measurements
- [ ] a test finds, for every set of slice 1, that texts which can be
  told apart in the room they have are different once cut, and that the
  same texts give the same cuts
- [ ] a test scrolls a list and finds no row's cut changed
- [ ] `bench-compare` and `counts` say what it costs: nothing for a text
  that fits, within 2% for the scenes that use none of it, and a warm
  table of cut cells no more than `89ed983f`'s
- [ ] a new scene of `core/bench/scenes.zig` declares a table of cut
  cells, which no scene does today
- [ ] nothing is allocated after `init`
- [ ] the owner's look at the names in the tour

**Waits for** nothing. It meets `12-font-system:03-runs-and-atlas` and
`12-font-system:04-shaping`, whose shaped runs answer question 10
better; whichever comes second fits itself to the first.

**Spec.** §9.2, §9.3, §19.2.1, §20.1.

**Status.** Not started. Next, slice 1, the research.
