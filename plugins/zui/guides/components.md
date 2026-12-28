# A component of your own

First look for it in [the widgets](widgets.md), then try composing two
of them. Write one when neither does. Some looks are an option of a
widget, not a component: a field that hides what is typed is `textField`
with `.purpose = .password` or `.pin` and its `.mask`, a settings row's
switch is a `toggle` with no content and its `.alignment`, and a stack
of toasts takes one width from `toastsWith`.
`zig build add -- component <name>` writes a working one to change.

## The look is in roles

```zig
const ChoiceCard = struct {
    pub const Part = enum { container, container_selected, title, title_selected, detail, detail_selected };

    pub const zuiAppearance = zui.design.Appearance(Part, .{
        .container = .{ .surface = .surface_raised, .outline = .outline, .shape = .container, .padding = .{ .x = .l, .y = .m }, .gap = .xs, .target = .pointer },
        .container_selected = .{ .surface = .accent_container, .outline = .accent, .shape = .container, .padding = .{ .x = .l, .y = .m }, .gap = .xs, .target = .pointer, .cue = "the word Chosen under its detail" },
        .title = .{ .text = .on_surface, .type = .body_strong, .on = .container },
        .title_selected = .{ .text = .on_accent_container, .type = .body_strong, .on = .container_selected },
        .detail = .{ .text = .on_surface_muted, .type = .label, .on = .container },
        .detail_selected = .{ .text = .on_accent_container, .type = .label, .on = .container_selected },
    });

    pub const zuiDistinguish = .{
        .{ .container, .container_selected },
    };
};
```

Text and icons name the part they are drawn `.on`, which lets zui keep
them legible. `zuiDistinguish` lists what must not look alike, and
`.cue` says what tells them apart without color. A part that forgets one
fails to compile, with a message that says which.

## The behaviour is declared

```zig
pub fn declare(ui: *Ui, kit: Kit, id: zui.Id, options: Options) bool {
    const look = kit.tokens.look(ChoiceCard, if (options.selected) .container_selected else .container, ui.widgetState(id));
    ui.open(.{
        .id = id,
        .focusable = true,
        .cursor = .pointer,
        .semantics = .{ .role = .radio, .label = options.title, .state = .{ .checked = .of(options.selected) } },
        .decoration = look.decoration,
        .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = look.padding, .child_gap = look.gap },
    });
    defer ui.close();
    ui.text(options.title, kit.tokens.look(ChoiceCard, if (options.selected) .title_selected else .title, .idle).text);
    const detail = kit.tokens.look(ChoiceCard, if (options.selected) .detail_selected else .detail, .idle).text;
    ui.text(options.detail, detail);
    if (options.selected) ui.text("Chosen", detail);
    return ui.clicked(id);
}
```

- `.focusable` puts it in the Tab order; `ui.clicked` then also answers
  Enter, Space and an assistive technology.
- `.semantics` gives its role, name and state. Use the nearest true
  role.
- `ui.widgetState(id)` picks hovered, pressed and focused looks. A part
  with a `target` draws its own focus ring and is never too small to
  hit: its look's `hit_size` is the target floor, which a coarse pointer
  raises to 44.
- A target smaller than the floor, such as a 16-unit swatch, keeps its
  size and declares `.hit_size = look.hit_size` (or
  `@splat(tokens.target_floors.get(.pointer))`): the pointer hits it
  across the floor without the layout keeping room for it. Neighbours'
  grown regions may overlap; the nearer box takes the pointer, and a
  point on a drawn box always goes to its element.
- What stands at a place along a length is declared by its share, so it
  is right in the first frame and in the one that changes the length: a
  `.percent` box with the mark floated at its end, or weights either
  side. Room for a scrollbar is
  `ui.padWhenOverflowing(view_id, .y, widgets.scrollbarRoom(ui))` after
  `open`, and a part as wide as another is `ui.keepAsWideAs(other_id)`.
  `ui.rectOf` answers last frame's: use it for pointer mathematics.
- `zui_widgets.focusShown(ui, id)` says whether to draw the focus ring:
  `ui.focused(id) and ui.focusVisible()`, so a click does not leave a
  ring and Tab does. `widgetState` answers `.hovered` before `.focused`,
  so a focused control under the pointer shows no ring through its look;
  a ring of your own, or one that must stay while hovered, reads
  `focusShown` instead:
  `.border = if (zui_widgets.focusShown(ui, id)) look.focus_ring else look.border`
  (a text entry reads `ui.focused`, as its ring shows however it was
  focused).
- Arrow keys within it: `ui.navigated(id)`. Steps of a value:
  `ui.adjusted(id)`.
- It takes its state as options and returns what happened. It keeps
  nothing the app should own.

## The preview is its test

`preview` declares it as people meet it: chosen and not, short text and
long. `zig build test` checks that in every view, and
`zig build look -- components` draws it.
