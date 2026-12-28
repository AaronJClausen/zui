## 35-inspector:07-source-locations — Research: the line of code that declared an element

Whether the inspector can say which line declared an element, and at
what cost. Research, and a recommendation; nothing is built before the
owner has read it (open decision 13).

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- No element knows its source. Three ways:
  - **Names and paths,** which cost nothing and are found by searching
    (`35-inspector:06-copy-elements`).
  - **`@src()`** passed at each call. Zig has no default argument that
    takes the caller's place, so every call, and every widget on the
    way, would pass it.
  - **The return address,** resolved through the build's debug
    information. A lone address inside a widget names zui's own file, so
    a short stack is needed.
- `open` and `box` are inline, and out of line cost about 35% of
  declaration (`core/src/context.zig:2197`), so nothing may be there in
  a build that does not ask.
- WebAssembly has no debug information at run time, so there the names
  remain the only way.

**Plan.**

- Prototype the stack for chosen elements alone: the inspector asks, and
  the next frame captures it only for those ids.
- Measure it on Linux and Windows, in Debug and in ReleaseSafe: the time
  to resolve, whether the lines are right through inlined calls and
  widgets, and declaration with it built in and not asked for.
- Compare it with `@src()` on the tour: how many calls would change, and
  what it costs.
- Write the options here with their numbers, and a recommendation.

**Done when.**

- [ ] the measurements and the options are in this file
- [ ] the owner has chosen, and the item that builds the choice is in
  the roadmap

**Waits for** `35-inspector:02-snapshot-and-picker`.

**Spec.** §19.7.12, which leaves it open, and §22.

**Status.** Not started.
