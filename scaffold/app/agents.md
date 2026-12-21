# {app}

A desktop app built on zui, the immediate-mode UI engine for Zig 0.16.

Look at the code first, then read zui's guides for what you are about to
do. Your memory of zui, or of another UI library, is likely wrong for
this version. `zig build guides` prints where they are:

| Before you | Read |
|---|---|
| write any UI here | `mental-model.md`, `widgets.md` |
| plan a screen or change the look | `design.md`, `layout.md` |
| load, stream or compute something | `live-data.md` |
| draw a control yourself | `components.md` |
| rebuild a design from screenshots | `quality.md` |
| call anything done | `quality.md` |

## Work like this

1. `zig build add` lists tested parts: screens, background work, a
   component. Add the nearest one (`zig build add -- browse port_calls`)
   and change it, rather than starting from an empty file.
2. `zig build test` runs the tests and checks every screen in light,
   dark, high contrast, large text, and wide and narrow windows.
3. `zig build look -- <screen>` draws the screen into `zig-out/look`.
   Look at the images, and fix what is wrong before going on.

`zig build run` opens the window and stays open until it is closed;
`zig build run -- --frames 120` closes it by itself.

## Rules

- A screen declares; it never reads files, waits or allocates. Work goes
  in `src/work/`.
- Colors, sizes and fonts come from `src/design.zig` through the kit's
  widgets and tokens.
- Layouts are chosen by the room there is, `kit.fits(width)`, in one
  place per screen.
- A failing view is fixed in the screen, never by removing the view or
  the check.
