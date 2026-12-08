## 33-adaptive:03-steady-place — The place of interaction holds still

What the user pressed, and what they will press next, stays where it is
when content changes around it.

**Grounding** (at `cd746798`).

- Layout clamps a scroll offset and writes it back in the pass that
  places the children (SPEC.md §8.3; `scrollOffset`,
  `core/src/layout.zig:947`), so a correction made there shows in the
  same frame.
- Nothing holds an element in place: a row that expands or loads above
  the pointer moves every row below it.

**Plan.**

- **Groups.** Lists, tables, trees, tabs, navigation, segmented controls
  and accordions declare their own; an application declares one for its
  own controls, such as next and previous.
- **Correct.** After an interaction, or when content arrives by itself,
  the scroll offset absorbs what changed before the group, in the same
  layout pass.
- **Hold.** Where the content is now too short for that, blank space is
  kept until the user scrolls, the pointer leaves the group, or the page
  changes.
- **Hand over.** When an item is removed, the next one takes its place
  under the pointer.
- **Within a control.** A label that changes, a count that gains a digit
  and a button that shows progress keep their siblings where they were.
- **Detect.** `zui_testing` presses a control, lets the frame settle and
  compares its group's rectangles: "opening `row 12` moved `row 13` by
  84 units". A debug build reports the same in `Diagnostics`.

**Done when.**

- [ ] collapsing, expanding, loading and inserting above a pressed row
  moves it by 0 units in every frame, the first included, at the middle
  and at both ends of a list
- [ ] ten presses in one place close ten items
- [ ] content that arrives 300 ms after the press moves nothing in the
  group
- [ ] a window's resize is not held back
- [ ] a frame that declares no group runs no more instructions than
  before

**Waits for** `33-adaptive:01-adaptive-in-spec`,
`20-input:02-core-modules-adopt`.

**Spec.** §8.3, §11; the section on `zui_adaptive`.

**Status.** Not started.
