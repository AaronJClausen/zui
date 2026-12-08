## 11-polish:10-samples — Samples

A settings screen with `zui_reflect` and ZON, a data feed, a
multi-window tool, a remote session.

One sample can show one app in two designs: the plan's personalities,
`quiet-instrument` and `crisp-technical`
(`docs/plans/default-ui-designs/personalities/`), each a `Design`
fragment with its preferences and skin choices.

**Waits for** `11-polish:09-template-project`, and
`18-gpu:08-retire-sokol`, the end of the platform plan's wave 2, so that
a sample names the renderers and hosts that will remain.

**Status.** Done. Four samples in `examples/samples/`: `settings`
(`zui_reflect` over a ZON file, in the `quiet-instrument` and
`crisp-technical` designs, each a `Design` fragment with a skin of its
own), `feed` (a `zui_async.Stream` filled by a thread, a virtual list,
pause, filter and every state), `windows` (a main window and an
inspector sharing one color through a source for each window) and
`remote` (a served application and its viewer over `zui_wire`). Each has
a renderer-agnostic UI, a `main.zig` that names the host and the
renderer once, and headless tests that audit its states in five views
(narrow, wide, dark, high contrast, large text). `zig build look` draws
them into PNGs. Verified here: `zig build test` (and `check` for
x86_64-windows and aarch64-macos) in `examples/`, and `zig build smoke`
under Hyprland. CI: a `samples` job under Weston replaces `examples` in
`packages-small`, and the nightly matrix runs their tests there in
ReleaseSafe. Plugin guide: `live-data.md` names the feed and remote
samples.
