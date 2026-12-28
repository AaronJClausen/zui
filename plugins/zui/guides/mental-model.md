# How zui thinks, and the usual mistakes

## A screen

```zig
pub const Screen = struct {
    pub const title = "Blank";

    pub fn declare(_: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("blank"), title);
        defer page.end(ui);
        _ = kit.widgets.emptyState(ui, .of("blank.empty"), .{
            .icon = .info,
            .title = "Nothing here yet",
            .message = "Say what belongs here, and offer the first step.",
        });
    }
};
```

- **State is yours.** What lasts across frames is a field of the screen.
  zui keeps only an element's own memory (scroll, focus, animation), by
  id.
- **Widgets answer at once.** `button` returns true in the frame it is
  clicked. There are no callbacks.
- **`open` and `close` pair up.** Write `defer ui.close();` on the line
  after `ui.open` wherever the scope allows. What a widget opens, such
  as a scroll area, its `end` closes.
- **Answers are for the last layout.** A click, a hover or `ui.rectOf`
  refers to the frame before. A test runs one frame that declares an
  element before it clicks it. So never place a panel of your own by
  `rectOf`: give its `.floating` a `.beside`, the sides of its target it
  may take, and the layout chooses one in the frame it opens.

## Ids

An element that takes input, scrolls or keeps memory has an id:
`.of("browse.search")`, `.indexed("dashboard.measure", index)` in a
loop, `id.child("value")` inside a component. Prefix them with the
screen's name. Build with `-Dzui-debug=true` and a duplicate id names
itself. Give a row that can move an id from its key, not its index.

## Usual mistakes

| Mistake | Instead |
|---|---|
| reading a file or sleeping in `declare` | note that you want it, and start it in `src/work/` ([live data](live-data.md)) |
| a flag or work of your own to copy text, open a link or show a dialog | `ui.call` in `declare` ([live data](live-data.md)) |
| calling `ui.requestFrame()` every frame | let input, sources and animations wake the app; at rest it draws nothing. Only a drawing of your own that moves asks, and only while it moves |
| allocating while declaring | a buffer on the stack: `ui.text` copies what it is given |
| a color, size or space written in a screen | a role or tier: `kit.tokens.space(.m)`, `.role = .title` ([design](design.md)) |
| a switch on the device or the operating system to choose a layout | `kit.fits(width)` ([layout](layout.md)) |
| moving a screen's state after `init` | leave it where it is: text fields point into it |
| drawing a button, field or list by hand | the widget, which has the keyboard, focus and semantics ([widgets](widgets.md)) |
| raising a limit at the first `CapacityExceeded` | a virtual list or table, which declares only the rows in view |

## Look things up in the source

`zig build guides` prints where the zui you are built on lives. Each
module's doc comments hold an example of every function: search
`core/zui_widgets/zui_widgets.zig` for `pub fn button`. `SPEC.md` is the
contract. Do not guess an API from another library or an older zui.
