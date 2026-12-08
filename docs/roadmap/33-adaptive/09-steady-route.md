## 33-adaptive:09-steady-route — Focus by direction, and the controller idiom

A D-pad, a remote or the arrow keys reach everything, and the opposite
direction always goes back.

**Grounding** (at `cd746798`).

- Focus moves by Tab in declaration order; `navigated` gives a widget
  the arrows only while it is focused (SPEC.md §11.2, §11.3).

**Plan.**

- **The route.** A direction moves focus to the next element that way,
  and its opposite returns along the remembered route, even where the
  nearest element would be another. A group entered again resumes where
  it was left.
- **The ring or the content.** The ring moves where a group fits; in a
  longer one the content moves beneath a still ring until an end. Which
  of the two a group does never changes while focus is in it.
- **What changes around it.** Focus follows the item, not its position;
  an item removed passes focus on in the direction of travel; a new pane
  never takes focus, and is reached in the direction it appeared. Quick
  presses go by the settled layout, not by an animation's.
- **The `controller` idiom,** at `hand` for a handheld and at `room` for
  a TV: type, spacing and focus at that distance, margins for overscan,
  and hints of what each button does.
- The rules follow the input that made the change, so a handheld's touch
  keeps the steady place and its D-pad the steady route. Content moved
  by keys beneath a resting mouse does not take the selection.

**Done when.**

- [ ] from every item of the tour, each direction and then its opposite
  returns to it, but at an edge, where focus stays
- [ ] every control of the tour is reached and used with a D-pad and two
  buttons
- [ ] items loaded, inserted and removed around the focus leave its
  route as specified
- [ ] the owner uses the tour on a Steam Deck-style handheld with its
  controls, where one is at hand; otherwise the item says it was not
  tried

**Waits for** `33-adaptive:07-quality-bar`,
`21-windowing:09-games-input`.

**Spec.** §11.2, §11.3, §18.5; the section on `zui_adaptive`.

**Status.** Not started.
