## 11-polish:108-reduced-motion-words — A motion setting that says what it does

"Reduce motion: None" means full motion, and beside it "Motion: None"
means no motion at all. Each option names what the user will see.

**Where it is wrong.** At the source: `zui_appearance`'s words and the
tour's catalog. The setting itself is right.

**Grounding** (at `7e2ffc83`, from the owner's review of the tour on
2026-12-23).

- "Reduce motion" offers System, None, Some, Most and All
  (`apps/tour/src/locales/en.zon:584`, in the order of
  `core/src/input.zig:1015`), and "Motion", on another page, offers
  None, Smooth and Bouncy (`apps/tour/src/locales/en.zon:590`). One word
  has opposite meanings.
- The degrees are the owner's choice of 2026-12-18
  (`11-polish:90-motion-feel`) and stay: `some` ends slow motion at
  once, `most` the standard too, `all` everything.

**Plan.**

- The setting is named for what remains and its options run from most to
  least: "Animations": "All", "No slow ones", "Quick ones only", "Off".
  Following the system reads in the same words, "System (All)".
- The motion style's "None" becomes "Instant", and is disabled with its
  reason while animations are off.
- A short sample beside the two settings moves as the choice says.
- The names in the code, and in what an application has saved, do not
  change.

**To settle.** The words. Planned, those above; the others are "Reduce
motion" with "Off, Slow ones, Most, All", or one setting that merges the
style and the degree.

**Done when.**

- [ ] no option of a motion setting reads "None", and a test pins each
  label to its value
- [ ] the owner can say what each option does without reading its
  description

**Waits for** `11-polish:107-settings-groups`, which puts the two side
by side.

**Spec.** §18.10, §19.17.

**Status.** Not started.
