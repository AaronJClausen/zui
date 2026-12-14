## 11-polish:90-motion-feel — An application's motion has a feel and a pace the user chooses

How animations feel is a choice across the whole application: a style
(none, smooth, bouncy, and others), and a target duration the user sets,
from which each animation's time follows by a label saying how long it
is relative to the target. Reduced motion becomes a choice of degree.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- Each kind of change has its own `SpringOptions` or tween in
  `Tokens.motion` (`core/src/design.zig:624-649`), set by the design.
- Reduced motion is a bool, `Environment.reduced_motion`
  (`core/src/input.zig:1014`), under which tweens and springs land at
  once (`core/src/motion.zig:62`, `:109`) and exits are dropped
  (`core/src/emission.zig:157`, `:212`).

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

- [ ] SPEC.md says it, with `11-polish`'s design-system decisions
  updated, and the second breaking change's list of the environment's
  fields where it changes
- [ ] a test resolves each style and target and finds every motion's
  time between its floor and ceiling, and each reduced-motion degree
  dropping its set
- [ ] the tour's Settings offers the style, the target and the degree,
  and the owner accepts each style in the review

**Waits for** nothing; the environment's change joins
`20-input:04-hosts-adopt`'s hosts where they report reduced motion.

**Spec.** §7.2, §18.3, §18.10, §19.9.

**Status.** Not started.
