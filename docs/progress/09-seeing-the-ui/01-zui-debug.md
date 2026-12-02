## 09-seeing-the-ui:01-zui-debug — `zui_debug`

**Plan.** An inspector over `Frame.inspect`: the element tree, the
hovered element and its configs, diagnostics, lowerings and fallbacks,
and a performance overlay from the tracer, its theme reloaded when its
file changes. **Done when:** `zui_testing` drives it over the Documents
view, and the demo toggles it with a key.

`Frame.inspect(index)` returns an `ElementView` of every element a frame
kept (`046724e`). The `zui_debug` module's `Inspector(Ui)` copies a
frame's tree out of it in `observe(frame, pointer)`, leaving out its own
panel, and `declare(ui)` floats a panel at the viewport's right edge
(`858acf3`): the frame's `Diagnostics`, each exceeded limit named by its
`limits` field, and the fallbacks in effect, with a line for each part
of what `reportRun` was handed, such as `zui_app`'s `Report`
(`5ee8be5`); each zone's time in the last frame, its mean and peak over
the last 60, from `zui_debug.ZoneTimer(Inner)`, a tracer that passes
each zone on to `Inner` (`54c97ac`); then the element under the pointer,
every field of its configs that differs from the default, and a row per
element, indented by depth. Its theme, `PanelTheme(FontId, Color)`, is
read from a ZON file when the host's file watch says it changed, with no
allocation, through a `Stream(zui.FileChange)` and a `Latest` of the
theme among the context's sources, so a replay restyles without reading
a file (`389e497`). `zui_app`'s optional `zuiObserve(app, ui, frame)`
hook hands the application each frame on the UI thread before it is
submitted, and `zui_testing`'s driver runs the inspector over the
Documents view of `core/bench/scenes.zig`: a row per element, and the
sixth document under the pointer with its rectangle, flags and hovered
background (`676799c`).

The raylib renderer's tour (`6a12de7`) toggles the panel with F12, or
opens it with `--zui-debug`, observing frames only while it is open; its
tracer is `ZoneTimer(zui_tracy.Tracer)`, and its fallbacks list the
`Report` `zui_app` started with. Its theme does not reload there, since
raylib's host has no file watch. The tour's headless test opened the
panel with F12 over the Classic screen and checked it lists the frame's
elements with every limit held.

Measured: `core/src/` gained only `Frame.inspect`, which no frame calls,
so no hot path or instruction count moved. The hidden demo drew 480
frames across every screen with the panel open, every limit held; the
panel lists a row per element, so a Box Storm raised to 14,000 boxes
would exceed `max_elements` with it open and say so in its diagnostics.
The idle budget was not measured again, since the machine was not in
benchmarking mode; a closed panel adds one branch per frame.
