# The template project

A small zui app that is also the source of every new one: what
`zig build new` writes and what an app's `zig build add` adds are this
project's files, renamed, so each part an app is given is built and
tested here. It runs on [`zui_app`](../../core/zui_app/zui_app.zig) over
the native host (`zui_host`, Windows and Linux), drawn by the GPU
renderer (`zui_gpu_renderer`), in the bundled fonts through
`zui_truetype`. It fetches nothing.

## Make an app from it

```sh
git clone --depth 1 https://github.com/AaronJClausen/zui
(cd zui && zig build new -- ../my-app)
cd my-app && zig fetch --save=zui git+https://github.com/AaronJClausen/zui
zig build run
```

The new app has a home and a settings screen, its tests, and an
`AGENTS.md` for coding agents.
[The first guide](../../plugins/zui/guides/start.md) says where
everything goes, which parts there are and what each step does.

## Build and run

Zig 0.16.0. On Linux the host needs
`libwayland-dev libxkbcommon-dev libegl-dev` and
`libx11-dev libx11-xcb-dev libxcb1-dev libxcb-xkb-dev libxcb-cursor-dev libxkbcommon-x11-dev`
(the names are Debian's and Ubuntu's).

| Command | What it does |
|---|---|
| `zig build run` | open the window; it stays open until you close it |
| `zig build run -- --frames 120` | draw 120 frames, then close the window: for scripts and CI |
| `zig build smoke` | draw 120 frames of the app in a window, then close it, every time it runs (needs a display) |
| `zig build look` | draw every screen in every view into `zig-out/look`, without a window; `-- browse dark` draws those whose names contain either word |
| `zig build test` | run the headless tests and check every screen in every view; here, also make an app with every part and test it, and check the guides and skills for agents |
| `zig build check` | type-check the app and compile its tests without running them; add `-Dtarget=x86_64-windows` to check another system, and run `zig build` with it to build the app there |
| `zig build add` | list the parts an app can be given, or add one (meant for an app made from this) |
| `zig build guides` | list zui's guides |
| `zig build fmt` | format the Zig sources; `fmt-check` fails if one is not formatted |

## Changing it

- A shell file or a part that is added, moved or removed is listed in
  [`scaffold/parts.zig`](../../scaffold/parts.zig).
- A part's own name (`browse`, `Browse`) is replaced wherever it stands
  as a whole word, so use it only for what should be renamed.
- Lines of `build.zig` between `// scaffold:template-only` and
  `// scaffold:end` are left out of an app.
- The guides quote this code; `zig build test` names each example that
  no longer matches.

## Limits

- The native host opens windows on Windows and Linux (Wayland or X11)
  only; on macOS `zig build run` fails with that message, and `test`,
  `look` and `check` still build.
