## 33-adaptive:01-adaptive-in-spec — Adaptive applications, in the spec

SPEC.md states how an application adapts, and everything the frame
record needs for it, while the second breaking change is still open.

**Grounding** (at `cd746798`).

- `Environment` in SPEC.md §7.2 has the safe area, the on-screen
  keyboard's area, pointing and the window's state, but no posture,
  fold, viewing distance, device or idiom.
- The record changes only in stage 20, and
  `20-input:02-core-modules-adopt` has two slices left, the wire and the
  environment. What this stage adds to the record goes in with them, so
  this item comes first.
- `WindowOperation` enters and leaves fullscreen (SPEC.md §7.3), but
  names no monitor and no way to open a window in fullscreen.
- `ui.rectOf` answers for the previous frame (SPEC.md §6.7), so a
  container that adapts by it is wrong for its first frame. State not
  touched for `state_frames_until_eviction` frames, 2 by default, is
  freed (`core/src/context.zig:117`), so a pane that is hidden loses its
  scroll offset.
- Tab moves in declaration order (SPEC.md §11.2); no focus moves by
  direction between widgets.

**Plan.** Write a section of §19 on `zui_adaptive`, and change §7.2,
§7.3, §8.3, §11.2, §12, §16.3, §18 and §19.2 to follow it. It states the
group's rules (`README.md`) as the contract, and:

- **The facts in the record:** each with its source on every platform,
  as §7.2's table has them: the hinge or fold and its posture, the
  viewing distance, a guess at the device that may be `unknown`, and the
  deliberate changes of mode (a keyboard detached, a dock, a console's
  mode). For fullscreen, the monitor and a window opened in it.
- **The idiom:** how it is resolved from the facts, the idioms the build
  includes and the user's override; which module holds it, so that
  `zui_widgets` reads it without importing `zui_adaptive`.
- **The shell:** destinations, panes with a least and an ideal width, a
  role and a priority, strategies, and the arrangements each strategy
  has in each idiom; the choice as a pure function of declared data and
  kept state, with the margin that stops it switching back and forth at
  a boundary, and the reason it reports.
- **The steady place:** what a change's cause is, which group is
  protected, how long it is held, and what is exempt.
- **The steady route:** the same for focus moved by direction.
- **Comptime:** what each idiom, distance and strategy left out removes,
  and an exhaustive `switch` over those left in; each mistake's compile
  error.
- **Budgets:** the shell's cost per frame, and none for an application
  that does not use it.

**To settle,** each taken on its default unless the owner chooses
otherwise:

| Question | Default |
|---|---|
| A tapped map pin that a phone's sheet would cover | the map stays; the sheet opens short, and a swipe on it moves between pins |
| An iPad with a trackpad | `touch`, with hover where the pointer has it |
| A web page whose device cannot be told | by the primary pointer: `touch` where it is coarse and cannot hover, otherwise `desktop` |
| Room for panes passed down the tree | handed to each pane's code as a value, never inherited, since zui has no cascade |

**Done when.**

- [x] SPEC.md states each of the above, with each compile-error message
- [x] the record's additions are in §7.2 and §7.3 before slices 6 and 7
  of `20-input:02-core-modules-adopt` are built
- [x] ARCHITECTURE.md §7 lists what the code does not yet do

**Waits for** nothing.

**Spec.** §7.2, §7.3, §8.3, §11.2, §12, §16.3, §18, §19.2; the section
on `zui_adaptive`, written by this item.

**Status.** Done. SPEC.md §19.19 is the contract of `zui_adaptive`. The
record gains six fields of `Environment` (`device`, `device_mode`,
`idiom_choice`, `viewing_distance`, `fold`, `monitors`) in §7.2 and
`FullscreenOn` in §7.3, with no new event. The core holds the idiom
(`ui.idiom()`), the steady place is in §8.3, the steady route in §11.2
and kept state in §12. Each question under *To settle* took its default.
The shell's budgets are provisional until `33-adaptive:05-shell`
measures them. Neither Valve nor Windows documents a signal for a
handheld or its console mode that a host can read without an SDK, so
`33-adaptive:02-device-facts` has an application report it or finds one
on a device.
