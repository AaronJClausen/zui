## 11-polish:23-design-workbench — The design workbench

One component, live, in a grid of its glance permutations, restyled as
its design file is saved, with a badge on the moment a check fails.

**Grounding** (at `c63c895`). Editing a theme file restyles a running
window within 4 ms through the host's file watch (stage 5);
`zui_debug`'s inspector reloads its theme the same way
(`core/zui_debug/zui_debug.zig:537`, `loadTheme`). A host offers the
watch as `zuiFileWatch`, which `zui_app.ServicesOf(Host).has_file_watch`
guards (`core/zui_app/zui_app.zig:203`); raylib's host has none.

**Plan.** A mode of the review app: the glance permutations of the
component under work, the design read from a watched ZON file, the audit
run on every frame that changes, and `zig build --watch` for code.

**Done when.** Saving a design file restyles every permutation in the
grid within 50 ms of the save on this machine; a change that fails a
check shows its badge in the same frame.

**Waits for** `11-polish:22-appearance-review`.

**Spec.** §18.8.

**Status.** Done. `zui_review`'s workbench,
`Options.workbench_component` (`--workbench <name>`, a component's type
name or its last part): the component's glance permutations in a grid,
each examined as the review examines it, hashed and audited, and drawn
by `zui_draw`'s CPU reference into an image of its own at the scale the
grid shows it, through scene builders of its own, eight drawing at once
on the app's `Io` while the examination goes on; the target shows them
as images. A badge on each permutation the audit finds fault with names
the checks, in the frame that shows the restyle. A design file is ZON
that sets any field of `zui.design.Design` but its name, each struct and
table in part, over `Config.design`; `readDesign` reads it through
`std.zig.Tokenizer`, allocating nothing, and a file that is not one
keeps the last good design, the workbench showing its line, column and
what was expected. The module reads no file: `App.loadDesign(bytes)`
restyles, and `designCheckDue` says when to look, once after each change
on a host with a file watch, which the review starts on the design
file's directory, and every frame, at most 10 ms apart, on one without.
Raylib's `review` target reads `--design <path>` when its modification
time moves, uploads the images as textures, and
`--measure-restyle <count>` saves the file by renaming a new one into
place, alternating two neutrals, each restyling every permutation, and
prints how long each save took to reach the end of the frame that showed
it. On this machine, with `--workbench Button` (19 permutations) in a
hidden window: in Debug, median 19.9 ms and slowest 20.6 ms over 40
saves (20.5 and 23.2 over 100), the restyle itself at most 13.1 ms; in
ReleaseFast, median 9.7 ms and slowest 10.1 ms, the restyle 2.4 ms. Each
look waits up to the 10 ms between frames, so the measurement includes
the most of it. Drawn at full size, one image at a time, a restyle took
150 ms in ReleaseFast. The tests drive the workbench through a host
whose file watch the test publishes into: a save of the design file
restyles every permutation (each image changes) and wakes the loop; a
design that sets 90-unit body text fails `text_contrast` and
`text_cut_short` in some permutations and the next frame badges exactly
those; a malformed file keeps the images and names line 2, column 27;
`readDesign` sets nested fields, tables and optionals and names what it
expected.
