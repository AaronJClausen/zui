## 33-adaptive:08-adaptive-components — Components that adapt

The components fit the idiom and their room by themselves.

**Grounding** (at `cd746798`).

- Dialogs become sheets, breadcrumbs fold and a toolbar's items
  overflow; nothing else changes its form.
- `Preferences.pointer = .coarse` raises targets to 44 units (SPEC.md
  §18.5).

**Plan.** A table in SPEC.md §19.2 says what each component does, by
what changes it:

- **The idiom:** menus, dropdowns and dialogs are sheets in a small
  `touch` window, and stay at their control or centred on `desktop` at
  any width; actions shown on hover are always shown, or reached by a
  long press.
- **The room:** a table's columns leave by priority until it is a list;
  a toolbar overflows; a form takes one column or two.
- **The input of the moment:** only what is not yet on screen, such as
  roomier rows in a menu a finger opened, and hints, hover and the focus
  ring.

Each can be fixed per call, or left out at comptime.

**Done when.**

- [ ] every component passes the device lab in every `desktop` and
  `touch` profile
- [ ] one tap on a touch laptop moves nothing already on screen
- [ ] a component fixed to one form generates no code for the others

**Waits for** `33-adaptive:07-quality-bar`,
`16-defects:42-dialog-sheet-by-width`.

**Spec.** §18.5, §19.2.

**Status.** Not started.
