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

- [ ] a test sets 130%, ticks System at 100%, finds the thumb unmoved,
  disabled, and 100% reported, then unticks and finds 130%
- [ ] keys and drags on the disabled slider change nothing
- [ ] a value kept while following survives a saved round trip
- [ ] the owner's look at the tour's Settings

**Waits for** nothing.

**Spec.** §18.3, §18.10, §19.17.

**Status.** Not started.
