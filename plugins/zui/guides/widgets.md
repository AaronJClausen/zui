# Which widget

Reach for one of these before drawing anything. Each has its keyboard,
focus, semantics and every state. The doc comment above each function
has an example.

## `kit.widgets`: `core/zui_widgets/zui_widgets.zig`

| For | Use |
|---|---|
| text | `label`, `labelWith`, `mutedLabel` |
| an action | `button` (`.variant`, `.leading_icon`), `iconButton`, `link` |
| on or off | `toggle` for at once, `checkbox` for in a form; a `toggle` given no content sits alone at the end of its line, which is what a settings row wants, and `.alignment` places it otherwise |
| one of a few or many | `choice` over an enum, `choiceIndex` over labels: segments for four options or fewer whose labels fit, else a dropdown |
| one of a few, always shown | `segmented`, `radioGroup` |
| one of many, always a list | `dropdown`, `dropdownEnum`, as wide as the widest option, its label cut with "…" in less room; `.style = .window` slides the options behind the field instead (an experiment) |
| a wheel of values, such as hours | `slidingColumn`, the column a window dropdown slides |
| a number | `slider`, `numberStepper` |
| typed text | `textField`, `searchField`, on an `EditableText`; `.purpose = .password` or `.pin` draws one `.mask` ("•" by default) for each character and reports the masks, never the text; a focused empty field keeps its `.placeholder` until something is typed |
| places | `navigationList`, `tabs`, `breadcrumbs` |
| grouping | `card`, `groupBox`, `labeledRow`, `disclosure`, `divider` |
| content longer than its place | `scrollArea`; its bar lies over the last 24 units at the edge and takes the pointer there even while it is not drawn: text read or worked in at length, and a small control at a row's end, keep clear of the bar, by `scrollbarRoom` and by the strip's 24; a row that is a control across its whole width runs beneath it; `.scrollbar` adds a `position_label`, `ticks` or a strip that jumps (`.strip_click`), and `.shown = .always` keeps the bar in sight |
| a list of settings | `controlColumn`, its rows' controls ending on one edge at the widest's width; give a slider or a text field a width of its own, and give `controlColumnWith` the rows' `.width` when you know it, so a `choice` has its form in the first frame |
| a choice that interrupts | `dialog`, `popover`, `menu`, `contextMenu` |
| news | `toasts` through `kit.notices`, every toast of the stack as wide as the widest shown (`toastsWith` with `.width = .fixed` makes each as wide as a toast may be), spread open on hover or focus; `banner` for what stays |
| waiting | `skeleton` for content, `progressBar` for known length, `spinner` |
| nothing to show | `emptyState`, with the first step as its action |
| a live number | `readout`, which never moves its neighbours |
| small marks | `badge`, `badgeCount`, `chip`, `avatar`, `tooltip` |

## `kit.data()`: `core/zui_widgets_data/zui_widgets_data.zig`

`table` and `tree` (a million rows cost what a hundred do), `splitPane`,
`toolbar`, `statusBar`, `commandPalette`, `propertyGrid`, `colorPicker`,
`calendar`, `datePicker`, `timePicker` (typed, `.steps` or `.columns` by
`mode`; its popover can show a `clock`), `clock` (its `daylight` follows
the sun at a place on a date), `placeClocks` for the time here and
there, `dropZone`.

## `kit.views()`: `core/zui_widgets_views/zui_widgets_views.zig`

`chart`, `sparkline`, `codeView`, `timeline`, `nodeGraph`, `minimap`.

## Other modules

Add a name to `zui_modules` in `build.zig` to import it.

| Module | For |
|---|---|
| `zui_appearance` | every appearance setting, as one control, a row or a panel in groups: `presets`, `color_and_theme`, `size_spacing_and_shape`, `text_and_layout` and `motion_and_performance`, or `all`; `openGroup` for rows of your own beneath a group's; the motion group reads "Animations" (All, No slow ones, Quick ones only, Off), disables its style and speed while animations are off, and ends with a sample of the design's motion, which `panel` and `openGroup` both draw |
| `zui_async` | data from outside the frame |
| `zui_locale` | translated text, plurals, numbers and dates |
| `zui_reflect` | an editor made from any struct, for tools and debugging |
| `zui_motion` | springs, and lists that move to their new order; each names a pace, and a loop of your own stops while `ui.environment().dropsMotion(.slow)` |
| `zui_debug` | an inspector over the running app |
| `zui_profile` | where a frame's time goes |

## A list in a table

```zig
var selected_storage: [1]u64 = undefined;
var selected: zui_widgets_data.KeySet = .init(&selected_storage);
if (screen.selected) |key| _ = selected.insert(key);
const list = kit.data().table(ui, .of("browse.list"), Item, screen.matching[0..screen.match_count], .{ .columns = &columns, .selection = &selected, .key = Item.keyOf, .label = title });
if (list.selection_changed) screen.selected = if (selected.len == 1) selected.keys()[0] else null;
if (list.activated != null) screen.reading_details = true;
```
