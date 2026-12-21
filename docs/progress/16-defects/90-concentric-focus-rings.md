## 16-defects:90-concentric-focus-rings — A focus ring near its container's corner follows that corner

A focused field close to the corner of the container it sits in draws
its focus ring with the field's own small radius, so the ring and the
container's corner do not run alongside each other.

**Grounding** (at `bab7cc9b`, from the owner's review of
`zui_widgets_data.previews.CommandPalette` under `zui_themes.fluent` on
2026-12-18, at `spacing=compact, text_scale=200%` and the permutations
beside it).

- The palette's query field takes focus when it opens
  (`core/zui_widgets_data/zui_widgets_data.zig:956`) and draws its focus
  ring at its own corner radius, inside the palette, whose decoration
  has the overlay's larger radius (`:1000`).
- `16-defects:82-dropdown-item-corners` gives a list's highlighted items
  the list's radius less its padding; nothing does the same for a
  control's focus ring inside a container.

**Plan.**

- Where a control sits within its container's padding of a corner, give
  its focus ring the container's radius less the gap between them, held
  at no less than the control's own, as the highlighted items of
  `16-defects:82-dropdown-item-corners` are.
- Start with the command palette's query field, then find the other
  controls placed flush in a padded container: a dialog's field, a
  popover's first control, the search field of a toolbar.
- A text field draws its part's `shadow`, focused and not, as `card`
  does, so a focus ring with a spread (a 3-unit halo outside a 1-unit
  border) is the skin's, not an element the application wraps around the
  field, as the capability test of 2026-12-16
  (`zui-effect-capability-test`, `notes/zui-friction.md`) had to.

**Done when.**

- [ ] the palette's focused query field draws its ring concentric with
  the palette's corner at every spacing and text scale, pinned by a test
- [ ] `CommandPalette`'s permutations approved by the owner in the
  review
- [ ] a skin's focused text-field shadow with a spread is drawn around
  the field, concentric with it, in a test

**Waits for** `16-defects:92-concentric-corners`, which makes this a
case of one rule for every nested corner.

**Spec.** §18.2, §19.2.

**Status.** Retired on 2026-12-19 into
`16-defects:92-concentric-corners`, at the owner's choice: a focus ring
and its container are nested corners, which 92 makes concentric and
tests at every corner size and shape, spacing and text size, and the
command palette's panel encloses its field; the owner's look at the
command palette is 92's.

On 2026-12-21 `16-defects:92-concentric-corners` was itself retired into
`11-polish:101-corner-system`.
