## 16-defects:111-system-over-slider — System overrides a slider without moving it

Ticking System beside a slider moves the slider and throws away the
value the user had set. It overrides what the setting reports, and
nothing else: the slider keeps its place, disabled, and gives its value
back when System is unticked.

**Where it is wrong.** At the source, `zui_appearance`, and in SPEC.md
§19.17, which asks for what it does.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- Contrast, transparency and text scale have the checkbox
  (`core/zui_design/settings.zig:97`).
- Ticking it writes `null` over the user's value; the slider then shows
  the system's (`core/zui_appearance/zui_appearance.zig:571`), and
  unticking writes the system's value as the user's (`:680`). `Choices`
  has one optional for both "follow" and the value
  (`core/zui_design/zui_design.zig:79`), so the value has nowhere to
  stay.
- The slider is never disabled (`zui_appearance.zig:572`), and moving it
  unticks System. `SliderOptions.disabled` exists.
- `core/zui_appearance/tests.zig:261` and `:279` pin today's behavior.

**Plan.**

- The value the user set is kept beside "follow", and only "follow"
  changes with the checkbox.
- While following, the slider is disabled at the user's value and the
  text beside it says the system's; an assistive technology hears the
  system's too.
- Unticking gives the user's value back.
- An on-off or a choice that follows the system behaves alike.
- SPEC.md §18.3, §18.10 and §19.17 change first.

**To settle.** Where the kept value lives: planned, in `Choices`, which
applications save, so that it survives a restart. Where the slider rests
if the user never set one: planned, the system's value.

**Done when.**

- [x] a test sets 130%, ticks System at 100%, finds the thumb unmoved,
  disabled, and 100% reported, then unticks and finds 130%
- [x] keys and drags on the disabled slider change nothing
- [x] a value kept while following survives a saved round trip
- [x] the owner's look at the tour's Settings

**Waits for** nothing.

**Spec.** §18.3, §18.10, §19.17.

**Status.** Done: built, and accepted by the owner on 2026-12-28.

- **Where the kept value lives:** `Choices.kept`, a
  `zui_design.KeptValues` with an optional for `contrast`,
  `transparency` and `text_scale`, the needs drawn with a "System"
  checkbox. Null in the need's own field still means "follow", so
  `Preferences.from` and every reader of `Choices` are as they were, and
  a file saved before the field existed still reads.
- **`choose` keeps it,** rather than the panel: null moves the value the
  user had set into `kept`, and a value empties it. So a control an
  application draws itself keeps the value too, and `kept` is never
  filled beside a fixed value. `State.reset` empties both.
- **What the slider says.** It is disabled at the kept value, or at the
  system's if the user never set one, and the text beside it says the
  system's. An assistive technology hears the system's in the slider's
  label, "Text scale, System (100%)"; its range value stays the thumb's,
  since `SliderOptions` has no other.
- **Steps and switches** take the same path (`overridableOf`), though no
  setting of theirs follows the system. No test covers them: they were
  driven once with two settings made up for it, not kept.
- **Tests** cover the three boxes above, a user who never set a value, a
  panel's reset leaving `Choices{}`, `choose` for each kept need, and
  the slider, thumb and row unmoved by ticking at scales 1, 1.25, 1.5
  and 2, mirrored, at text scales 1 and 2, narrow and wide.
- **Measured:** nothing; no budget is touched.
