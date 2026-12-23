# Start an app, and know where everything goes

zui is an immediate-mode UI engine for Zig 0.16. Every frame, the app
declares its whole UI from its own state; zui lays it out, draws it and
answers what the user did.

## Make the app

```sh
git clone --depth 1 https://github.com/AaronJClausen/zui
(cd zui && zig build new -- ../my-app)
cd my-app && zig fetch --save=zui git+https://github.com/AaronJClausen/zui
zig build test
```

`new` writes a window, navigation, a home and a settings screen, tests
and a program that draws every screen into images. To develop against
the clone instead of fetching, add `--zui .` after the directory. To
drop the settings screen, delete its file, its line in `src/screens.zig`
and the test in `src/tests.zig` that names it.

Windows open on Windows and Linux; `test`, `look` and `check` run on
macOS too. On Debian or Ubuntu the window needs
`libwayland-dev libxkbcommon-dev libegl-dev libx11-dev libx11-xcb-dev libxcb1-dev libxcb-xkb-dev libxcb-cursor-dev libxkbcommon-x11-dev`.

## Add parts, then change them

`zig build add` lists the parts; `zig build add -- browse port_calls`
adds one under your name and lists it where the app finds it. Every part
already builds, passes the checks and handles its empty, failed and
narrow states. Start from the nearest one instead of an empty file, then
replace its sample content and whatever your design does differently.

| Part | Gives |
|---|---|
| `blank` | a screen with an empty state |
| `browse` | a list to search beside the chosen item's details, one at a time where both do not fit |
| `dashboard` | a few numbers with their history, and a chart |
| `form` | fields checked when sent, each mistake beside its field |
| `loaded` | background work that loads once, and its screen: loading, failed, empty, ready |
| `live` | background work that keeps sending readings, and its screen |
| `component` | a control of your own: look in roles, semantics, preview |

## Where things go

| File | Holds |
|---|---|
| `src/screens/<name>.zig` | one screen: its state, its `declare`, its tests |
| `src/screens.zig` | the list of screens, in navigation order |
| `src/components/<name>.zig` | one control of your own, with its `preview` |
| `src/work/<name>.zig` | one piece of background work and the source it publishes into |
| `src/design.zig` | the look, as seeds; no other file names a color |
| `src/kit.zig` | what every screen draws with: widgets, tokens, the room it has |
| `src/app.zig` | the app's state, its navigation and how it is arranged |
| `src/harness.zig` | the app without a window, and the views it is checked in |

## The commands

| Command | Does |
|---|---|
| `zig build test` | runs the tests, and checks every screen in every view |
| `zig build look` | draws every screen in every view into `zig-out/look`; `-- browse dark` draws those whose names contain either word |
| `zig build run` | opens the window |
| `zig build check` | type-checks everything, linking nothing; add `-Dtarget=x86_64-windows` for another system |
| `zig build add` | lists the parts, or adds one |
| `zig build guides` | lists these guides, for the zui the app is built on |
