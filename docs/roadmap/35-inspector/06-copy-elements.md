## 35-inspector:06-copy-elements — Elements copied for a person or an agent

The user picks the elements that look wrong and copies what someone else
needs to find them in the code and understand them.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- An element's id is its best tie to the code: with names on, `#save` is
  found by searching for `"save"`. One without an id has only its path.
- SPEC.md §19.14.3 gives the text of an agent's `layout` view and
  §19.14.4 its selectors, for `29-agents:02-attach-and-outline`, not yet
  built.
- A widget can write the clipboard through `ui.call`
  (`core/src/context.zig:1672`).

**Plan.**

- **Choosing several:** while picking, a click chooses, Shift+click adds
  or takes away, and a drag chooses what it encloses, by
  `36-selection:02-marquee`'s recognizer if it is there. The tree
  chooses several in the same way.
- **The copied text,** plain and short: the application, its build and
  commit, the window's size, scale and theme; then for each element its
  selector, its path of named ancestors, its rectangle, its layout and
  styling where they are not the defaults, its text, and any diagnostic
  that names it; and what the elements have in common. The user's note,
  if they typed one, comes first.
- **Three forms:** for an agent, as above; the selector alone; and the
  whole as JSON.
- Text typed into a field is left out unless the user asks, and a
  password's always.
- If `29-agents:02-attach-and-outline` has landed, its formatter is
  used; if not, this item writes it in `zui_testing`, beside `Selector`,
  where that one will take it.

**Done when.**

- [ ] a test copies two elements and finds each selector resolving to
  the element it came from
- [ ] a copied field says nothing of what was typed in it
- [ ] an agent given only the copied text, a note and the repository
  finds the code that declares three elements of the tour, one of them
  without an id
- [ ] the owner uses it on something that is wrong in the tour

**Waits for** `35-inspector:05-marks-on-the-page`.

**Spec.** §19.7.8, and choosing several in §19.7.7; §19.14.3 and
§19.14.4, whose grammar it writes.

**Status.** Not started.
