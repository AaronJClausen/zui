## 19-present:01-contract — The present contract

SPEC.md says what a surface is, who commits a frame to it, and how a
frame is timed.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-07: The contract has no display timing.** `NextFrame` is
  `immediately`, `at` or `on_event`, and `FrameParams` is `now`,
  viewport, scale and zoom (`core/src/record.zig:40`, `:257`). `now` is
  read when the host is polled. Each host then improvises: Windows and
  X11 return at once from `.immediately`
  (`hosts/native/windows/host.zig:1005`,
  `hosts/native/linux/x11_host.zig:754`), so the rate is however long
  the swap blocks; Wayland holds for its frame callback inside
  `zuiWait`, for all windows together
  (`hosts/native/linux/wayland_host.zig:787`); the terminal does not
  pace at all (`renderers/terminal/src/terminal.zig:87`).
- **F-08: Commit, resize and loss have no owner.** On Wayland the host
  sets the viewport, the scale and the frame callback, and the renderer
  commits through `eglSwapBuffers`. The host learns that a frame was
  drawn from `zuiApply` (`hosts/native/linux/wayland_host.zig:898`),
  which `zui_app` calls before a render thread's submit
  (`core/zui_app/zui_app.zig:921`). Nothing synchronizes a resize with
  the frame drawn for it on any host. There is no damage, and no redraw
  event; a single pulled window redeclares after every wait to make up
  for it (`core/zui_app/zui_app.zig:783`). A renderer's error ends the
  run. Attaching, detaching and stopping wait on the render thread
  without a bound (`:994`, `:1007`, `:1021`).
- **F-09: `Surface` is a union of native handles.** `zui.Surface` is a
  closed union in the core: `win32`, `cocoa`, `wayland` (libwayland's
  display and surface), `x11` (an Xlib display), `web`, `offscreen`,
  `terminal`, `wire`, and `library` for a window raylib or sokol_app
  owns (`core/src/surface.zig:45`). The renderer is given no pixel size,
  which it derives as `round(viewport × scale × zoom)`
  (`renderers/sokol/src/renderer.zig:669`), and no window id, so it
  matches windows by raw handle.

It carries D-05 (*What a surface is*), D-10 (*The instant a frame is
shown*) and D-11 (*A frame clock*), under *Made* in
`roadmap/decisions.md`.

**Plan.** A surface is a window's id, its size in pixels, its scale, its
format and a present path: a handle for the GPU's own window
integration, buffers the host presents, cells, the wire, or an
embedder's target. Each surface has a frame clock: the host says when a
frame was shown and when the next one can be, the record carries the
instant its frame is expected on screen, and `NextFrame` gains "at the
next display frame". A redraw request is an event. A resize is
acknowledged by the frame drawn for it. The swapchain half is written
with `18-gpu:01-contract`. A surface may be a child of a window's,
placed in it and committed with it, so that a host can composite a layer
of `28-embed:01-embedding-in-spec`'s.

**Done when.**

- [x] SPEC.md §6.2, §6.6 and §16.3 to §16.4 state the surface, the frame
  clock, the predicted instant, redraw and resize
- [x] `checkHost` and `checkHostAndRenderer` check present paths, with
  their messages and compile-error cases
- [x] the host suites have checks for pacing, written to fail on today's
  hosts
- [x] the surface can be a child of a window's, as
  `28-embed:04-compositor-layers` needs, though no host makes one yet

**To settle.** Whether motion reads the predicted instant in place of
`now` or beside it; default: animation reads the predicted instant,
timers and gestures keep `now`.

**Waits for** `18-gpu:01-contract`.

**Spec.** §6.2, §6.6, §16.3, §16.4, which this item rewrites.

**Status.** Done. SPEC.md §6.2, §6.6, §16.3 and §16.4 state the surface
(a window's id, pixel size, scale, format and present path, and a child
placed in a window's surface), who commits on each path, the frame
clock, the predicted instant, redraw and resize; §19.4 the pacing
checks. In code: `zui.PresentPath` and `zui_present_paths`, by default
the paths of a party's surface kinds, which `checkHostAndRenderer`
requires a pair to share; `zuiFrameClock` and `zuiPresenting`, declared
together; `FrameParams.predicted`, carried on the wire;
`NextFrame.next_display_frame`, which every host and `zui_app` take as
`.immediately` for now; `zui.ChildPlacement`; and the `embedded` kind,
an embedder's target, in place of `library`, which the sokol renderer
and its conformance harness draw sokol_app's swapchain through. Six new
compile-error cases pin the messages. The host suite's pacing checks,
`HostConformance.pacing` and `findPacingViolation`, are off by default;
a fake host that paces passes them, and one with no clock, one whose
display-frame wait returns at once and one that acknowledges a resize
with a frame of the old size each fail them. The To settle took its
default, recorded under *Made* in `roadmap/decisions.md`. What remains
of the contract in code, the spec's `Surface` struct, requested frames
at the display frame, motion on the predicted instant and `.redraw`, is
`19-present:02-the-app-loop`'s; hosts keeping time,
`19-present:03-hosts-keep-time`'s; a child surface,
`28-embed:04-compositor-layers`'s.
