## 03-contracts:03-conformance-suites — Conformance suites

`zui_testing.expectRendererConforms(Renderer, harness, .{ .gpa, .io })`
and `expectHostConforms(Host, harness, .{ .io })`, with
`findRendererViolation` and `findHostViolation` returning the first
violation instead. Each takes a harness, as `expectSourceConforms` does,
for what only the implementation can do.

The renderer suite draws five frames from a `Context` built on the
backend's own `Config`: a reference scene of a fill, a border, text, an
image when the renderer has `ImageHandle` and a clip inside a clip, each
clip cutting off a child larger than itself; clips nested 100 deep, then
a fill drawn after them; commands of no size and 100,000 units wide; an
empty frame; and the reference scene again. With a harness that reads
pixels back it checks the colors at 10 points of the scene, inside,
outside and below each clip and after each clip ends, and that the
text's bounds hold its color somewhere, since glyphs differ between
fonts. A software renderer in `zui_testing`'s tests passes with no
tolerance; the same renderer restoring no clip when an inner one ends
fails with "drew #0040ff at (248, 64) in the reference scene, where what
the outer clip cut off should be #203040".

The host suite generalizes `03-contracts:02-host-contract`'s test host's
checks: a poll keeps the application's zoom, reports a viewport and
gives back what the harness posted (a click, a key, typed text and a
move) in order; `zuiSurface` gives a kind `zui_surfaces` names;
`.immediately` returns at once; a wake before an `.on_event` wait ends
it at once and is cleared, so the next 30 ms `.at` wait lasts until its
instant; a wake from another thread ends an `.on_event` wait; an `.at`
wait ends within `prompt_ns` of its instant; and a closed window polls
false. Every wait is bounded: past `lost_wake_ns` the suite keeps waking
the host, so a lost wake fails it rather than hanging it. A test host in
`zui_testing` passes; one that clears its wake before waiting fails with
`WakeNotSticky`. The three wait tests of `core/src/tests/hosts.zig`
moved into the suite. `zig build check` instantiates both suites on
every target.

Each backend has `src/conformance.zig` and a `conformance` step, which
its CI runs (`docs/development.md`'s *Conformance suites* is the
recipe):

- **the terminal renderer** reads each pixel as the cell covering it,
  and passes with no tolerance; its `test` step runs the suite too;
- **the raylib renderer** draws into a render texture of a hidden window
  and reads it back with `LoadImageFromTexture`; on Linux CI under Xvfb;
- **the sokol renderer** runs the suite in a sokol_app window's first
  frame, reading each frame back with `glReadPixels` before it is
  presented, so its suite always renders with OpenGL; on Linux CI under
  Xvfb.

All three pass on Windows here. Breaking either readback (rows read top
down) fails the suite at the scene's first point.

Nothing on a hot path changed, so there is nothing to count or compare.

What remains, and where it went:

- **The host suite against a real host** is
  `03-contracts:06-raylib-adapter-host`'s: the raylib adapter runs
  `expectHostConforms` in its `conformance` step.
- **Optional commands** are drawn by no scene yet, since no declaration
  produces one; each stage-8 item adds its command to the reference
  scene with the declaration (*Done when* of stage 8).
