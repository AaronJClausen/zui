## 11-polish:90-motion-feel — An application's motion has a feel and a pace the user chooses

How animations feel is a choice across the whole application: a style
(none, smooth, bouncy, and others), and a target duration the user sets,
from which each animation's time follows by a label saying how long it
is relative to the target. Reduced motion becomes a choice of degree.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14; its lines confirmed at `16632ede`).

- Each kind of change has its own `SpringOptions` or tween in
  `Tokens.motion` (`core/src/design.zig:650-677`), set by the design.
- Reduced motion is a bool, `Environment.reduced_motion`
  (`core/src/input.zig:1014`), under which tweens and springs land at
  once (`core/src/motion.zig:62`, `:109`) and exits are dropped
  (`core/src/emission.zig:158`, `:213`).

**Plan.**

- **In the spec first** (§7.2, §18.3, §18.10, §19.9), since the
  environment changes:
  - a **motion style**, a factor: `none`, `smooth`, `bouncy` and others
    the review finds, each a family of curves and springs;
  - a **duration target**, a factor the user sets, which bounds every
    animation's time between a floor and a ceiling derived from it;
  - each kind of motion in `Tokens.motion` names a **pace**, such as
    `instant`, `quick`, `standard` or `slow`, relative to the target,
    rather than a time;
  - **reduced motion** becomes `system` (on or off as the system says),
    or the user's `none` (off), `some`, `most` or `all` (on), each a
    larger set of motions dropped, the paces naming which go first.
- **Build** it in `zui_design.resolve`, the core's motion and
  `zui_motion`, and describe the settings in `zui_design.settings` so
  `zui_appearance` draws them and the tour offers them.

**Done when.**

- [x] SPEC.md says it, with `11-polish`'s design-system decisions
  updated, and the second breaking change's list of the environment's
  fields where it changes
- [x] a test resolves each style and target and finds every motion's
  time between its floor and ceiling, and each reduced-motion degree
  dropping its set
- [x] the tour's Settings offers the style, the target and the degree,
  and the owner accepts each style in the review

**Waits for** nothing; the environment's change joins
`20-input:04-hosts-adopt`'s hosts where they report reduced motion.

**Spec.** §7.2, §18.3, §18.10, §19.9.

**Status.** Done; the owner accepted each style, pace and degree of
reduced motion in the tour on 2026-12-18, reviewed in Settings,
Appearance, set *Motion* to None, Smooth and Bouncy and *Motion pace*
from Fastest to Slowest, and watch a switch, a checkbox, a dropdown's
popover, a dialog, a toast and a disclosure; in Accessibility, set
*Reduce motion* to None, Some, Most and All. SPEC.md §7.2, §7.6, §18.1,
§18.3, §18.10, §19.9 and §19.17 say it, and `decisions.md` records the
choices. Built: `zui.motion.Pace` on every `TweenOptions`,
`SpringOptions` and `Exit`; springs below critical damping and
`Easing.overshoot`; `Factors.motion_style` and `motion_target`, from
which `zui_design.resolve` (`motionOf`) writes every motion's time and
curve; `zui.ReducedMotion` and `Environment.reduced_motion_choice`, read
through `dropsMotion(pace)` by the core's motion, the exits and the
widgets' loops, the hosts' `reduced_motion` unchanged as the system's;
the settings described in `zui_design.settings`, drawn by
`zui_appearance` and offered in the tour; the shipped designs' motion as
presets of target and style. Tests: every motion's time lies between the
target's floor and ceiling at each style and target, each degree drops
its set of paces, tweens and ghosts land by degree, an underdamped
spring settles, and the tour passes the user's degree on through the
system's changes. The tour's test "every preference the system reports
offers the system's first", which failed at `16632ede` before this item,
passes at `215257f7`.
