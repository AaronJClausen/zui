## 06-text-and-layout:16-one-hit-test-per-press — One hit test per press

**Grounding.** A primary `pointer_down` ran `Results.topmostAt` in
`refreshHover`, `longPressOwner` and `recognizerAt`, and `startZoom` a
fourth time when another contact was down, each at the same point over
the same results.

**Plan.** Hit-test once per press. **Done when:**
`4096 interactive, pressed` runs fewer instructions in its declaration
by `counts`, and no scenario is slower.

The press hit-tests once and hands the region to the four; a move, a
release and the wheel still hit-test for themselves. `zig build counts`
against `b0106bd`: `4096 interactive, pressed` declares in 2.6% fewer
instructions (1,303,365 to 1,269,280, `beginFrame`'s events included),
with 10.3% fewer simulated D1 misses; nothing else changed.
`zig build bench-compare -- b0106bd` calls nothing faster or slower: the
scene presses on every other frame, and `bench` keeps each scene's
fastest frame, which is always a release, so the clock cannot see a
press. `4096 interactive, clicked every frame` was added after it to
time one: with that scene on both, `bench-compare` (100 rounds over 3
layouts, turbo off) times its declaration 3.9% faster (137.3 µs to 131.9
µs, 95% interval −4.5% to −3.1%) and calls nothing slower.

**Spec.** §11.
