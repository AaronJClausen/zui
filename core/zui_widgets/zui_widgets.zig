//! Reference widgets styled by a skin.
//!
//! ```zig
//! const widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)) = .{ .skin = .{ .tokens = &app.tokens } };
//!
//! if (widgets.button(ui, .of("save"), "Save", .{})) save();
//! _ = widgets.checkbox(ui, .of("autosave"), "Autosave", &settings.autosave, .{});
//! _ = widgets.slider(ui, .of("volume"), &settings.volume, .{ .min = 0, .max = 100 });
//! _ = widgets.textField(ui, .of("name"), &settings.name, .{ .placeholder = "Name" });
//! _ = widgets.dropdownEnum(ui, .of("quality"), &settings.quality, .{});
//! ```

const std = @import("std");
const zui = @import("zui");
const text_ink = @import("ink.zig");

pub const InkAxes = text_ink.InkAxes;
pub const centeredText = text_ink.centeredText;
pub const textOnBaseline = text_ink.textOnBaseline;
pub const linePadding = text_ink.linePadding;
pub const heightOnBaseline = text_ink.heightOnBaseline;
const centeredWidth = text_ink.centeredWidth;

/// Text a `textField` edits in place, in a caller-owned buffer.
///
/// ```zig
/// var name_bytes: [64]u8 = undefined;
/// var name: zui_widgets.EditableText = .init(&name_bytes, "Ada");
/// ```
pub const EditableText = struct {
    buffer: []u8,
    len: usize = 0,

    /// Copies `initial`, cut at a character boundary if the buffer is smaller.
    pub fn init(buffer: []u8, initial: []const u8) EditableText {
        var text: EditableText = .{ .buffer = buffer };
        _ = text.insert(0, initial);
        return text;
    }

    pub fn slice(self: *const EditableText) []const u8 {
        return self.buffer[0..self.len];
    }

    /// Inserts as much of `bytes` as fits, cut at a character boundary, and
    /// returns how many bytes that was.
    pub fn insert(self: *EditableText, position: usize, bytes: []const u8) usize {
        var count = @min(bytes.len, self.buffer.len - self.len);
        while (count > 0 and count < bytes.len and isContinuationByte(bytes[count])) count -= 1;
        std.mem.copyBackwards(u8, self.buffer[position + count .. self.len + count], self.buffer[position..self.len]);
        @memcpy(self.buffer[position..][0..count], bytes[0..count]);
        self.len += count;
        return count;
    }

    pub fn remove(self: *EditableText, start: usize, end: usize) void {
        std.mem.copyForwards(u8, self.buffer[start .. self.len - (end - start)], self.buffer[end..self.len]);
        self.len -= end - start;
    }

    pub fn set(self: *EditableText, content: []const u8) void {
        self.len = 0;
        _ = self.insert(0, content);
    }
};

/// `"max_fps"` becomes `"Max fps"`.
pub fn labelFromIdentifier(comptime identifier: []const u8) []const u8 {
    return &LabelFromIdentifier(identifier).label;
}

/// A label for each tag of `Enum`: the `labels` option of `tabs`,
/// `segmented`, `choice`, `radioGroup` and `dropdownEnum`.
///
/// ```zig
/// _ = widgets.segmented(ui, .of("listing"), &app.listing, .{
///     .label = catalog.text(.show_as, .{}),
///     .labels = .{ .grid = catalog.text(.listing_grid, .{}), .list = catalog.text(.listing_list, .{}) },
/// });
/// ```
pub fn TagLabels(comptime Enum: type) type {
    return std.enums.EnumFieldStruct(Enum, []const u8, null);
}

fn LabelFromIdentifier(comptime identifier: []const u8) type {
    return struct {
        const label = blk: {
            var bytes: [identifier.len]u8 = identifier[0..identifier.len].*;
            for (&bytes) |*byte| {
                if (byte.* == '_') byte.* = ' ';
            }
            if (bytes.len != 0) bytes[0] = std.ascii.toUpper(bytes[0]);
            break :blk bytes;
        };
    };
}

/// The path a `lasso` draws, kept by the application; points past `capacity`
/// are dropped.
pub const Lasso = struct {
    buffer: [capacity][2]f32 = undefined,
    len: usize = 0,
    pen: ?zui.PointerId = null,

    pub const capacity = 256;

    /// In layout units, from the surface's top-left.
    pub fn points(self: *const Lasso) []const [2]f32 {
        return self.buffer[0..self.len];
    }

    fn add(self: *Lasso, point: [2]f32) void {
        if (self.len == capacity) return;
        self.buffer[self.len] = point;
        self.len += 1;
    }
};

/// Every element a widget asks its skin to style; each tag lists the `Style`
/// fields its widget reads.
pub const Part = enum {
    /// `label`, and `labelWith` in the `body` role and the `default` tone:
    /// `text`.
    label,
    /// `mutedLabel`, and the `muted` tone's color: `text`.
    muted_label,
    /// The `accent` tone's color: `text`.
    label_accent,
    /// `labelWith` in each other type role: `text`.
    label_display,
    label_headline,
    label_title,
    label_body_strong,
    label_label,
    label_label_strong,
    label_caption,
    label_code,
    label_numeric,
    /// `labeledRow`'s label: `text`, `size[0]` for the label's column and
    /// `gap` between the label and the control.
    row_label,
    /// The description under a row's label: `text`.
    row_description,
    /// `disclosure`'s header: `background`, `border`, `focus_ring`,
    /// `corner_radius`, `size[1]`, `padding`, `gap` and `text`.
    disclosure,
    /// The header's chevron: `glyph`, `text`, `size[0]` for the icon's
    /// side, and `motion` for its turn. Each state reads as this one.
    disclosure_expanded,
    disclosure_collapsed,
    /// A control of each `ControlSize`: `size[0]` for its icon's side,
    /// `size[1]` for its height, and `text` for its label's type.
    control_small,
    control_medium,
    control_large,
    /// `button`: `background`, `border`, `focus_ring`, `corner_radius`,
    /// `padding`, `gap`, `text` for its color, and `scale` and `motion`
    /// while pressed. Its size is its `ControlSize`'s part.
    button,
    /// Each variant reads as `button`.
    button_secondary,
    button_tonal,
    button_tertiary,
    button_danger,
    /// `checkbox`'s row: `size[0]` for its least width, `size[1]`, `gap` and
    /// its label's `text`.
    checkbox,
    /// The box while unchecked: `background`, `border`, `focus_ring`,
    /// `corner_radius` and `size`.
    checkbox_box,
    /// Read as `checkbox_box`.
    checkbox_box_checked,
    /// The mark in a checked box: `background`, `corner_radius`, `size`,
    /// and `motion` as it grows in.
    checkbox_mark,
    /// `slider`: `size[1]`.
    slider,
    /// The track before the thumb: `background`, `corner_radius` and
    /// `size[1]`.
    slider_filled,
    /// Read as `slider_filled`.
    slider_empty,
    /// The thumb: `background`, `border`, `corner_radius` and `size`; its
    /// `focus_ring` is drawn round the whole slider, clear of the track.
    slider_thumb,
    /// The value shown above the thumb while it is dragged: `background`,
    /// `corner_radius`, `padding`, `text`, and `gap` between it and the
    /// thumb.
    slider_bubble,
    /// A step's tick on the track before the thumb: `background`,
    /// `corner_radius`, `corner_shape` and `size`.
    slider_tick_filled,
    /// Read as `slider_tick_filled`.
    slider_tick_empty,
    /// `textField`: `background`, `border`, `focus_ring`, `corner_radius`,
    /// `size[1]`, `padding` and `text`.
    text_field,
    /// The placeholder of an empty field: `text`.
    text_field_placeholder,
    /// The caret, as tall as the field's text: `background` and `size[0]`.
    text_field_caret,
    /// Read as `text_field`.
    text_field_error,
    /// The label shown above a field: `text`, and `gap` below it.
    text_field_label,
    /// The help below a field: `text`, and `gap` above it.
    text_field_help,
    /// The error below a field in place of its help: `text`, and `gap`
    /// above it and after its icon.
    text_field_error_message,
    /// The error's alert icon: `text` and `size[0]`.
    text_field_error_icon,
    /// The icon at a field's start: `text` and `size[0]`.
    text_field_icon,
    /// The text at a field's end, such as a unit: `text`.
    text_field_trailing,
    /// `dropdown`'s button: `background`, `border`, `focus_ring`,
    /// `corner_radius`, `size[1]`, `padding`, `gap` and `text`.
    dropdown,
    /// The button's indicator: `glyph` and `text`.
    dropdown_indicator,
    /// The open list: `background`, `backdrop_blur_radius`, `border`,
    /// `corner_radius`, `shadow`, `padding`, `gap` between it and the button,
    /// `layer`, and `motion` as it enters.
    dropdown_popup,
    /// An option in the list: `background`, `border`, `focus_ring`,
    /// `corner_radius`, `size[1]`, `padding` and `text`; at `.idle`, the
    /// `motion` a `slidingColumn` moves from one option to another by.
    dropdown_option,
    /// Read as `dropdown_option`.
    dropdown_option_selected,
    /// The check at the selected option's end: `text` and `size[0]`.
    dropdown_check,
    /// `card`: `background`, `border`, `focus_ring`, `corner_radius`,
    /// `shadow`, `padding`, `gap`, and `scale` and `motion` while pressed.
    /// A card that is not interactive is asked only `.idle`.
    card,
    /// `cardTitle`: `text`.
    card_title,
    /// `cardBody`: `text`.
    card_body,
    /// `divider`'s line: `background`, `size[0]` for its thickness and
    /// `padding.left` for how far an inset pulls it in.
    divider,
    /// A divider's label: `text`, and `gap` between it and the line.
    divider_label,
    /// `scrollArea` while it is focused: `focus_ring` and `corner_radius`.
    scroll_area,
    /// The strip along the edge that takes the pointer for a scrollbar,
    /// drawn or not: `size[0]`, its width across the scrolling axis.
    scroll_track,
    /// The thumb: `background`, `corner_radius`, `size[0]` for its
    /// thickness, `size[1]` for its least length, `padding.top` for its
    /// inset from the strip's ends and side, and `motion`. The strip's
    /// hover asks it `.hovered`, a drag `.pressed`.
    scroll_thumb,
    /// What a finger's thumb turns into to be dragged: `background`,
    /// `corner_radius`, `size`, across and along the scrolling axis,
    /// `hit_size`, `padding.top` for its inset from the side, `text` for its
    /// two chevrons, `gap` between their middles, and `motion` of the turn. A
    /// `size` of 0 has no handle. A drag asks it `.pressed`.
    scroll_handle,
    /// A tick on a scrollbar: `background`, `corner_radius` and `size`,
    /// across and along the scrolling axis. The one the pointer reaches is
    /// asked `.hovered`.
    scroll_tick,
    /// The fade at an edge with more content beyond it: `background`, the
    /// surface it fades into, and `size[1]`, how deep it is.
    scroll_edge_fade,
    /// Over a card's surface, read as `scroll_edge_fade`.
    scroll_edge_fade_raised,
    /// `groupBox`'s title: `text`, `padding`, and `gap` below it.
    group_box_title,
    /// The box its rows sit in: `background`, `border`, `corner_radius`,
    /// `shadow`, `padding` and `gap`.
    group_box_body,
    /// The description below the box: `text`, `padding`, and `gap` above it.
    group_box_description,
    /// `tabs` of `.style = .underline`, the bar: `border` along its bottom
    /// and `gap` between the tabs.
    tabs,
    /// A tab: `background`, `border`, `focus_ring`, `corner_radius`,
    /// `size[1]`, `padding` and `text`.
    tab,
    /// Read as `tab`.
    tab_selected,
    /// The line under the selected tab's label: `background`,
    /// `corner_radius`, `size[1]` for its thickness, and `motion`.
    tab_indicator,
    /// `tabs` of `.style = .pill`, the groove: `background`,
    /// `corner_radius`, `size[1]` and `padding`.
    tabs_groove,
    /// A tab in the groove; both read as `tab`.
    tab_pill,
    tab_pill_selected,
    /// The thumb behind the selected tab in the groove: `background`,
    /// `border`, `corner_radius`, `shadow` and `motion`.
    tab_pill_thumb,
    /// `navigationList` itself: `gap` between its rows and headings.
    navigation_list,
    /// A row of `navigationList`: `background`, `border`, `focus_ring`,
    /// `corner_radius`, `size[1]`, `padding`, `gap` and `text`.
    navigation_item,
    /// Read as `navigation_item`.
    navigation_item_selected,
    /// A section's heading: `text`, `padding`, and `gap` above it.
    navigation_heading,
    /// A row's count and shortcut at its end: `text`.
    navigation_count,
    /// `text`.
    navigation_count_selected,
    /// A crumb of `breadcrumbs` that leads back: `background`, `border`,
    /// `focus_ring`, `corner_radius`, `size[1]`, `padding` and `text`.
    crumb,
    /// The page the trail ends at, read as `crumb`.
    crumb_current,
    /// Between two crumbs: `glyph`, `text`, and `gap` either side.
    crumb_separator,
    /// `radioGroup` itself: `gap` between options stacked in a column.
    radio_group,
    /// Read as `radio_group`.
    radio_group_horizontal,
    /// An option of a radio group: `focus_ring`, `corner_radius`, `size[0]`
    /// for its least width, `size[1]`, `gap` and its label's `text`.
    radio,
    /// The circle of an option not chosen: `background`, `border`,
    /// `corner_radius` and `size`.
    radio_circle,
    /// Read as `radio_circle`, its ring the `border`.
    radio_circle_selected,
    /// `segmented`'s groove: `background`, `corner_radius`, `size[1]` and
    /// `padding`.
    segmented,
    /// A segment: `background`, `border`, `focus_ring`, `corner_radius`,
    /// `size[1]`, `padding` and `text`.
    segment,
    /// Read as `segment`.
    segment_selected,
    /// The thumb behind the selected segment: `background`, `border`,
    /// `corner_radius`, `shadow` and `motion`.
    segmented_thumb,
    /// Between two unselected segments: `background`, and `size`, its width
    /// and its share of the groove's height.
    segmented_separator,
    /// `numberStepper`'s container: `background`, `border`, `focus_ring`,
    /// `corner_radius` and `size[1]`.
    number_stepper,
    /// Its value: `text`, and `padding` either side.
    number_stepper_value,
    /// The unit after its value: `text`.
    number_stepper_unit,
    /// The button that steps down: `background`, `corner_radius`, `size[1]`
    /// for its side, `glyph` and `text`.
    number_stepper_decrement,
    /// Read as `number_stepper_decrement`.
    number_stepper_increment,
    /// `searchField`, read as `text_field`.
    search_field,
    /// Its search icon: `text` and `size[0]`.
    search_field_icon,
    /// The shortcut shown while it is empty and unfocused: `background`,
    /// `corner_radius`, `padding` and `text`.
    search_field_shortcut,
    /// The button that clears it: `background`, `corner_radius`, `size`,
    /// for its side and its icon's, `glyph` and `text`.
    search_field_clear,
    /// `iconButton` of `.variant = .tertiary`: `background`, `border`,
    /// `focus_ring`, `corner_radius`, `text` for its icon's color, and
    /// `scale` and `motion` while pressed. Its size is its `ControlSize`'s
    /// part.
    icon_button,
    /// Each variant reads as `icon_button`.
    icon_button_filled,
    icon_button_tonal,
    /// `link`: `focus_ring`, `corner_radius`, `size[1]` for its least
    /// height, and `text`.
    link,
    /// The line under a link's text: `background` for its color and
    /// `size[1]` for its thickness.
    link_underline,
    /// `chip`: `background`, `border`, `focus_ring`, `corner_radius`,
    /// `size[1]`, `padding`, `gap` and `text`.
    chip,
    /// Read as `chip`.
    chip_selected,
    /// The check a selected chip leads with: `text`, `size[0]`, and
    /// `motion` as it grows in.
    chip_check,
    /// The icon a chip leads with: `text` and `size[0]`.
    chip_icon,
    /// A closable chip's close button: `background`, `corner_radius`,
    /// `size` for its side and its icon's, `glyph` and `text`.
    chip_close,
    /// `toggle`'s row: `size[1]`, `gap` and its label's `text`.
    toggle,
    /// The track while off: `background`, `border`, `focus_ring`,
    /// `corner_radius` and `size`.
    toggle_track,
    /// Read as `toggle_track`.
    toggle_track_on,
    /// The thumb while off: `background`, `corner_radius`, `shadow`,
    /// `size`, `gap` for how much it widens while pressed, and `motion`.
    toggle_thumb,
    /// Read as `toggle_thumb`.
    toggle_thumb_on,
    /// `tooltip`'s bubble and a scrollbar's label: `background`, `backdrop_blur_radius`,
    /// `corner_radius`, `shadow`, `padding`, `text`, `size[0]` for its greatest
    /// width, `gap` from its anchor, `layer`, `motion` as it enters and `exit`
    /// as it leaves.
    tooltip,
    /// The shortcut after a tooltip's text: `text`, and `gap` before it.
    tooltip_shortcut,
    /// `menu`'s panel: `background`, `backdrop_blur_radius`, `border`,
    /// `corner_radius`, `shadow`, `padding`, `size` for its least and greatest
    /// width, `gap` from its anchor, `layer`, `motion` and `exit`.
    menu,
    /// A menu's item: `background`, `border`, `focus_ring`,
    /// `corner_radius`, `size[1]`, `padding`, `gap` and `text`.
    menu_item,
    /// Read as `menu_item`.
    menu_item_danger,
    /// The icon in an item's leading column: `text` and `size[0]`.
    menu_icon,
    /// The shortcut at an item's end: `text`, and `gap` before it.
    menu_shortcut,
    /// The check of a checked item: `glyph`, `text`, and `size[0]` for the
    /// leading column's least width. The check is drawn at the item's text
    /// size.
    menu_check,
    /// The line between groups of items: `background`, `size[1]` for its
    /// thickness and `padding` round it.
    menu_separator,
    /// A group's label: `text` and `padding`.
    menu_section,
    /// `popover`'s panel: `background`, `backdrop_blur_radius`, `border`,
    /// `corner_radius`, `shadow`, `padding`, `size[0]` for its greatest width,
    /// `gap` from its anchor, `layer`, `motion` and `exit`.
    popover,
    /// The scrim beneath a dialog: `background`, `layer`, `motion` and
    /// `exit`.
    dialog_scrim,
    /// `dialog`'s panel: `background`, `backdrop_blur_radius`, `border`,
    /// `corner_radius`, `shadow`, `padding`, `gap`, `size[0]` for its greatest
    /// width, `layer`, `motion` and `exit`.
    dialog,
    /// Its title: `text`.
    dialog_title,
    /// Its description: `text`.
    dialog_description,
    /// The row of its actions: `gap`.
    dialog_actions,
    /// The button at its top trailing corner that closes it: `background`,
    /// `corner_radius`, `size[1]` for its side, `padding` for its inset from
    /// the corner, `glyph` and `text`.
    dialog_close,
    /// The stack of toasts: `padding.bottom` from the window's edge, `gap`
    /// by which each older toast shows above the next, and `layer`.
    toast_stack,
    /// A toast: `background`, `backdrop_blur_radius`, `border`,
    /// `corner_radius`, `shadow`, `padding`, `gap`, `text`, `size[0]` for its
    /// greatest width, `scale` each older one shrinks by, `motion` and `exit`.
    toast,
    /// A toast's action: `focus_ring`, `corner_radius`, `size[1]` for its
    /// least height, and `text`.
    toast_action,
    /// The line under the action: `background` and `size[1]`.
    toast_action_underline,
    /// The icon of a toast of `.tone = .neutral`: `text` and `size[0]`.
    toast_icon,
    /// Each tone reads as `toast_icon`.
    toast_icon_success,
    toast_icon_danger,
    /// `banner` of `.tone = .info`: `background`, `corner_radius`,
    /// `padding`, `gap`, and `text` for its message, whose color its
    /// title, icon, action and close button take too.
    banner,
    /// Each tone reads as `banner`.
    banner_success,
    banner_warning,
    banner_danger,
    /// A banner's title: `text`, its color aside.
    banner_title,
    /// A banner's icon: `size[0]`.
    banner_icon,
    /// A banner's action: `focus_ring` but its color, `corner_radius`,
    /// `size[1]` for its least height, and `text` but its color.
    banner_action,
    /// The button that dismisses a banner: `focus_ring` but its color,
    /// `corner_radius`, `size` for its icon's side and its own, and
    /// `glyph`.
    banner_close,
    /// `badge` of `.tone = .neutral`: `background`, `corner_radius`,
    /// `size[1]` for its least height and width, `padding` and `text`.
    badge,
    /// Each tone reads as `badge`.
    badge_accent,
    badge_success,
    badge_warning,
    badge_danger,
    /// A badge without text, of `.tone = .neutral`: `background`,
    /// `border` for its ring, `corner_radius` and `size`.
    badge_dot,
    /// Each tone reads as `badge_dot`.
    badge_dot_accent,
    badge_dot_success,
    badge_dot_warning,
    badge_dot_danger,
    /// `readout`'s value: `text`, whose figures should all be one width.
    readout,
    /// The unit after a readout's value: `text`, and `gap` between the
    /// value and the unit.
    readout_unit,
    /// `spinner`'s circle, which its arc runs along: `background` for its
    /// color.
    spinner_track,
    /// The arc that turns: `background` for its color.
    spinner_arc,
    /// A line of `skeleton` of `.shape = .lines`: `background` and
    /// `corner_radius`.
    skeleton_line,
    /// Each shape reads as `skeleton_line`.
    skeleton_block,
    skeleton_circle,
    /// The highlight that sweeps across a skeleton, or an image while it
    /// loads: `background` and `size[0]` for its share of the width.
    skeleton_shimmer,
    /// `emptyState`: `padding` and `gap`.
    empty_state,
    /// The circle behind its icon: `background`, `corner_radius` and
    /// `size[0]`.
    empty_state_illustration,
    /// Its icon: `text` and `size[0]`.
    empty_state_icon,
    /// Its title: `text`.
    empty_state_title,
    /// Its message: `text`, `size[0]` for its greatest width, and `gap`
    /// above its action.
    empty_state_message,
    /// `avatar` of `.size = .small`: `size[0]` for its side and `text`
    /// for its initials' type.
    avatar_small,
    /// Each size reads as `avatar_small`.
    avatar_medium,
    avatar_large,
    avatar_xlarge,
    /// An avatar without its image, whose name falls in
    /// `zui.design.Category.blue`: `background`, `corner_radius` and
    /// `text` for its initials' color.
    avatar_blue,
    /// Each `zui.design.Category` reads as `avatar_blue`.
    avatar_violet,
    avatar_rose,
    avatar_coral,
    avatar_amber,
    avatar_green,
    avatar_teal,
    avatar_graphite,
    /// The circle at the end of `avatarStack` that counts the rest:
    /// `background`, `corner_radius` and `text`.
    avatar_overflow,
    /// The ring round each avatar of a stack: `border`.
    avatar_stack,
    /// The dot of an avatar of `.presence = .online`: `background`,
    /// `border` for its ring, and `corner_radius`.
    avatar_presence_online,
    /// Each presence reads as `avatar_presence_online`.
    avatar_presence_away,
    avatar_presence_offline,
    /// `progressBar`'s track: `background`, `corner_radius` and `size[1]`
    /// for its thickness.
    progress_track,
    /// What it has done: `background`, `corner_radius`, and `motion` as
    /// the value changes.
    progress_fill,
    /// `asyncImage`'s frame: `background` while the image is not there,
    /// `corner_radius`, and `motion` as the image fades in.
    async_image,
    /// The icon of an image that failed: `text`, `size[0]` and `glyph`.
    async_image_failed,
    /// `zui_widgets_data`'s table header: `background`, `border` for the
    /// line beneath it and `size[1]` for its least height. It uses the
    /// rows' `padding` and `gap`.
    table_header,
    /// A column's title in the header: `text`, `focus_ring`,
    /// `corner_radius` and `gap` before its sort arrow.
    table_header_cell,
    /// The arrow of the column the rows are sorted by, in ascending
    /// order: `text`, `size[0]` for its side and `glyph`.
    table_sort_ascending,
    /// Read as `table_sort_ascending`.
    table_sort_descending,
    /// A row: `background`, `border` for the line beneath it, `focus_ring`
    /// on the row the keyboard is on, `size[1]` for its least height,
    /// `padding`, `gap` between the columns and `text`.
    table_row,
    /// Read as `table_row`.
    table_row_selected,
    /// Every second row, when a table asks for it, read as `table_row`.
    table_row_alternate,
    /// A numeric cell: `text`, whose font and size it takes, drawn in the
    /// row's color and aligned to the column's trailing edge.
    table_cell_numeric,
    /// The handle at a column's trailing edge that resizes it:
    /// `size[0]` for the width it takes the pointer in, `size[1]` for its
    /// line's thickness, and `background` for the line, drawn while
    /// dragged.
    table_resize_handle,
    /// `zui_widgets_data`'s tree row: `background`, `focus_ring`,
    /// `corner_radius`, `size[0]` for the indent of each level, `size[1]`
    /// for its height, `padding`, `gap` and `text`.
    tree_row,
    /// Read as `tree_row`.
    tree_row_selected,
    /// The chevron of an expanded row: `text`, `size[0]` for its side,
    /// `glyph`, and `motion` for its turn.
    tree_chevron_expanded,
    /// Read as `tree_chevron_expanded`.
    tree_chevron_collapsed,
    /// The line beside the rows of the focused row's branch: `background`
    /// and `size[0]` for its thickness.
    tree_guide,
    /// `zui_widgets_data`'s split pane divider: `background`, `size[0]`
    /// for its thickness and `size[1]` for the width it takes the pointer
    /// in.
    split_divider,
    /// The divider while dragged, focused or hovered a moment, read as
    /// `split_divider`.
    split_divider_active,
    /// `zui_widgets_data`'s toolbar: `background`, `backdrop_blur_radius`,
    /// `border` for the line beneath it, `size[1]` for its least height,
    /// `padding` and `gap` between its items.
    toolbar,
    /// The line between two groups of a toolbar's items: `background`,
    /// `size` for its thickness and length, and `padding` for the room
    /// either side of it.
    toolbar_separator,
    /// `zui_widgets_data`'s status bar: `background`, `backdrop_blur_radius`,
    /// `border` for the line above it, `size[1]` for its least height,
    /// `padding`, `gap` between its items and `text`.
    status_bar,
    /// The scrim behind a command palette: `background`, `layer`,
    /// `motion` as it fades in and `exit`.
    command_palette_scrim,
    /// The command palette's panel: `background`, `backdrop_blur_radius`,
    /// `border`, `shadow`, `corner_radius`, `size[0]` for its greatest width,
    /// `padding`, `gap`, `layer`, `motion` as it enters and `exit`.
    command_palette,
    /// One command it lists: `background`, `text`, `corner_radius`,
    /// `size[1]` for its height, `padding` and `gap` before its shortcut.
    command_palette_result,
    /// Read as `command_palette_result`.
    command_palette_result_selected,
    /// The part of a command's name that matches what was typed: `text`.
    command_palette_match,
    /// A command's shortcut, drawn as a keycap: `background`, `text`,
    /// `corner_radius` and `padding`.
    command_palette_shortcut,
    /// The heading above a group of commands: `text` and `padding`.
    command_palette_heading,
    /// A row of `zui_widgets_data`'s property grid and of
    /// `zui_reflect.inspector`: `size[0]` for its label column's least
    /// width, `size[1]` for its least height, `padding` and `gap` between
    /// the label and the editor.
    property_row,
    /// A property's name: `text`.
    property_label,
    /// The dot beside a property changed from its default: `background`,
    /// `corner_radius` and `size[0]` for its side.
    property_changed,
    /// `zui_widgets_data`'s color picker's field of lightness and chroma:
    /// `border`, `focus_ring`, `corner_radius`, `size` and `gap` between
    /// its rows.
    color_plane,
    /// The line along sRGB's edge in the field: `background` and `size[0]`
    /// for its thickness.
    color_gamut_edge,
    /// The strip of hues: `background`, `border`, `focus_ring`,
    /// `corner_radius`, `size[0]` for the height it takes the pointer in
    /// and `size[1]` for its own.
    color_hue_strip,
    /// The strip of opacity, read as `color_hue_strip`, its `background`
    /// beneath the checkerboard.
    color_alpha_strip,
    /// The checkerboard's darker squares: `background` and `size[0]` for
    /// their side.
    color_checker,
    /// The handle on the field and on each strip: `border`, `shadow` and
    /// `size[0]` for its side.
    color_handle,
    /// A swatch: `border`, `focus_ring`, `corner_radius`, `size` and
    /// `gap` between swatches and fields.
    color_swatch,
    /// Read as `color_swatch`.
    color_swatch_selected,
    /// `zui_widgets_data`'s calendar's month and year: `text` and `gap`.
    calendar_header,
    /// The button to the month before: `background`, `focus_ring`,
    /// `corner_radius`, `size[1]` for its side, `text` and `glyph`.
    calendar_previous,
    /// Read as `calendar_previous`.
    calendar_next,
    /// A weekday's name above its column: `text` and `size[1]` for its
    /// height.
    calendar_weekday,
    /// A day: `background`, `border`, `focus_ring` on the keyboard's day,
    /// `corner_radius`, `size[0]` for its side and `text`.
    calendar_day,
    /// Each reads as `calendar_day`; `calendar_day_selected` also marks a
    /// range's ends. `calendar_today` is drawn in a box inset from the day
    /// by its `border`'s width and its `gap`, and its `text` over a day
    /// that is neither selected nor in the range.
    calendar_today,
    /// Reads as `calendar_today`, with its `background` filling the box
    /// and its `text` drawn on it.
    calendar_today_filled,
    calendar_day_selected,
    calendar_day_in_range,
    calendar_day_outside,
    /// `zui_widgets_data`'s time picker's field: `background`, `border`,
    /// `corner_radius`, `size[1]` for its least height, `padding` and
    /// `gap` before its button.
    time_field,
    /// Its hours or its minutes: `background`, `focus_ring`,
    /// `corner_radius`, `size` for its least width and height, `padding`
    /// and `text`.
    time_segment,
    /// The colon between them: `text`.
    time_separator,
    /// `zui_widgets_data`'s drop zone: `background`, `border`,
    /// `corner_radius`, `padding`, `gap` and `text` for its message.
    drop_zone,
    /// Each state reads as `drop_zone`.
    drop_zone_dragging_over,
    drop_zone_rejected,
    /// The icon above the message: `text`, `size[0]` for its side and
    /// `glyph`.
    drop_zone_icon,
    /// `zui_widgets_views`' code view: `background`, `border`,
    /// `focus_ring`, `corner_radius`, `padding` and `text`.
    code_view,
    /// The column of line numbers: `text`, `border` for the line at its
    /// trailing edge and `padding`.
    code_view_gutter,
    /// A line: `text` and `size[1]` for its least height.
    code_view_line,
    /// The line the application is at: `background`.
    code_view_current_line,
    /// A highlighted line: `background` and `text`.
    code_view_highlight,
    /// An error's level tag: `background`, `corner_radius`, `padding` and
    /// `text`.
    code_view_level_error,
    /// Each level reads as `code_view_level_error`; `code_view_level_info` also
    /// tags debug lines.
    code_view_level_warning,
    code_view_level_info,
    /// `zui_widgets_views`' sparkline's line: `background` and `size[0]`
    /// for its thickness.
    sparkline_line,
    /// The area beneath the line: `background`.
    sparkline_area,
    /// The dot at the last value: `background`, `border` for its ring,
    /// `corner_radius` and `size[0]` for its side with the ring.
    sparkline_endpoint,
    /// The dashed line at the baseline's value: `background`, `size[0]`
    /// for a dash's length, `size[1]` for its thickness and `gap` between
    /// dashes.
    sparkline_baseline,
    /// `zui_widgets_views`' chart's plot, which takes the pointer and the
    /// keyboard: `focus_ring` and `corner_radius`.
    chart_plot,
    /// A line of the grid at a round value: `background` and `size[1]` for
    /// its thickness.
    chart_grid,
    /// A value along the side or a point's name along the bottom: `text`
    /// and `gap` from the plot.
    chart_axis_label,
    /// The first series' bars and line: `background` and `size[0]` for its
    /// line's thickness.
    chart_series_1,
    /// Each series reads as `chart_series_1`.
    chart_series_2,
    chart_series_3,
    chart_series_4,
    chart_series_5,
    chart_series_6,
    /// The dot on a line at the point the tooltip shows: `border` for its
    /// ring, `corner_radius` and `size[0]` for its side with the ring; its
    /// series gives its fill.
    chart_point,
    /// A series' swatch in the tooltip and the legend: `corner_radius` and
    /// `size`.
    chart_tooltip_swatch,
    /// The legend beneath a chart of more than one series: `text` and
    /// `gap` between its entries.
    chart_legend,
    /// `zui_widgets_views`' timeline's track: `background`, `focus_ring`,
    /// `corner_radius` and `size[1]` for its height.
    timeline_track,
    /// A range along it: `background`, `border` and `corner_radius`.
    timeline_range,
    /// The playhead's line: `background` and `size[0]` for its thickness.
    timeline_playhead,
    /// The handle at the top of the playhead: `background`,
    /// `corner_radius` and `size[0]` for its side.
    timeline_playhead_handle,
    /// A tick beneath the track: `background`, `size[0]` for its
    /// thickness and `size[1]` for a major tick's length.
    timeline_tick,
    /// The time beside a major tick: `text`.
    timeline_tick_label,
    /// A marker on the track: `background`, `corner_radius` and `size[0]`
    /// for its side.
    timeline_marker,
    /// `zui_widgets_views`' node graph's canvas: `background`,
    /// `focus_ring` and `size[0]` for the grid's spacing at a zoom of 1.
    node_graph_canvas,
    /// A dot of the canvas's grid: `background`, `corner_radius` and
    /// `size[0]` for its side.
    node_graph_grid_dot,
    /// A node: `background`, `border`, `focus_ring`, `shadow`,
    /// `corner_radius`, `padding` and `size[1]` for the height of its
    /// title and of each row of ports, at a zoom of 1.
    node_graph_node,
    /// Read as `node_graph_node`.
    node_graph_node_selected,
    /// A node's title: `text`.
    node_graph_node_title,
    /// A port's name: `text`.
    node_graph_port_label,
    /// A port on a node's edge: `background`, `border` for its ring,
    /// `corner_radius` and `size[0]` for its side with the ring.
    node_graph_port,
    /// An edge between two ports: `background` and `size[0]` for its
    /// thickness.
    node_graph_edge,
    /// Read as `node_graph_edge`.
    node_graph_edge_selected,
    /// `zui_widgets_views`' minimap's frame: `background`, `focus_ring`,
    /// `shadow`, `corner_radius` and `size`.
    minimap,
    /// What the minimap draws of the content: `background`.
    minimap_item,
    /// The part of the content in view: `background`, `border` and
    /// `corner_radius`.
    minimap_viewport,
};

/// The parts only `zui_widgets_data` and `zui_reflect`'s inspector ask for;
/// their own tests cover them.
pub const data_parts = [_]Part{
    .table_header,
    .table_header_cell,
    .table_sort_ascending,
    .table_sort_descending,
    .table_row,
    .table_row_selected,
    .table_row_alternate,
    .table_cell_numeric,
    .table_resize_handle,
    .tree_row,
    .tree_row_selected,
    .tree_chevron_expanded,
    .tree_chevron_collapsed,
    .tree_guide,
    .split_divider,
    .split_divider_active,
    .toolbar,
    .toolbar_separator,
    .status_bar,
    .command_palette_scrim,
    .command_palette,
    .command_palette_result,
    .command_palette_result_selected,
    .command_palette_match,
    .command_palette_shortcut,
    .command_palette_heading,
    .property_row,
    .property_label,
    .property_changed,
    .color_plane,
    .color_gamut_edge,
    .color_hue_strip,
    .color_alpha_strip,
    .color_checker,
    .color_handle,
    .color_swatch,
    .color_swatch_selected,
    .calendar_header,
    .calendar_previous,
    .calendar_next,
    .calendar_weekday,
    .calendar_day,
    .calendar_today,
    .calendar_today_filled,
    .calendar_day_selected,
    .calendar_day_in_range,
    .calendar_day_outside,
    .time_field,
    .time_segment,
    .time_separator,
    .drop_zone,
    .drop_zone_dragging_over,
    .drop_zone_rejected,
    .drop_zone_icon,
};

/// The parts only `zui_widgets_views` asks for; its own tests cover them.
pub const views_parts = [_]Part{
    .code_view,
    .code_view_gutter,
    .code_view_line,
    .code_view_current_line,
    .code_view_highlight,
    .code_view_level_error,
    .code_view_level_warning,
    .code_view_level_info,
    .sparkline_line,
    .sparkline_area,
    .sparkline_endpoint,
    .sparkline_baseline,
    .chart_plot,
    .chart_grid,
    .chart_axis_label,
    .chart_series_1,
    .chart_series_2,
    .chart_series_3,
    .chart_series_4,
    .chart_series_5,
    .chart_series_6,
    .chart_point,
    .chart_tooltip_swatch,
    .chart_legend,
    .timeline_track,
    .timeline_range,
    .timeline_playhead,
    .timeline_playhead_handle,
    .timeline_tick,
    .timeline_tick_label,
    .timeline_marker,
    .node_graph_canvas,
    .node_graph_grid_dot,
    .node_graph_node,
    .node_graph_node_selected,
    .node_graph_node_title,
    .node_graph_port_label,
    .node_graph_port,
    .node_graph_edge,
    .node_graph_edge_selected,
    .minimap,
    .minimap_item,
    .minimap_viewport,
};

/// How a widget moves a value it draws toward the skin's next one.
pub const Motion = union(enum) {
    none,
    tween: zui.motion.TweenOptions,
    spring: zui.motion.SpringOptions,
};

/// What a skin's `zuiStyle` returns for one `Part` in one state; a part reads
/// only the fields its `Part` tag lists.
pub fn Style(comptime Ui: type) type {
    return struct {
        background: ?Ui.Color = null,
        /// How far a panel or a bar blurs what lies beneath it, tinted by
        /// `background`; 0 does not blur.
        backdrop_blur_radius: f32 = 0,
        border: ?Ui.Border = null,
        /// Replaces `border` while the element has keyboard focus, even when
        /// hovered or pressed.
        focus_ring: ?Ui.Border = null,
        corner_radius: zui.CornerRadius = .zero,
        corner_shape: zui.CornerShape = .round,
        /// Where the context nests corners, `.lead = .children` on a
        /// container or a popup, whose corners then enclose its children,
        /// and `.painted_at_rest = false` on a part painted only in some
        /// state, which leads no corner. A widget passes it on to its
        /// element's decoration.
        nested_corners: @FieldType(Ui.Decoration, "nested_corners") = (Ui.Decoration{}).nested_corners,
        shadow: ?Ui.Shadow = null,
        /// Always laid out on one line.
        text: Ui.TextStyle = .{},
        size: [2]f32 = .{ 0, 0 },
        /// The least width and height the pointer hits the part across,
        /// grown about it without changing its size or its layout.
        hit_size: [2]f32 = .{ 0, 0 },
        padding: zui.Edges = .zero,
        gap: f32 = 0,
        /// An indicator's text, such as a dropdown's arrow.
        glyph: []const u8 = "",
        /// The `z` an overlay takes: a popup's backdrop this one and its panel
        /// the next, in the context it opens in; a scrim, a dialog, a toast or
        /// a tooltip this one in the root's.
        layer: i16 = 0,
        /// Scales the part about its center, where the context draws
        /// transforms.
        scale: f32 = 1,
        motion: Motion = .none,
        /// How a leaving part fades, where the context keeps exit ghosts; null
        /// leaves at once.
        exit: ?zui.Exit = null,

        /// The blur a panel or a bar draws beneath itself; null where it does
        /// not blur.
        pub fn backdropBlur(style: @This()) ?Ui.BackdropBlur {
            if (Ui.limits.max_effects == 0 or !(style.backdrop_blur_radius > 0)) return null;
            return .{ .radius = style.backdrop_blur_radius, .tint = style.background orelse return null };
        }

        /// Null where `backdropBlur` draws the background.
        pub fn backgroundOverBackdrop(style: @This()) ?Ui.Color {
            return if (style.backdropBlur() != null) null else style.background;
        }
    };
}

/// Fails to compile unless `Skin` implements the skin contract for `Ui`:
/// a struct declaring
///
/// ```zig
/// pub fn zuiStyle(skin: *const Skin, part: zui_widgets.Part, state: zui.WidgetState, environment: *const zui.Environment) zui_widgets.Style(Ui)
/// ```
///
/// and, to draw icons, optionally
///
/// ```zig
/// pub fn zuiIcon(skin: *const Skin, name: zui.design.Icon) ?zui.design.IconGlyph
/// ```
///
/// and no other `zui`-prefixed declaration. A skin without `zuiIcon`, or one
/// returning null, has no icon font.
pub fn expectSkin(comptime Ui: type, comptime Skin: type) void {
    const name = @typeName(Skin);
    if (@typeInfo(Skin) != .@"struct") @compileError("zui_widgets: a skin must be a struct type, got " ++ name);
    for (@typeInfo(Skin).@"struct".decls) |declaration| {
        const known = std.mem.eql(u8, declaration.name, "zuiStyle") or std.mem.eql(u8, declaration.name, "zuiIcon");
        if (std.mem.startsWith(u8, declaration.name, "zui") and !known)
            @compileError("zui_widgets: " ++ name ++ " declares unknown `" ++ declaration.name ++ "`");
    }
    if (!@hasDecl(Skin, "zuiStyle")) @compileError("zui_widgets: " ++ name ++ " does not implement the skin contract: missing `zuiStyle`");
    const Expected = fn (*const Skin, Part, zui.WidgetState, *const zui.Environment) Style(Ui);
    const Found = @TypeOf(Skin.zuiStyle);
    if (Found != Expected) @compileError("zui_widgets: " ++ name ++ ".zuiStyle must be fn (*const " ++ name ++
        ", zui_widgets.Part, zui.WidgetState, *const zui.Environment) zui_widgets.Style(Ui), found " ++ @typeName(Found));
    if (@hasDecl(Skin, "zuiIcon")) {
        const FoundIcon = @TypeOf(Skin.zuiIcon);
        if (FoundIcon != fn (*const Skin, zui.design.Icon) ?zui.design.IconGlyph) @compileError("zui_widgets: " ++ name ++
            ".zuiIcon must be fn (*const " ++ name ++ ", zui.design.Icon) ?zui.design.IconGlyph, found " ++ @typeName(FoundIcon));
    }
}

/// zui's own skin, every part styled from `tokens`, which the application
/// resolves again when a preference changes.
///
/// ```zig
/// var tokens: zui.design.Tokens(Ui, void) = .{};
/// _ = zui_design.resolve(zui_design.default, .from(ui.environment(), choices), &tokens);
/// const widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)) = .{ .skin = .{ .tokens = &tokens } };
/// ```
pub fn DesignSkin(comptime Ui: type) type {
    return DesignSkinWith(Ui, void);
}

/// `DesignSkin` over tokens with the application's own `ExtraRoles`.
pub fn DesignSkinWith(comptime Ui: type, comptime ExtraRoles: type) type {
    return struct {
        const Skin = @This();

        tokens: *const zui.design.Tokens(Ui, ExtraRoles),
        /// Draws one surface behind the whole window, for a root that paints
        /// the design's translucent chrome over the system's material: a
        /// toolbar and a status bar draw no surface or line of their own, and
        /// a card and a group box let the window through.
        ///
        /// ```zig
        /// const widgets: Widgets = .{ .skin = .{ .tokens = &app.tokens, .on_window_material = ui.environment().system_material } };
        /// ui.open(.{ .layout = .{ .sizing = .grow_both }, .decoration = .{ .background = app.tokens.colors.get(.idle).get(.surface_chrome) } });
        /// ```
        on_window_material: bool = false,

        /// What a card in `surface` is drawn in: the role's color, or on the
        /// window's material a translucent one that stands as far from what is
        /// beneath it as `surface` does from the page.
        pub fn cardSurface(skin: *const Skin, surface: zui.design.ColorRole) Ui.Color {
            const colors = skin.tokens.colors.getPtrConst(.idle);
            if (!skin.on_window_material) return colors.get(surface);
            return translucentStep(colors.get(.background), colors.get(surface), leastCardAlphaOver(colors.get(.surface_chrome)));
        }

        pub fn zuiIcon(skin: *const Skin, name: zui.design.Icon) ?zui.design.IconGlyph {
            return skin.tokens.icon(name);
        }

        pub fn zuiStyle(skin: *const Skin, part: Part, state: zui.WidgetState, environment: *const zui.Environment) Style(Ui) {
            const tokens = skin.tokens;
            const medium_height = tokens.control_heights.get(.medium);
            const small_icon = tokens.icon_sizes.get(.small);
            return switch (part) {
                .label => skin.styled(.label, state),
                .muted_label => skin.styled(.muted_label, state),
                .label_accent => skin.styled(.label_accent, state),
                .label_display => skin.styled(.label_display, state),
                .label_headline => skin.styled(.label_headline, state),
                .label_title => skin.styled(.label_title, state),
                .label_body_strong => skin.styled(.label_body_strong, state),
                .label_label => skin.styled(.label_label, state),
                .label_label_strong => skin.styled(.label_label_strong, state),
                .label_caption => skin.styled(.label_caption, state),
                .label_code => skin.styled(.label_code, state),
                .label_numeric => skin.styled(.label_numeric, state),
                .row_label => sized(skin.styled(.row_label, state), .{ label_column_width * tokens.text_padding_scale, 0 }),
                .row_description => skin.styled(.row_description, state),
                .disclosure => sized(skin.styled(.disclosure, state), .{ 0, medium_height }),
                .disclosure_expanded, .disclosure_collapsed => chevron: {
                    var chevron = sized(withGlyph(skin.styled(.disclosure_indicator, state), if (part == .disclosure_expanded) "v" else ">"), .{ small_icon, 0 });
                    chevron.motion = .{ .tween = tokens.motion.disclosure };
                    break :chevron chevron;
                },
                .control_small => skin.controlOfSize(.control_small, .small, state),
                .control_medium => skin.controlOfSize(.control_medium, .medium, state),
                .control_large => skin.controlOfSize(.control_large, .large, state),
                .button => skin.button(.button, state),
                .button_secondary => skin.button(.button_secondary, state),
                .button_tonal => skin.button(.button_tonal, state),
                .button_tertiary => skin.button(.button_tertiary, state),
                .button_danger => skin.button(.button_danger, state),
                .checkbox => sized(skin.styled(.checkbox, state), .{ zui.design.pointer_floor, tokens.control_heights.get(.small) }),
                .checkbox_box => skin.checkboxBox(.checkbox_box, state),
                .checkbox_box_checked => skin.checkboxBox(.checkbox_box_checked, state),
                .checkbox_mark => mark: {
                    const box_side = skin.checkboxSide();
                    const side = box_side - 2 * @round(box_side * check_mark_inset_share);
                    var check = sized(withGlyph(skin.styled(.checkbox_mark, state), check_glyph), .{ side, side });
                    check.text.size = side;
                    check.text.line_height = side;
                    check.motion = .{ .tween = tokens.motion.check };
                    break :mark check;
                },
                .slider => .{ .size = .{ 0, medium_height } },
                .slider_filled => sized(skin.styled(.slider_filled, state), .{ 0, slider_track_thickness }),
                .slider_empty => sized(skin.styled(.slider_empty, state), .{ 0, slider_track_thickness }),
                .slider_thumb => thumb: {
                    var thumb = sized(skin.styled(.slider_thumb, state), @splat(slider_thumb_side));
                    if (thumb.border) |*border| border.widths = .all(slider_thumb_border_in_state_outlines * tokens.state_outline_width);
                    break :thumb thumb;
                },
                .slider_bubble => bubble: {
                    var bubble = skin.styled(.slider_bubble, state);
                    bubble.gap = slider_bubble_offset;
                    break :bubble bubble;
                },
                .slider_tick_filled => skin.sliderTick(.slider_tick_filled, state),
                .slider_tick_empty => skin.sliderTick(.slider_tick_empty, state),
                .text_field => sized(skin.styled(.text_field, state), .{ 0, medium_height }),
                .text_field_error => field: {
                    var field = sized(skin.styled(.text_field_error, state), .{ 0, medium_height });
                    if (field.border) |*border| border.widths = .all(text_field_error_border_in_state_outlines * tokens.state_outline_width);
                    break :field field;
                },
                .text_field_placeholder => skin.styled(.text_field_placeholder, state),
                .text_field_caret => sized(skin.styled(.text_field_caret, state), .{ caret_width, 0 }),
                .text_field_label => skin.styled(.text_field_label, state),
                .text_field_help => skin.styled(.text_field_help, state),
                .text_field_error_message => skin.styled(.text_field_error_message, state),
                .text_field_error_icon => sized(skin.styled(.text_field_error_icon, state), .{ error_icon_side, 0 }),
                .text_field_icon => sized(skin.styled(.text_field_icon, state), .{ small_icon, 0 }),
                .text_field_trailing => skin.styled(.text_field_trailing, state),
                .dropdown => sized(skin.styled(.dropdown, state), .{ 0, medium_height }),
                .dropdown_indicator => sized(withGlyph(skin.styled(.dropdown_indicator, state), "v"), .{ small_icon, 0 }),
                .dropdown_popup => panel: {
                    var panel = skin.lifted(.dropdown_popup, state, .floating);
                    panel.motion = .{ .tween = tokens.motion.popover_enter };
                    break :panel panel;
                },
                .dropdown_option => option: {
                    var option = skin.listItem(.dropdown_option, state, .dropdown_popup);
                    option.motion = .{ .spring = tokens.motion.reorder };
                    break :option option;
                },
                .dropdown_option_selected => skin.listItem(.dropdown_option_selected, state, .dropdown_popup),
                .dropdown_check => sized(skin.styled(.dropdown_check, state), .{ small_icon, 0 }),
                .card => card: {
                    var card = skin.raised(.card, state, if (state == .hovered) .floating else .raised);
                    card.motion = .{ .tween = tokens.motion.press };
                    if (state == .pressed) card.scale = card_pressed_scale;
                    break :card card;
                },
                .card_title => skin.styled(.card_title, state),
                .card_body => skin.styled(.card_body, state),
                .divider => sized(skin.styled(.divider, state), .{ tokens.outline_width, 0 }),
                .divider_label => skin.styled(.divider_label, state),
                .scroll_area => skin.styled(.scroll_area, state),
                .scroll_track => sized(skin.styled(.scroll_track, state), .{ scroll_strip_width, 0 }),
                .scroll_thumb => skin.scrollThumb(state),
                .scroll_handle => skin.scrollHandle(state),
                .scroll_tick => sized(skin.styled(.scroll_tick, state), .{ if (state == .hovered) scroll_tick_width + 2 else scroll_tick_width, scroll_tick_thickness }),
                .scroll_edge_fade => sized(skin.styled(.scroll_edge_fade, state), .{ 0, scroll_edge_fade_depth }),
                .scroll_edge_fade_raised => sized(skin.styled(.scroll_edge_fade_raised, state), .{ 0, scroll_edge_fade_depth }),
                .group_box_title => skin.styled(.group_box_title, state),
                .group_box_body => skin.raised(.group_box_body, state, .raised),
                .group_box_description => skin.styled(.group_box_description, state),
                .tabs => bar: {
                    var bar = skin.styled(.tabs, state);
                    if (bar.border) |*border| border.widths = .{ .bottom = tokens.outline_width };
                    break :bar bar;
                },
                .tab => sized(skin.styled(.tab, state), .{ 0, medium_height }),
                .tab_selected => sized(skin.styled(.tab_selected, state), .{ 0, medium_height }),
                .tab_indicator => indicator: {
                    var indicator = sized(skin.styled(.tab_indicator, state), .{ 0, tab_indicator_thickness });
                    indicator.motion = .{ .spring = tokens.motion.toggle };
                    break :indicator indicator;
                },
                .tabs_groove => sized(skin.styled(.tabs_groove, state), .{ 0, medium_height }),
                .tab_pill => sized(skin.styled(.tab_pill, state), .{ 0, skin.pillHeight() }),
                .tab_pill_selected => sized(skin.styled(.tab_pill_selected, state), .{ 0, skin.pillHeight() }),
                .tab_pill_thumb => thumb: {
                    var thumb = sized(skin.raised(.tab_pill_thumb, state, .raised), .{ 0, skin.pillHeight() });
                    thumb.corner_radius = skin.nestedInGroove();
                    thumb.motion = .{ .spring = tokens.motion.toggle };
                    break :thumb thumb;
                },
                .navigation_list => skin.styled(.navigation_list, state),
                .navigation_item => sized(skin.styled(.navigation_item, state), .{ 0, medium_height }),
                .navigation_item_selected => sized(skin.styled(.navigation_item_selected, state), .{ 0, medium_height }),
                .navigation_heading => skin.styled(.navigation_heading, state),
                .navigation_count => skin.styled(.navigation_count, state),
                .navigation_count_selected => skin.styled(.navigation_count_selected, state),
                .crumb => sized(skin.styled(.crumb, state), .{ 0, tokens.control_heights.get(.small) }),
                .crumb_current => sized(skin.styled(.crumb_current, state), .{ 0, tokens.control_heights.get(.small) }),
                .crumb_separator => withGlyph(skin.styled(.crumb_separator, state), "›"),
                .radio_group => skin.styled(.radio_group, state),
                .radio_group_horizontal => skin.styled(.radio_group_horizontal, state),
                .radio => sized(skin.styled(.radio, state), .{ zui.design.pointer_floor, tokens.control_heights.get(.small) }),
                .radio_circle => skin.radioCircle(.radio_circle, skin.checkboxBorderWidth(), state),
                .radio_circle_selected => skin.radioCircle(.radio_circle_selected, skin.checkboxBorderWidth() + radio_mark_ring_widening, state),
                .segmented => sized(skin.styled(.segmented, state), .{ 0, medium_height }),
                .segment => sized(skin.styled(.segment, state), .{ 0, skin.pillHeight() }),
                .segment_selected => sized(skin.styled(.segment_selected, state), .{ 0, skin.pillHeight() }),
                .segmented_thumb => thumb: {
                    var thumb = sized(skin.raised(.segmented_thumb, state, .raised), .{ 0, skin.pillHeight() });
                    thumb.corner_radius = skin.nestedInGroove();
                    thumb.motion = .{ .spring = tokens.motion.toggle };
                    break :thumb thumb;
                },
                .segmented_separator => sized(skin.styled(.segmented_separator, state), .{ tokens.outline_width, segmented_separator_share }),
                .number_stepper => sized(skin.styled(.number_stepper, state), .{ 0, medium_height }),
                .number_stepper_value => skin.styled(.number_stepper_value, state),
                .number_stepper_unit => skin.styled(.number_stepper_unit, state),
                .number_stepper_decrement => sized(withGlyph(skin.styled(.number_stepper_decrement, state), "-"), .{ small_icon, medium_height }),
                .number_stepper_increment => sized(withGlyph(skin.styled(.number_stepper_increment, state), "+"), .{ small_icon, medium_height }),
                .search_field => sized(skin.styled(.search_field, state), .{ 0, medium_height }),
                .search_field_icon => sized(skin.styled(.search_field_icon, state), .{ small_icon, 0 }),
                .search_field_shortcut => skin.styled(.search_field_shortcut, state),
                .search_field_clear => sized(withGlyph(skin.styled(.search_field_clear, state), "×"), .{ small_icon, tokens.control_heights.get(.small) }),
                .icon_button => skin.button(.icon_button, state),
                .icon_button_filled => skin.button(.icon_button_filled, state),
                .icon_button_tonal => skin.button(.icon_button_tonal, state),
                .link => sized(skin.styled(.link, state), @splat(zui.design.pointer_floor)),
                .link_underline => underline: {
                    var underline = sized(skin.styled(.link_underline, state), .{ 0, link_underline_thickness });
                    const hovered = state == .hovered or state == .pressed;
                    if (!hovered) if (underline.background) |line| {
                        underline.background = faded(line, link_underline_resting_share);
                    };
                    break :underline underline;
                },
                .chip => sized(skin.styled(.chip, state), .{ 0, tokens.control_heights.get(.small) }),
                .chip_selected => sized(skin.styled(.chip_selected, state), .{ 0, tokens.control_heights.get(.small) }),
                .chip_check => check: {
                    var check = sized(skin.styled(.chip_check, state), .{ small_icon, 0 });
                    check.motion = .{ .tween = tokens.motion.check };
                    break :check check;
                },
                .chip_icon => sized(skin.styled(.chip_icon, state), .{ small_icon, 0 }),
                .chip_close => sized(withGlyph(skin.styled(.chip_close, state), "×"), .{ small_icon, zui.design.pointer_floor }),
                .toggle => sized(skin.styled(.toggle, state), .{ 0, tokens.control_heights.get(.small) }),
                .toggle_track => skin.toggleTrack(.toggle_track, state),
                .toggle_track_on => skin.toggleTrack(.toggle_track_on, state),
                .toggle_thumb => skin.toggleThumb(.toggle_thumb, state),
                .toggle_thumb_on => skin.toggleThumb(.toggle_thumb_on, state),
                .tooltip => bubble: {
                    var bubble = sized(skin.styled(.tooltip, state), .{ tooltip_greatest_width, 0 });
                    bubble.shadow = tokens.elevations.get(.floating).shadow;
                    bubble.layer = tooltip_layer;
                    bubble.motion = .{ .tween = tokens.motion.popover_enter };
                    bubble.exit = exitThrough(tokens.motion.popover_exit);
                    break :bubble bubble;
                },
                .tooltip_shortcut => skin.styled(.tooltip_shortcut, state),
                .menu => panel: {
                    var panel = sized(skin.lifted(.menu, state, .floating), .{ menu_least_width, menu_greatest_width });
                    panel.motion = .{ .tween = tokens.motion.popover_enter };
                    panel.exit = exitThrough(tokens.motion.popover_exit);
                    break :panel panel;
                },
                .menu_item => skin.listItem(.menu_item, state, .menu),
                .menu_item_danger => skin.listItem(.menu_item_danger, state, .menu),
                .menu_icon => sized(skin.styled(.menu_icon, state), .{ small_icon, 0 }),
                .menu_shortcut => skin.styled(.menu_shortcut, state),
                .menu_check => sized(withGlyph(skin.styled(.menu_check, state), "•"), .{ small_icon, 0 }),
                .menu_separator => sized(skin.styled(.menu_separator, state), .{ 0, tokens.outline_width }),
                .menu_section => skin.styled(.menu_section, state),
                .popover => panel: {
                    var panel = sized(skin.lifted(.popover, state, .floating), .{ popover_greatest_width, 0 });
                    panel.motion = .{ .tween = tokens.motion.popover_enter };
                    panel.exit = exitThrough(tokens.motion.popover_exit);
                    break :panel panel;
                },
                .dialog_scrim => scrim: {
                    var scrim = skin.styled(.dialog_scrim, state);
                    scrim.layer = dialog_layer;
                    scrim.motion = .{ .tween = tokens.motion.dialog_enter };
                    scrim.exit = exitThrough(tokens.motion.dialog_exit);
                    break :scrim scrim;
                },
                .dialog => panel: {
                    var panel = sized(skin.lifted(.dialog, state, .modal), .{ dialog_greatest_width, 0 });
                    panel.layer = dialog_layer;
                    panel.motion = .{ .tween = tokens.motion.dialog_enter };
                    panel.exit = exitThrough(tokens.motion.dialog_exit);
                    break :panel panel;
                },
                .dialog_title => skin.styled(.dialog_title, state),
                .dialog_description => skin.styled(.dialog_description, state),
                .dialog_actions => skin.styled(.dialog_actions, state),
                .dialog_close => sized(withGlyph(skin.styled(.dialog_close, state), "×"), .{ small_icon, tokens.control_heights.get(.small) }),
                .toast_stack => stack: {
                    var stack = skin.styled(.toast_stack, state);
                    stack.layer = toast_layer;
                    break :stack stack;
                },
                .toast => toast: {
                    var toast = sized(skin.styled(.toast, state), .{ toast_greatest_width, 0 });
                    toast.shadow = tokens.elevations.get(.modal).shadow;
                    toast.scale = toast_tucked_scale;
                    toast.motion = .{ .spring = tokens.motion.toast_enter };
                    toast.exit = exitThrough(tokens.motion.toast_exit);
                    break :toast toast;
                },
                .toast_action => sized(skin.styled(.toast_action, state), .{ 0, zui.design.pointer_floor }),
                .toast_action_underline => underline: {
                    var underline = sized(skin.styled(.toast_action_underline, state), .{ 0, link_underline_thickness });
                    const hovered = state == .hovered or state == .pressed;
                    if (!hovered) if (underline.background) |line| {
                        underline.background = faded(line, link_underline_resting_share);
                    };
                    break :underline underline;
                },
                .toast_icon => sized(skin.styled(.toast_icon, state), .{ tokens.icon_sizes.get(.medium), 0 }),
                .toast_icon_success => sized(skin.styled(.toast_icon_success, state), .{ tokens.icon_sizes.get(.medium), 0 }),
                .toast_icon_danger => sized(skin.styled(.toast_icon_danger, state), .{ tokens.icon_sizes.get(.medium), 0 }),
                .banner => skin.styled(.banner, state),
                .banner_success => skin.styled(.banner_success, state),
                .banner_warning => skin.styled(.banner_warning, state),
                .banner_danger => skin.styled(.banner_danger, state),
                .banner_title => skin.styled(.label_body_strong, state),
                .banner_icon => .{ .size = .{ tokens.icon_sizes.get(.medium), 0 } },
                .banner_action => sized(skin.styled(.banner_action, state), .{ 0, zui.design.pointer_floor }),
                .banner_close => sized(withGlyph(skin.styled(.banner_close, state), "×"), .{ small_icon, zui.design.pointer_floor }),
                .badge => skin.badge(.badge, state),
                .badge_accent => skin.badge(.badge_accent, state),
                .badge_success => skin.badge(.badge_success, state),
                .badge_warning => skin.badge(.badge_warning, state),
                .badge_danger => skin.badge(.badge_danger, state),
                .badge_dot => skin.ringed(sized(skin.styled(.badge_dot, state), @splat(badge_dot_side + 2 * skin.surfaceRingWidth()))),
                .badge_dot_accent => skin.ringed(sized(skin.styled(.badge_dot_accent, state), @splat(badge_dot_side + 2 * skin.surfaceRingWidth()))),
                .badge_dot_success => skin.ringed(sized(skin.styled(.badge_dot_success, state), @splat(badge_dot_side + 2 * skin.surfaceRingWidth()))),
                .badge_dot_warning => skin.ringed(sized(skin.styled(.badge_dot_warning, state), @splat(badge_dot_side + 2 * skin.surfaceRingWidth()))),
                .badge_dot_danger => skin.ringed(sized(skin.styled(.badge_dot_danger, state), @splat(badge_dot_side + 2 * skin.surfaceRingWidth()))),
                .readout => skin.styled(.readout, state),
                .readout_unit => skin.styled(.readout_unit, state),
                .spinner_track => skin.styled(.spinner_track, state),
                .spinner_arc => skin.styled(.spinner_arc, state),
                .skeleton_line => line: {
                    var line = skin.styled(.skeleton_line, state);
                    line.corner_radius = .all(skeleton_line_corner_radius);
                    break :line line;
                },
                .skeleton_block => skin.styled(.skeleton_block, state),
                .skeleton_circle => skin.styled(.skeleton_circle, state),
                .skeleton_shimmer => shimmer: {
                    var shimmer = sized(skin.styled(.skeleton_shimmer, state), .{ shimmer_share, 0 });
                    if (shimmer.background) |color| shimmer.background = faded(color, shimmer_alpha);
                    break :shimmer shimmer;
                },
                .empty_state => skin.styled(.empty_state, state),
                .empty_state_illustration => sized(skin.styled(.empty_state_illustration, state), @splat(empty_state_illustration_side)),
                .empty_state_icon => sized(skin.styled(.empty_state_icon, state), .{ empty_state_icon_side, 0 }),
                .empty_state_title => skin.styled(.empty_state_title, state),
                .empty_state_message => sized(skin.styled(.empty_state_message, state), .{ empty_state_measure_characters * average_character_share * tokens.text_styles.get(.body).size, 0 }),
                .avatar_small => sized(skin.styled(.avatar_small, state), .{ avatar_sides.get(.small), 0 }),
                .avatar_medium => sized(skin.styled(.avatar_medium, state), .{ avatar_sides.get(.medium), 0 }),
                .avatar_large => sized(skin.styled(.avatar_large, state), .{ avatar_sides.get(.large), 0 }),
                .avatar_xlarge => sized(skin.styled(.avatar_xlarge, state), .{ avatar_sides.get(.xlarge), 0 }),
                inline .avatar_blue, .avatar_violet, .avatar_rose, .avatar_coral, .avatar_amber, .avatar_green, .avatar_teal, .avatar_graphite => |category_part| skin.categoryAvatar(comptime categoryOfAvatar(category_part)),
                .avatar_overflow => skin.styled(.avatar_overflow, state),
                .avatar_stack => skin.ringed(skin.styled(.avatar_stack, state)),
                .avatar_presence_online => skin.ringed(skin.styled(.avatar_presence_online, state)),
                .avatar_presence_away => skin.ringed(skin.styled(.avatar_presence_away, state)),
                .avatar_presence_offline => skin.ringed(skin.styled(.avatar_presence_offline, state)),
                .progress_track => sized(skin.styled(.progress_track, state), .{ 0, progress_track_thickness }),
                .progress_fill => fill: {
                    var fill = skin.styled(.progress_fill, state);
                    fill.motion = .{ .tween = progress_motion };
                    break :fill fill;
                },
                .async_image => frame: {
                    var frame = skin.styled(.async_image, state);
                    frame.motion = .{ .tween = image_fade_in };
                    break :frame frame;
                },
                .async_image_failed => sized(withGlyph(skin.styled(.async_image_failed, state), "!"), .{ tokens.icon_sizes.get(.medium), 0 }),
                .table_header => header: {
                    var header = sized(skin.styled(.table_header, state), .{ 0, medium_height });
                    if (header.border) |*border| border.widths = .{ .bottom = tokens.outline_width };
                    break :header header;
                },
                .table_header_cell => skin.styled(.table_header_cell, state),
                .table_sort_ascending => sized(withGlyph(skin.styled(.table_sort_indicator, state), "^"), .{ small_icon, 0 }),
                .table_sort_descending => sized(withGlyph(skin.styled(.table_sort_indicator, state), "v"), .{ small_icon, 0 }),
                .table_row => skin.tableRow(.table_row, state),
                .table_row_selected => skin.tableRow(.table_row_selected, state),
                .table_row_alternate => skin.tableRow(.table_row_alternate, state),
                .table_cell_numeric => skin.styled(.table_cell_numeric, state),
                .table_resize_handle => sized(skin.styled(.table_resize_handle, state), .{ @max(resize_hit_width, tokens.target_floors.get(.pointer)), tokens.state_outline_width }),
                .tree_row => skin.treeRow(.tree_row, state),
                .tree_row_selected => skin.treeRow(.tree_row_selected, state),
                .tree_chevron_expanded, .tree_chevron_collapsed => chevron: {
                    var chevron = sized(withGlyph(skin.styled(.tree_chevron, state), if (part == .tree_chevron_expanded) "v" else ">"), .{ small_icon, 0 });
                    chevron.motion = .{ .tween = tokens.motion.disclosure };
                    break :chevron chevron;
                },
                .tree_guide => sized(skin.styled(.tree_guide, state), .{ tokens.outline_width, 0 }),
                .split_divider => sized(skin.styled(.split_divider, state), .{ tokens.outline_width, @max(resize_hit_width, tokens.target_floors.get(.pointer)) }),
                .split_divider_active => sized(skin.styled(.split_divider_active, state), .{ split_divider_active_in_state_outlines * tokens.state_outline_width, @max(resize_hit_width, tokens.target_floors.get(.pointer)) }),
                .toolbar => bar: {
                    var bar = sized(skin.styled(.toolbar, state), .{ 0, tokens.control_heights.get(.large) });
                    if (bar.border) |*border| border.widths = .{ .bottom = tokens.outline_width };
                    bar.backdrop_blur_radius = skin.chromeBlurRadius(environment);
                    break :bar if (skin.on_window_material) withoutSurface(bar) else bar;
                },
                .toolbar_separator => sized(skin.styled(.toolbar_separator, state), .{ tokens.outline_width, toolbar_separator_length }),
                .status_bar => bar: {
                    var bar = sized(skin.styled(.status_bar, state), .{ 0, status_bar_height });
                    if (bar.border) |*border| border.widths = .{ .top = tokens.outline_width };
                    bar.backdrop_blur_radius = skin.chromeBlurRadius(environment);
                    break :bar if (skin.on_window_material) withoutSurface(bar) else bar;
                },
                .command_palette_scrim => scrim: {
                    var scrim = skin.styled(.command_palette_scrim, state);
                    if (scrim.background) |color| scrim.background = faded(color, command_palette_scrim_share);
                    scrim.layer = command_palette_layer;
                    scrim.motion = .{ .tween = tokens.motion.dialog_enter };
                    scrim.exit = exitThrough(tokens.motion.dialog_exit);
                    break :scrim scrim;
                },
                .command_palette => panel: {
                    var panel = sized(skin.lifted(.command_palette, state, .topmost), .{ command_palette_greatest_width, 0 });
                    panel.layer = command_palette_layer;
                    panel.motion = .{ .tween = tokens.motion.dialog_enter };
                    panel.exit = exitThrough(tokens.motion.dialog_exit);
                    break :panel panel;
                },
                .command_palette_result => skin.listItem(.command_palette_result, state, .command_palette),
                .command_palette_result_selected => skin.listItem(.command_palette_result_selected, state, .command_palette),
                .command_palette_match => skin.styled(.command_palette_match, state),
                .command_palette_shortcut => skin.styled(.command_palette_shortcut, state),
                .command_palette_heading => skin.styled(.command_palette_heading, state),
                .property_row => sized(skin.styled(.property_row, state), .{ property_label_least_width, medium_height }),
                .property_label => skin.styled(.property_label, state),
                .property_changed => sized(skin.styled(.property_changed, state), @splat(property_changed_side)),
                .color_plane => sized(skin.styled(.color_plane, state), .{ color_plane_width, color_plane_height }),
                .color_gamut_edge => sized(skin.styled(.color_gamut_edge, state), .{ data_guide_thickness, 0 }),
                .color_hue_strip => skin.colorStrip(.color_hue_strip, state),
                .color_alpha_strip => skin.colorStrip(.color_alpha_strip, state),
                .color_checker => sized(skin.styled(.color_checker, state), @splat(color_checker_side)),
                .color_handle => handle: {
                    var handle = sized(skin.styled(.color_handle, state), @splat(color_handle_side));
                    handle.border = .{ .color = Ui.Color.white, .widths = .all(color_handle_border_in_state_outlines * tokens.state_outline_width) };
                    handle.shadow = .{ .color = faded(tokens.colors.get(.idle).get(.shadow), color_handle_ring_share), .spread = tokens.state_outline_width };
                    break :handle handle;
                },
                .color_swatch => sized(skin.styled(.color_swatch, state), @splat(color_swatch_side)),
                .color_swatch_selected => swatch: {
                    var swatch = sized(skin.styled(.color_swatch_selected, state), @splat(color_swatch_side));
                    if (swatch.border) |*border| {
                        border.widths = .all(tokens.focus_ring_width);
                        border.offset = if (swatch.focus_ring) |ring| ring.offset else 0;
                    }
                    break :swatch swatch;
                },
                .calendar_header => skin.styled(.calendar_header, state),
                .calendar_previous => sized(withGlyph(skin.styled(.calendar_navigation, state), "<"), .{ small_icon, tokens.control_heights.get(.small) }),
                .calendar_next => sized(withGlyph(skin.styled(.calendar_navigation, state), ">"), .{ small_icon, tokens.control_heights.get(.small) }),
                .calendar_weekday => sized(skin.styled(.calendar_weekday, state), .{ skin.calendarDaySide(), tokens.control_heights.get(.small) }),
                .calendar_day => sized(skin.styled(.calendar_day, state), @splat(skin.calendarDaySide())),
                .calendar_today => sized(skin.styled(.calendar_today, state), @splat(skin.calendarDaySide())),
                .calendar_today_filled => sized(skin.styled(.calendar_today_filled, state), @splat(skin.calendarDaySide())),
                .calendar_day_selected => sized(skin.styled(.calendar_day_selected, state), @splat(skin.calendarDaySide())),
                .calendar_day_in_range => sized(skin.styled(.calendar_day_in_range, state), @splat(skin.calendarDaySide())),
                .calendar_day_outside => sized(skin.styled(.calendar_day_outside, state), @splat(skin.calendarDaySide())),
                .time_field => sized(skin.styled(.time_field, state), .{ 0, medium_height }),
                .time_segment => sized(skin.styled(.time_segment, state), @splat(tokens.target_floors.get(.pointer))),
                .time_separator => skin.styled(.time_separator, state),
                .drop_zone => skin.dropZone(.drop_zone, state, drop_zone_border_in_state_outlines * tokens.state_outline_width, 1),
                .drop_zone_dragging_over => skin.dropZone(.drop_zone_dragging_over, state, drop_zone_active_border_in_state_outlines * tokens.state_outline_width, drop_zone_fill_share),
                .drop_zone_rejected => skin.dropZone(.drop_zone_rejected, state, drop_zone_active_border_in_state_outlines * tokens.state_outline_width, drop_zone_fill_share),
                .drop_zone_icon => sized(skin.styled(.drop_zone_icon, state), .{ tokens.icon_sizes.get(.large), 0 }),
                .code_view => skin.styled(.code_view, state),
                .code_view_gutter => gutter: {
                    var gutter = skin.styled(.code_view_gutter, state);
                    if (gutter.border) |*border| border.widths = .{ .right = tokens.outline_width };
                    break :gutter gutter;
                },
                .code_view_line => skin.styled(.code_view_line, state),
                .code_view_current_line => line: {
                    var line = skin.styled(.code_view_current_line, state);
                    if (line.background) |color| line.background = faded(color, code_view_current_line_share);
                    break :line line;
                },
                .code_view_highlight => skin.styled(.code_view_highlight, state),
                .code_view_level_error => skin.styled(.code_view_level_error, state),
                .code_view_level_warning => skin.styled(.code_view_level_warning, state),
                .code_view_level_info => skin.styled(.code_view_level_info, state),
                .sparkline_line => sized(skin.styled(.sparkline_line, state), .{ sparkline_stroke_width, 0 }),
                .sparkline_area => area: {
                    var area = skin.styled(.sparkline_area, state);
                    if (area.background) |color| area.background = faded(color, sparkline_area_share);
                    break :area area;
                },
                .sparkline_endpoint => skin.ringedDot(.sparkline_endpoint, state, sparkline_endpoint_side),
                .sparkline_baseline => baseline: {
                    var baseline = sized(skin.styled(.sparkline_baseline, state), .{ sparkline_dash_length, data_guide_thickness });
                    baseline.gap = sparkline_dash_gap;
                    break :baseline baseline;
                },
                .chart_plot => skin.styled(.chart_plot, state),
                .chart_grid => sized(skin.styled(.chart_grid, state), .{ 0, data_guide_thickness }),
                .chart_axis_label => skin.styled(.chart_axis_label, state),
                inline .chart_series_1, .chart_series_2, .chart_series_3, .chart_series_4, .chart_series_5, .chart_series_6 => |series_part| skin.seriesFill(comptime seriesIndexOf(series_part)),
                .chart_point => skin.ringedDot(.chart_point, state, chart_point_side),
                .chart_tooltip_swatch => sized(skin.styled(.chart_tooltip_swatch, state), @splat(chart_swatch_side)),
                .chart_legend => skin.styled(.chart_legend, state),
                .timeline_track => sized(skin.styled(.timeline_track, state), .{ 0, timeline_track_height }),
                .timeline_range => skin.styled(.timeline_range, state),
                .timeline_playhead => sized(skin.styled(.timeline_playhead, state), .{ timeline_playhead_width, 0 }),
                .timeline_playhead_handle => sized(skin.styled(.timeline_playhead_handle, state), @splat(timeline_handle_side)),
                .timeline_tick => sized(skin.styled(.timeline_tick, state), .{ data_guide_thickness, timeline_major_tick_length }),
                .timeline_tick_label => skin.styled(.timeline_tick_label, state),
                .timeline_marker => sized(skin.styled(.timeline_marker, state), @splat(timeline_marker_side)),
                .node_graph_canvas => sized(skin.styled(.node_graph_canvas, state), @splat(node_graph_grid_spacing)),
                .node_graph_grid_dot => sized(skin.styled(.node_graph_grid_dot, state), @splat(node_graph_dot_side)),
                .node_graph_node => skin.graphNode(.node_graph_node, state, .raised, tokens.outline_width),
                .node_graph_node_selected => skin.graphNode(.node_graph_node_selected, state, .floating, node_graph_selected_border_in_state_outlines * tokens.state_outline_width),
                .node_graph_node_title => skin.styled(.node_graph_node_title, state),
                .node_graph_port_label => skin.styled(.node_graph_port_label, state),
                .node_graph_port => skin.ringedDot(.node_graph_port, state, node_graph_port_side),
                .node_graph_edge => sized(skin.styled(.node_graph_edge, state), .{ node_graph_edge_width, 0 }),
                .node_graph_edge_selected => sized(skin.styled(.node_graph_edge_selected, state), .{ node_graph_edge_width, 0 }),
                .minimap => frame: {
                    var frame = sized(skin.styled(.minimap, state), .{ minimap_width, minimap_height });
                    frame.shadow = tokens.elevations.get(.raised).shadow;
                    break :frame frame;
                },
                .minimap_item => skin.styled(.minimap_item, state),
                .minimap_viewport => viewport: {
                    var viewport = skin.styled(.minimap_viewport, state);
                    if (viewport.background) |color| viewport.background = faded(color, minimap_viewport_share);
                    if (viewport.border) |*border| border.widths = .all(minimap_viewport_border_in_state_outlines * tokens.state_outline_width);
                    break :viewport viewport;
                },
            };
        }

        fn colorStrip(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            return sized(skin.styled(designed, state), .{ @max(color_strip_thickness, skin.tokens.target_floors.get(.pointer)), color_strip_thickness });
        }

        fn ringedDot(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState, side: f32) Style(Ui) {
            return skin.ringed(sized(skin.styled(designed, state), @splat(side + 2 * skin.surfaceRingWidth())));
        }

        fn seriesFill(skin: *const Skin, index: usize) Style(Ui) {
            const tokens = skin.tokens;
            const fill = if (index == 0) tokens.colors.get(.idle).get(.accent) else tokens.categories.get(chart_series_categories[index - 1]).fill;
            return .{ .background = fill, .size = .{ chart_line_width, 0 } };
        }

        fn seriesIndexOf(comptime part: Part) usize {
            return (std.fmt.parseInt(usize, @tagName(part)["chart_series_".len..], 10) catch unreachable) - 1;
        }

        fn graphNode(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState, elevation: zui.design.Elevation, border_width: f32) Style(Ui) {
            const tokens = skin.tokens;
            var node = sized(skin.styled(designed, state), .{ 0, tokens.control_heights.get(.small) });
            node.shadow = tokens.elevations.get(elevation).shadow;
            if (node.border) |*border| border.widths = .all(border_width);
            return node;
        }

        fn dropZone(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState, border_width: f32, fill_share: f32) Style(Ui) {
            var zone = skin.styled(designed, state);
            if (zone.border) |*border| border.widths = .all(border_width);
            if (fill_share < 1) if (zone.background) |color| {
                zone.background = faded(color, fill_share);
            };
            return zone;
        }

        fn tableRow(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            const tokens = skin.tokens;
            const compact = skin.heightBeforeGrowth(.small) == small_control_compact_height;
            var row = sized(skin.styled(designed, state), .{ 0, tokens.control_heights.get(if (compact) .medium else .large) });
            if (row.border) |*border| border.widths = .{ .bottom = tokens.outline_width };
            if (designed != .table_row_selected and state == .hovered) if (row.background) |color| {
                row.background = faded(color, table_row_hover_share);
            };
            return row;
        }

        fn treeRow(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            const tokens = skin.tokens;
            return sized(skin.styled(designed, state), .{ tokens.space(.l), tokens.control_heights.get(.medium) });
        }

        fn badge(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            return sized(skin.styled(designed, state), .{ 0, badge_least_height + (skin.heightBeforeGrowth(.small) - small_control_compact_height) / 2 });
        }

        fn categoryAvatar(skin: *const Skin, category: zui.design.Category) Style(Ui) {
            const tokens = skin.tokens;
            const colors = tokens.categories.get(category);
            var text_style = tokens.text_styles.get(.label_strong);
            text_style.color = colors.on_container;
            return .{
                .background = colors.container,
                .corner_radius = tokens.corner_radii.get(.indicator),
                .corner_shape = tokens.corner_shapes.get(.indicator),
                .text = text_style,
            };
        }

        fn categoryOfAvatar(comptime part: Part) zui.design.Category {
            return @field(zui.design.Category, @tagName(part)["avatar_".len..]);
        }

        fn ringed(skin: *const Skin, style: Style(Ui)) Style(Ui) {
            var with_ring = style;
            if (with_ring.border) |*border| border.widths = .all(skin.surfaceRingWidth());
            return with_ring;
        }

        fn surfaceRingWidth(skin: *const Skin) f32 {
            return surface_ring_in_outlines * skin.tokens.outline_width;
        }

        /// The system blurs its own material, so chrome over it draws only its
        /// tint.
        fn chromeBlurRadius(skin: *const Skin, environment: *const zui.Environment) f32 {
            return if (environment.system_material) 0 else skin.tokens.blurRadiusOf(.surface_chrome);
        }

        fn lifted(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState, elevation: zui.design.Elevation) Style(Ui) {
            const tokens = skin.tokens;
            const lift = tokens.elevations.get(elevation);
            var panel = skin.styled(designed, state);
            panel.background = tokens.colors.get(state).get(lift.surface);
            panel.backdrop_blur_radius = tokens.blurRadiusOf(lift.surface);
            panel.border = if (lift.rim) |rim| .{ .color = rim, .widths = .all(tokens.outline_width) } else null;
            panel.shadow = lift.shadow;
            panel.layer = popup_layer;
            return panel;
        }

        /// Takes its own role's radius, the target, and the list's shape, so
        /// the list can enclose it.
        fn listItem(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState, list: Designed.Part) Style(Ui) {
            var item = sized(skin.styled(designed, state), .{ skin.tokens.target_floors.get(.pointer), skin.tokens.control_heights.get(.medium) });
            item.corner_shape = skin.styled(list, .idle).corner_shape;
            return item;
        }

        fn exitThrough(tween: zui.motion.TweenOptions) zui.Exit {
            return .{ .seconds = tween.duration, .pace = tween.pace, .fade = switch (tween.easing) {
                .overshoot => .ease_out,
                inline else => |easing| @field(zui.ExitFade, @tagName(easing)),
            } };
        }

        fn sliderTick(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            const tick = skin.styled(designed, state);
            return .{ .background = tick.text.color, .corner_radius = tick.corner_radius, .corner_shape = tick.corner_shape, .size = @splat(slider_tick_side) };
        }

        fn radioCircle(skin: *const Skin, designed: Designed.Part, ring_width: f32, state: zui.WidgetState) Style(Ui) {
            const side = skin.checkboxSide();
            var circle = sized(skin.styled(designed, state), @splat(side));
            if (circle.border) |*border| border.widths = .all(ring_width);
            circle.motion = .{ .tween = skin.tokens.motion.check };
            return circle;
        }

        fn toggleTrack(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            const height = skin.toggleTrackHeight();
            var track = sized(skin.styled(designed, state), .{ 2 * height - 8, height });
            track.corner_radius = .all(height / 2);
            return track;
        }

        fn toggleThumb(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            const side = skin.toggleTrackHeight() - 2 * toggle_thumb_inset;
            var thumb = sized(skin.styled(designed, state), @splat(side));
            thumb.corner_radius = .all(side / 2);
            thumb.shadow = skin.tokens.elevations.get(.raised).shadow;
            thumb.gap = toggle_thumb_pressed_widening;
            thumb.motion = .{ .spring = skin.tokens.motion.toggle };
            return thumb;
        }

        fn toggleTrackHeight(skin: *const Skin) f32 {
            return skin.heightBeforeGrowth(.small) - 4;
        }

        /// The groove leads: it keeps the control's radius, which its
        /// thumb nests inside at a hair's gap.
        fn nestedInGroove(skin: *const Skin) zui.CornerRadius {
            const control = skin.tokens.corner_radii.get(.control);
            const lost = skin.tokens.space(.hair) * skin.tokens.corner_shapes.get(.control).radiusPerGap();
            return .{
                .top_left = @max(control.top_left - lost, 0),
                .top_right = @max(control.top_right - lost, 0),
                .bottom_left = @max(control.bottom_left - lost, 0),
                .bottom_right = @max(control.bottom_right - lost, 0),
            };
        }

        /// A state lifts or presses the part rather than tinting it, so muted
        /// text on it keeps its contrast.
        fn raised(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState, elevation: zui.design.Elevation) Style(Ui) {
            const tokens = skin.tokens;
            const resting = tokens.elevations.get(.raised);
            const lift = tokens.elevations.get(elevation);
            var part = skin.styled(designed, state);
            part.background = skin.cardSurface(resting.surface);
            part.border = if (resting.rim) |rim| .{ .color = rim, .widths = .all(tokens.outline_width) } else null;
            // A shadow is drawn beneath its whole box, so it would darken a
            // translucent card.
            part.shadow = if (skin.on_window_material) null else lift.shadow;
            return part;
        }

        fn withoutSurface(style: Style(Ui)) Style(Ui) {
            var bare = style;
            bare.background = null;
            bare.border = null;
            bare.backdrop_blur_radius = 0;
            return bare;
        }

        fn scrollThumb(skin: *const Skin, state: zui.WidgetState) Style(Ui) {
            const in_use = state == .hovered or state == .pressed;
            var thumb = sized(skin.styled(.scroll_thumb, state), .{ if (in_use) scroll_thumb_thickness_in_use else scroll_thumb_resting_thickness, scroll_thumb_least_length });
            thumb.padding = .all(scroll_thumb_inset);
            thumb.motion = .{ .tween = skin.tokens.motion.state };
            const share: f32 = switch (state) {
                .hovered => scroll_thumb_hovered_share,
                .pressed => scroll_thumb_dragged_share,
                else => scroll_thumb_resting_share,
            };
            if (thumb.background) |color| thumb.background = faded(color, share);
            return thumb;
        }

        /// Opaque, since it lies over text, in the gray the thumb's ink makes
        /// on the surface.
        fn scrollHandle(skin: *const Skin, state: zui.WidgetState) Style(Ui) {
            const colors = skin.tokens.colors.getPtrConst(.idle);
            var handle = sized(skin.styled(.scroll_handle, state), .{ scroll_handle_thickness, scroll_handle_length });
            handle.background = colors.get(.surface).mix(colors.get(.on_surface), if (state == .pressed) scroll_handle_dragged_share else scroll_handle_resting_share);
            handle.corner_radius = .all(scroll_handle_thickness / 2);
            handle.padding = .all(scroll_handle_inset);
            handle.text.size = scroll_handle_chevron_size;
            handle.gap = scroll_handle_chevron_gap;
            handle.motion = .{ .tween = skin.tokens.motion.disclosure };
            return handle;
        }

        /// Without what the text scale or a coarse pointer added.
        fn heightBeforeGrowth(skin: *const Skin, size: zui.design.ControlSize) f32 {
            return skin.tokens.control_heights.get(size) - skin.tokens.control_height_growth.get(size);
        }

        /// Large text widens a day only to its line, so a week still fits a
        /// popover.
        fn calendarDaySide(skin: *const Skin) f32 {
            const line = skin.tokens.text_styles.get(.body).line_height;
            return @min(skin.tokens.control_heights.get(.medium), @max(skin.heightBeforeGrowth(.medium), skin.tokens.target_floors.get(.pointer), line));
        }

        fn controlOfSize(skin: *const Skin, designed: Designed.Part, size: zui.design.ControlSize, state: zui.WidgetState) Style(Ui) {
            return sized(skin.styled(designed, state), .{ skin.tokens.icon_sizes.get(size), skin.tokens.control_heights.get(size) });
        }

        fn button(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            var pressable = skin.styled(designed, state);
            pressable.motion = .{ .tween = skin.tokens.motion.press };
            if (state == .pressed) pressable.scale = skin.tokens.motion.press_scale;
            return pressable;
        }

        fn pillHeight(skin: *const Skin) f32 {
            return skin.tokens.control_heights.get(.medium) - 2 * skin.tokens.space(.hair);
        }

        fn checkboxSide(skin: *const Skin) f32 {
            return skin.heightBeforeGrowth(.small) / 2 + 4;
        }

        fn checkboxBox(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            var box = sized(skin.styled(designed, state), @splat(skin.checkboxSide()));
            box.corner_radius = .all(checkbox_corner_radius);
            if (box.border) |*border| border.widths = .all(skin.checkboxBorderWidth());
            return box;
        }

        fn checkboxBorderWidth(skin: *const Skin) f32 {
            return checkbox_border_in_state_outlines * skin.tokens.state_outline_width;
        }

        // A comptime `designed` analyses this once per part for every `Ui`,
        // which took minutes to compile in the widgets' tests.
        fn styled(skin: *const Skin, designed: Designed.Part, state: zui.WidgetState) Style(Ui) {
            const tokens = skin.tokens;
            const look = tokens.look(Designed, designed, state);
            const resting = if (state == .focused) tokens.look(Designed, designed, .idle) else look;
            return .{
                .background = if (look.backdrop_blur) |blur| blur.tint else look.decoration.background,
                .border = resting.decoration.border,
                .focus_ring = if (targetless_parts.contains(designed)) null else focusRingOf(tokens.look(Designed, designed, .focused).decoration.border, tokens.focus_ring_width),
                .corner_radius = look.decoration.corner_radius,
                .corner_shape = look.decoration.corner_shape,
                .nested_corners = look.decoration.nested_corners,
                .text = look.text,
                .padding = look.padding,
                .gap = look.gap,
                .hit_size = look.hit_size,
            };
        }

        fn focusRingOf(border: ?Ui.Border, width: f32) ?Ui.Border {
            var ring = border orelse return null;
            ring.widths = .all(width);
            return ring;
        }

        fn sized(style: Style(Ui), size: [2]f32) Style(Ui) {
            var with_size = style;
            with_size.size = size;
            return with_size;
        }

        fn withGlyph(style: Style(Ui), glyph: []const u8) Style(Ui) {
            var with_glyph = style;
            with_glyph.glyph = glyph;
            return with_glyph;
        }
    };
}

const label_column_width = 160;
const checkbox_corner_radius = 4;
const checkbox_border_in_state_outlines = 1.5;
const check_mark_inset_share = 0.1;
const check_glyph = "✓";
const check_stroke_share = 0.14;
const check_path_corners = [3][2]f32{ .{ 0.2, 0.52 }, .{ 0.42, 0.72 }, .{ 0.8, 0.28 } };
const slider_track_thickness = 4;
const slider_thumb_side = 20;
const slider_thumb_border_in_state_outlines = 2;
const caret_width = 2;
/// Keeps a mistaken setting from asking for every frame.
const shortest_blink_ns = 50 * std.time.ns_per_ms;
const slider_bubble_offset = 8;
const slider_tick_side = 4;
/// More steps draw no ticks, which would run together.
const slider_ticks_most = 64;
const text_field_error_border_in_state_outlines = 2;
/// Added to the checkbox's border, so a selected radio's ring leaves a dot of
/// its fill in the middle.
const radio_mark_ring_widening = 4;
const segmented_separator_share = 0.5;
const link_underline_thickness = 1;
const link_underline_resting_share = 0.4;
const toggle_thumb_inset = 2;
const toggle_thumb_pressed_widening = 4;
/// A number stepper's value is at least as wide as these digits.
const stepper_value_widest = "0000";
/// Pointer travel along a number stepper's value per step it scrubs.
const stepper_scrub_distance = 4;
const error_icon_side = 12;
/// Popups paint at this `z` and the next in the context they open in.
/// Dialogs, toasts, the command palette and tooltips paint in the root's
/// context, above its popups, so a dialog opened in a popover covers it.
/// A dialog's scrim and panel share a `z`, so a nested dialog covers both.
const popup_layer = 100;
const dialog_layer = 102;
const toast_layer = 104;
const tooltip_layer = 120;
const tooltip_greatest_width = 240;
const tooltip_delay_seconds = 0.5;
/// A tooltip within this long of another closing shows at once.
const tooltip_warm_seconds = 0.3;
const menu_least_width = 200;
const menu_greatest_width = 320;
/// Up and Down skip disabled items only among a menu's first this many.
const menu_items_tracked = 64;
const popover_greatest_width = 360;
const dialog_greatest_width = 480;
const bottom_sheet_below_width = 600;
const toast_greatest_width = 420;
const toast_tucked_scale = 0.96;
const toast_seconds = 5;
const toasts_shown_most = 3;
const toast_message_capacity = 160;
const toast_action_capacity = 32;
const enter_slide = 8;
const toast_enter_slide = 24;
const enter_scale = 0.96;
const viewport_margin = 8;
const card_pressed_scale = 0.985;
const scroll_strip_width = 24;
const scroll_thumb_resting_thickness = 4;
const scroll_thumb_thickness_in_use = 8;
const scroll_thumb_least_length = 32;
const scroll_thumb_inset = 2;
const scroll_thumb_resting_share = 0.36;
const scroll_thumb_hovered_share = 0.5;
const scroll_thumb_dragged_share = 0.62;
const scroll_handle_thickness = 22;
const scroll_handle_length = 38;
const scroll_handle_inset = 6;
const scroll_handle_chevron_size = 14;
const scroll_handle_chevron_gap = 14;
const scroll_handle_resting_share = 0.5;
const scroll_handle_dragged_share = 0.74;
const scroll_tick_width = 8;
const scroll_tick_thickness = 3;
const scroll_edge_fade_depth = 16;
const tab_indicator_thickness = 2;
const badge_least_height = 18;
const small_control_compact_height = 24;
const badge_dot_side = 8;
const badge_count_most = 99;
const surface_ring_in_outlines = 2;
/// A longer formatted value shows the readout's overflow text.
pub const readout_value_capacity = 32;
const spinner_period_seconds = 0.9;
const spinner_sweep_turns = 0.25;
const spinner_arc_dots = 7;
const skeleton_shimmer_period_seconds = 1.6;
const skeleton_line_corner_radius = 4;
/// Of the type's size: about its x-height, times 1.6.
const skeleton_line_share = 0.4 * 1.6;
const skeleton_last_line_share = 0.6;
const shimmer_share = 0.4;
const shimmer_alpha = 0.6;
const empty_state_illustration_side = 96;
const empty_state_icon_side = 48;
const empty_state_measure_characters = 40;
/// Mean advance as a share of the type's size.
const average_character_share = 0.5;
const avatar_sides: std.EnumArray(AvatarSize, f32) = .init(.{ .small = 24, .medium = 32, .large = 48, .xlarge = 72 });
const avatar_presence_least_side = 8;
const avatar_text_most_share = 0.8;
const progress_track_thickness = 4;
const progress_motion: zui.motion.TweenOptions = .{ .duration = 0.3, .easing = .ease_out };
const progress_period_seconds = 1.4;
const progress_indeterminate_share = 0.3;
/// Under reduced motion, an indeterminate bar pulses down to this opacity.
const progress_pulse_least_alpha = 0.4;
const image_fade_in: zui.motion.TweenOptions = .{ .duration = 0.2, .easing = .ease_out };
const banner_close_hover_share = 0.12;
const table_row_hover_share = 0.5;
/// Widened to the pointer's target floor.
const resize_hit_width = 8;
const split_divider_active_in_state_outlines = 3;
const toolbar_separator_length = 20;
const status_bar_height = 24;
const command_palette_layer = 110;
const command_palette_greatest_width = 560;
const command_palette_scrim_share = 0.5;
const property_label_least_width = 120;
const property_changed_side = 6;
const color_plane_width = 240;
const color_plane_height = 160;
const color_strip_thickness = 12;
const color_checker_side = 8;
const color_handle_side = 18;
const color_handle_border_in_state_outlines = 2;
const color_handle_ring_share = 0.4;
const color_swatch_side = 24;
const drop_zone_border_in_state_outlines = 1.5;
const drop_zone_active_border_in_state_outlines = 2;
const drop_zone_fill_share = 0.4;
const code_view_current_line_share = 0.5;
/// A grid line, a tick, a baseline or an edge drawn with data, which no
/// border width thins.
const data_guide_thickness = 1;
const sparkline_stroke_width = 1.5;
const sparkline_area_share = 0.24;
const sparkline_endpoint_side = 6;
const sparkline_dash_length = 2;
const sparkline_dash_gap = 3;
const chart_point_side = 8;
const chart_line_width = 2;
const chart_swatch_side = 10;
const chart_series_categories = [_]zui.design.Category{ .violet, .teal, .amber, .rose, .green };
const timeline_track_height = 32;
const timeline_playhead_width = 2;
const timeline_handle_side = 12;
const timeline_major_tick_length = 8;
const timeline_marker_side = 8;
const node_graph_grid_spacing = 24;
const node_graph_dot_side = 1.5;
const node_graph_port_side = 10;
const node_graph_edge_width = 2;
const node_graph_selected_border_in_state_outlines = 2;
const minimap_width = 160;
const minimap_height = 100;
const minimap_viewport_share = 0.12;
const minimap_viewport_border_in_state_outlines = 1.5;
const badge_count_overflow = std.fmt.comptimePrint("{d}+", .{badge_count_most});

/// How far an arrow key scrolls a view, in units.
pub const keyboard_scroll_step = 40;
/// The share of a view that Page Up and Page Down scroll, so a line of the
/// last page stays in sight on the next.
pub const page_share = 0.9;
const scrollbar_idle_seconds = 1.6;
const scrollbar_shown_after_pointer_seconds = 0.5;
const scroll_handle_turns_back_before_fade_seconds = 0.35;
/// Pages follow each other this many times slower than repeated keys.
const scroll_page_repeat_stretch = 3;
const scroll_drag_slop = 4;
const chevrons_appear_at_turn = 0.4;
const scroll_label_gap = 6;
const scroll_label_margin = 4;
const scroll_to_tick_seconds = 0.25;
/// A strong flick: a finger crosses this share of the view, up to a length,
/// in this time.
const strong_flick_view_share = 0.6;
const strong_flick_greatest_stroke = 300;
const strong_flick_seconds = 0.1;
/// The lift is one of the few motions a flick's speed is measured over, and
/// stands still.
const flick_speed_kept_at_lift = 2.0 / 3.0;
/// Whether a finger's tap at the edge pages while no bar is drawn there,
/// rather than reaching what lies beneath.
const finger_taps_page_while_bar_is_hidden = true;
/// Rows a dropdown's window shows above and below the field, where the
/// screen has room for them.
const window_greatest_reach = 2;
/// A drum's row at the window's edge is drawn at this scale.
const drum_least_scale = 0.8;
/// Below 1, so a drum's spring swings past its rest and back.
const drum_damping_ratio = 0.6;
/// A drum settles in this many times the time of the column's motion.
const drum_settling_share = 2;
/// The share of a row the wheel travels before the column moves an option:
/// a mouse's notch moves one, and a touchpad one a half row of its travel.
const wheel_notch_share = 0.5;
const most_crumbs_shown = 4;
const collapsed_crumbs_glyph = "…";

/// The motion a `slidingColumn` of `treatment` comes to rest by, timed
/// and paced as `base`.
fn columnMotion(base: Motion, treatment: ColumnTreatment) Motion {
    const seconds: f32, const pace: zui.motion.Pace = switch (base) {
        .none => return .none,
        .tween => |tween| .{ tween.duration, tween.pace },
        .spring => |spring| .{ spring.settlingSeconds(), spring.pace },
    };
    return switch (treatment) {
        .fade => .{ .tween = .{ .duration = seconds, .easing = .ease_out, .pace = pace } },
        .drum => .{ .spring = .settlingIn(seconds * drum_settling_share, drum_damping_ratio, pace) },
        .band => .{ .tween = .{ .duration = seconds, .easing = .ease_in_out, .pace = pace } },
    };
}

/// How strongly a `slidingColumn` draws a row `distance` rows from its
/// middle, from 1 at full strength to 0, not drawn.
fn columnRowStrength(treatment: ColumnTreatment, distance: f32, reach: f32) f32 {
    const share = @min(distance / (reach + 1), 1);
    return switch (treatment) {
        .fade => 1 - share,
        .drum => @cos(share * std.math.pi / 2.0),
        .band => std.math.clamp(reach + 0.5 - distance, 0, 1),
    };
}

fn drumScale(distance: f32, reach: f32) f32 {
    const share = @min(distance / (reach + 1), 1);
    return 1 - (1 - drum_least_scale) * share * share;
}

/// `color` with its alpha scaled by `share`, in any context's color type.
pub inline fn faded(color: anytype, share: f32) @TypeOf(color) {
    var clear = color;
    clear.a = 0;
    return clear.mix(color, share);
}

/// A card's color is mixed for the page, which a thick tint lies near. Over a
/// thin one a clearer, brighter card keeps its step from what shows instead.
fn leastCardAlphaOver(window_tint: anytype) f32 {
    const tint = if (@TypeOf(window_tint) == zui.ExtendedColor) window_tint.toColor() else window_tint;
    return 0.1 + 0.3 * @as(f32, @floatFromInt(tint.a)) / 255;
}

const most_card_alpha = 0.7;

/// The clearest color that composites over `page` to `surface`, or its
/// nearest where only an opaque one would.
fn translucentStep(page: anytype, surface: @TypeOf(page), least_alpha: f32) @TypeOf(page) {
    const extended = @TypeOf(page) == zui.ExtendedColor;
    const from = if (extended) page.toColor() else page;
    const to = if (extended) surface.toColor() else surface;
    var alpha = least_alpha;
    inline for (.{ "r", "g", "b" }) |channel| {
        const start: f32 = @floatFromInt(@field(from, channel));
        const step = @as(f32, @floatFromInt(@field(to, channel))) - start;
        const room = if (step > 0) 255 - start else start;
        if (step != 0) alpha = @max(alpha, @abs(step) / room);
    }
    alpha = @min(alpha, most_card_alpha);
    var translucent: zui.Color = .{ .r = 0, .g = 0, .b = 0, .a = @intFromFloat(@round(alpha * 255)) };
    inline for (.{ "r", "g", "b" }) |channel| {
        const start: f32 = @floatFromInt(@field(from, channel));
        const step = @as(f32, @floatFromInt(@field(to, channel))) - start;
        @field(translucent, channel) = @intFromFloat(@round(std.math.clamp(start + step / alpha, 0, 255)));
    }
    return if (extended) .fromColor(translucent) else translucent;
}

/// `text_style` laid out on one line.
pub inline fn singleLine(text_style: anytype) @TypeOf(text_style) {
    var single_line = text_style;
    single_line.wrap = .none;
    return single_line;
}

/// Whether `id` has keyboard focus that `ui` shows; a text entry reads
/// `ui.focused` instead, as its ring shows however it was focused.
pub inline fn focusShown(ui: anytype, id: zui.Id) bool {
    return ui.focused(id) and ui.focusVisible();
}

/// The decoration of a part drawn with `look`, its border the focus ring
/// while `focused`.
pub inline fn decorationOf(comptime Ui: type, look: Style(Ui), focused: bool) Ui.Decoration {
    return .{
        .background = look.background,
        .border = if (focused) look.focus_ring else look.border,
        .corner_radius = look.corner_radius,
        .corner_shape = look.corner_shape,
        .nested_corners = look.nested_corners,
    };
}

/// `decorationOf` for a selected part whose fill comes with the selection:
/// around it, corners stay as they are around `unselected`, the same part at
/// rest.
pub inline fn decorationOfSelected(comptime Ui: type, look: Style(Ui), unselected: Style(Ui), focused: bool) Ui.Decoration {
    var decoration = decorationOf(Ui, look, focused);
    decoration.nested_corners = unselected.nested_corners;
    return decoration;
}

/// `off` at 0 and `on` at 1, and between them their fill, border, focus ring
/// and text color mixed.
inline fn blendedStyle(comptime Ui: type, off: Style(Ui), on: Style(Ui), amount: f32) Style(Ui) {
    if (!(amount > 0)) return off;
    if (amount >= 1) return on;
    var blended = on;
    blended.background = blendedColor(Ui.Color, off.background, on.background, amount);
    blended.border = blendedBorder(Ui, off.border, off.background, on.border, on.background, amount);
    blended.focus_ring = blendedBorder(Ui, off.focus_ring, null, on.focus_ring, null, amount);
    blended.text.color = off.text.color.mixOklab(on.text.color, amount);
    return blended;
}

/// A missing color is the other one, transparent.
fn blendedColor(comptime Color: type, off: ?Color, on: ?Color, amount: f32) ?Color {
    if (off == null and on == null) return null;
    return (off orelse clearOf(on.?)).mixOklab(on orelse clearOf(off.?), amount);
}

fn clearOf(color: anytype) @TypeOf(color) {
    var clear = color;
    clear.a = 0;
    return clear;
}

/// A missing border is the other one in its own fill's color, so a border that
/// appears or disappears grows out of, or into, the fill.
fn blendedBorder(comptime Ui: type, off: ?Ui.Border, off_fill: ?Ui.Color, on: ?Ui.Border, on_fill: ?Ui.Color, amount: f32) ?Ui.Border {
    if (off == null and on == null) return null;
    const present = off orelse on.?;
    const from: Ui.Border = off orelse .{ .color = off_fill orelse clearOf(present.color), .widths = on.?.widths };
    const to: Ui.Border = on orelse .{ .color = on_fill orelse clearOf(present.color), .widths = off.?.widths };
    var blended = to;
    blended.color = from.color.mixOklab(to.color, amount);
    blended.widths = .{
        .left = from.widths.left + (to.widths.left - from.widths.left) * amount,
        .right = from.widths.right + (to.widths.right - from.widths.right) * amount,
        .top = from.widths.top + (to.widths.top - from.widths.top) * amount,
        .bottom = from.widths.bottom + (to.widths.bottom - from.widths.bottom) * amount,
    };
    return blended;
}

/// The steps `adjust` actions asked of `element_id` this frame, less the
/// arrow keys, which a component reads itself.
pub inline fn actionSteps(ui: anytype, element_id: zui.Id) ?i32 {
    var steps = ui.adjusted(element_id) orelse return null;
    if (ui.focused(element_id)) for (ui.keyEvents()) |key_event| switch (key_event.key) {
        .right, .up => steps -|= 1,
        .left, .down => steps +|= 1,
        else => {},
    };
    return if (steps == 0) null else steps;
}

/// `units` in whole device steps, which the layout keeps as they are, for a
/// widget that works out a position from a length it also declares, or many
/// of one length.
///
/// ```zig
/// const row_height = zui_widgets.wholeSteps(ui, look.size[1], .y);
/// const visible = zui_widgets.visibleRows(count, offset, view_height, row_height);
/// ```
pub fn wholeSteps(ui: anytype, units: f32, axis: zui.Axis) f32 {
    const steps_per_unit = ui.pixelsPerUnit()[@intFromEnum(axis)];
    return @round(units * steps_per_unit) / steps_per_unit;
}

/// The rows of a list of rows of one height that a view scrolled to
/// `offset` lays out, with a row beyond each edge, and the space the rest
/// hold.
pub const VisibleRows = struct {
    first: usize,
    last: usize,
    count: usize,
    row_height: f32,

    /// Which way `rowsBefore` rounds a share of a row.
    pub const Rounding = enum { up, down };

    /// How many rows of `row_height` fit in `length`, rounded by `rounding`.
    pub inline fn rowsBefore(length: f32, row_height: f32, rounding: Rounding) usize {
        const rows = @max(length, 0) / row_height;
        return @intFromFloat(switch (rounding) {
            .up => @ceil(rows),
            .down => @floor(rows),
        });
    }

    /// The height of `rows` rows of `row_height`.
    pub inline fn heightOf(rows: usize, row_height: f32) f32 {
        return @as(f32, @floatFromInt(rows)) * row_height;
    }

    /// Lays out the space of the rows above `first`.
    pub inline fn spaceBefore(rows: VisibleRows, ui: anytype) void {
        if (rows.first != 0) spacer(ui, heightOf(rows.first, rows.row_height));
    }

    /// Lays out the space of the rows from `last` on.
    pub inline fn spaceAfter(rows: VisibleRows, ui: anytype) void {
        if (rows.last != rows.count) spacer(ui, heightOf(rows.count - rows.last, rows.row_height));
    }

    /// Not of a fixed height: the sum of millions of pixels is off by some,
    /// and rows of fixed heights that overflow by little are moved up by half
    /// of it, as the rounding of a few would need.
    fn spacer(ui: anytype, height: f32) void {
        ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fitBetween(height, std.math.inf(f32)) } } });
    }
};

/// The rows of `count` rows of `row_height` that a view `view_height` high,
/// scrolled to `offset`, lays out.
pub inline fn visibleRows(count: usize, offset: f32, view_height: f32, row_height: f32) VisibleRows {
    const last = @min(count, VisibleRows.rowsBefore(offset + view_height, row_height, .up) + 1);
    const first = @min(last, VisibleRows.rowsBefore(offset, row_height, .down) -| 1);
    return .{ .first = first, .last = last, .count = count, .row_height = row_height };
}

/// Reads a list given as a slice of `Item`, a pointer to an array of them,
/// or a value with `count()` and a method named `method_name` taking an
/// index.
pub fn ItemSource(comptime Item: type, comptime method_name: []const u8) type {
    return struct {
        /// Whether `Items` is a slice of `Item` or a pointer to an array of them.
        pub fn isList(comptime Items: type) bool {
            const info = @typeInfo(Items);
            if (info != .pointer) return false;
            if (info.pointer.size == .slice) return info.pointer.child == Item;
            return info.pointer.size == .one and @typeInfo(info.pointer.child) == .array and @typeInfo(info.pointer.child).array.child == Item;
        }

        /// How many items `items` holds.
        pub inline fn count(items: anytype) usize {
            return if (comptime isList(@TypeOf(items))) items.len else items.count();
        }

        /// The item of `items` at `index`.
        pub inline fn at(items: anytype, index: usize) Item {
            const Items = @TypeOf(items);
            if (comptime isList(Items)) return items[index];
            const items_is_pointer = @typeInfo(Items) == .pointer;
            const Source = if (items_is_pointer) @typeInfo(Items).pointer.child else Items;
            const method = @field(Source, method_name);
            const Receiver = @typeInfo(@TypeOf(method)).@"fn".params[0].type orelse Items;
            const receiver_is_pointer = @typeInfo(Receiver) == .pointer;
            if (receiver_is_pointer == items_is_pointer) return method(items, index);
            return if (items_is_pointer) method(items.*, index) else method(&items, index);
        }
    };
}

const targetless_parts = targetless: {
    @setEvalBranchQuota(100_000);
    var parts: std.EnumSet(Designed.Part) = .initEmpty();
    for (std.enums.values(Designed.Part)) |part| {
        if (Designed.zuiAppearance.of(part).target == .none) parts.insert(part);
    }
    break :targetless parts;
};

/// The roles and tiers of each part of `DesignSkin`; `page` is the surface
/// beneath every widget.
const Designed = struct {
    pub const Part = enum {
        page,
        label,
        muted_label,
        label_accent,
        label_display,
        label_headline,
        label_title,
        label_body_strong,
        label_label,
        label_label_strong,
        label_caption,
        label_code,
        label_numeric,
        row_label,
        row_description,
        disclosure,
        disclosure_indicator,
        control_small,
        control_medium,
        control_large,
        button,
        button_secondary,
        button_tonal,
        button_tertiary,
        button_danger,
        checkbox,
        checkbox_box,
        checkbox_box_checked,
        checkbox_mark,
        slider_filled,
        slider_empty,
        slider_thumb,
        slider_bubble,
        slider_tick_filled,
        slider_tick_empty,
        text_field,
        text_field_error,
        text_field_placeholder,
        text_field_caret,
        text_field_label,
        text_field_help,
        text_field_error_message,
        text_field_error_icon,
        text_field_icon,
        text_field_trailing,
        dropdown,
        dropdown_indicator,
        dropdown_popup,
        dropdown_option,
        dropdown_option_selected,
        dropdown_check,
        card,
        card_title,
        card_body,
        divider,
        divider_label,
        scroll_area,
        scroll_track,
        scroll_thumb,
        scroll_handle,
        scroll_tick,
        scroll_edge_fade,
        scroll_edge_fade_raised,
        group_box_title,
        group_box_body,
        group_box_description,
        tabs,
        tab,
        tab_selected,
        tab_indicator,
        tabs_groove,
        tab_pill,
        tab_pill_selected,
        tab_pill_thumb,
        navigation_list,
        navigation_item,
        navigation_item_selected,
        navigation_heading,
        navigation_count,
        navigation_count_selected,
        crumb,
        crumb_current,
        crumb_separator,
        radio_group,
        radio_group_horizontal,
        radio,
        radio_circle,
        radio_circle_selected,
        segmented,
        segment,
        segment_selected,
        segmented_thumb,
        segmented_separator,
        number_stepper,
        number_stepper_value,
        number_stepper_unit,
        number_stepper_decrement,
        number_stepper_increment,
        search_field,
        search_field_icon,
        search_field_shortcut,
        search_field_clear,
        icon_button,
        icon_button_filled,
        icon_button_tonal,
        link,
        link_underline,
        chip,
        chip_selected,
        chip_check,
        chip_icon,
        chip_close,
        toggle,
        toggle_track,
        toggle_track_on,
        toggle_thumb,
        toggle_thumb_on,
        tooltip,
        tooltip_shortcut,
        menu,
        menu_item,
        menu_item_danger,
        menu_icon,
        menu_shortcut,
        menu_check,
        menu_separator,
        menu_section,
        popover,
        dialog_scrim,
        dialog,
        dialog_title,
        dialog_description,
        dialog_actions,
        dialog_close,
        toast_stack,
        toast,
        toast_action,
        toast_action_underline,
        toast_icon,
        toast_icon_success,
        toast_icon_danger,
        banner,
        banner_success,
        banner_warning,
        banner_danger,
        banner_action,
        banner_close,
        badge,
        badge_accent,
        badge_success,
        badge_warning,
        badge_danger,
        badge_dot,
        badge_dot_accent,
        badge_dot_success,
        badge_dot_warning,
        badge_dot_danger,
        readout,
        readout_unit,
        spinner_track,
        spinner_arc,
        skeleton_line,
        skeleton_block,
        skeleton_circle,
        skeleton_shimmer,
        empty_state,
        empty_state_illustration,
        empty_state_icon,
        empty_state_title,
        empty_state_message,
        avatar_small,
        avatar_medium,
        avatar_large,
        avatar_xlarge,
        avatar_overflow,
        avatar_stack,
        avatar_presence_online,
        avatar_presence_away,
        avatar_presence_offline,
        progress_track,
        progress_fill,
        async_image,
        async_image_failed,
        table_header,
        table_header_cell,
        table_sort_indicator,
        table_row,
        table_row_selected,
        table_row_alternate,
        table_cell_numeric,
        table_resize_handle,
        tree_row,
        tree_row_selected,
        tree_chevron,
        tree_guide,
        split_divider,
        split_divider_active,
        toolbar,
        toolbar_separator,
        status_bar,
        command_palette_scrim,
        command_palette,
        command_palette_result,
        command_palette_result_selected,
        command_palette_match,
        command_palette_shortcut,
        command_palette_heading,
        property_row,
        property_label,
        property_changed,
        color_plane,
        color_gamut_edge,
        color_hue_strip,
        color_alpha_strip,
        color_checker,
        color_handle,
        color_swatch,
        color_swatch_selected,
        calendar_header,
        calendar_navigation,
        calendar_weekday,
        calendar_day,
        calendar_today,
        calendar_today_filled,
        calendar_day_selected,
        calendar_day_in_range,
        calendar_day_outside,
        time_field,
        time_segment,
        time_separator,
        drop_zone,
        drop_zone_dragging_over,
        drop_zone_rejected,
        drop_zone_icon,
        code_view,
        code_view_gutter,
        code_view_line,
        code_view_current_line,
        code_view_highlight,
        code_view_level_error,
        code_view_level_warning,
        code_view_level_info,
        sparkline_line,
        sparkline_area,
        sparkline_endpoint,
        sparkline_baseline,
        chart_plot,
        chart_grid,
        chart_axis_label,
        chart_point,
        chart_tooltip_swatch,
        chart_legend,
        timeline_track,
        timeline_range,
        timeline_playhead,
        timeline_playhead_handle,
        timeline_tick,
        timeline_tick_label,
        timeline_marker,
        node_graph_canvas,
        node_graph_grid_dot,
        node_graph_node,
        node_graph_node_selected,
        node_graph_node_title,
        node_graph_port_label,
        node_graph_port,
        node_graph_edge,
        node_graph_edge_selected,
        minimap,
        minimap_item,
        minimap_viewport,
    };

    const on_hover: zui.design.PartAppearance(void).Colors = .{ .surface = .secondary_container, .text = .on_secondary_container };

    pub const zuiAppearance = zui.design.Appearance(@This().Part, .{
        .page = .{ .surface = .surface },
        .label = .{ .text = .on_surface, .type = .body, .on = .page },
        .muted_label = .{ .text = .on_surface_muted, .type = .body, .on = .page },
        .label_accent = .{ .text = .on_surface_accent, .type = .body, .on = .page },
        .label_display = onPage(.display),
        .label_headline = onPage(.headline),
        .label_title = onPage(.title),
        .label_body_strong = onPage(.body_strong),
        .label_label = onPage(.label),
        .label_label_strong = onPage(.label_strong),
        .label_caption = onPage(.caption),
        .label_code = onPage(.code),
        .label_numeric = onPage(.numeric),
        .row_label = .{ .text = .on_surface, .type = .body, .on = .page, .gap = .l },
        .row_description = .{ .text = .on_surface_muted, .type = .caption, .on = .page, .gap = .s },
        .disclosure = .{
            .text = .on_surface,
            .type = .body_strong,
            .on = .page,
            .shape = .control,
            .padding = .{ .x = .s },
            .gap = .s,
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        },
        .disclosure_indicator = .{ .text = .on_surface_muted, .type = .body, .on = .page },
        .control_small = .{ .type = .label_strong },
        .control_medium = .{ .type = .body_strong },
        .control_large = .{ .type = .body_strong },
        .button = filledButton(.accent, .on_accent),
        .button_secondary = filledButton(.secondary_container, .on_secondary_container),
        .button_tonal = filledButton(.accent_container, .on_accent_container),
        .button_tertiary = .{
            .text = .on_surface_accent,
            .type = .body_strong,
            .on = .page,
            .shape = .control,
            .padding = .{ .x = .l },
            .gap = .s,
            .target = .pointer,
            .states = .{ .hovered = .{ .surface = .secondary_container }, .pressed = .{ .surface = .secondary_container } },
        },
        .button_danger = filledButton(.danger, .on_danger),
        .checkbox = .{ .text = .on_surface, .type = .body, .on = .page, .gap = .s },
        .checkbox_box = .{ .surface = .surface, .outline = .outline, .target = .pointer },
        .checkbox_box_checked = .{ .surface = .accent, .target = .pointer, .cue = "its check mark" },
        .checkbox_mark = .{ .icon = .on_accent, .on = .checkbox_box_checked },
        .slider_filled = .{ .surface = .accent, .shape = .indicator },
        .slider_empty = .{ .surface = .outline_muted, .shape = .indicator },
        // Not `accent`, which high contrast draws in the focus ring's color,
        // so a focused thumb would look like an idle one.
        .slider_thumb = .{ .surface = .surface_raised, .outline = .outline, .shape = .indicator, .target = .pointer },
        .slider_bubble = .{ .surface = .surface_inverse, .text = .on_surface_inverse, .type = .label_strong, .on = .slider_bubble, .shape = .chip, .padding = .{ .x = .s, .y = .xs } },
        .slider_tick_filled = .{ .icon = .on_accent, .on = .slider_filled, .shape = .indicator },
        .slider_tick_empty = .{ .icon = .outline, .on = .slider_empty, .shape = .indicator },
        .text_field = textField(false),
        .text_field_error = textField(true),
        .text_field_placeholder = .{ .text = .on_surface_muted, .type = .body, .on = .text_field },
        .text_field_caret = .{ .surface = .accent },
        .text_field_label = .{ .text = .on_surface, .type = .label_strong, .on = .page, .gap = .xs },
        .text_field_help = .{ .text = .on_surface_muted, .type = .caption, .on = .page, .gap = .xs },
        .text_field_error_message = .{ .text = .on_danger_container, .type = .caption, .on = .page, .gap = .xs },
        .text_field_error_icon = .{ .icon = .on_danger_container, .on = .page },
        .text_field_icon = .{ .icon = .on_surface_muted, .on = .text_field },
        .text_field_trailing = .{ .text = .on_surface_muted, .type = .body, .on = .text_field },
        .dropdown = .{ .surface = .surface_sunken, .text = .on_surface, .type = .body, .on = .dropdown, .shape = .control, .padding = .{ .x = .m }, .gap = .s, .target = .pointer },
        // Muted only at rest: a focused or pressed button's layer leaves muted
        // text short of its contrast.
        .dropdown_indicator = .{ .text = .on_surface_muted, .type = .body, .on = .dropdown, .states = .{ .focused = .{ .text = .on_surface }, .pressed = .{ .text = .on_surface } } },
        .dropdown_popup = .{ .surface = .surface_overlay, .shape = .popup, .padding = .{ .x = .xs, .y = .xs }, .gap = .xs },
        .dropdown_option = option(.body),
        .dropdown_option_selected = selected: {
            var selected = option(.body_strong);
            selected.cue = "its label in the strong font and its check";
            break :selected selected;
        },
        .dropdown_check = .{ .icon = .on_surface_accent, .on = .dropdown_popup },
        .card = .{ .surface = .surface_raised, .shape = .container, .padding = .{ .x = .l, .y = .l }, .gap = .m, .target = .pointer },
        .card_title = .{ .text = .on_surface, .type = .title, .on = .card },
        .card_body = .{ .text = .on_surface_muted, .type = .body, .on = .card },
        .divider = .{ .surface = .outline_muted, .padding = .{ .x = .l } },
        .divider_label = .{ .text = .on_surface_muted, .type = .caption, .on = .page, .gap = .m },
        .scroll_area = .{ .shape = .control, .target = .pointer },
        .scroll_track = .{},
        .scroll_thumb = .{ .surface = .on_surface, .shape = .indicator },
        .scroll_handle = .{ .surface = .on_surface, .icon = .surface, .on = .scroll_handle, .target = .touch },
        .scroll_tick = .{ .surface = .accent, .shape = .indicator },
        .scroll_edge_fade = .{ .surface = .surface },
        .scroll_edge_fade_raised = .{ .surface = .surface_raised },
        .group_box_title = .{ .text = .on_surface_muted, .type = .label_strong, .on = .page, .padding = .{ .x = .l }, .gap = .s },
        .group_box_body = .{ .surface = .surface_raised, .shape = .container, .padding = .{ .x = .l, .y = .m }, .gap = .s },
        .group_box_description = .{ .text = .on_surface_muted, .type = .caption, .on = .page, .padding = .{ .x = .l }, .gap = .s },
        .tabs = .{ .outline = .outline_muted, .gap = .xs },
        .tab = tab(.on_surface_muted, .page),
        .tab_selected = selected: {
            var selected = tab(.on_surface_accent, .page);
            selected.states = .{};
            selected.cue = "the line beneath its label";
            break :selected selected;
        },
        .tab_indicator = .{ .surface = .accent, .shape = .indicator },
        .tabs_groove = .{ .surface = .surface_sunken, .shape = .control, .padding = .{ .x = .hair, .y = .hair } },
        .tab_pill = tab(.on_surface_muted, .tabs_groove),
        .tab_pill_selected = selected: {
            var selected = tab(.on_surface, .tab_pill_thumb);
            selected.cue = "the raised thumb behind it";
            break :selected selected;
        },
        .tab_pill_thumb = .{ .surface = .surface_raised, .shape = .control },
        .navigation_list = .{ .gap = .xs },
        .navigation_item = .{
            .text = .on_surface,
            .type = .body,
            .on = .page,
            .shape = .control,
            .padding = .{ .x = .m },
            .gap = .m,
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        },
        .navigation_item_selected = .{
            .surface = .accent_container,
            .text = .on_accent_container,
            .type = .body_strong,
            .on = .navigation_item_selected,
            .shape = .control,
            .padding = .{ .x = .m },
            .gap = .m,
            .target = .pointer,
            .cue = "its fill and its label in the strong font",
        },
        .navigation_heading = .{ .text = .on_surface_muted, .type = .label_strong, .on = .page, .padding = .{ .x = .m, .y = .s }, .gap = .l },
        .navigation_count = .{ .text = .on_surface_muted, .type = .label, .on = .page, .states = .{ .hovered = .{ .text = .on_secondary_container }, .pressed = .{ .text = .on_secondary_container } } },
        .navigation_count_selected = .{ .text = .on_accent_container, .type = .label, .on = .navigation_item_selected },
        .crumb = .{
            .text = .on_surface_muted,
            .type = .label,
            .on = .page,
            .shape = .control,
            .padding = .{ .x = .xs },
            .target = .pointer,
            .states = .{ .hovered = .{ .text = .on_surface }, .pressed = .{ .text = .on_surface } },
        },
        .crumb_current = .{ .text = .on_surface, .type = .label_strong, .on = .page, .padding = .{ .x = .xs } },
        .crumb_separator = .{ .text = .on_surface_muted, .type = .label, .on = .page, .gap = .xs },
        .radio_group = .{ .gap = .s },
        .radio_group_horizontal = .{ .gap = .l },
        .radio = .{ .text = .on_surface, .type = .body, .on = .page, .shape = .control, .gap = .s, .target = .pointer },
        .radio_circle = .{ .surface = .surface, .outline = .outline, .shape = .indicator },
        .radio_circle_selected = .{ .surface = .on_accent, .outline = .accent, .shape = .indicator, .cue = "its ring" },
        .segmented = .{ .surface = .surface_sunken, .shape = .control, .padding = .{ .x = .hair, .y = .hair } },
        .segment = .{
            .text = .on_surface_muted,
            .type = .label_strong,
            .on = .segmented,
            .shape = .control,
            .padding = .{ .x = .m },
            .target = .pointer,
            .states = .{ .hovered = .{ .text = .on_surface }, .pressed = .{ .text = .on_surface } },
        },
        .segment_selected = .{ .text = .on_surface, .type = .label_strong, .on = .segmented_thumb, .shape = .control, .padding = .{ .x = .m }, .target = .pointer, .cue = "the raised thumb behind it" },
        .segmented_thumb = .{ .surface = .surface_raised, .shape = .control },
        .segmented_separator = .{ .surface = .outline_muted },
        .number_stepper = .{ .surface = .surface_sunken, .shape = .control, .target = .pointer },
        .number_stepper_value = .{ .text = .on_surface, .type = .numeric, .on = .number_stepper, .padding = .{ .x = .s } },
        .number_stepper_unit = .{ .text = .on_surface_muted, .type = .body, .on = .number_stepper, .states = .{ .focused = .{ .text = .on_surface }, .pressed = .{ .text = .on_surface } } },
        .number_stepper_decrement = stepperButton(),
        .number_stepper_increment = stepperButton(),
        .search_field = field: {
            var search = textField(false);
            search.shape = .chip;
            search.gap = .s;
            break :field search;
        },
        .search_field_icon = .{ .icon = .on_surface_muted, .on = .search_field },
        .search_field_shortcut = .{ .surface = .surface, .text = .on_surface_muted, .type = .label, .on = .search_field_shortcut, .shape = .control, .padding = .{ .x = .xs } },
        .search_field_clear = .{
            .icon = .on_surface_muted,
            .on = .search_field,
            .shape = .indicator,
            .target = .pointer,
            .states = .{ .hovered = .{ .surface = .secondary_container, .icon = .on_secondary_container }, .pressed = .{ .surface = .secondary_container, .icon = .on_secondary_container }, .focused = .{ .icon = .on_surface } },
        },
        .icon_button = .{
            .icon = .on_surface_muted,
            .on = .page,
            .shape = .indicator,
            .target = .pointer,
            .states = .{ .hovered = on_hover_icon, .pressed = on_hover_icon },
        },
        .icon_button_filled = .{ .surface = .accent, .icon = .on_accent, .on = .icon_button_filled, .shape = .indicator, .target = .pointer },
        .icon_button_tonal = .{ .surface = .secondary_container, .icon = .on_secondary_container, .on = .icon_button_tonal, .shape = .indicator, .target = .pointer },
        .link = .{ .text = .on_surface_accent, .type = .body, .on = .page, .shape = .control, .target = .pointer },
        .link_underline = .{ .surface = .on_surface_accent },
        .chip = .{
            .surface = .surface_sunken,
            .text = .on_surface,
            .type = .label_strong,
            .on = .chip,
            .shape = .chip,
            .padding = .{ .x = .m },
            .gap = .xs,
            .target = .pointer,
        },
        .chip_selected = .{
            .surface = .accent_container,
            .text = .on_accent_container,
            .type = .label_strong,
            .on = .chip_selected,
            .shape = .chip,
            .padding = .{ .x = .m },
            .gap = .xs,
            .target = .pointer,
            .cue = "its check",
        },
        .chip_check = .{ .icon = .on_accent_container, .on = .chip_selected },
        .chip_icon = .{ .icon = .on_surface, .on = .chip },
        .chip_close = .{
            .icon = .on_surface_muted,
            .on = .chip,
            .shape = .indicator,
            .target = .pointer,
            .states = .{ .hovered = .{ .surface = .secondary_container, .icon = .on_secondary_container }, .pressed = .{ .surface = .secondary_container, .icon = .on_secondary_container }, .focused = .{ .icon = .on_surface } },
        },
        .toggle = .{ .text = .on_surface, .type = .body, .on = .page, .gap = .m },
        .toggle_track = .{ .surface = .outline_muted, .outline = .outline, .target = .pointer },
        .toggle_track_on = .{ .surface = .accent, .target = .pointer, .cue = "its thumb at the far end" },
        .toggle_thumb = .{ .surface = .outline },
        .toggle_thumb_on = .{ .surface = .surface_raised },
        .tooltip = .{ .surface = .surface_inverse, .text = .on_surface_inverse, .type = .label, .on = .tooltip, .shape = .control, .padding = .{ .x = .s, .y = .xs }, .gap = .xs },
        .tooltip_shortcut = .{ .text = .on_surface_inverse, .type = .label, .on = .tooltip, .gap = .s },
        .menu = .{ .surface = .surface_overlay, .shape = .popup, .padding = .{ .x = .xs, .y = .xs }, .gap = .xs },
        .menu_item = .{
            .text = .on_surface,
            .type = .body,
            .on = .menu,
            .shape = .control,
            .padding = .{ .x = .s },
            .gap = .m,
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        },
        .menu_item_danger = .{
            .text = .on_danger_container,
            .type = .body,
            .on = .menu,
            .shape = .control,
            .padding = .{ .x = .s },
            .gap = .m,
            .target = .pointer,
            .states = .{ .hovered = on_danger_hover, .pressed = on_danger_hover },
        },
        .menu_icon = .{ .icon = .on_surface_muted, .on = .menu, .states = .{ .hovered = .{ .icon = .on_secondary_container }, .pressed = .{ .icon = .on_secondary_container } } },
        .menu_shortcut = .{ .text = .on_surface_muted, .type = .label, .on = .menu, .gap = .xl, .states = .{ .hovered = .{ .text = .on_secondary_container }, .pressed = .{ .text = .on_secondary_container } } },
        .menu_check = .{ .icon = .on_surface_accent, .on = .menu, .states = .{ .hovered = .{ .icon = .on_secondary_container }, .pressed = .{ .icon = .on_secondary_container } } },
        .menu_separator = .{ .surface = .outline_muted, .padding = .{ .x = .s, .y = .xs } },
        .menu_section = .{ .text = .on_surface_muted, .type = .caption, .on = .menu, .padding = .{ .x = .s, .y = .xs } },
        .popover = .{ .surface = .surface_overlay, .shape = .popup, .padding = .{ .x = .l, .y = .l }, .gap = .s },
        .dialog_scrim = .{ .surface = .scrim },
        .dialog = .{ .surface = .surface_overlay, .shape = .popup, .padding = .{ .x = .xl, .y = .xl }, .gap = .l },
        .dialog_title = .{ .text = .on_surface, .type = .headline, .on = .dialog },
        .dialog_description = .{ .text = .on_surface_muted, .type = .body, .on = .dialog },
        .dialog_actions = .{ .gap = .s },
        .dialog_close = .{
            .icon = .on_surface_muted,
            .on = .dialog,
            .shape = .indicator,
            .padding = .{ .x = .m, .y = .m },
            .target = .pointer,
            .states = .{ .hovered = .{ .surface = .secondary_container, .icon = .on_secondary_container }, .pressed = .{ .surface = .secondary_container, .icon = .on_secondary_container }, .focused = .{ .icon = .on_surface } },
        },
        .toast_stack = .{ .padding = .{ .y = .xl }, .gap = .s },
        .toast = .{ .surface = .surface_inverse, .text = .on_surface_inverse, .type = .body, .on = .toast, .shape = .popup, .padding = .{ .x = .l, .y = .m }, .gap = .m },
        // The accent's focus ring falls short of its contrast on the
        // inverse surface, so the ring is drawn in the inverse surface's text.
        .toast_action = .{ .text = .on_surface_inverse, .type = .body_strong, .on = .toast, .shape = .control, .target = .pointer, .states = .{ .focused = .{ .outline = .on_surface_inverse } } },
        .toast_action_underline = .{ .surface = .on_surface_inverse },
        .toast_icon = .{ .icon = .on_surface_inverse, .on = .toast },
        .toast_icon_success = .{ .icon = .on_surface_inverse, .on = .toast },
        .toast_icon_danger = .{ .icon = .on_surface_inverse, .on = .toast },
        .banner = bannerOf(.accent_container, .on_accent_container, .banner),
        .banner_success = bannerOf(.success_container, .on_success_container, .banner_success),
        .banner_warning = bannerOf(.warning_container, .on_warning_container, .banner_warning),
        .banner_danger = bannerOf(.danger_container, .on_danger_container, .banner_danger),
        .banner_action = .{ .text = .on_accent_container, .type = .body_strong, .on = .banner, .shape = .control, .target = .pointer },
        .banner_close = .{ .icon = .on_accent_container, .on = .banner, .shape = .indicator, .target = .pointer },
        .badge = badgeOf(.secondary_container, .on_secondary_container, .badge),
        .badge_accent = badgeOf(.accent, .on_accent, .badge_accent),
        .badge_success = badgeOf(.success_container, .on_success_container, .badge_success),
        .badge_warning = badgeOf(.warning_container, .on_warning_container, .badge_warning),
        .badge_danger = badgeOf(.danger, .on_danger, .badge_danger),
        .badge_dot = dotOf(.outline),
        .badge_dot_accent = dotOf(.accent),
        .badge_dot_success = dotOf(.success),
        .badge_dot_warning = dotOf(.warning),
        .badge_dot_danger = dotOf(.danger),
        .readout = onPage(.numeric),
        .readout_unit = .{ .text = .on_surface_muted, .type = .numeric, .on = .page, .gap = .xs },
        .spinner_track = .{ .surface = .outline_muted },
        .spinner_arc = .{ .surface = .accent },
        .skeleton_line = .{ .surface = .surface_sunken },
        .skeleton_block = .{ .surface = .surface_sunken, .shape = .image },
        .skeleton_circle = .{ .surface = .surface_sunken, .shape = .indicator },
        // The overlay's surface is the light theme's page and lighter than
        // the dark theme's, so one role sweeps both.
        .skeleton_shimmer = .{ .surface = .surface_overlay },
        .empty_state = .{ .padding = .{ .x = .xl, .y = .xxl }, .gap = .s },
        .empty_state_illustration = .{ .surface = .surface_sunken, .shape = .indicator },
        .empty_state_icon = .{ .icon = .on_surface_muted, .on = .empty_state_illustration },
        .empty_state_title = .{ .text = .on_surface, .type = .title, .on = .page },
        .empty_state_message = .{ .text = .on_surface_muted, .type = .body, .on = .page, .gap = .l },
        .avatar_small = .{ .type = .label_strong },
        .avatar_medium = .{ .type = .label_strong },
        .avatar_large = .{ .type = .body_strong },
        .avatar_xlarge = .{ .type = .title },
        .avatar_overflow = .{ .surface = .secondary_container, .text = .on_secondary_container, .type = .label_strong, .on = .avatar_overflow, .shape = .indicator },
        .avatar_stack = .{ .outline = .surface },
        .avatar_presence_online = dotOf(.success),
        .avatar_presence_away = dotOf(.warning),
        .avatar_presence_offline = dotOf(.outline),
        .progress_track = .{ .surface = .outline_muted, .shape = .indicator },
        .progress_fill = .{ .surface = .accent, .shape = .indicator },
        .async_image = .{ .surface = .surface_sunken, .shape = .image },
        .async_image_failed = .{ .icon = .on_surface_muted, .on = .async_image },
        .table_header = .{ .surface = .surface, .outline = .outline_muted },
        .table_header_cell = .{
            .text = .on_surface_muted,
            .type = .label_strong,
            .on = .table_header,
            .shape = .control,
            .gap = .xs,
            .target = .pointer,
            .states = .{ .hovered = .{ .text = .on_surface }, .pressed = .{ .text = .on_surface } },
        },
        .table_sort_indicator = .{ .icon = .on_surface, .on = .table_header },
        .table_row = .{
            .text = .on_surface,
            .type = .body,
            .on = .page,
            .outline = .outline_muted,
            .padding = .{ .x = .m },
            .gap = .m,
            .target = .pointer,
            .states = .{ .hovered = .{ .surface = .secondary_container }, .pressed = .{ .surface = .secondary_container } },
        },
        .table_row_alternate = .{
            .surface = .surface_alternate,
            .text = .on_surface,
            .type = .body,
            .on = .table_row_alternate,
            .outline = .outline_muted,
            .padding = .{ .x = .m },
            .gap = .m,
            .target = .pointer,
            .states = .{ .hovered = .{ .surface = .secondary_container }, .pressed = .{ .surface = .secondary_container } },
        },
        .table_row_selected = .{
            .surface = .selection,
            .text = .on_selection,
            .type = .body,
            .on = .table_row_selected,
            .outline = .outline_muted,
            .padding = .{ .x = .m },
            .gap = .m,
            .target = .pointer,
        },
        .table_cell_numeric = .{ .text = .on_surface, .type = .numeric, .on = .page },
        .table_resize_handle = .{ .states = .{ .pressed = .{ .surface = .accent } } },
        .tree_row = .{
            .text = .on_surface,
            .type = .body,
            .on = .page,
            .shape = .control,
            .padding = .{ .x = .s },
            .gap = .xs,
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        },
        .tree_row_selected = .{
            .surface = .accent_container,
            .text = .on_accent_container,
            .type = .body,
            .on = .tree_row_selected,
            .shape = .control,
            .padding = .{ .x = .s },
            .gap = .xs,
            .target = .pointer,
        },
        .tree_chevron = .{ .icon = .on_surface_muted, .on = .page, .states = .{ .hovered = .{ .icon = .on_secondary_container }, .pressed = .{ .icon = .on_secondary_container } } },
        .tree_guide = .{ .surface = .outline_muted },
        .split_divider = .{ .surface = .outline_muted, .target = .pointer },
        .split_divider_active = .{ .surface = .accent, .target = .pointer },
        .toolbar = .{ .surface = .surface_chrome, .outline = .outline_muted, .padding = .{ .x = .s }, .gap = .xs },
        .toolbar_separator = .{ .surface = .outline_muted, .padding = .{ .x = .s } },
        .status_bar = .{ .surface = .surface_chrome, .outline = .outline_muted, .text = .on_surface_muted, .type = .caption, .on = .status_bar, .padding = .{ .x = .m }, .gap = .l },
        .command_palette_scrim = .{ .surface = .scrim },
        .command_palette = .{ .surface = .surface_overlay, .shape = .popup, .padding = .{ .x = .xs, .y = .xs }, .gap = .xs },
        .command_palette_result = .{
            .text = .on_surface,
            .type = .body,
            .on = .command_palette,
            .shape = .control,
            .padding = .{ .x = .m },
            .gap = .m,
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        },
        .command_palette_result_selected = .{
            .surface = .secondary_container,
            .text = .on_secondary_container,
            .type = .body,
            .on = .command_palette_result_selected,
            .shape = .control,
            .padding = .{ .x = .m },
            .gap = .m,
            .target = .pointer,
        },
        .command_palette_match = .{ .text = .on_surface_accent, .type = .body_strong, .on = .command_palette },
        .command_palette_shortcut = .{ .surface = .surface_sunken, .text = .on_surface_muted, .type = .label, .on = .command_palette_shortcut, .shape = .control, .padding = .{ .x = .xs } },
        .command_palette_heading = .{ .text = .on_surface_muted, .type = .caption, .on = .command_palette, .padding = .{ .x = .m, .y = .s } },
        .property_row = .{ .padding = .{ .y = .xs }, .gap = .m },
        .property_label = .{ .text = .on_surface_muted, .type = .label, .on = .page },
        .property_changed = .{ .surface = .accent, .shape = .indicator },
        .color_plane = .{ .outline = .outline_muted, .shape = .control, .gap = .s, .target = .pointer },
        .color_gamut_edge = .{ .surface = .on_surface },
        .color_hue_strip = .{ .outline = .outline_muted, .shape = .indicator, .target = .pointer },
        .color_alpha_strip = .{ .surface = .surface, .outline = .outline_muted, .shape = .indicator, .target = .pointer },
        .color_checker = .{ .surface = .surface_sunken },
        .color_handle = .{ .shape = .indicator },
        .color_swatch = .{ .outline = .outline_muted, .shape = .indicator, .gap = .s, .target = .pointer },
        .color_swatch_selected = .{ .outline = .on_surface, .shape = .indicator, .gap = .s, .target = .pointer },
        .calendar_header = .{ .text = .on_surface, .type = .title, .on = .page, .gap = .s },
        .calendar_navigation = .{
            .text = .on_surface,
            .type = .body_strong,
            .on = .page,
            .shape = .control,
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        },
        .calendar_weekday = .{ .text = .on_surface_muted, .type = .caption, .on = .page },
        .calendar_day = calendarDay(.on_surface, .body),
        .calendar_today = today: {
            var today = calendarDay(.on_surface_accent, .body_strong);
            today.outline = .accent;
            today.gap = .hair;
            break :today today;
        },
        .calendar_today_filled = .{
            .surface = .secondary_container,
            .text = .on_secondary_container,
            .outline = .accent,
            .type = .body_strong,
            .on = .calendar_today_filled,
            .shape = .indicator,
            .gap = .hair,
            .target = .pointer,
        },
        .calendar_day_selected = .{ .surface = .accent, .text = .on_accent, .type = .body, .on = .calendar_day_selected, .shape = .indicator, .target = .pointer },
        .calendar_day_in_range = .{ .surface = .accent_container, .text = .on_accent_container, .outline = .outline, .type = .body, .on = .calendar_day_in_range, .target = .pointer },
        .calendar_day_outside = calendarDay(.on_surface_muted, .body),
        .time_field = .{ .surface = .surface_sunken, .shape = .control, .padding = .{ .x = .s }, .gap = .xs },
        .time_segment = .{ .text = .on_surface, .type = .numeric, .on = .time_field, .shape = .control, .padding = .{ .x = .xs }, .target = .pointer },
        .time_separator = .{ .text = .on_surface_muted, .type = .numeric, .on = .time_field },
        .drop_zone = dropZoneOf(.surface, .outline, .on_surface, .drop_zone),
        .drop_zone_dragging_over = dropZoneOf(.accent_container, .accent, .on_accent_container, .drop_zone_dragging_over),
        .drop_zone_rejected = dropZoneOf(.danger_container, .danger, .on_danger_container, .drop_zone_rejected),
        .drop_zone_icon = .{ .icon = .on_surface_muted, .on = .drop_zone },
        .code_view = .{ .surface = .surface_sunken, .text = .on_surface, .type = .code, .on = .code_view, .shape = .control, .padding = .{ .x = .m, .y = .m }, .target = .pointer },
        .code_view_gutter = .{ .text = .on_surface_muted, .type = .code, .on = .code_view, .outline = .outline_muted, .padding = .{ .x = .m } },
        .code_view_line = .{ .text = .on_surface, .type = .code, .on = .code_view },
        .code_view_current_line = .{ .surface = .secondary_container },
        .code_view_highlight = .{ .surface = .selection, .text = .on_selection, .type = .code, .on = .code_view_highlight },
        .code_view_level_error = levelTagOf(.danger_container, .on_danger_container, .code_view_level_error),
        .code_view_level_warning = levelTagOf(.warning_container, .on_warning_container, .code_view_level_warning),
        .code_view_level_info = .{ .text = .on_surface_muted, .type = .code, .on = .code_view, .shape = .control, .padding = .{ .x = .xs } },
        .sparkline_line = .{ .surface = .accent },
        .sparkline_area = .{ .surface = .accent },
        .sparkline_endpoint = dotOf(.accent),
        .sparkline_baseline = .{ .surface = .outline_muted },
        .chart_plot = .{ .shape = .control, .target = .pointer },
        .chart_grid = .{ .surface = .outline_muted },
        .chart_axis_label = .{ .text = .on_surface_muted, .type = .caption, .on = .page, .gap = .s },
        .chart_point = dotOf(.accent),
        .chart_tooltip_swatch = .{ .shape = .indicator },
        .chart_legend = .{ .text = .on_surface_muted, .type = .caption, .on = .page, .gap = .m },
        .timeline_track = .{ .surface = .surface_sunken, .shape = .control, .target = .pointer },
        .timeline_range = .{ .surface = .accent_container, .outline = .accent },
        .timeline_playhead = .{ .surface = .accent },
        .timeline_playhead_handle = .{ .surface = .accent, .shape = .indicator },
        .timeline_tick = .{ .surface = .outline },
        .timeline_tick_label = .{ .text = .on_surface_muted, .type = .caption, .on = .page },
        .timeline_marker = .{ .surface = .warning, .shape = .indicator },
        .node_graph_canvas = .{ .surface = .background, .target = .pointer },
        .node_graph_grid_dot = .{ .surface = .outline_muted, .shape = .indicator },
        .node_graph_node = .{ .surface = .surface_raised, .shape = .container, .padding = .{ .x = .m, .y = .s }, .target = .pointer },
        .node_graph_node_selected = .{ .surface = .surface_raised, .outline = .on_surface, .shape = .container, .padding = .{ .x = .m, .y = .s }, .target = .pointer },
        .node_graph_node_title = .{ .text = .on_surface, .type = .label_strong, .on = .node_graph_node },
        .node_graph_port_label = .{ .text = .on_surface_muted, .type = .caption, .on = .node_graph_node, .states = .{ .hovered = .{ .text = .on_surface }, .pressed = .{ .text = .on_surface }, .focused = .{ .text = .on_surface } } },
        .node_graph_port = .{ .surface = .outline, .outline = .surface_raised, .shape = .indicator },
        .node_graph_edge = .{ .surface = .outline },
        .node_graph_edge_selected = .{ .surface = .accent },
        .minimap = .{ .surface = .surface_sunken, .shape = .control, .target = .pointer },
        .minimap_item = .{ .surface = .outline },
        .minimap_viewport = .{ .surface = .accent, .outline = .accent },
    });

    fn calendarDay(comptime text: zui.design.ColorChoice(void), comptime type_role: zui.design.TypeRole) zui.design.PartAppearance(void) {
        return .{
            .text = text,
            .type = type_role,
            .on = .page,
            .shape = .indicator,
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        };
    }

    fn dropZoneOf(comptime surface: zui.design.ColorChoice(void), comptime outline: zui.design.ColorChoice(void), comptime text: zui.design.ColorChoice(void), comptime on: @EnumLiteral()) zui.design.PartAppearance(void) {
        return .{ .surface = surface, .outline = outline, .text = text, .type = .body, .on = on, .shape = .container, .padding = .{ .x = .xl, .y = .xl }, .gap = .s };
    }

    fn bannerOf(comptime surface: zui.design.ColorChoice(void), comptime text: zui.design.ColorChoice(void), comptime on: @EnumLiteral()) zui.design.PartAppearance(void) {
        return .{ .surface = surface, .text = text, .type = .body, .on = on, .shape = .container, .padding = .{ .x = .l, .y = .m }, .gap = .m };
    }

    fn badgeOf(comptime surface: zui.design.ColorChoice(void), comptime text: zui.design.ColorChoice(void), comptime on: @EnumLiteral()) zui.design.PartAppearance(void) {
        return .{ .surface = surface, .text = text, .type = .label_strong, .on = on, .shape = .chip, .padding = .{ .x = .s } };
    }

    fn levelTagOf(comptime surface: zui.design.ColorChoice(void), comptime text: zui.design.ColorChoice(void), comptime on: @EnumLiteral()) zui.design.PartAppearance(void) {
        return .{ .surface = surface, .text = text, .type = .code, .on = on, .shape = .control, .padding = .{ .x = .xs } };
    }

    fn dotOf(comptime surface: zui.design.ColorChoice(void)) zui.design.PartAppearance(void) {
        return .{ .surface = surface, .outline = .surface, .shape = .indicator };
    }

    const on_danger_hover: zui.design.PartAppearance(void).Colors = .{ .surface = .danger_container, .text = .on_danger_container };

    const on_hover_icon: zui.design.PartAppearance(void).Colors = .{ .surface = .secondary_container, .icon = .on_surface };

    fn stepperButton() zui.design.PartAppearance(void) {
        return .{
            .text = .on_surface,
            .type = .body_strong,
            .on = .number_stepper,
            .shape = .control,
            .states = .{ .hovered = on_hover, .pressed = on_hover, .disabled = .{ .text = .on_surface_muted } },
        };
    }

    fn onPage(comptime type_role: zui.design.TypeRole) zui.design.PartAppearance(void) {
        return .{ .text = .on_surface, .type = type_role, .on = .page };
    }

    fn textField(comptime errored: bool) zui.design.PartAppearance(void) {
        return .{
            .surface = .surface_sunken,
            .outline = if (errored) .danger else null,
            .text = .on_surface,
            .type = .body,
            .on = .text_field,
            .shape = .control,
            .padding = .{ .x = .m },
            .target = .pointer,
            .states = if (errored)
                .{ .focused = .{ .surface = .surface } }
            else
                .{ .hovered = .{ .outline = .outline_muted }, .focused = .{ .surface = .surface, .outline = .accent } },
            .cue = if (errored) "its error message below it" else null,
        };
    }

    fn tab(comptime text: zui.design.ColorChoice(void), comptime on: @EnumLiteral()) zui.design.PartAppearance(void) {
        return .{
            .text = text,
            .type = .label_strong,
            .on = on,
            .shape = .control,
            .padding = .{ .x = .m },
            .target = .pointer,
            .states = .{ .hovered = .{ .text = .on_surface }, .pressed = .{ .text = .on_surface } },
        };
    }

    fn filledButton(comptime surface: zui.design.ColorChoice(void), comptime text: zui.design.ColorChoice(void)) zui.design.PartAppearance(void) {
        return .{
            .surface = surface,
            .text = text,
            .type = .body_strong,
            .on = .button,
            .shape = .control,
            .padding = .{ .x = .l },
            .gap = .s,
            .target = .pointer,
        };
    }

    fn option(comptime type_role: zui.design.TypeRole) zui.design.PartAppearance(void) {
        return .{
            .text = .on_surface,
            .type = type_role,
            .on = .dropdown_popup,
            .shape = .control,
            .padding = .{ .x = .m },
            .target = .pointer,
            .states = .{ .hovered = on_hover, .pressed = on_hover },
        };
    }
};

/// The parts `DesignSkin` draws and the roles and tiers each takes from the design, as `zui_design.auditPaddingBalance` reads them.
pub const DesignedParts = Designed;

/// How a dropdown shows its options once opened.
pub const DropdownStyle = enum {
    /// A list under the field.
    list,
    /// One column sliding behind the field, which is a window onto it, the
    /// chosen option in the field; a list where the screen has no room for a
    /// row above and below the field.
    window,
};

/// How a `slidingColumn` slides to rest and fades its rows with their
/// distance from its middle.
pub const ColumnTreatment = enum {
    /// Eases out to rest; the rows fade evenly with distance.
    fade,
    /// Springs past its rest and back; the rows fade faster with distance
    /// and shrink, as on a turning drum, where the context draws transforms.
    drum,
    /// Eases in and out; the rows keep their strength but at the window's
    /// ends, where they fade in and out.
    band,
};

/// What a `slidingColumn` did this frame.
pub const ColumnOutcome = enum {
    none,
    /// A key, the wheel or a drag moved another option to the middle.
    moved,
    /// Enter, Space or a click chose the middle option; a click first moves
    /// the option it hit there.
    chosen,
    /// Escape.
    cancelled,
};

/// How much a button stands out: `primary` for the one main action,
/// `tertiary` unfilled until hovered, `danger` for one that destroys.
pub const ButtonVariant = enum {
    primary,
    secondary,
    tonal,
    tertiary,
    danger,

    pub fn part(variant: ButtonVariant) Part {
        return switch (variant) {
            .primary => .button,
            .secondary => .button_secondary,
            .tonal => .button_tonal,
            .tertiary => .button_tertiary,
            .danger => .button_danger,
        };
    }
};

/// An icon button unfilled until hovered, `tertiary`; filled in the accent
/// for the main action, `filled`; or softly filled, `tonal`.
pub const IconButtonVariant = enum {
    tertiary,
    filled,
    tonal,

    pub fn part(variant: IconButtonVariant) Part {
        return switch (variant) {
            .tertiary => .icon_button,
            .filled => .icon_button_filled,
            .tonal => .icon_button_tonal,
        };
    }
};

pub const LabelTone = enum {
    default,
    muted,
    accent,

    pub fn part(tone: LabelTone) Part {
        return switch (tone) {
            .default => .label,
            .muted => .muted_label,
            .accent => .label_accent,
        };
    }
};

/// The part a control of `size` reads its height, icon side and label type
/// from.
pub fn controlSizePart(size: zui.design.ControlSize) Part {
    return switch (size) {
        .small => .control_small,
        .medium => .control_medium,
        .large => .control_large,
    };
}

pub const DividerAxis = enum { horizontal, vertical };

/// Where a divider stops short of its parent's edges: the leading one, as
/// under an inset label, or both.
pub const DividerInset = enum { none, leading, both };

pub const ScrollAxis = enum { vertical, horizontal, both };

/// The surface a scroll area's edge fades into where more content lies beyond.
pub const EdgeFade = enum { none, page, card };

/// `.underline` for a page's sections, `.pill` for views of one thing in a
/// groove, as a segmented control.
pub const TabsStyle = enum { underline, pill };

/// A row of `navigationList`, or a section's heading above the rows after
/// it.
pub const NavigationItem = struct {
    label: []const u8,
    /// Shown at the row's end, such as how many items are unread.
    count: []const u8 = "",
    /// The keys that reach the place, shown after `count`, such as "Ctrl+1".
    shortcut: []const u8 = "",
    /// Never selected.
    heading: bool = false,
};

/// The side of its anchor an overlay opens on, flipped where only the
/// opposite side has room; `leading` and `trailing` follow the reading
/// direction.
pub const Placement = enum { below, above, leading, trailing };

pub const ToastTone = enum { neutral, success, danger };

/// How wide a stack of toasts is: as wide as its widest toast's content,
/// or as wide as a toast may be, whatever its content.
pub const ToastStackWidth = enum { widest, fixed };

/// How a banner stands out: `info` in the accent's container, the rest in
/// their status containers.
pub const BannerTone = enum {
    info,
    success,
    warning,
    danger,

    pub fn part(tone: BannerTone) Part {
        return switch (tone) {
            .info => .banner,
            .success => .banner_success,
            .warning => .banner_warning,
            .danger => .banner_danger,
        };
    }

    pub fn icon(tone: BannerTone) zui.design.Icon {
        return switch (tone) {
            .info => .info,
            .success => .success,
            .warning => .warning,
            .danger => .danger,
        };
    }
};

pub const BadgeTone = enum {
    neutral,
    accent,
    success,
    warning,
    danger,

    pub fn part(tone: BadgeTone) Part {
        return switch (tone) {
            .neutral => .badge,
            .accent => .badge_accent,
            .success => .badge_success,
            .warning => .badge_warning,
            .danger => .badge_danger,
        };
    }

    /// The dot a badge without text is.
    pub fn dotPart(tone: BadgeTone) Part {
        return switch (tone) {
            .neutral => .badge_dot,
            .accent => .badge_dot_accent,
            .success => .badge_dot_success,
            .warning => .badge_dot_warning,
            .danger => .badge_dot_danger,
        };
    }
};

/// What a skeleton stands in for: lines of text, the last one shorter; an
/// image's block; or an avatar's circle.
pub const SkeletonShape = union(enum) {
    lines: u8,
    block_aspect: f32,
    circle_diameter: f32,
};

/// An avatar's side: 24, 32, 48 or 72 in `DesignSkin`.
pub const AvatarSize = enum {
    small,
    medium,
    large,
    xlarge,

    pub fn part(size: AvatarSize) Part {
        return switch (size) {
            .small => .avatar_small,
            .medium => .avatar_medium,
            .large => .avatar_large,
            .xlarge => .avatar_xlarge,
        };
    }
};

/// Whether the person an avatar shows is there, as a dot at its corner.
pub const Presence = enum {
    online,
    away,
    offline,

    pub fn part(presence: Presence) Part {
        return switch (presence) {
            .online => .avatar_presence_online,
            .away => .avatar_presence_away,
            .offline => .avatar_presence_offline,
        };
    }
};

/// The part an avatar without its image is drawn in.
pub fn categoryPart(category: zui.design.Category) Part {
    return switch (category) {
        inline else => |known| @field(Part, "avatar_" ++ @tagName(known)),
    };
}

/// The first letters of `name`'s first and last words, in `buffer`, ASCII
/// upper-cased.
///
/// ```zig
/// var buffer: [8]u8 = undefined;
/// const shown = zui_widgets.initialsOf("Ana Ribeiro", &buffer); // "AR"
/// ```
pub fn initialsOf(name: []const u8, buffer: *[8]u8) []const u8 {
    var words = std.mem.tokenizeAny(u8, name, " \t\n");
    const first = words.next() orelse return buffer[0..0];
    var last: ?[]const u8 = null;
    while (words.next()) |word| last = word;
    var length = copyFirstCharacter(first, buffer[0..4]);
    if (last) |word| length += copyFirstCharacter(word, buffer[length..][0..4]);
    return buffer[0..length];
}

fn copyFirstCharacter(word: []const u8, into: *[4]u8) usize {
    const length = @min(std.unicode.utf8ByteSequenceLength(word[0]) catch 1, word.len);
    @memcpy(into[0..length], word[0..length]);
    if (length == 1) into[0] = std.ascii.toUpper(into[0]);
    return length;
}

/// What `ToastQueue.push` shows.
pub const Toast = struct {
    /// Copied, up to 160 bytes, cut at a character boundary.
    message: []const u8,
    /// A button's label, such as "Undo"; copied, up to 32 bytes.
    action: []const u8 = "",
    tone: ToastTone = .neutral,
    /// What `toasts` returns when this toast's action is chosen.
    tag: u32 = 0,
};

/// One toast in a `ToastQueue`'s storage.
pub const ToastEntry = struct {
    message_bytes: [toast_message_capacity]u8,
    message_len: u8,
    action_bytes: [toast_action_capacity]u8,
    action_len: u8,
    tone: ToastTone,
    tag: u32,
    key: u32,
    shown: bool,
    paused: bool,
    /// Declared one last time, so its exit fade starts from this frame.
    leaving: bool,
    deadline: zui.Instant,
    paused_seconds_left: f32,

    pub fn message(entry: *const ToastEntry) []const u8 {
        return entry.message_bytes[0..entry.message_len];
    }

    pub fn action(entry: *const ToastEntry) []const u8 {
        return entry.action_bytes[0..entry.action_len];
    }
};

/// The toasts waiting and showing, oldest first, in storage the
/// application owns.
///
/// ```zig
/// var toast_storage: [8]zui_widgets.ToastEntry = undefined;
/// var notices: zui_widgets.ToastQueue = .init(&toast_storage);
/// _ = notices.push(.{ .message = "Booking confirmed", .action = "Undo", .tone = .success, .tag = booking.id });
/// ```
pub const ToastQueue = struct {
    entries: []ToastEntry,
    len: usize = 0,
    next_key: u32 = 0,

    pub fn init(storage: []ToastEntry) ToastQueue {
        return .{ .entries = storage };
    }

    /// Queues `toast` after those already waiting; a full queue keeps the
    /// toasts it has and returns false.
    pub fn push(queue: *ToastQueue, toast: Toast) bool {
        if (queue.len == queue.entries.len) return false;
        const entry = &queue.entries[queue.len];
        entry.* = .{
            .message_bytes = undefined,
            .message_len = @intCast(copyCut(&entry.message_bytes, toast.message)),
            .action_bytes = undefined,
            .action_len = @intCast(copyCut(&entry.action_bytes, toast.action)),
            .tone = toast.tone,
            .tag = toast.tag,
            .key = queue.next_key,
            .shown = false,
            .paused = false,
            .leaving = false,
            .deadline = .zero,
            .paused_seconds_left = 0,
        };
        queue.next_key +%= 1;
        queue.len += 1;
        return true;
    }

    pub fn waiting(queue: *const ToastQueue) []const ToastEntry {
        return queue.entries[0..queue.len];
    }

    fn remove(queue: *ToastQueue, index: usize) void {
        std.mem.copyForwards(ToastEntry, queue.entries[index .. queue.len - 1], queue.entries[index + 1 .. queue.len]);
        queue.len -= 1;
    }
};

fn copyCut(buffer: []u8, bytes: []const u8) usize {
    var count = @min(bytes.len, buffer.len);
    while (count > 0 and count < bytes.len and isContinuationByte(bytes[count])) count -= 1;
    @memcpy(buffer[0..count], bytes[0..count]);
    return count;
}

/// Controls declared into a `*Ui` and styled by a skin that passes
/// `expectSkin`.
///
/// Each options' `label` is the control's name to an assistive technology.
pub fn Widgets(comptime UiType: type, comptime SkinType: type) type {
    expectSkin(UiType, SkinType);
    return struct {
        const Self = @This();
        pub const Ui = UiType;
        pub const Skin = SkinType;
        pub const TextStyle = Ui.TextStyle;
        pub const SkinStyle = Style(Ui);
        /// The handle an avatar or async image draws; `void` in a context
        /// without images.
        pub const ImageHandle = @FieldType(Ui.Image, "handle");
        const FontId = @FieldType(TextStyle, "font");

        skin: Skin,

        /// The skin's style for `part` in `state`, under `ui`'s last
        /// environment.
        ///
        /// ```zig
        /// .decoration = .{ .background = widgets.style(ui, .button, ui.widgetState(id)).background },
        /// ```
        pub fn style(self: *const Self, ui: *const Ui, part: Part, state: zui.WidgetState) SkinStyle {
            return self.skin.zuiStyle(part, state, ui.environment());
        }

        pub fn label(self: Self, ui: *Ui, content: []const u8) void {
            ui.text(content, singleLine(self.style(ui, .label, .idle).text));
        }

        pub fn mutedLabel(self: Self, ui: *Ui, content: []const u8) void {
            ui.text(content, singleLine(self.style(ui, .muted_label, .idle).text));
        }

        pub const LabelOptions = struct {
            role: zui.design.TypeRole = .body,
            tone: LabelTone = .default,
            wrap: zui.TextWrap = .none,
        };

        /// Text in a type role and tone.
        ///
        /// ```zig
        /// widgets.labelWith(ui, "Storage", .{ .role = .title });
        /// widgets.labelWith(ui, "12 GB of 50 GB used", .{ .role = .caption, .tone = .muted });
        /// ```
        pub fn labelWith(self: Self, ui: *Ui, content: []const u8, options: LabelOptions) void {
            var text_style = self.style(ui, labelPartOf(options.role), .idle).text;
            if (options.tone != .default) text_style.color = self.style(ui, options.tone.part(), .idle).text.color;
            text_style.wrap = options.wrap;
            ui.text(content, text_style);
        }

        fn labelPartOf(role: zui.design.TypeRole) Part {
            return switch (role) {
                .body => .label,
                .display => .label_display,
                .headline => .label_headline,
                .title => .label_title,
                .body_strong => .label_body_strong,
                .label => .label_label,
                .label_strong => .label_label_strong,
                .caption => .label_caption,
                .code => .label_code,
                .numeric => .label_numeric,
            };
        }

        /// Opens a row labeled `content`; declare its control, then close the
        /// row:
        ///
        /// ```zig
        /// widgets.labeledRow(ui, "Volume");
        /// _ = widgets.slider(ui, .of("volume"), &volume, .{ .max = 100 });
        /// ui.close();
        /// ```
        pub fn labeledRow(self: Self, ui: *Ui, content: []const u8) void {
            self.labeledRowWith(ui, content, .{});
        }

        pub const LabeledRowOptions = struct {
            /// Wrapped below the label.
            description: []const u8 = "",
            /// Set on every row of a card's list but the first.
            divider_above: bool = false,
            id: zui.Id = .none,
            control_below: bool = false,
        };

        /// `labeledRow` with a description or a divider:
        ///
        /// ```zig
        /// const sync = widgets.groupBox(ui, .of("sync"), "Sync", .{});
        /// widgets.labeledRowWith(ui, "Wi-Fi only", .{ .description = "Waits for Wi-Fi before uploading." });
        /// _ = widgets.toggle(ui, .of("wifi_only"), "", &app.wifi_only, .{ .label = "Wi-Fi only" });
        /// ui.close();
        /// widgets.labeledRowWith(ui, "Photos", .{ .divider_above = true });
        /// _ = widgets.toggle(ui, .of("photos"), "", &app.sync_photos, .{ .label = "Photos" });
        /// ui.close();
        /// sync.end(ui);
        /// ```
        pub fn labeledRowWith(self: Self, ui: *Ui, content: []const u8, options: LabeledRowOptions) void {
            if (options.divider_above) self.divider(ui, .{ .inset = .leading });
            const row_label = self.style(ui, .row_label, .idle);
            if (options.control_below) {
                ui.open(.{ .id = options.id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = self.style(ui, .row_description, .idle).gap } });
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            } else {
                ui.open(.{ .id = options.id, .layout = .{ .sizing = .{ .width = .grow }, .child_gap = row_label.gap, .child_alignment = .{ .y = .center } } });
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(row_label.size[0]) } } });
            }
            if (options.description.len == 0) centeredText(ui, content, singleLine(row_label.text), .vertical) else ui.text(content, singleLine(row_label.text));
            if (options.description.len != 0) ui.text(options.description, self.style(ui, .row_description, .idle).text);
            ui.close();
        }

        const ControlColumnState = struct {
            narrowest_row: u64,
            rows: u32,
        };

        pub const ControlColumnOptions = struct {
            /// The rows' width, for an application that knows it: a `choice`
            /// then takes the form it keeps in the first frame. Null is the
            /// narrowest row's in the last frame.
            width: ?f32 = null,
        };

        /// Labeled rows whose controls end on one edge, opened by
        /// `controlColumn`: each row's control sits at the end of a slot as
        /// wide as the widest control, so a dropdown, a stepper and a
        /// segmented control line up and a change of value moves nothing.
        pub const ControlColumn = struct {
            widgets: Self,
            id: zui.Id,
            /// The width beside a label, for `ChoiceOptions.room`; null in the
            /// first frame unless `ControlColumnOptions.width` gives it.
            room: ?f32,
            measures_rows: bool,

            /// Opens a labeled row in the column; declare its control, then
            /// call `endRow`.
            pub fn row(column: ControlColumn, ui: *Ui, content: []const u8, options: LabeledRowOptions) void {
                var row_options = options;
                if (column.measures_rows) column.measureRow(ui, &row_options);
                column.widgets.labeledRowWith(ui, content, row_options);
                ui.open(.{ .layout = .{ .sizing = .{ .width = if (options.control_below) .grow else .fit }, .child_alignment = .{ .x = if (options.control_below) .start else .end, .y = .center } } });
                if (!options.control_below) ui.shareWidth(column.id, .shared);
                ui.open(.{ .layout = .{ .child_gap = column.widgets.style(ui, .row_label, .idle).gap, .child_alignment = .{ .y = .center } } });
            }

            /// Finds the narrowest row for the next frame's `room`.
            fn measureRow(column: ControlColumn, ui: *Ui, options: *LabeledRowOptions) void {
                const kept = ui.state(column.id, ControlColumnState);
                if (options.id.eql(.none)) options.id = column.id.indexedChild("row", kept.rows);
                kept.rows += 1;
                if (options.control_below) return;
                const room = column.widgets.roomBesideLabel(ui, options.id.hash);
                if (room == null or column.room == null or room.? < column.room.?) ui.requestFrame();
                const narrowest = if (kept.narrowest_row != 0) column.widgets.roomBesideLabel(ui, kept.narrowest_row) else null;
                if (narrowest == null or (room != null and room.? < narrowest.?)) kept.narrowest_row = options.id.hash;
            }

            pub fn endRow(_: ControlColumn, ui: *Ui) void {
                ui.close();
                ui.close();
                ui.close();
            }
        };

        /// Starts a column of labeled rows whose controls share the widest's
        /// width from the first frame, within the room beside the labels:
        ///
        /// ```zig
        /// const column = widgets.controlColumn(ui, .of("sync.controls"));
        /// column.row(ui, "Units", .{});
        /// _ = widgets.choice(ui, .of("units"), &app.units, .{ .label = "Units", .room = column.room });
        /// column.endRow(ui);
        /// column.row(ui, "Wi-Fi only", .{ .divider_above = true });
        /// _ = widgets.toggle(ui, .of("wifi_only"), "", &app.wifi_only, .{ .label = "Wi-Fi only" });
        /// column.endRow(ui);
        /// ```
        ///
        /// A control that grows takes only its content's width in a column;
        /// give a slider or a text field a width of its own.
        pub fn controlColumn(self: Self, ui: *Ui, id: zui.Id) ControlColumn {
            return self.controlColumnWith(ui, id, .{});
        }

        /// `controlColumn` in rows of a width the application knows:
        ///
        /// ```zig
        /// const column = widgets.controlColumnWith(ui, .of("sync.controls"), .{ .width = page_width - 2 * page_padding });
        /// ```
        pub fn controlColumnWith(self: Self, ui: *Ui, id: zui.Id, options: ControlColumnOptions) ControlColumn {
            if (options.width) |width| return .{ .widgets = self, .id = id, .room = self.roomInRow(ui, width), .measures_rows = false };
            const kept = ui.state(id, ControlColumnState);
            const room = if (kept.narrowest_row != 0) self.roomBesideLabel(ui, kept.narrowest_row) else null;
            kept.* = .{ .narrowest_row = 0, .rows = 0 };
            return .{ .widgets = self, .id = id, .room = room, .measures_rows = true };
        }

        /// In the last frame's row whose id hashes to `row_hash`.
        fn roomBesideLabel(self: Self, ui: *Ui, row_hash: u64) ?f32 {
            const row = ui.rectOf(.{ .hash = row_hash }) orelse return null;
            return self.roomInRow(ui, row.width);
        }

        fn roomInRow(self: Self, ui: *Ui, row_width: f32) f32 {
            const row_label = self.style(ui, .row_label, .idle);
            return @max(0, row_width - row_label.size[0] - row_label.gap);
        }

        /// A full-width header that toggles `expanded` when clicked; returns
        /// whether it toggled.
        ///
        /// ```zig
        /// if (widgets.disclosure(ui, .of("advanced"), "Advanced", &advanced_open)) {}
        /// if (advanced_open) advancedSettings(ui);
        /// ```
        pub fn disclosure(self: Self, ui: *Ui, id: zui.Id, content: []const u8, expanded: *bool) bool {
            const toggled = ui.clicked(id);
            if (toggled) expanded.* = !expanded.*;
            const state = ui.widgetState(id);
            const header = self.style(ui, .disclosure, state);
            ui.open(.{
                .id = id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = content, .state = .{ .expanded = .of(expanded.*) } },
                .decoration = decorationOf(Ui, header, focusShown(ui, id)),
                .layout = .{
                    .sizing = .{ .width = .grow, .height = .fixed(header.size[1]) },
                    .padding = header.padding,
                    .child_gap = header.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            self.turningChevron(ui, id.child("chevron"), expanded.*, self.style(ui, .disclosure_collapsed, state), self.style(ui, .disclosure_expanded, state));
            centeredText(ui, content, singleLine(header.text), .vertical);
            ui.close();
            return toggled;
        }

        /// A chevron that points along the text while `expanded` is false and
        /// down while it is true, turning between them by `collapsed`'s motion
        /// where the context draws transforms.
        pub fn turningChevron(self: Self, ui: *Ui, id: zui.Id, expanded: bool, collapsed: SkinStyle, expanded_look: SkinStyle) void {
            if (Ui.draws_transforms) {
                const quarter_turns = animate(ui, id, f32, if (expanded) 1 else 0, collapsed.motion);
                if (quarter_turns != 0 and quarter_turns != 1) {
                    const effects: Ui.Effects = .{ .transform = .{ .rotation = quarter_turns * std.math.pi / 2.0 } };
                    ui.open(.{ .effects = &effects, .layout = .{ .child_alignment = .{ .x = .center, .y = .center } } });
                    self.icon(ui, .chevron_right, collapsed);
                    ui.close();
                    return;
                }
            }
            // A turned icon is resampled, so at rest one is drawn that needs no turn.
            self.icon(ui, if (expanded) .chevron_down else .chevron_right, if (expanded) expanded_look else collapsed);
        }

        /// Draws the skin's icon `name`, its shape in the middle of what holds
        /// it, falling back to `look.glyph`, else counting it in
        /// `Diagnostics.missing_icons`.
        pub fn icon(self: Self, ui: *Ui, name: zui.design.Icon, look: SkinStyle) void {
            self.iconCentered(ui, name, look, .both);
        }

        fn iconCentered(self: Self, ui: *Ui, name: zui.design.Icon, look: SkinStyle, axes: InkAxes) void {
            if (self.iconGlyph(name)) |glyph| {
                centeredText(ui, glyph.utf8(), glyphStyle(glyph, look), axes);
            } else if (look.glyph.len != 0) {
                centeredText(ui, look.glyph, singleLine(look.text), axes);
            } else ui.countMissingIcon();
        }

        /// How wide `icon` draws, or null where it draws nothing.
        fn iconWidth(self: Self, ui: *Ui, name: zui.design.Icon, look: SkinStyle) ?f32 {
            if (self.iconGlyph(name)) |glyph| return centeredWidth(ui, glyph.utf8(), glyphStyle(glyph, look));
            if (look.glyph.len != 0) return centeredWidth(ui, look.glyph, singleLine(look.text));
            return null;
        }

        fn glyphStyle(glyph: zui.design.IconGlyph, look: SkinStyle) TextStyle {
            var icon_style = singleLine(look.text);
            icon_style.font = fontOf(glyph.font);
            if (look.size[0] > 0) icon_style.size = look.size[0];
            return icon_style;
        }

        fn iconGlyph(self: Self, name: zui.design.Icon) ?zui.design.IconGlyph {
            return if (@hasDecl(Skin, "zuiIcon")) self.skin.zuiIcon(name) else null;
        }

        fn fontOf(index: u32) FontId {
            return switch (@typeInfo(FontId)) {
                .int => @intCast(index),
                .@"enum" => @enumFromInt(index),
                else => @compileError("zui_widgets: icons need a FontId that is an integer or an enum, got " ++ @typeName(FontId)),
            };
        }

        pub const ButtonOptions = struct {
            disabled: bool = false,
            /// `.fit` is at least twice the button's height.
            width: zui.Sizing = .fit,
            variant: ButtonVariant = .primary,
            size: zui.design.ControlSize = .medium,
            leading_icon: ?zui.design.Icon = null,
        };

        /// True in the frame it is clicked or activated.
        ///
        /// ```zig
        /// if (widgets.button(ui, .of("export"), "Export", .{ .variant = .secondary, .size = .small, .leading_icon = .arrow_down })) app.exportReport();
        /// ```
        pub fn button(self: Self, ui: *Ui, id: zui.Id, content: []const u8, options: ButtonOptions) bool {
            const state = stateOf(ui, id, options.disabled);
            const look = self.style(ui, options.variant.part(), state);
            const control = self.style(ui, controlSizePart(options.size), state);
            var label_style = singleLine(control.text);
            label_style.color = look.text.color;
            var width = options.width;
            if (width.rule == .fit) width.min = @max(width.min, control.size[1] * 2);
            var padding = look.padding;
            if (width.rule == .fixed) {
                padding.left = 0;
                padding.right = 0;
            }
            const scale = pressScale(ui, id, look);
            const effects: Ui.Effects = .{ .transform = .{ .scale = @splat(scale) } };
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .semantics = .{ .role = .button, .label = content },
                .decoration = decorationOf(Ui, look, focusShown(ui, id)),
                .effects = if (scale != 1) &effects else null,
                .layout = .{
                    .sizing = .{ .width = width, .height = .fixed(control.size[1]) },
                    .padding = padding,
                    .child_gap = look.gap,
                    .child_alignment = .{ .x = .center, .y = .center },
                },
            });
            if (options.leading_icon) |name| {
                var icon_look = look;
                icon_look.size[0] = control.size[0];
                icon_look.glyph = "";
                self.icon(ui, name, icon_look);
            }
            centeredText(ui, content, label_style, if (options.leading_icon == null) .both else .vertical);
            ui.close();
            return ui.clicked(id);
        }

        fn pressScale(ui: *Ui, id: zui.Id, look: SkinStyle) f32 {
            if (!Ui.draws_transforms) return 1;
            return animate(ui, id.child("press"), f32, look.scale, look.motion);
        }

        pub const CheckboxOptions = struct {
            disabled: bool = false,
            /// `content` when empty.
            label: []const u8 = "",
        };

        /// Toggles `checked` when clicked and returns whether it did; an empty
        /// `content` draws the box alone.
        pub fn checkbox(self: Self, ui: *Ui, id: zui.Id, content: []const u8, checked: *bool, options: CheckboxOptions) bool {
            const toggled = ui.clicked(id);
            if (toggled) checked.* = !checked.*;

            const state = stateOf(ui, id, options.disabled);
            const row = self.style(ui, .checkbox, state);
            const mark = self.style(ui, .checkbox_mark, state);
            const grown = animate(ui, id.child("mark"), f32, if (checked.*) 1 else 0, mark.motion);
            const box = blendedStyle(Ui, self.style(ui, .checkbox_box, state), self.style(ui, .checkbox_box_checked, state), grown);
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .semantics = .{ .role = .checkbox, .label = if (options.label.len != 0) options.label else content, .state = .{ .checked = .of(checked.*) } },
                .hit_size = box.hit_size,
                .layout = .{ .sizing = .{ .width = .fitBetween(row.size[0], std.math.inf(f32)), .height = .fixed(row.size[1]) }, .child_gap = row.gap, .child_alignment = .{ .y = .center } },
            });
            ui.open(.{
                .decoration = decorationOf(Ui, box, focusShown(ui, id)),
                .layout = .{
                    .sizing = .{ .width = .fixed(box.size[0]), .height = .fixed(box.size[1]) },
                    .child_alignment = .{ .x = .center, .y = .center },
                },
            });
            if (grown > 0) self.checkMark(ui, mark, box.size[0], grown);
            ui.close();
            if (content.len != 0) centeredText(ui, content, singleLine(row.text), .vertical);
            ui.close();
            return toggled;
        }

        /// The design's check icon, else a path where the context draws
        /// paths, else the skin's glyph, grown to `grown` of `mark`'s size.
        /// A terminal has no icon font, so among its cells it is the glyph.
        fn checkMark(self: Self, ui: *Ui, mark: SkinStyle, box_side: f32, grown: f32) void {
            var look = mark;
            look.text.color = faded(mark.text.color, grown);
            const steps_per_unit = ui.pixelsPerUnit();
            const draws_cells = steps_per_unit[1] < steps_per_unit[0];
            if (draws_cells and look.glyph.len != 0) return centeredText(ui, look.glyph, singleLine(look.text), .both);
            if (comptime Ui.RenderCommand.draws_paths) if (self.iconGlyph(.check) == null) return drawCheckPath(ui, look, box_side, grown);
            const scale = if (Ui.draws_transforms) grown else 1;
            const effects: Ui.Effects = .{ .transform = .{ .scale = @splat(scale) } };
            if (look.size[0] > 0) look.size = @splat(sideCenteredIn(box_side, look.size[0], steps_per_unit[1]));
            ui.open(.{ .effects = if (scale != 1) &effects else null });
            self.iconCentered(ui, .check, look, .both);
            ui.close();
        }

        /// `side`, less a step if need be so that a square of it lands in the
        /// middle of one of `within` in whole device steps.
        fn sideCenteredIn(within: f32, side: f32, steps_per_unit: f32) f32 {
            const outer = @round(within * steps_per_unit);
            const inner = @round(side * steps_per_unit);
            return (if (@mod(outer - inner, 2) != 0) inner - 1 else inner) / steps_per_unit;
        }

        fn drawCheckPath(ui: *Ui, look: SkinStyle, box_side: f32, grown: f32) void {
            const side = sideCenteredIn(box_side, look.size[0], ui.pixelsPerUnit()[0]);
            var points: [check_path_corners.len][2]f32 = undefined;
            for (&points, check_path_corners) |*point, corner| {
                point.* = .{ side * (0.5 + (corner[0] - 0.5) * grown), side * (0.5 + (corner[1] - 0.5) * grown) };
            }
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) } } });
            ui.path(&points, .{ .stroke = .{ .width = side * check_stroke_share * grown, .color = look.text.color, .cap = .round } });
            ui.close();
        }

        /// Draws `path` with a pen on `id`, which must declare
        /// `.gestures.custom`. Other pointers keep the element's own gestures.
        /// True in the frame the pen lifts.
        ///
        /// ```zig
        /// ui.open(.{ .id = map_id, .gestures = .{ .pan = .both, .zoom = true, .custom = true } });
        /// if (widgets.lasso(ui, map_id, &app.selection)) app.selectInside(app.selection.points());
        /// ```
        pub fn lasso(self: Self, ui: *Ui, id: zui.Id, path: *Lasso) bool {
            _ = self;
            var finished = false;
            var events = ui.pointerEvents(id);
            while (events.next()) |event| switch (event) {
                .pointer_down => |down| {
                    if (down.pointer.kind != .pen or path.pen != null) {
                        ui.decline(down.pointer.id);
                        continue;
                    }
                    ui.claim(down.pointer.id);
                    path.pen = down.pointer.id;
                    path.len = 0;
                    path.add(down.pointer.position);
                },
                .pointer_move => |moved| if (path.pen == moved.pointer.id) path.add(moved.pointer.position),
                .pointer_up => |lifted| if (path.pen == lifted.pointer.id) {
                    path.add(lifted.pointer.position);
                    path.pen = null;
                    finished = true;
                },
                .pointer_cancel => |pointer_id| if (path.pen == pointer_id) {
                    path.pen = null;
                    path.len = 0;
                },
                else => {},
            };
            return finished;
        }

        pub const SliderOptions = struct {
            min: f64 = 0,
            max: f64 = 1,
            /// Snaps the value to `min + n * step`; integers always round.
            step: ?f64 = null,
            disabled: bool = false,
            width: zui.Sizing = .grow,
            label: []const u8 = "",
            /// A tick at each `step`, when there are few enough.
            ticks: bool = false,
            /// Shows the value above the thumb while dragged.
            bubble: bool = true,
        };

        /// Edits the integer or float behind `value` and returns whether it
        /// changed. A list around it scrolls only on a vertical drag.
        pub fn slider(self: Self, ui: *Ui, id: zui.Id, value: anytype, options: SliderOptions) bool {
            const Value = NumberPointee(@TypeOf(value), "slider");
            const state = stateOf(ui, id, options.disabled);
            const thumb = self.style(ui, .slider_thumb, state);
            const range = options.max - options.min;
            const previous: f64 = numberToFloat(value.*);
            var proposed = previous;
            const key_step = options.step orelse if (@typeInfo(Value) == .int) 1 else range / 100;

            if (!options.disabled) {
                if (pointerActivated(ui, id)) if (ui.pointerLocal(id)) |local| if (ui.rectOf(id)) |rect| {
                    const travel = rect.width - thumb.size[0];
                    if (travel > 0) proposed = options.min + range * (local[0] - thumb.size[0] / 2) / travel;
                };
                if (ui.focused(id)) for (ui.keyEvents()) |key_event| switch (key_event.key) {
                    .page_down => proposed -= key_step * 10,
                    .page_up => proposed += key_step * 10,
                    .home => proposed = options.min,
                    .end => proposed = options.max,
                    else => {},
                };
                if (ui.adjusted(id)) |steps| proposed += key_step * @as(f64, @floatFromInt(steps));
            }

            var changed = false;
            if (proposed != previous) {
                const stored = floatToNumber(Value, snap(proposed, options));
                changed = stored != value.*;
                value.* = stored;
            }

            const current: f64 = numberToFloat(value.*);
            const fraction: f32 = if (range > 0) @floatCast(std.math.clamp((current - options.min) / range, 0, 1)) else 0;
            const filled = self.style(ui, .slider_filled, state);
            const empty = self.style(ui, .slider_empty, state);
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .gestures = .{ .pan = .horizontal },
                .semantics = .{
                    .role = .slider,
                    .label = options.label,
                    .value = .{ .range = .{ .value = current, .min = options.min, .max = options.max, .step = key_step } },
                    .actions = .initOne(.adjust),
                },
                .decoration = .{ .border = if (focusShown(ui, id)) thumb.focus_ring else null, .corner_radius = thumb.corner_radius, .corner_shape = thumb.corner_shape },
                .layout = .{ .sizing = .{ .width = options.width, .height = .fixed(self.style(ui, .slider, state).size[1]) }, .child_alignment = .{ .y = .center } },
            });
            // Each half keeps half a thumb as padding and the grow weights split
            // the rest at the value, so both halves meet at the thumb's
            // center, behind it, without last frame's width.
            const filled_id = id.child("filled");
            ui.box(.{
                .id = filled_id,
                .decoration = decorationOf(Ui, filled, false),
                .layout = .{ .sizing = .{ .width = .growWeighted(fraction), .height = .fixed(filled.size[1]) }, .padding = .{ .left = thumb.size[0] / 2 } },
            });
            ui.box(.{
                .decoration = decorationOf(Ui, empty, false),
                .layout = .{ .sizing = .{ .width = .growWeighted(1 - fraction), .height = .fixed(empty.size[1]) }, .padding = .{ .right = thumb.size[0] / 2 } },
            });
            if (options.ticks) if (options.step) |step| self.sliderTicks(ui, id, thumb.size[0], fraction, step, options, state);
            const thumb_id = id.child("thumb");
            ui.box(.{
                .id = thumb_id,
                .floating = .{ .attach_to = .{ .element = filled_id }, .anchor = .center, .attach_point = .center_right, .capture = false, .clip = .target },
                .decoration = decorationOf(Ui, thumb, false),
                .layout = .{ .sizing = .{ .width = .fixed(thumb.size[0]), .height = .fixed(thumb.size[1]) } },
            });
            if (options.bubble and !options.disabled and ui.pressed(id)) self.sliderBubble(ui, thumb_id, Value, current, key_step);
            ui.close();
            return changed;
        }

        /// Draws nothing in the first frame: placed from last frame's
        /// rectangle.
        fn sliderTicks(self: Self, ui: *Ui, id: zui.Id, thumb_side: f32, fraction: f32, step: f64, options: SliderOptions, state: zui.WidgetState) void {
            const range = options.max - options.min;
            if (step <= 0 or range <= 0) return;
            const intervals = @floor(range / step + 1e-9);
            if (intervals < 1 or intervals > slider_ticks_most) return;
            const rect = ui.rectOf(id) orelse return ui.requestFrame();
            const filled = self.style(ui, .slider_tick_filled, state);
            const empty = self.style(ui, .slider_tick_empty, state);
            const travel = rect.width - thumb_side;
            const count: usize = @intFromFloat(intervals);
            for (0..count + 1) |index| {
                const at: f32 = @floatCast(@as(f64, @floatFromInt(index)) * step / range);
                if (@abs(at - fraction) * travel < thumb_side / 2) continue;
                const tick = if (at < fraction) filled else empty;
                ui.box(.{
                    .floating = .{ .attach_to = .parent, .anchor = .center_left, .attach_point = .center_left, .offset = .{ thumb_side / 2 + at * travel - tick.size[0] / 2, 0 }, .capture = false, .clip = .target },
                    .decoration = decorationOf(Ui, tick, false),
                    .layout = .{ .sizing = .{ .width = .fixed(tick.size[0]), .height = .fixed(tick.size[1]) } },
                });
            }
        }

        fn sliderBubble(self: Self, ui: *Ui, thumb_id: zui.Id, comptime Value: type, value: f64, key_step: f64) void {
            const bubble = self.style(ui, .slider_bubble, .idle);
            var digits: [32]u8 = undefined;
            const shown = if (@typeInfo(Value) == .int or @round(key_step) == key_step)
                std.fmt.bufPrint(&digits, "{d}", .{@round(value)}) catch ""
            else
                std.fmt.bufPrint(&digits, "{d:.2}", .{value}) catch "";
            ui.open(.{
                .floating = .{ .attach_to = .{ .element = thumb_id }, .anchor = .bottom_center, .attach_point = .top_center, .offset = .{ 0, -bubble.gap }, .z = popup_layer, .capture = false },
                .decoration = decorationOf(Ui, bubble, false),
                .layout = .{ .padding = bubble.padding, .child_alignment = .{ .x = .center, .y = .center } },
            });
            centeredText(ui, shown, singleLine(bubble.text), .both);
            ui.close();
        }

        fn snap(proposed: f64, options: SliderOptions) f64 {
            var snapped = proposed;
            if (options.step) |step| if (step > 0) {
                snapped = options.min + @round((proposed - options.min) / step) * step;
            };
            return std.math.clamp(snapped, @min(options.min, options.max), @max(options.min, options.max));
        }

        pub const TextFieldOptions = struct {
            placeholder: []const u8 = "",
            /// `placeholder` when empty.
            label: []const u8 = "",
            show_label: bool = false,
            /// Wrapped below the field.
            help: []const u8 = "",
            /// Replaces `help` and outlines the field in the danger color.
            error_message: []const u8 = "",
            leading_icon: ?zui.design.Icon = null,
            /// Text at the field's end, such as a unit.
            trailing: []const u8 = "",
            /// Chooses the on-screen keyboard; `password` and `pin` hide the
            /// text from the input method, draw `mask` in its place and give
            /// assistive technology no value.
            purpose: zui.TextPurpose = .text,
            /// Drawn once for each character of a concealed field.
            mask: []const u8 = default_mask,
            disabled: bool = false,
            width: zui.Sizing = .grow,
        };

        const default_mask = "•";
        const masked_run_bytes = 96;
        const masked_value_bytes = 1024;

        pub const TextFieldResult = struct {
            changed: bool = false,
            /// Enter was pressed while focused.
            submitted: bool = false,
        };

        const Caret = struct {
            position: u32,
            was_focused: bool,
            /// Lets a host edit made against an older revision be dropped.
            revision: u32,
            was_blinking: bool,
            blink_started_at: zui.Instant,
        };

        /// One line of editable text, holding the host's text-input session
        /// while focused.
        ///
        /// ```zig
        /// _ = widgets.textField(ui, .of("email"), &app.email, .{
        ///     .label = "Email",
        ///     .show_label = true,
        ///     .help = "We send the receipt here.",
        ///     .error_message = if (app.email_valid) "" else "Enter an address like ada@example.com.",
        /// });
        /// ```
        pub fn textField(self: Self, ui: *Ui, id: zui.Id, text: *EditableText, options: TextFieldOptions) TextFieldResult {
            const errored = options.error_message.len != 0;
            const framed = options.show_label or options.help.len != 0 or errored;
            if (framed) {
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width }, .child_gap = self.style(ui, .text_field_label, .idle).gap } });
                if (options.show_label) ui.text(options.label, singleLine(self.style(ui, .text_field_label, .idle).text));
            }
            const result = self.editableLine(ui, id, text, .{
                .field = if (errored) .text_field_error else .text_field,
                .placeholder = options.placeholder,
                .label = options.label,
                .leading_icon = options.leading_icon,
                .trailing = options.trailing,
                .purpose = options.purpose,
                .mask = options.mask,
                .disabled = options.disabled,
                .width = if (framed) .grow else options.width,
            });
            if (framed) {
                if (errored) {
                    const message = self.style(ui, .text_field_error_message, .idle);
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = message.gap } });
                    const error_icon = self.style(ui, .text_field_error_icon, .idle);
                    const first_line_height = @max(ui.measureText("0", singleLine(message.text))[1], error_icon.size[0]);
                    ui.open(.{ .layout = .{ .sizing = .{ .height = .fixed(first_line_height) }, .child_alignment = .{ .y = .center } } });
                    self.icon(ui, .alert, error_icon);
                    ui.close();
                    ui.text(options.error_message, message.text);
                    ui.close();
                } else if (options.help.len != 0) {
                    ui.text(options.help, self.style(ui, .text_field_help, .idle).text);
                }
                ui.close();
            }
            return result;
        }

        const Line = struct {
            field: Part,
            placeholder: []const u8,
            label: []const u8,
            leading_icon: ?zui.design.Icon,
            leading_part: Part = .text_field_icon,
            trailing: []const u8 = "",
            shortcut: []const u8 = "",
            clearable: bool = false,
            purpose: zui.TextPurpose = .text,
            mask: []const u8 = default_mask,
            disabled: bool,
            width: zui.Sizing,
        };

        fn editableLine(self: Self, ui: *Ui, id: zui.Id, text: *EditableText, options: Line) TextFieldResult {
            const state = textEntryStateOf(ui, id, options.disabled);
            const field = self.style(ui, options.field, state);
            const caret_look = self.style(ui, .text_field_caret, state);
            const clear_id = id.child("clear");
            var cleared = false;
            if (options.clearable and !options.disabled and text.len != 0 and ui.clicked(clear_id)) {
                text.set("");
                cleared = true;
                ui.requestFocus(id);
            }
            const text_style = singleLine(field.text);
            const mask: ?[]const u8 = if (options.purpose == .password or options.purpose == .pin) options.mask else null;
            const scroll_id = id.child("scroll");
            const caret = ui.state(id, Caret);
            const focused = ui.focused(id) and !options.disabled;
            var result: TextFieldResult = .{ .changed = cleared };

            var position = boundaryAtOrBefore(text.slice(), caret.position);
            var moved_itself = cleared or (focused and !caret.was_focused);
            if (focused and !caret.was_focused) position = text.len;
            caret.was_focused = focused;

            if (!options.disabled and pointerActivated(ui, id)) if (ui.pointerLocal(scroll_id)) |local| {
                position = nearestCharacterBoundary(ui, text.slice(), mask, text_style, local[0] + ui.scrollOffset(scroll_id)[0]);
                moved_itself = true;
            };

            if (focused) {
                const edits = ui.textEdits();
                var edits_passed: usize = 0;
                var changed_by_key = false;
                for (ui.keyEvents()) |key_event| {
                    while (!changed_by_key and edits_passed < edits.len and !key_event.at.isBefore(edits[edits_passed].at)) : (edits_passed += 1) {
                        if (applyTextEdit(id, text, &position, caret.revision, edits[edits_passed])) result.changed = true;
                    }
                    const position_before_key = position;
                    const len_before_key = text.len;
                    switch (key_event.key) {
                        .left => position = previousBoundary(text.slice(), position),
                        .right => position = nextBoundary(text.slice(), position),
                        .home => position = 0,
                        .end => position = text.len,
                        .backspace => if (position > 0) {
                            const start = previousBoundary(text.slice(), position);
                            text.remove(start, position);
                            position = start;
                            result.changed = true;
                        },
                        .delete => if (position < text.len) {
                            text.remove(position, nextBoundary(text.slice(), position));
                            result.changed = true;
                        },
                        .enter, .numpad_enter => result.submitted = true,
                        else => {},
                    }
                    if (position != position_before_key or text.len != len_before_key) changed_by_key = true;
                }
                if (!changed_by_key) for (edits[edits_passed..]) |edit| {
                    if (applyTextEdit(id, text, &position, caret.revision, edit)) result.changed = true;
                };

                var printable: [Ui.limits.max_text_input_bytes]u8 = undefined;
                var printable_len: usize = 0;
                for (ui.typedText()) |byte| {
                    if (byte < 0x20 or byte == 0x7f) continue;
                    printable[printable_len] = byte;
                    printable_len += 1;
                }
                const inserted = text.insert(position, printable[0..printable_len]);
                position += inserted;
                if (inserted != 0) result.changed = true;
                if (changed_by_key or inserted != 0) moved_itself = true;
            }
            const composing = if (focused) ui.composition() else null;
            const blinking = focused and composing == null and ui.environment().window_focused;
            if (!caret.was_blinking or moved_itself or result.changed or position != caret.position) caret.blink_started_at = ui.now();
            caret.was_blinking = blinking;
            const caret_shown = focused and (!blinking or blinkShown(ui, caret.blink_started_at));
            caret.position = @intCast(position);
            if (moved_itself) caret.revision +%= 1;

            const shown = shownAround(text.slice(), position, composing);
            const before = text.slice()[0..shown.before_end];
            const after = text.slice()[shown.after_start..];
            if (focused) if (ui.rectOf(scroll_id)) |visible| {
                const caret_left = shownWidth(ui, before, mask, text_style) + shownWidth(ui, shown.composed_before, mask, text_style);
                const caret_right = caret_left + caret_look.size[0];
                var offset = ui.scrollOffset(scroll_id);
                if (caret_left < offset[0]) offset[0] = caret_left;
                if (caret_right > offset[0] + visible.width) offset[0] = caret_right - visible.width;
                ui.setScrollOffset(scroll_id, offset);
            };

            var masked_value: [masked_value_bytes]u8 = undefined;
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .text,
                .semantics = .{ .role = .text_field, .label = if (options.label.len != 0) options.label else options.placeholder, .value = .{ .text = if (mask) |shown_mask| maskRun(&masked_value, characterCount(text.slice()), shown_mask) else text.slice() } },
                .decoration = decorationOf(Ui, field, ui.focused(id)),
                .layout = .{
                    .sizing = .{ .width = options.width, .height = .fixed(field.size[1]) },
                    .padding = field.padding,
                    .child_gap = if (options.field == .search_field) field.gap else if (options.leading_icon != null or options.trailing.len != 0) field.padding.left else 0,
                    .child_alignment = .{ .y = .center },
                },
            });
            if (options.leading_icon) |name| self.icon(ui, name, self.style(ui, options.leading_part, state));
            ui.open(.{
                .id = scroll_id,
                .scroll = .{ .horizontal = true, .vertical = false },
                .layout = .{ .sizing = .grow_both, .padding = linePadding(ui, text_style), .child_alignment = .{ .y = .center } },
            });
            const placeholder_visible = text.len == 0 and composing == null and options.placeholder.len != 0;
            if (text.len == 0 and !focused) {
                if (placeholder_visible) ui.text(options.placeholder, singleLine(self.style(ui, .text_field_placeholder, state).text));
            } else {
                shownText(ui, before, mask, text_style);
                composedText(ui, id.child("composed before"), shown.composed_before, mask, text_style);
                ui.box(.{
                    .id = id.child("caret"),
                    .floating = if (placeholder_visible) .{ .anchor = .center_left, .attach_point = .center_left, .capture = false } else null,
                    .decoration = .{
                        .background = if (caret_shown) caret_look.background else null,
                    },
                    .layout = .{ .sizing = .{ .width = .fixed(caret_look.size[0]), .height = .fixed(text_style.size) } },
                });
                composedText(ui, id.child("composed after"), shown.composed_after, mask, text_style);
                shownText(ui, after, mask, text_style);
                if (placeholder_visible) ui.text(options.placeholder, singleLine(self.style(ui, .text_field_placeholder, state).text));
            }
            ui.close();
            if (options.trailing.len != 0) textOnBaseline(ui, options.trailing, singleLine(self.style(ui, .text_field_trailing, state).text), text_style);
            if (options.shortcut.len != 0 and text.len == 0 and !focused) {
                const hint = self.style(ui, .search_field_shortcut, state);
                ui.open(.{ .decoration = decorationOf(Ui, hint, false), .layout = .{ .padding = hint.padding, .child_alignment = .{ .y = .center } } });
                centeredText(ui, options.shortcut, singleLine(hint.text), .both);
                ui.close();
            }
            if (options.clearable and text.len != 0 and !options.disabled) {
                const clear = self.style(ui, .search_field_clear, nestedState(ui, clear_id, state));
                ui.open(.{
                    .id = clear_id,
                    .interactive = true,
                    .cursor = .pointer,
                    .semantics = .{ .role = .button, .label = "Clear" },
                    .decoration = decorationOf(Ui, clear, false),
                    .layout = .{ .sizing = .{ .width = .fixed(clear.size[1]), .height = .fixed(clear.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
                });
                self.icon(ui, .close, clear);
                ui.close();
            }
            ui.close();
            ui.requestTextInput(.{
                .editable = id,
                .caret = id.child("caret"),
                .text = text.slice(),
                .selection = .{ caret.position, caret.position },
                .revision = caret.revision,
                .purpose = options.purpose,
            });
            return result;
        }

        /// Asks for a frame at the next flip.
        fn blinkShown(ui: *Ui, started_at: zui.Instant) bool {
            const half_seconds = ui.environment().caret_blink_seconds;
            if (!(half_seconds > 0)) return true;
            const half_ns = @max(zui.Instant.zero.addSeconds(half_seconds).nanoseconds, shortest_blink_ns);
            const flips = (ui.now().nanoseconds -| started_at.nanoseconds) / half_ns;
            ui.requestFrameAt(started_at.addNanoseconds((flips + 1) *| half_ns));
            return flips % 2 == 0;
        }

        /// False for an edit made against another field or an older revision.
        fn applyTextEdit(id: zui.Id, text: *EditableText, position: *usize, revision: u32, edit: zui.TextEdit) bool {
            if (edit.field != id.hash or edit.revision != revision) return false;
            const start = boundaryAtOrBefore(text.slice(), @min(edit.replace[0], text.len));
            const end = boundaryAtOrBefore(text.slice(), std.math.clamp(edit.replace[1], start, text.len));
            text.remove(start, end);
            const inserted = text.insert(start, edit.text);
            position.* = if (edit.selection) |selection| boundaryAtOrBefore(text.slice(), @min(selection[1], text.len)) else start + inserted;
            return true;
        }

        const ShownAround = struct {
            before_end: usize,
            composed_before: []const u8 = "",
            composed_after: []const u8 = "",
            after_start: usize,
        };

        /// The composed text replaces its range, split at the input method's
        /// caret.
        fn shownAround(text: []const u8, position: usize, composing: ?zui.Composition) ShownAround {
            const preedit = composing orelse return .{ .before_end = position, .after_start = position };
            var before_end = position;
            var after_start = position;
            if (preedit.replace) |replaced| {
                before_end = boundaryAtOrBefore(text, @min(replaced[0], text.len));
                after_start = boundaryAtOrBefore(text, std.math.clamp(replaced[1], before_end, text.len));
            }
            const split = boundaryAtOrBefore(preedit.text, @min(preedit.caret, preedit.text.len));
            return .{ .before_end = before_end, .composed_before = preedit.text[0..split], .composed_after = preedit.text[split..], .after_start = after_start };
        }

        fn composedText(ui: *Ui, id: zui.Id, composed: []const u8, mask: ?[]const u8, text_style: TextStyle) void {
            if (composed.len == 0) return;
            ui.open(.{ .id = id, .decoration = .{ .border = .{ .color = text_style.color, .widths = .{ .bottom = 1 } } } });
            shownText(ui, composed, mask, text_style);
            ui.close();
        }

        /// Draws `text`, or one `mask` for each of its characters, in runs
        /// laid side by side.
        fn shownText(ui: *Ui, text: []const u8, mask: ?[]const u8, text_style: TextStyle) void {
            if (text.len == 0) return;
            const shown_mask = mask orelse return ui.text(text, text_style);
            if (shown_mask.len == 0) return;
            if (shown_mask.len > masked_run_bytes) {
                for (0..characterCount(text)) |_| ui.text(shown_mask, text_style);
                return;
            }
            var run: [masked_run_bytes]u8 = undefined;
            var remaining = characterCount(text);
            while (remaining != 0) {
                const masks = maskRun(&run, remaining, shown_mask);
                ui.text(masks, text_style);
                remaining -= masks.len / shown_mask.len;
            }
        }

        /// As many whole copies of `mask` as `count` asks for and `buffer` holds.
        fn maskRun(buffer: []u8, count: usize, mask: []const u8) []const u8 {
            if (mask.len == 0) return buffer[0..0];
            const kept = @min(count, buffer.len / mask.len);
            for (0..kept) |index| @memcpy(buffer[index * mask.len ..][0..mask.len], mask);
            return buffer[0 .. kept * mask.len];
        }

        fn shownWidth(ui: *Ui, text: []const u8, mask: ?[]const u8, text_style: TextStyle) f32 {
            if (text.len == 0) return 0;
            const shown_mask = mask orelse return ui.measureText(text, text_style)[0];
            if (shown_mask.len == 0) return 0;
            return @as(f32, @floatFromInt(characterCount(text))) * ui.measureText(shown_mask, text_style)[0];
        }

        fn nearestCharacterBoundary(ui: *Ui, text: []const u8, mask: ?[]const u8, text_style: TextStyle, x: f32) usize {
            var nearest: usize = 0;
            var nearest_distance = @abs(x);
            var boundary: usize = 0;
            while (boundary < text.len) {
                boundary = nextBoundary(text, boundary);
                const width = shownWidth(ui, text[0..boundary], mask, text_style);
                const distance = @abs(width - x);
                if (distance < nearest_distance) {
                    nearest = boundary;
                    nearest_distance = distance;
                } else if (width > x) break;
            }
            return nearest;
        }

        pub const DropdownOptions = struct {
            disabled: bool = false,
            label: []const u8 = "",
            /// `.fit` prefers the widest label, so the size holds as the
            /// selection changes, and narrows with the room or the width's
            /// `max`; a label wider than the field is cut short with an
            /// ellipsis unless `wraps_label`.
            width: zui.Sizing = .fit,
            /// Wraps a label wider than the control; needs a width other than
            /// `.fit`.
            wraps_label: bool = false,
            style: DropdownStyle = .list,
            /// How `.window`'s column slides and fades.
            treatment: ColumnTreatment = .drum,
        };

        const Popup = struct {
            open: bool,
            as_window: bool,
            window_reach: u8,
            /// The option in the window's middle, chosen by Enter.
            highlighted: usize,
        };

        /// A button showing `labels[selected.*]` that opens a list of `labels`;
        /// returns true when one is chosen into `selected`.
        pub fn dropdown(self: Self, ui: *Ui, id: zui.Id, selected: *usize, labels: []const []const u8, options: DropdownOptions) bool {
            const popup = ui.state(id, Popup);
            const backdrop_id = id.child("backdrop");
            var changed = false;
            var opening = false;

            if (options.disabled) {
                popup.open = false;
            } else if (ui.clicked(id)) {
                popup.open = !popup.open;
                opening = popup.open;
                if (popup.open) {
                    const reach = if (options.style == .window) self.windowReach(ui, id, labels.len) else null;
                    popup.as_window = reach != null;
                    popup.window_reach = reach orelse 0;
                    popup.highlighted = @min(selected.*, labels.len -| 1);
                    if (popup.as_window) {
                        ui.requestFocus(windowColumnId(id));
                    } else if (selected.* < labels.len) {
                        ui.requestFocus(id.indexedChild("option", selected.*));
                    }
                }
            } else if (popup.open) {
                if (ui.clicked(backdrop_id)) popup.open = false;
                if (ui.keyPressed(.escape) or ui.dismissed(id.child("popup"))) {
                    popup.open = false;
                    ui.requestFocus(id);
                }
                for (0..labels.len) |index| {
                    if (!ui.clicked(id.indexedChild("option", index))) continue;
                    changed = selected.* != index;
                    selected.* = index;
                    popup.open = false;
                    ui.requestFocus(id);
                }
            } else if (ui.focused(id) and labels.len != 0) {
                const previous = selected.*;
                if (ui.keyPressed(.down)) selected.* = if (selected.* + 1 < labels.len) selected.* + 1 else @min(selected.*, labels.len - 1);
                if (ui.keyPressed(.up) and selected.* > 0) selected.* = @min(selected.*, labels.len) - 1;
                changed = selected.* != previous;
            }

            // Declared before the field, which it floats over, so the field
            // shows an option chosen in it this frame.
            if (popup.open and popup.as_window) switch (self.declareWindow(ui, id, backdrop_id, popup, selected.*, labels, options)) {
                .chosen => {
                    changed = selected.* != popup.highlighted;
                    selected.* = popup.highlighted;
                    popup.open = false;
                    ui.requestFocus(id);
                },
                .cancelled => {
                    popup.open = false;
                    ui.requestFocus(id);
                },
                .none, .moved => {},
            };

            const state = stateOf(ui, id, options.disabled);
            const look = self.style(ui, .dropdown, state);
            const indicator = self.style(ui, .dropdown_indicator, state);
            const wraps_label = options.wraps_label;
            var text_style = look.text;
            text_style.wrap = if (wraps_label) .words else .ellipsis;
            const indicator_style = singleLine(indicator.text);
            var width = options.width;
            if (width.rule == .fit) {
                const indicator_width = if (self.iconGlyph(.chevron_down) != null) indicator.size[0] else ui.measureText(indicator.glyph, indicator_style)[0];
                const beside_label = indicator_width + 2 * look.gap + look.padding.total(.x);
                var widest_label: f32 = 0;
                for (labels) |option_label| widest_label = @max(widest_label, ui.measureText(option_label, text_style)[0]);
                width.amount = @max(width.amount, widest_label + beside_label);
            }
            const selected_label = if (selected.* < labels.len) labels[selected.*] else "";
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .semantics = .{ .role = .combo_box, .label = options.label, .value = .{ .text = selected_label }, .state = .{ .expanded = .of(popup.open) } },
                .decoration = decorationOf(Ui, look, focusShown(ui, id)),
                .layout = .{
                    .sizing = .{ .width = width, .height = if (wraps_label) .fitBetween(look.size[1], std.math.inf(f32)) else .fixed(look.size[1]) },
                    .padding = look.padding,
                    .child_gap = look.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            centeredText(ui, selected_label, text_style, .vertical);
            ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
            self.icon(ui, .chevron_down, indicator);
            ui.close();

            if (popup.open and !popup.as_window) self.declarePopup(ui, id, backdrop_id, selected.*, labels, opening);
            return changed;
        }

        fn declareBackdrop(ui: *Ui, backdrop_id: zui.Id, layer: i16) void {
            const viewport = ui.viewport();
            ui.box(.{
                .id = backdrop_id,
                .interactive = true,
                .floating = .{ .attach_to = .root, .z = layer },
                .layout = .{ .sizing = .{ .width = .fixed(viewport[0]), .height = .fixed(viewport[1]) } },
            });
        }

        fn windowColumnId(dropdown_id: zui.Id) zui.Id {
            return dropdown_id.child("column");
        }

        /// The most rows, up to `window_greatest_reach`, that fit above and
        /// below the field's middle on the screen, or null where not even
        /// one does.
        fn windowReach(self: Self, ui: *const Ui, id: zui.Id, count: usize) ?u8 {
            const field = ui.rectOf(id) orelse return null;
            const row_height = self.style(ui, .dropdown_option, .idle).size[1];
            const middle = field.y + field.height / 2;
            const room = @min(middle, ui.viewport()[1] - middle);
            const most: usize = @min(window_greatest_reach, count -| 1);
            const least: usize = @min(1, most);
            var reach = most + 1;
            while (reach > least) {
                reach -= 1;
                if ((@as(f32, @floatFromInt(reach)) + 0.5) * row_height <= room) return @intCast(reach);
            }
            return null;
        }

        fn declareWindow(self: Self, ui: *Ui, id: zui.Id, backdrop_id: zui.Id, popup: *Popup, selected: usize, labels: []const []const u8, options: DropdownOptions) ColumnOutcome {
            const list = self.style(ui, .dropdown_popup, .idle);
            declareBackdrop(ui, backdrop_id, list.layer);
            const field_width = if (ui.rectOf(id)) |rect| rect.width else 0;
            const effects = overlayEffects(list, 1, .{ 0.5, 0.5 });
            ui.open(.{
                .id = id.child("popup"),
                .effects = effectsOrNull(&effects),
                .focus_scope = true,
                .semantics = .{ .role = .group, .actions = .initOne(.dismiss) },
                .floating = .{ .attach_to = .{ .element = id }, .anchor = .center_left, .attach_point = .center_left, .z = list.layer +| 1 },
                .decoration = overlayDecorationOf(list),
                .layout = .{ .sizing = .{ .width = .fixed(field_width) } },
            });
            const outcome = self.slidingColumn(ui, windowColumnId(id), &popup.highlighted, labels, .{
                .label = options.label,
                .reach = popup.window_reach,
                .width = .grow,
                .treatment = options.treatment,
                .selected = selected,
            });
            ui.close();
            return outcome;
        }

        pub const SlidingColumnOptions = struct {
            label: []const u8 = "",
            /// Rows in view above and below the middle one.
            reach: usize = 2,
            /// `.fit` is as wide as the widest label.
            width: zui.Sizing = .fit,
            treatment: ColumnTreatment = .drum,
            /// The option drawn in the selected option's look.
            selected: ?usize = null,
        };

        const ColumnMotion = struct {
            /// Where the column was drawn: the option at the middle, between
            /// two while it moves.
            shown: f32,
            /// Names a fresh rest motion each time a drag lets the column
            /// go, so it starts from where it was let go.
            releases: u32,
            /// The wheel's travel since it last moved the column an option.
            wheel_travel: f32,
            follows_pointer: bool,
        };

        /// A window `2 * reach + 1` rows tall onto `labels` as one column,
        /// `middle.*` at rest in its middle. The arrow keys, Page Up, Page
        /// Down, Home, End, a click on a row, the wheel, an option a notch,
        /// and a drag move the column, which slides to rest on an option
        /// through the motion of `dropdown_option`, and lands at once under
        /// reduced motion. The wheel and a drag need
        /// `Config.features.gestures`.
        ///
        /// ```zig
        /// switch (widgets.slidingColumn(ui, .of("hour"), &app.hour, &hour_labels, .{ .label = "Hour" })) {
        ///     .chosen => app.picking = false,
        ///     .none, .moved, .cancelled => {},
        /// }
        /// ```
        pub fn slidingColumn(self: Self, ui: *Ui, id: zui.Id, middle: *usize, labels: []const []const u8, options: SlidingColumnOptions) ColumnOutcome {
            const row_look = self.style(ui, .dropdown_option, .idle);
            const row_height = @max(row_look.size[1], 1);
            const reach: f32 = @floatFromInt(options.reach);
            const last = labels.len -| 1;
            const motion = ui.state(id, ColumnMotion);
            const was_declared = ui.rectOf(id) != null;
            if (!was_declared) {
                motion.follows_pointer = false;
                motion.releases +%= 1;
            }
            middle.* = @min(middle.*, last);
            const before = middle.*;
            var outcome: ColumnOutcome = .none;

            var activated_by_key = false;
            if (ui.focused(id)) for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .down => middle.* = @min(middle.* + 1, last),
                .up => middle.* -|= 1,
                .page_down => middle.* = @min(middle.* + @max(options.reach, 1), last),
                .page_up => middle.* -|= @max(options.reach, 1),
                .home => middle.* = 0,
                .end => middle.* = last,
                .enter, .numpad_enter, .space => activated_by_key = true,
                .escape => outcome = .cancelled,
                else => {},
            };

            var moved_by_pointer = false;
            if (comptime Ui.features.gestures) if (ui.manipulation(id)) |moved| {
                // Unpressed, a manipulation is the wheel, or a flung drag
                // coasting on.
                if (ui.pressed(id) or motion.follows_pointer) {
                    motion.shown = std.math.clamp(motion.shown - moved.translation[1] / row_height, 0, @as(f32, @floatFromInt(last)));
                    motion.follows_pointer = true;
                    motion.wheel_travel = 0;
                    moved_by_pointer = true;
                    middle.* = @intFromFloat(@round(motion.shown));
                } else {
                    motion.wheel_travel += moved.translation[1];
                    if (@abs(motion.wheel_travel) >= wheel_notch_share * row_height) {
                        middle.* = if (motion.wheel_travel > 0) middle.* -| 1 else @min(middle.* + 1, last);
                        motion.wheel_travel = 0;
                    }
                }
            };

            if (ui.clicked(id) and outcome == .none) {
                if (!activated_by_key) if (rowAtPointer(ui, id, motion.shown, row_height, last)) |row| {
                    middle.* = row;
                };
                outcome = .chosen;
            }

            const column_motion = columnMotion(row_look.motion, options.treatment);
            const let_go = motion.follows_pointer and !moved_by_pointer and !ui.pressed(id);
            if (let_go) {
                motion.follows_pointer = false;
                motion.releases +%= 1;
                _ = animate(ui, id.indexedChild("rest", motion.releases), f32, motion.shown, column_motion);
            }
            const shown = if (motion.follows_pointer) motion.shown else animate(ui, id.indexedChild("rest", motion.releases), f32, @floatFromInt(middle.*), column_motion);
            motion.shown = shown;
            if (outcome == .none and middle.* != before) outcome = .moved;

            var width = options.width;
            if (width.rule == .fit) {
                var widest_label: f32 = 0;
                for (labels) |option_label| widest_label = @max(widest_label, ui.measureText(option_label, row_look.text)[0]);
                width.amount = @max(width.amount, row_look.size[0], widest_label + row_look.padding.total(.x));
            }
            const list = self.style(ui, .dropdown_popup, .idle);
            ui.open(.{
                .id = id,
                .focusable = true,
                .cursor = .pointer,
                .gestures = .{ .pan = .vertical },
                .clip = .both,
                .semantics = .{ .role = .list_box, .label = options.label, .value = .{ .text = if (labels.len != 0) labels[middle.*] else "" } },
                .decoration = .{ .border = if (focusShown(ui, id)) row_look.focus_ring else null, .corner_radius = list.corner_radius, .corner_shape = list.corner_shape },
                .layout = .{ .sizing = .{ .width = width, .height = .fixed((2 * reach + 1) * row_height) } },
            });
            const lens = self.style(ui, .dropdown_option, .hovered);
            ui.box(.{
                .floating = .{ .anchor = .center_left, .attach_point = .center_left, .z = 0, .capture = false, .clip = .target },
                .decoration = decorationOf(Ui, lens, false),
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(row_height) } },
            });
            const nearest_first = @max(@floor(shown - reach - 1), 0);
            const first: usize = @intFromFloat(nearest_first);
            const beyond: usize = @min(@as(usize, @intFromFloat(@max(@ceil(shown + reach + 1), 0))) + 1, labels.len);
            for (first..beyond) |index| {
                const distance = @abs(@as(f32, @floatFromInt(index)) - shown);
                const strength = columnRowStrength(options.treatment, distance, reach);
                if (strength <= 0) continue;
                const is_selected = options.selected == index;
                const look = self.style(ui, if (is_selected) .dropdown_option_selected else .dropdown_option, .idle);
                const scale = if (Ui.draws_transforms and options.treatment == .drum) drumScale(distance, reach) else 1;
                const effects: Ui.Effects = .{ .transform = if (scale != 1) .{ .scale = @splat(scale) } else null };
                ui.open(.{
                    .id = id.indexedChild("option", index),
                    .effects = effectsOrNull(&effects),
                    .floating = .{ .offset = .{ 0, (reach + @as(f32, @floatFromInt(index)) - shown) * row_height }, .z = 0, .capture = false, .clip = .target },
                    .semantics = .{ .role = .option, .label = labels[index], .state = .{ .selected = index == middle.* } },
                    .layout = .{
                        .sizing = .{ .width = .grow, .height = .fixed(row_height) },
                        .padding = .{ .left = look.padding.left, .right = look.padding.right },
                        .child_alignment = .{ .y = .center },
                    },
                });
                centeredText(ui, labels[index], singleLine(look.text), .vertical);
                // Laid over the text rather than fading its color, so the
                // contrast audit reads the label as the design draws it.
                if (strength < 1) if (list.background) |surface| ui.box(.{
                    .floating = .{ .z = 0, .capture = false, .clip = .target },
                    .decoration = .{ .background = faded(surface, 1 - strength) },
                    .layout = .{ .sizing = .grow_both },
                });
                ui.close();
            }
            ui.close();
            return outcome;
        }

        fn rowAtPointer(ui: *const Ui, id: zui.Id, shown: f32, row_height: f32, last: usize) ?usize {
            const local = ui.pointerLocal(id) orelse return null;
            const rect = ui.rectOf(id) orelse return null;
            if (local[1] < 0 or local[1] >= rect.height) return null;
            const row = @round(shown + (local[1] - rect.height / 2) / row_height);
            return @min(@as(usize, @intFromFloat(@max(row, 0))), last);
        }

        fn declarePopup(self: Self, ui: *Ui, id: zui.Id, backdrop_id: zui.Id, selected: usize, labels: []const []const u8, opening: bool) void {
            const list = self.style(ui, .dropdown_popup, .idle);
            const backdrop_layer = list.layer;
            declareBackdrop(ui, backdrop_id, backdrop_layer);
            const button_width = if (ui.rectOf(id)) |rect| rect.width else 0;
            const placed = placeBeside(ui, id, id.child("popup"), .below, list.gap, .start);
            const entered = entrance(ui, id.child("popup").child("enter"), opening, list.motion);
            const effects = overlayEffects(list, enteredScale(entered), placed.origin);
            ui.open(.{
                .id = id.child("popup"),
                .effects = effectsOrNull(&effects),
                .focus_scope = true,
                .semantics = .{ .role = .list_box, .actions = .initOne(.dismiss) },
                .floating = slid(placed, entered, backdrop_layer +| 1, true, .context),
                .decoration = overlayDecorationOf(list),
                .layout = .{
                    .direction = .top_to_bottom,
                    .padding = list.padding,
                    .sizing = .{ .width = .fitBetween(button_width, std.math.inf(f32)) },
                },
            });
            for (labels, 0..) |option_label, index| {
                const option_id = id.indexedChild("option", index);
                const option = self.style(ui, if (index == selected) .dropdown_option_selected else .dropdown_option, ui.widgetState(option_id));
                ui.open(.{
                    .id = option_id,
                    .focusable = true,
                    .cursor = .pointer,
                    .semantics = .{ .role = .option, .label = option_label, .state = .{ .selected = index == selected } },
                    .decoration = decorationOf(Ui, option, focusShown(ui, option_id)),
                    .layout = .{
                        .sizing = .{ .width = .grow, .height = .fixed(option.size[1]) },
                        .padding = option.padding,
                        .child_alignment = .{ .y = .center },
                    },
                });
                centeredText(ui, option_label, singleLine(option.text), .vertical);
                if (index == selected) {
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    self.icon(ui, .check, self.style(ui, .dropdown_check, ui.widgetState(option_id)));
                }
                ui.close();
            }
            ui.close();
        }

        pub fn DropdownEnumOptions(comptime Enum: type) type {
            return struct {
                disabled: bool = false,
                label: []const u8 = "",
                /// As `DropdownOptions.width`.
                width: zui.Sizing = .fit,
                /// Null labels the tags with `labelFromIdentifier`.
                labels: ?TagLabels(Enum) = null,
                /// As `DropdownOptions.wraps_label`.
                wraps_label: bool = false,
                style: DropdownStyle = .list,
                /// As `DropdownOptions.treatment`.
                treatment: ColumnTreatment = .drum,
            };
        }

        /// `dropdown` over an enum's named tags.
        ///
        /// ```zig
        /// _ = widgets.dropdownEnum(ui, .of("sort"), &app.sort, .{
        ///     .label = catalog.text(.sort_by, .{}),
        ///     .labels = .{ .name = catalog.text(.sort_name, .{}), .size = catalog.text(.sort_size, .{}) },
        /// });
        /// ```
        pub fn dropdownEnum(self: Self, ui: *Ui, id: zui.Id, value: anytype, options: DropdownEnumOptions(EnumPointee(@TypeOf(value), "dropdownEnum"))) bool {
            const Enum = EnumPointee(@TypeOf(value), "dropdownEnum");
            const tags = @typeInfo(Enum).@"enum".fields;
            const labels = labelsInTagOrder(Enum, options.labels);
            var selected: usize = tags.len;
            inline for (tags, 0..) |tag, index| {
                if (@intFromEnum(value.*) == tag.value) selected = index;
            }
            if (!self.dropdown(ui, id, &selected, &labels, .{ .disabled = options.disabled, .label = options.label, .width = options.width, .wraps_label = options.wraps_label, .style = options.style, .treatment = options.treatment })) return false;
            inline for (tags, 0..) |tag, index| {
                if (index == selected) value.* = @enumFromInt(tag.value);
            }
            return true;
        }

        pub const CardOptions = struct {
            /// Focusable and clickable as a button.
            interactive: bool = false,
            /// Read only when `interactive`.
            label: []const u8 = "",
            width: zui.Sizing = .grow,
            height: zui.Sizing = .fit,
        };

        /// Opens a card, its content in a column; close it with `ui.close()`.
        /// True in the frame an interactive card is clicked or activated.
        ///
        /// ```zig
        /// if (widgets.card(ui, .of("notes"), .{ .interactive = true, .label = "Release notes" })) app.open(.release_notes);
        /// widgets.cardTitle(ui, "Release notes");
        /// widgets.cardBody(ui, "Version 2.4 adds offline sync.");
        /// ui.close();
        /// ```
        pub fn card(self: Self, ui: *Ui, id: zui.Id, options: CardOptions) bool {
            const interactive = options.interactive;
            const look = self.style(ui, .card, if (interactive) ui.widgetState(id) else .idle);
            const scale = if (interactive and Ui.draws_transforms) animate(ui, id.child("press"), f32, look.scale, look.motion) else 1;
            const effects: Ui.Effects = .{ .shadow = look.shadow, .transform = if (scale != 1) .{ .scale = @splat(scale) } else null };
            ui.open(.{
                .id = id,
                .focusable = interactive,
                .cursor = if (interactive) .pointer else null,
                .semantics = if (interactive) .{ .role = .button, .label = options.label } else null,
                .decoration = decorationOf(Ui, look, interactive and focusShown(ui, id)),
                .effects = if (look.shadow != null or scale != 1) &effects else null,
                .layout = .{
                    .direction = .top_to_bottom,
                    .sizing = .{ .width = options.width, .height = options.height },
                    .padding = look.padding,
                    .child_gap = look.gap,
                },
            });
            return interactive and ui.clicked(id);
        }

        /// A card's title, wrapped to its width.
        pub fn cardTitle(self: Self, ui: *Ui, content: []const u8) void {
            ui.text(content, self.style(ui, .card_title, .idle).text);
        }

        /// A card's text, wrapped to its width.
        pub fn cardBody(self: Self, ui: *Ui, content: []const u8) void {
            ui.text(content, self.style(ui, .card_body, .idle).text);
        }

        pub const DividerOptions = struct {
            axis: DividerAxis = .horizontal,
            inset: DividerInset = .none,
            /// Centered, breaking the line.
            label: ?[]const u8 = null,
        };

        /// A line across its parent, or down it, between groups of content.
        ///
        /// ```zig
        /// widgets.divider(ui, .{ .label = "or" });
        /// ```
        pub fn divider(self: Self, ui: *Ui, options: DividerOptions) void {
            const line = self.style(ui, .divider, .idle);
            const label_look = if (options.label != null) self.style(ui, .divider_label, .idle) else line;
            const leading: f32 = if (options.inset == .none) 0 else line.padding.left;
            const trailing: f32 = if (options.inset == .both) line.padding.left else 0;
            const horizontal = options.axis == .horizontal;
            ui.open(.{ .layout = .{
                .direction = if (horizontal) .left_to_right else .top_to_bottom,
                .sizing = if (horizontal) .{ .width = .grow } else .{ .height = .grow },
                .padding = if (horizontal) .{ .left = leading, .right = trailing } else .{ .top = leading, .bottom = trailing },
                .child_gap = label_look.gap,
                .child_alignment = .{ .x = .center, .y = .center },
            } });
            dividerLine(ui, line, horizontal);
            if (options.label) |content| {
                centeredText(ui, content, singleLine(label_look.text), .both);
                dividerLine(ui, line, horizontal);
            }
            ui.close();
        }

        fn dividerLine(ui: *Ui, line: SkinStyle, horizontal: bool) void {
            ui.box(.{
                .decoration = .{ .background = line.background },
                .layout = .{ .sizing = if (horizontal) .{ .width = .grow, .height = .fixed(line.size[0]) } else .{ .width = .fixed(line.size[0]), .height = .grow } },
            });
        }

        pub const ScrollAreaOptions = struct {
            axis: ScrollAxis = .vertical,
            width: zui.Sizing = .grow,
            height: zui.Sizing = .grow,
            direction: zui.Direction = .top_to_bottom,
            padding: zui.Edges = .zero,
            child_gap: f32 = 0,
            label: []const u8 = "",
            /// Drawn only where the context draws gradients.
            edge_fade: EdgeFade = .page,
            /// The `z` of its scrollbars and fades; at 0 they paint over its
            /// content in place.
            layer: i16 = 0,
            /// Its scrollbars', drawn in the area's own `layer`. The ticks and
            /// the label's text are the vertical one's where it scrolls both
            /// ways.
            scrollbar: ScrollbarOptions = .{},
        };

        /// What `scrollArea` opened, which `end` closes.
        pub const ScrollArea = struct {
            widgets: Self,
            id: zui.Id,
            options: ScrollAreaOptions,

            pub fn end(area: ScrollArea, ui: *Ui) void {
                ui.close();
                const axes = scrolledAxes(area.options.axis);
                const overflow = overflowOf(ui, area.id);
                const bars_cross = axes[0] and axes[1] and overflow[0] >= 0.5 and overflow[1] >= 0.5;
                const room_at_end = if (bars_cross) area.widgets.scrollbarRoom(ui) else 0;
                for ([_]zui.Axis{ .x, .y }) |axis| {
                    if (axes[@intFromEnum(axis)]) area.widgets.edgeFades(ui, area.id, axis, area.options);
                }
                for ([_]zui.Axis{ .x, .y }) |axis| {
                    if (!axes[@intFromEnum(axis)]) continue;
                    var options = area.options.scrollbar;
                    options.layer = area.options.layer;
                    if (axis == .x and axes[1]) {
                        options.ticks = &.{};
                        if (options.position_label) |*position_label| position_label.text = "";
                    }
                    area.widgets.scrollbarBefore(ui, area.id, contentId(area.id), axis, options, room_at_end);
                }
                ui.close();
            }
        };

        /// Opens a view that scrolls its content, over whose edge its bar lies,
        /// taking no space; declare the content, then call `end` on what it
        /// returns:
        ///
        /// ```zig
        /// const history = widgets.scrollArea(ui, .of("history"), .{ .height = .fixed(240), .child_gap = 4 });
        /// for (app.events) |event| widgets.label(ui, event.summary);
        /// history.end(ui);
        /// ```
        pub fn scrollArea(self: Self, ui: *Ui, id: zui.Id, options: ScrollAreaOptions) ScrollArea {
            const axes = scrolledAxes(options.axis);
            const view = ui.rectOf(id);
            const overflow = overflowOf(ui, id);
            const overflows = (axes[0] and overflow[0] > 0) or (axes[1] and overflow[1] > 0);
            if (ui.focused(id)) if (view) |rect| scrollByKeys(ui, id, axes, .{ rect.width, rect.height }, overflow);

            const look = self.style(ui, .scroll_area, ui.widgetState(id));
            ui.open(.{
                .id = id,
                .interactive = true,
                .focusable = overflows,
                .scroll = .{ .horizontal = axes[0], .vertical = axes[1] },
                .semantics = .{ .role = .scroll_area, .label = options.label },
                .decoration = .{ .border = if (focusShown(ui, id)) look.focus_ring else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width, .height = options.height } },
            });
            ui.open(.{
                .id = contentId(id),
                .layout = .{
                    .direction = options.direction,
                    .sizing = .{ .width = if (axes[0]) .fit else .grow, .height = if (axes[1]) .fit else .grow },
                    .padding = options.padding,
                    .child_gap = options.child_gap,
                },
            });
            return .{ .widgets = self, .id = id, .options = options };
        }

        fn contentId(area_id: zui.Id) zui.Id {
            return area_id.child("content");
        }

        fn scrolledAxes(axis: ScrollAxis) [2]bool {
            return .{ axis != .vertical, axis != .horizontal };
        }

        /// Last frame's overflow on each axis.
        fn overflowOf(ui: *const Ui, id: zui.Id) [2]f32 {
            const view = ui.rectOf(id) orelse return .{ 0, 0 };
            const content = ui.rectOf(contentId(id)) orelse return .{ 0, 0 };
            return .{ @max(content.width - view.width, 0), @max(content.height - view.height, 0) };
        }

        fn scrollByKeys(ui: *Ui, id: zui.Id, axes: [2]bool, view: [2]f32, overflow: [2]f32) void {
            const paged: usize = if (axes[1]) 1 else 0;
            const previous = ui.scrollOffset(id);
            var offset = previous;
            for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .up => offset[1] -= keyboard_scroll_step,
                .down => offset[1] += keyboard_scroll_step,
                .left => offset[0] -= keyboard_scroll_step,
                .right => offset[0] += keyboard_scroll_step,
                .page_up => offset[paged] -= view[paged] * page_share,
                .page_down => offset[paged] += view[paged] * page_share,
                .home => offset[paged] = 0,
                .end => offset[paged] = overflow[paged],
                else => {},
            };
            for (0..2) |axis| offset[axis] = if (axes[axis]) std.math.clamp(offset[axis], 0, overflow[axis]) else 0;
            if (!std.meta.eql(offset, previous)) ui.setScrollOffset(id, offset);
        }

        const ScrollbarMotion = struct {
            fades_at: zui.Instant,
            turns_back_at: zui.Instant,
            lifted_at: zui.Instant,
            repeats_at: zui.Instant,
            last_offset: f32,
            /// How far the thumb has turned into the handle, 0 to 1.
            turned: f32,
            pressed_at: f32,
            thumb_start_when_pressed: f32,
            flicks: u8,
            seen: bool,
            finger_moved: bool,
            lifted: bool,
            flicks_forward: bool,
            is_handle: bool,
            held: bool,
            drags: bool,
            was_dragged: bool,
            has_repeated: bool,

            fn countFlicks(motion: *ScrollbarMotion, finger_is_down: bool, moved: f32, now: zui.Instant) void {
                if (finger_is_down) {
                    motion.lifted = false;
                    if (moved != 0) motion.finger_moved = true;
                    return;
                }
                if (motion.finger_moved) {
                    motion.finger_moved = false;
                    motion.lifted = true;
                    motion.lifted_at = now;
                }
                if (!motion.lifted) return;
                if (now.secondsSince(motion.lifted_at) > 0.1) {
                    motion.lifted = false;
                } else if (@abs(moved) > 1) {
                    motion.lifted = false;
                    const forward = moved > 0;
                    if (forward != motion.flicks_forward) motion.flicks = 0;
                    motion.flicks_forward = forward;
                    motion.flicks +|= 1;
                }
            }
        };

        /// Going to a tick, and which one was last gone to.
        const ScrollbarTravel = struct {
            began: zui.Instant,
            from: f32,
            to: f32,
            /// One past its index; 0 for none.
            last_tick: u32,
            active: bool,

            fn at(travel: ScrollbarTravel, now: zui.Instant) f32 {
                const left = 1 - std.math.clamp(now.secondsSince(travel.began) / scroll_to_tick_seconds, 0, 1);
                return travel.to + (travel.from - travel.to) * left * left * left;
            }
        };

        /// What a click on the strip beside the thumb does.
        pub const ScrollStripClick = enum {
            /// A page toward the click, and again while it is held until the
            /// thumb is under the pointer.
            pages,
            /// The thumb goes under the pointer, which then drags it.
            jumps,
        };

        /// When a finger's thumb, which only shows the place, turns into a
        /// handle to drag.
        pub const ScrollHandle = union(enum) {
            /// After this many flicks one way, while more than a view remains.
            after_flicks: u8,
            /// While the content is longer than this many strong flicks.
            beyond_flicks: f32,
            never,
        };

        /// A place marked on a scrollbar.
        pub const ScrollTick = struct {
            /// Its place in the content, 0 at the start and 1 at the end.
            at: f32,
            /// Shown while the pointer is over it, where ticks take clicks.
            name: []const u8 = "",
        };

        /// What a scrollbar says beside its thumb while it is dragged.
        pub const ScrollPositionLabel = struct {
            /// Such as "June 2026"; how far it is, in percent, when empty.
            text: []const u8 = "",
            /// `above` for a finger and `beside` for a mouse when null.
            /// Where `above` has no room, at the start, the label is beside.
            place: ?ScrollLabelPlace = null,
        };

        pub const ScrollLabelPlace = enum { beside, above, below };

        /// ```zig
        /// const photos = widgets.scrollArea(ui, .of("photos"), .{ .scrollbar = .{
        ///     .position_label = .{ .text = app.monthInView() },
        ///     .ticks = &.{ .{ .at = 0.25, .name = "2025" }, .{ .at = 0.7, .name = "2026" } },
        ///     .ticks_clickable = true,
        /// } });
        /// ```
        pub const ScrollbarOptions = struct {
            /// Its `z`; at 0 it paints over the content in place.
            layer: i16 = 0,
            shown: ScrollbarShown = .by_setting,
            strip_click: ScrollStripClick = .pages,
            handle: ScrollHandle = .{ .after_flicks = 2 },
            position_label: ?ScrollPositionLabel = null,
            /// In order of their place. Those too close to hit apart are drawn
            /// as one, whose clicks go to each in turn.
            ticks: []const ScrollTick = &.{},
            ticks_clickable: bool = false,
        };

        pub const ScrollbarShown = enum {
            /// Follows the environment's `scroll_bars`; `overlay` shows it only
            /// while in use.
            by_setting,
            /// Whenever the content does not fit.
            always,
        };

        /// How wide a scrollbar draws with its margins, for content that must
        /// not lie beneath it:
        ///
        /// ```zig
        /// ui.open(.{ .id = lines_id, .layout = .{ .padding = .{ .right = widgets.scrollbarRoom(ui) } } });
        /// ```
        pub fn scrollbarRoom(self: Self, ui: *Ui) f32 {
            const thumb = self.style(ui, .scroll_thumb, .hovered);
            return thumb.size[0] + 2 * thumb.padding.top;
        }

        /// The scrollbar along `axis` of `scroll_id`, whose one child
        /// `content_id` holds what it scrolls. Its strip takes the pointer over
        /// the content's edge, drawn or not. Declare it inside the container,
        /// after the content:
        ///
        /// ```zig
        /// ui.open(.{ .id = table_id, .scroll = .{}, .layout = .{ .sizing = .grow_both } });
        /// ui.open(.{ .id = table_id.child("rows"), .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
        /// declareRows(ui);
        /// ui.close();
        /// widgets.scrollbar(ui, table_id, table_id.child("rows"), .y, .{});
        /// ui.close();
        /// ```
        pub fn scrollbar(self: Self, ui: *Ui, scroll_id: zui.Id, content_id: zui.Id, axis: zui.Axis, options: ScrollbarOptions) void {
            self.scrollbarBefore(ui, scroll_id, content_id, axis, options, 0);
        }

        /// Ends `room_at_end` before the view does, where another bar crosses it.
        fn scrollbarBefore(self: Self, ui: *Ui, scroll_id: zui.Id, content_id: zui.Id, axis: zui.Axis, options: ScrollbarOptions, room_at_end: f32) void {
            const along = @intFromEnum(axis);
            const vertical = axis == .y;
            const view = ui.rectOf(scroll_id) orelse return;
            const content = ui.rectOf(content_id) orelse return;
            const view_length = if (vertical) view.height else view.width;
            const content_length = if (vertical) content.height else content.width;
            const overflow = content_length - view_length;
            const strip_length = view_length - room_at_end;
            if (overflow < 0.5 or strip_length <= 0) return;

            const now = ui.now();
            const strip_id = if (vertical) scroll_id.child("vertical_track") else scroll_id.child("horizontal_track");
            const thumb_id = strip_id.child("thumb");
            const motion = ui.state(strip_id, ScrollbarMotion);
            const pointer = ui.primaryPointer();
            const by_finger = usesFinger(ui);
            const strip = self.style(ui, .scroll_track, .idle);
            const over_strip = !by_finger and (ui.hovered(strip_id) or ui.hovered(thumb_id));
            const resting = self.style(ui, .scroll_thumb, .idle);
            const inset = wholeSteps(ui, resting.padding.top, axis);
            const room = @max(strip_length - 2 * inset, 0);
            const bar_length = std.math.clamp(room * view_length / content_length, @min(resting.size[1], room), room);
            const handle: SkinStyle = if (by_finger or motion.turned > 0) self.style(ui, .scroll_handle, if (motion.drags) .pressed else .idle) else .{};
            const handle_fits = handle.size[1] > 0 and handle.hit_size[1] < strip_length;
            const drawn_length_before = between(bar_length, handle.size[1], motion.turned);
            const travel_before = room - drawn_length_before;

            var offset = ui.scrollOffset(scroll_id);
            const moved = if (motion.seen) offset[along] - motion.last_offset else 0;
            const thumb_start_before = inset + travel_before * offset[along] / overflow;
            const pointer_along: ?f32 = if (pointer) |found| found.position[along] - (if (vertical) view.y else view.x) else null;

            const ticks_take_clicks = options.ticks_clickable and options.ticks.len != 0;
            const going: ?*ScrollbarTravel = if (ticks_take_clicks) ui.state(strip_id.child("travel"), ScrollbarTravel) else null;
            var pressed_tick = false;
            var chosen_group: ?ScrollTickGroups.Group = null;
            if (going) |travel| {
                if (travel.active) {
                    if (@abs(moved) > 1) travel.active = false else {
                        offset[along] = travel.at(now);
                        travel.active = now.isBefore(travel.began.addSeconds(scroll_to_tick_seconds));
                        ui.requestFrame();
                    }
                }
                var groups: ScrollTickGroups = .of(options.ticks, strip_length, by_finger);
                while (groups.next()) |group| {
                    const tick_id = strip_id.indexedChild("tick", group.first);
                    if (ui.pressed(tick_id)) pressed_tick = true;
                    if (ui.clicked(tick_id)) chosen_group = group;
                }
            }

            const thumb_is_dragged_by_pointer = !by_finger or motion.is_handle;
            const pressed_thumb = ui.pressed(thumb_id) and thumb_is_dragged_by_pointer;
            const pressed_strip = !by_finger and (ui.pressed(strip_id) or pressed_tick);
            // A press moves to what the scrolled thumb lies on, so the button is
            // what tells that it lasts.
            const still_held = motion.held and pointer != null and pointer.?.buttons.contains(.primary);
            if (pointer_along != null and (pressed_thumb or pressed_strip or still_held)) {
                const place = pointer_along.?;
                if (!motion.held) {
                    motion.held = true;
                    motion.drags = pressed_thumb;
                    motion.was_dragged = false;
                    motion.has_repeated = false;
                    motion.pressed_at = place;
                    motion.thumb_start_when_pressed = thumb_start_before;
                    motion.repeats_at = now.addSeconds(ui.environment().key_repeat_delay_seconds);
                    if (ui.pressed(strip_id) and options.strip_click == .jumps) {
                        motion.drags = true;
                        motion.was_dragged = true;
                        motion.thumb_start_when_pressed = place - drawn_length_before / 2;
                    }
                }
                if (@abs(place - motion.pressed_at) > scroll_drag_slop and !motion.was_dragged) {
                    motion.drags = true;
                    motion.was_dragged = true;
                    motion.thumb_start_when_pressed = thumb_start_before;
                }
                if (motion.was_dragged) {
                    if (travel_before > 0) offset[along] = std.math.clamp((motion.thumb_start_when_pressed + place - motion.pressed_at - inset) / travel_before * overflow, 0, overflow);
                } else if (!motion.drags and !pressed_tick and ui.environment().key_repeat_interval_seconds > 0) {
                    if (!now.isBefore(motion.repeats_at)) {
                        offset[along] = pagedToward(place, thumb_start_before, drawn_length_before, offset[along], view_length, overflow);
                        motion.repeats_at = now.addSeconds(ui.environment().key_repeat_interval_seconds * scroll_page_repeat_stretch);
                        motion.has_repeated = true;
                    }
                    ui.requestFrameAt(motion.repeats_at);
                }
                if (going) |travel| travel.active = false;
            } else {
                const ended_as_click = !motion.was_dragged and !motion.has_repeated;
                motion.held = false;
                motion.drags = false;
                motion.was_dragged = false;
                motion.has_repeated = false;
                if (ended_as_click) if (pointer_along) |place| {
                    if (going != null and !by_finger and (ui.clicked(strip_id) or ui.clicked(thumb_id))) chosen_group = tickGroupAt(options.ticks, strip_length, place);
                    if (chosen_group == null and ui.clicked(strip_id)) offset[along] = switch (options.strip_click) {
                        .pages => pagedToward(place, thumb_start_before, drawn_length_before, offset[along], view_length, overflow),
                        .jumps => if (travel_before > 0) std.math.clamp((place - drawn_length_before / 2 - inset) / travel_before * overflow, 0, overflow) else offset[along],
                    };
                };
                if (going) |travel| if (chosen_group) |group| {
                    const tick = group.after(travel.last_tick);
                    const beyond_a_quarter_view = options.ticks[tick].at * content_length - view_length / 4;
                    travel.* = .{ .active = true, .from = offset[along], .to = std.math.clamp(beyond_a_quarter_view, 0, overflow), .began = now, .last_tick = tick + 1 };
                    if (ui.environment().dropsMotion(.standard)) {
                        travel.active = false;
                        offset[along] = travel.to;
                    } else ui.requestFrame();
                };
            }
            if (offset[along] != ui.scrollOffset(scroll_id)[along]) ui.setScrollOffset(scroll_id, offset);

            const in_hand = over_strip or motion.held;
            const travelling = if (going) |travel| travel.active else false;
            if (offset[along] != motion.last_offset or motion.held or travelling or !motion.seen) {
                motion.fades_at = now.addSeconds(scrollbar_idle_seconds);
                motion.turns_back_at = now.addSeconds(scrollbar_idle_seconds - scroll_handle_turns_back_before_fade_seconds);
            }
            if (in_hand) {
                const shown_until = now.addSeconds(scrollbar_shown_after_pointer_seconds);
                if (motion.fades_at.isBefore(shown_until)) motion.fades_at = shown_until;
            }
            motion.last_offset = offset[along];
            motion.seen = true;

            if (by_finger and handle_fits and !motion.held and !travelling) {
                const finger_is_down = if (pointer) |found| found.buttons.contains(.primary) else false;
                motion.countFlicks(finger_is_down, moved, now);
            }
            if (by_finger and handle_fits and (motion.held or now.isBefore(motion.turns_back_at))) {
                const remaining = if (motion.flicks_forward) overflow - offset[along] else offset[along];
                switch (options.handle) {
                    .after_flicks => |least| if (motion.flicks >= least and remaining > view_length) {
                        motion.is_handle = true;
                    },
                    .beyond_flicks => |least| motion.is_handle = overflow > strongFlickDistance(view_length) * least,
                    .never => motion.is_handle = false,
                }
                if (motion.is_handle) ui.requestFrameAt(motion.turns_back_at);
            } else {
                motion.flicks = 0;
                motion.is_handle = false;
            }

            const stays = options.shown == .always or ui.environment().scroll_bars == .always;
            const shown = stays or shown: {
                const recently_used = now.isBefore(motion.fades_at);
                if (recently_used and !in_hand) ui.requestFrameAt(motion.fades_at);
                break :shown recently_used or in_hand or focusShown(ui, scroll_id);
            };
            if (going) |travel| {
                if (!shown) travel.last_tick = 0;
            }
            const thumb = self.style(ui, .scroll_thumb, if (motion.drags) .pressed else if (in_hand) .hovered else .idle);
            const opacity = animate(ui, thumb_id.child("opacity"), f32, if (shown) 1 else 0, thumb.motion);
            const bar_thickness = animate(ui, thumb_id.child("thickness"), f32, thumb.size[0], thumb.motion);
            if (by_finger or motion.turned > 0) motion.turned = animate(ui, thumb_id.child("turned"), f32, if (motion.is_handle) 1 else 0, handle.motion);
            const turned = motion.turned;

            const drawn_length = between(bar_length, handle.size[1], turned);
            const drawn_start = inset + (room - drawn_length) * offset[along] / overflow;
            const thickness = if (turned == 0) bar_thickness else wholeSteps(ui, between(bar_thickness, handle.size[0], turned), if (vertical) .x else .y);
            const from_edge = between(thumb.padding.top, handle.padding.top, turned);
            const takes_pointer = !by_finger or shown or finger_taps_page_while_bar_is_hidden;
            const pan_along: zui.Gestures = .{ .pan = if (vertical) .vertical else .horizontal };
            const pointed_group: ?ScrollTickGroups.Group = if (going != null and in_hand and !motion.drags) tickGroupAt(options.ticks, strip_length, pointer_along orelse -1) else null;

            ui.open(.{
                .id = strip_id,
                .interactive = takes_pointer,
                .cursor = if (pointed_group != null) .pointer else null,
                .gestures = if (by_finger) .{} else pan_along,
                .floating = onScrollEdge(vertical, 0, 0, options.layer, takes_pointer),
                .layout = .{ .sizing = scrollSizing(vertical, strip_length, strip.size[0]) },
            });
            if (options.ticks.len != 0) self.scrollTicks(ui, strip_id, options, vertical, strip_length, by_finger, shown, opacity, pointed_group);
            ui.close();

            const hit_length = if (motion.is_handle) @max(drawn_length, handle.hit_size[1]) else drawn_length;
            const hit_start = std.math.clamp(drawn_start - (hit_length - drawn_length) / 2, 0, @max(strip_length - hit_length, 0));
            const before_drawn = drawn_start - hit_start;
            ui.open(.{
                .id = thumb_id,
                .interactive = takes_pointer,
                .cursor = if (pointed_group != null) .pointer else null,
                .gestures = if (by_finger and !motion.is_handle) .{} else pan_along,
                .floating = onScrollEdge(vertical, hit_start, 0, options.layer, takes_pointer),
                .layout = .{
                    .sizing = scrollSizing(vertical, hit_length, if (motion.is_handle) @max(strip.size[0], handle.hit_size[0]) else strip.size[0]),
                    .padding = if (vertical) .{ .top = before_drawn, .right = from_edge } else .{ .left = before_drawn, .bottom = from_edge },
                    .child_alignment = if (vertical) .{ .x = .end } else .{ .y = .end },
                },
            });
            const fill: ?Ui.Color = if (turned == 0) thumb.background else if (thumb.background) |bar_color| bar_color.mix(handle.background orelse bar_color, turned) else handle.background;
            ui.open(.{
                .decoration = .{
                    .background = if (fill) |color| faded(color, opacity) else null,
                    .corner_radius = if (turned == 0) thumb.corner_radius else radiusBetween(thumb.corner_radius, handle.corner_radius, turned),
                    .corner_shape = thumb.corner_shape,
                },
                .layout = .{ .sizing = scrollSizing(vertical, drawn_length, thickness) },
            });
            const chevrons_shown = (turned - chevrons_appear_at_turn) / (1 - chevrons_appear_at_turn);
            if (chevrons_shown > 0) self.scrollChevrons(ui, vertical, handle, chevrons_shown, opacity);
            ui.close();
            ui.close();

            const beside: ScrollLabelTarget = .{ .start = drawn_start, .length = drawn_length, .from_edge = @max(from_edge + thickness, self.scrollbarRoom(ui)) + scroll_label_gap };
            const view_size: [2]f32 = .{ view.width, view.height };
            if (pointed_group) |group| {
                const tick = group.after(going.?.last_tick);
                const name = options.ticks[tick].name;
                if (name.len == 0) return;
                var storage: [96]u8 = undefined;
                const says = if (group.count == 1) name else std.fmt.bufPrint(&storage, "{s} ({d}/{d})", .{ name, tick - group.first + 1, group.count }) catch name;
                self.scrollLabel(ui, strip_id.child("label"), vertical, .{ .start = (group.start + group.end) / 2, .length = 0, .from_edge = beside.from_edge }, .beside, says, opacity, view_size, options.layer);
            } else if (options.position_label) |position_label| {
                const label_opacity = opacity * animate(ui, strip_id.child("label_opacity"), f32, if (motion.drags) 1 else 0, thumb.motion);
                if (label_opacity == 0) return;
                var storage: [8]u8 = undefined;
                const says = if (position_label.text.len != 0) position_label.text else std.fmt.bufPrint(&storage, "{d:.0}%", .{std.math.clamp(offset[along] / overflow, 0, 1) * 100}) catch unreachable;
                self.scrollLabel(ui, strip_id.child("label"), vertical, beside, position_label.place orelse if (by_finger) .above else .beside, says, label_opacity, view_size, options.layer);
            }
        }

        fn usesFinger(ui: *const Ui) bool {
            if (ui.primaryPointer()) |pointer| return pointer.kind == .touch;
            const device = ui.lastPressDevice() orelse return !ui.environment().pointing.fine;
            return device == .touch;
        }

        fn strongFlickDistance(view_length: f32) f32 {
            const stroke = @min(view_length * strong_flick_view_share, strong_flick_greatest_stroke);
            return stroke + stroke / strong_flick_seconds * flick_speed_kept_at_lift * zui.Gestures.momentum_seconds;
        }

        /// A page nearer to `place`, unless the thumb lies there.
        fn pagedToward(place: f32, thumb_start: f32, thumb_length: f32, offset: f32, view_length: f32, overflow: f32) f32 {
            const page = view_length * page_share;
            if (place < thumb_start) return @max(offset - page, 0);
            if (place > thumb_start + thumb_length) return @min(offset + page, overflow);
            return offset;
        }

        fn scrollSizing(vertical: bool, along: f32, across: f32) zui.Sizing2 {
            return if (vertical) .{ .width = .fixed(across), .height = .fixed(along) } else .{ .width = .fixed(along), .height = .fixed(across) };
        }

        fn onScrollEdge(vertical: bool, along: f32, from_edge: f32, layer: i16, captures: bool) zui.Floating {
            const corner: zui.AnchorPoint = if (vertical) .top_right else .bottom_left;
            return .{
                .attach_to = .parent,
                .anchor = corner,
                .attach_point = corner,
                .offset = if (vertical) .{ -from_edge, along } else .{ along, -from_edge },
                .z = layer,
                .capture = captures,
                .clip = .target,
            };
        }

        fn between(from: f32, to: f32, share: f32) f32 {
            return from + (to - from) * share;
        }

        fn radiusBetween(from: zui.CornerRadius, to: zui.CornerRadius, share: f32) zui.CornerRadius {
            return .{
                .top_left = between(from.top_left, to.top_left, share),
                .top_right = between(from.top_right, to.top_right, share),
                .bottom_left = between(from.bottom_left, to.bottom_left, share),
                .bottom_right = between(from.bottom_right, to.bottom_right, share),
            };
        }

        fn scrollChevrons(self: Self, ui: *Ui, vertical: bool, handle: SkinStyle, grown: f32, opacity: f32) void {
            const names: [2]zui.design.Icon = if (!vertical) .{ .chevron_left, .chevron_right } else if (Ui.draws_transforms) .{ .chevron_down, .chevron_down } else .{ .arrow_up, .arrow_down };
            if (self.iconGlyph(names[0]) == null) return;
            var look = handle;
            look.size = .{ 0, 0 };
            look.text.color = faded(look.text.color, grown * opacity);
            const from_middle = handle.gap / 2 * between(0.5, 1, grown);
            const half_turned: Ui.Effects = if (Ui.draws_transforms) .{ .transform = .{ .rotation = std.math.pi } } else .{};
            for (names, [_]f32{ -from_middle, from_middle }, 0..) |name, shift, index| {
                ui.open(.{
                    .effects = if (Ui.draws_transforms and vertical and index == 0) &half_turned else null,
                    .floating = .{ .attach_to = .parent, .anchor = .center, .attach_point = .center, .offset = if (vertical) .{ 0, shift } else .{ shift, 0 }, .z = 0, .capture = false, .clip = .target },
                });
                self.icon(ui, name, look);
                ui.close();
            }
        }

        /// Ticks along a strip, those too close to hit apart in one group.
        const ScrollTickGroups = struct {
            ticks: []const ScrollTick,
            strip_length: f32,
            least_gap: f32,
            reach: f32,
            index: u32 = 0,
            previous_end: ?f32 = null,

            const Group = struct {
                first: u32,
                count: u32,
                start: f32,
                end: f32,
                reach_start: f32,
                reach_end: f32,

                /// The one after `last_tick`, which counts from 1, or the first.
                fn after(group: Group, last_tick: u32) u32 {
                    const was_in_group = last_tick > group.first and last_tick <= group.first + group.count;
                    return group.first + if (was_in_group) (last_tick - group.first) % group.count else 0;
                }
            };

            fn of(ticks: []const ScrollTick, strip_length: f32, by_finger: bool) ScrollTickGroups {
                return .{ .ticks = ticks, .strip_length = strip_length, .least_gap = if (by_finger) 16 else 7, .reach = if (by_finger) 22 else 7 };
            }

            fn place(groups: *const ScrollTickGroups, index: u32) f32 {
                return std.math.clamp(groups.ticks[index].at, 0, 1) * groups.strip_length;
            }

            fn next(groups: *ScrollTickGroups) ?Group {
                const first = groups.index;
                if (first >= groups.ticks.len) return null;
                const start = groups.place(first);
                var end = start;
                groups.index += 1;
                const following: ?f32 = while (groups.index < groups.ticks.len) : (groups.index += 1) {
                    const found = groups.place(groups.index);
                    if (found - end >= groups.least_gap) break found;
                    end = found;
                } else null;
                const before = if (groups.previous_end) |previous| (previous + start) / 2 else 0;
                const beyond = if (following) |found| (end + found) / 2 else groups.strip_length;
                groups.previous_end = end;
                return .{
                    .first = first,
                    .count = groups.index - first,
                    .start = start,
                    .end = end,
                    .reach_start = @max(before, start - groups.reach),
                    .reach_end = @min(beyond, end + groups.reach),
                };
            }
        };

        fn tickGroupAt(ticks: []const ScrollTick, strip_length: f32, place: f32) ?ScrollTickGroups.Group {
            var groups: ScrollTickGroups = .of(ticks, strip_length, false);
            while (groups.next()) |group| {
                if (place >= group.reach_start and place < group.reach_end) return group;
            }
            return null;
        }

        fn scrollTicks(self: Self, ui: *Ui, strip_id: zui.Id, options: ScrollbarOptions, vertical: bool, strip_length: f32, by_finger: bool, shown: bool, opacity: f32, pointed: ?ScrollTickGroups.Group) void {
            const inset = self.style(ui, .scroll_thumb, .idle).padding.top;
            const resting = self.style(ui, .scroll_tick, .idle);
            const strip = self.style(ui, .scroll_track, .idle);
            var groups: ScrollTickGroups = .of(options.ticks, strip_length, by_finger);
            while (groups.next()) |group| {
                const is_pointed = if (pointed) |found| found.first == group.first else false;
                const look = if (is_pointed) self.style(ui, .scroll_tick, .hovered) else resting;
                if (opacity > 0) ui.box(.{
                    .floating = onScrollEdge(vertical, wholeSteps(ui, group.start - look.size[1] / 2, if (vertical) .y else .x), inset, 0, false),
                    .decoration = .{ .background = if (look.background) |color| faded(color, opacity) else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                    .layout = .{ .sizing = scrollSizing(vertical, group.end - group.start + look.size[1], look.size[0]) },
                });
                if (options.ticks_clickable) ui.box(.{
                    .id = strip_id.indexedChild("tick", group.first),
                    .interactive = !by_finger or shown or finger_taps_page_while_bar_is_hidden,
                    .cursor = .pointer,
                    .gestures = if (by_finger) .{} else .{ .pan = if (vertical) .vertical else .horizontal },
                    .semantics = .{ .role = .button, .label = options.ticks[group.first].name },
                    .floating = onScrollEdge(vertical, group.reach_start, 0, 0, true),
                    .layout = .{ .sizing = scrollSizing(vertical, group.reach_end - group.reach_start, if (by_finger and shown) @max(strip.size[0], self.style(ui, .scroll_handle, .idle).hit_size[0]) else strip.size[0]) },
                });
            }
        }

        const ScrollLabelTarget = struct { start: f32, length: f32, from_edge: f32 };

        fn scrollLabel(self: Self, ui: *Ui, id: zui.Id, vertical: bool, target: ScrollLabelTarget, place: ScrollLabelPlace, says: []const u8, opacity: f32, view: [2]f32, layer: i16) void {
            const look = self.style(ui, .tooltip, .idle);
            var text_style = singleLine(look.text);
            text_style.color = faded(text_style.color, opacity);
            const text_size = ui.measureText(says, text_style);
            const size: [2]f32 = .{ @ceil(text_size[0] + look.padding.total(.x)), @ceil(text_size[1] + look.padding.total(.y)) };
            const length = size[if (vertical) 1 else 0];
            const last_start = @max(view[if (vertical) 1 else 0] - length - scroll_label_margin, scroll_label_margin);
            const before = target.start - length - scroll_label_margin;
            const after = target.start + target.length + scroll_label_margin;
            const beside_start = std.math.clamp(target.start + (target.length - length) / 2, scroll_label_margin, last_start);
            const start = std.math.clamp(switch (place) {
                .beside => beside_start,
                .above => before,
                .below => if (after <= last_start) after else before,
            }, scroll_label_margin, last_start);
            // Below a handle at the top, the hand that drags it would hide the label.
            const lacks_room_above = place == .above and before < scroll_label_margin;
            const beside: f32 = if (place == .beside) 1 else animate(ui, id.child("beside"), f32, if (lacks_room_above) 1 else 0, self.style(ui, .scroll_thumb, .idle).motion);
            ui.open(.{
                .id = id,
                .floating = onScrollEdge(vertical, between(start, beside_start, beside), between(scroll_label_margin, target.from_edge, beside), layer +| 1, false),
                .decoration = .{
                    .background = if (look.background) |color| faded(color, opacity) else null,
                    .corner_radius = look.corner_radius,
                    .corner_shape = look.corner_shape,
                },
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            centeredText(ui, says, text_style, .both);
            ui.close();
        }

        fn edgeFades(self: Self, ui: *Ui, id: zui.Id, axis: zui.Axis, options: ScrollAreaOptions) void {
            if (comptime !Ui.RenderCommand.commands.contains(.gradient)) return;
            if (options.edge_fade == .none) return;
            const look = self.style(ui, if (options.edge_fade == .card) .scroll_edge_fade_raised else .scroll_edge_fade, .idle);
            const surface = look.background orelse return;
            const along = @intFromEnum(axis);
            const overflow = overflowOf(ui, id)[along];
            const offset = ui.scrollOffset(id)[along];
            if (offset > 0.5) edgeFade(ui, axis, false, surface, faded(surface, 0), look.size[1], options.layer);
            if (offset < overflow - 0.5) edgeFade(ui, axis, true, faded(surface, 0), surface, look.size[1], options.layer);
        }

        fn edgeFade(ui: *Ui, axis: zui.Axis, at_end: bool, from: Ui.Color, to: Ui.Color, depth: f32, layer: i16) void {
            const effects: Ui.Effects = .{ .gradient = .{ .from = from, .to = to, .angle = if (axis == .y) std.math.pi / 2.0 else 0 } };
            const point: zui.AnchorPoint = if (!at_end) .top_left else if (axis == .y) .bottom_left else .top_right;
            ui.box(.{
                .effects = &effects,
                .floating = .{ .attach_to = .parent, .anchor = point, .attach_point = point, .z = layer, .capture = false, .clip = .target },
                .layout = .{ .sizing = if (axis == .y) .{ .width = .grow, .height = .fixed(depth) } else .{ .width = .fixed(depth), .height = .grow } },
            });
        }

        pub const GroupBoxOptions = struct {
            /// Wrapped below the box.
            description: []const u8 = "",
            width: zui.Sizing = .grow,
        };

        /// What `groupBox` opened, which `end` closes.
        pub const GroupBox = struct {
            widgets: Self,
            description: []const u8,

            pub fn end(group: GroupBox, ui: *Ui) void {
                ui.close();
                if (group.description.len != 0) {
                    const description = group.widgets.style(ui, .group_box_description, .idle);
                    var padding = description.padding;
                    padding.top = description.gap;
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = padding } });
                    ui.text(group.description, description.text);
                    ui.close();
                }
                ui.close();
            }
        };

        /// Opens a titled box of related rows; declare the rows, then call
        /// `end` on what it returns:
        ///
        /// ```zig
        /// const account = widgets.groupBox(ui, .of("account"), "Account", .{ .description = "Your team sees your name." });
        /// widgets.labeledRow(ui, "Name");
        /// _ = widgets.textField(ui, .of("name"), &app.name, .{ .label = "Name" });
        /// ui.close();
        /// account.end(ui);
        /// ```
        pub fn groupBox(self: Self, ui: *Ui, id: zui.Id, title: []const u8, options: GroupBoxOptions) GroupBox {
            const title_look = self.style(ui, .group_box_title, .idle);
            const body = self.style(ui, .group_box_body, .idle);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = title },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width } },
            });
            var title_padding = title_look.padding;
            title_padding.bottom = title_look.gap;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = title_padding } });
            ui.text(title, singleLine(title_look.text));
            ui.close();
            const effects: Ui.Effects = .{ .shadow = body.shadow };
            ui.open(.{
                .decoration = decorationOf(Ui, body, false),
                .effects = if (body.shadow != null) &effects else null,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = body.padding, .child_gap = body.gap },
            });
            return .{ .widgets = self, .description = options.description };
        }

        pub fn TabsOptions(comptime Enum: type) type {
            return struct {
                style: TabsStyle = .underline,
                label: []const u8 = "",
                /// Null labels the tags with `labelFromIdentifier`.
                labels: ?TagLabels(Enum) = null,
            };
        }

        /// A tab for each named tag of the enum behind `selected`; returns
        /// whether the selection changed.
        ///
        /// ```zig
        /// _ = widgets.tabs(ui, .of("project.tabs"), &app.project_tab, .{
        ///     .labels = .{ .overview = catalog.text(.tab_overview, .{}), .activity = catalog.text(.tab_activity, .{}) },
        /// });
        /// switch (app.project_tab) { ... }
        /// ```
        pub fn tabs(self: Self, ui: *Ui, id: zui.Id, selected: anytype, options: TabsOptions(EnumPointee(@TypeOf(selected), "tabs"))) bool {
            const Enum = EnumPointee(@TypeOf(selected), "tabs");
            const tags = comptime std.enums.values(Enum);
            const labels = labelsInTagOrder(Enum, options.labels);
            const current = std.mem.indexOfScalar(Enum, tags, selected.*) orelse 0;
            const chosen = rovingChoice(ui, id, "tab", current, tags.len, .horizontal, true);
            const changed = chosen != current;
            if (changed) selected.* = tags[chosen];

            const pill = options.style == .pill;
            const bar = self.style(ui, if (pill) .tabs_groove else .tabs, .idle);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = options.label },
                .decoration = decorationOf(Ui, bar, false),
                .layout = .{
                    .sizing = if (pill) .{ .height = .fixed(bar.size[1]) } else .{ .width = .grow },
                    .padding = bar.padding,
                    .child_gap = bar.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            self.tabIndicator(ui, id, id.indexedChild("tab", chosen), pill);
            for (labels, 0..) |tab_label, index| {
                const tab_id = id.indexedChild("tab", index);
                const is_selected = index == chosen;
                const part: Part = if (pill) (if (is_selected) .tab_pill_selected else .tab_pill) else if (is_selected) .tab_selected else .tab;
                const look = self.style(ui, part, ui.widgetState(tab_id));
                ui.open(.{
                    .id = tab_id,
                    .interactive = true,
                    .focusable = is_selected,
                    .cursor = .pointer,
                    .semantics = .{ .role = .radio, .label = tab_label, .state = .{ .checked = .of(is_selected), .selected = is_selected } },
                    .decoration = decorationOf(Ui, look, focusShown(ui, tab_id)),
                    .layout = .{ .sizing = .{ .height = .fixed(look.size[1]) }, .padding = look.padding, .child_alignment = .{ .x = .center, .y = .center } },
                });
                centeredText(ui, tab_label, singleLine(look.text), .both);
                ui.close();
            }
            ui.close();
            return changed;
        }

        /// Draws nothing in the first frame: placed from last frame's
        /// rectangles.
        fn tabIndicator(self: Self, ui: *Ui, bar_id: zui.Id, tab_id: zui.Id, pill: bool) void {
            if (pill) return self.slidingIndicator(ui, bar_id, tab_id, .tab_pill_thumb, 0, .center_left);
            self.slidingIndicator(ui, bar_id, tab_id, .tab_indicator, self.style(ui, .tab, .idle).padding.left, .bottom_left);
        }

        fn slidingIndicator(self: Self, ui: *Ui, bar_id: zui.Id, tab_id: zui.Id, part: Part, label_inset: f32, point: zui.AnchorPoint) void {
            const bar_rect = ui.rectOf(bar_id) orelse return ui.requestFrame();
            const tab_rect = ui.rectOf(tab_id) orelse return ui.requestFrame();
            const look = self.style(ui, part, .idle);
            const from_start = if (ui.mirrored())
                (bar_rect.x + bar_rect.width) - (tab_rect.x + tab_rect.width)
            else
                tab_rect.x - bar_rect.x;
            const placed = animate(ui, bar_id.child("indicator"), [2]f32, .{ from_start + label_inset, @max(tab_rect.width - 2 * label_inset, 0) }, look.motion);
            const effects: Ui.Effects = .{ .shadow = look.shadow };
            ui.box(.{
                .floating = .{ .attach_to = .parent, .anchor = point, .attach_point = point, .offset = .{ placed[0], 0 }, .z = 0, .capture = false },
                .decoration = decorationOf(Ui, look, false),
                .effects = if (look.shadow != null) &effects else null,
                .layout = .{ .sizing = .{ .width = .fixed(placed[1]), .height = .fixed(look.size[1]) } },
            });
        }

        pub const NavigationListOptions = struct {
            label: []const u8 = "",
            width: zui.Sizing = .grow,
        };

        /// A sidebar's list of places, `selected` indexing `items`; returns
        /// whether the selection changed.
        ///
        /// ```zig
        /// const places = [_]zui_widgets.NavigationItem{
        ///     .{ .label = "Mail", .heading = true },
        ///     .{ .label = "Inbox", .count = "12", .shortcut = "Ctrl+1" },
        ///     .{ .label = "Sent", .shortcut = "Ctrl+2" },
        /// };
        /// _ = widgets.navigationList(ui, .of("places"), &places, &app.place, .{ .label = "Places" });
        /// ```
        pub fn navigationList(self: Self, ui: *Ui, id: zui.Id, items: []const NavigationItem, selected: *usize, options: NavigationListOptions) bool {
            const focus_row = if (selected.* < items.len and !items[selected.*].heading) selected.* else nextRow(items, 0, .forward);
            var chosen = selected.*;
            for (items, 0..) |item, index| {
                if (!item.heading and ui.clicked(id.indexedChild("item", index))) chosen = index;
            }
            if (focus_row) |row| if (ui.focused(id.indexedChild("item", row))) {
                if (ui.navigated(id.indexedChild("item", row))) |direction| switch (direction) {
                    .up => if (row > 0) if (nextRow(items, row - 1, .backward)) |previous| {
                        chosen = previous;
                    },
                    .down => if (nextRow(items, row + 1, .forward)) |next| {
                        chosen = next;
                    },
                    else => {},
                };
                if (ui.keyPressed(.home)) chosen = nextRow(items, 0, .forward) orelse chosen;
                if (ui.keyPressed(.end)) chosen = nextRow(items, items.len - 1, .backward) orelse chosen;
            };
            const changed = chosen != selected.*;
            if (changed) {
                selected.* = chosen;
                ui.requestFocus(id.indexedChild("item", chosen));
            }
            const focusable_row = if (changed) chosen else focus_row;

            ui.open(.{
                .id = id,
                .semantics = .{ .role = .list_box, .label = options.label },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width }, .child_gap = self.style(ui, .navigation_list, .idle).gap },
            });
            for (items, 0..) |item, index| {
                if (item.heading) {
                    const heading = self.style(ui, .navigation_heading, .idle);
                    var padding = heading.padding;
                    if (index != 0) padding.top += heading.gap;
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = padding } });
                    centeredText(ui, item.label, singleLine(heading.text), .vertical);
                    ui.close();
                    continue;
                }
                const row_id = id.indexedChild("item", index);
                const is_selected = index == chosen;
                const state = ui.widgetState(row_id);
                const look = self.style(ui, if (is_selected) .navigation_item_selected else .navigation_item, state);
                ui.open(.{
                    .id = row_id,
                    .interactive = true,
                    .focusable = focusable_row == index,
                    .cursor = .pointer,
                    .semantics = .{ .role = .option, .label = item.label, .state = .{ .selected = is_selected } },
                    .decoration = if (is_selected) decorationOfSelected(Ui, look, self.style(ui, .navigation_item, .idle), focusShown(ui, row_id)) else decorationOf(Ui, look, focusShown(ui, row_id)),
                    .layout = .{
                        .sizing = .{ .width = .grow, .height = .fixed(look.size[1]) },
                        .padding = look.padding,
                        .child_gap = look.gap,
                        .child_alignment = .{ .y = .center },
                    },
                });
                centeredText(ui, item.label, singleLine(look.text), .vertical);
                if (item.count.len != 0 or item.shortcut.len != 0) {
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    const trailing = singleLine(self.style(ui, if (is_selected) .navigation_count_selected else .navigation_count, state).text);
                    if (item.count.len != 0) textOnBaseline(ui, item.count, trailing, look.text);
                    if (item.shortcut.len != 0) textOnBaseline(ui, item.shortcut, trailing, look.text);
                }
                ui.close();
            }
            ui.close();
            return changed;
        }

        const Toward = enum { forward, backward };

        /// The first non-heading row at or past `from`.
        fn nextRow(items: []const NavigationItem, from: usize, toward: Toward) ?usize {
            var index = from;
            while (index < items.len) {
                if (!items[index].heading) return index;
                if (toward == .backward) {
                    if (index == 0) return null;
                    index -= 1;
                } else index += 1;
            }
            return null;
        }

        pub const BreadcrumbsOptions = struct {
            label: []const u8 = "",
        };

        const Trail = struct { folded_open: bool };

        /// The way back from the current page, `crumbs` from the top; returns
        /// the crumb chosen this frame. Middle crumbs fold into a menu when
        /// there are too many.
        ///
        /// ```zig
        /// if (widgets.breadcrumbs(ui, .of("path"), app.path(), .{ .label = "Location" })) |depth| app.goUp(depth);
        /// ```
        pub fn breadcrumbs(self: Self, ui: *Ui, id: zui.Id, crumbs: []const []const u8, options: BreadcrumbsOptions) ?usize {
            if (crumbs.len == 0) return null;
            const last = crumbs.len - 1;
            const folded = crumbs.len > most_crumbs_shown;
            var chosen: ?usize = null;
            for (0..last) |index| {
                if (ui.clicked(id.indexedChild("crumb", index))) chosen = index;
            }

            const separator = self.style(ui, .crumb_separator, .idle);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = options.label },
                .layout = .{ .child_gap = separator.gap, .child_alignment = .{ .y = .center } },
            });
            for (crumbs, 0..) |crumb, index| {
                if (folded and index > 0 and index < last - 1) {
                    if (index == 1) {
                        const more_id = id.child("more");
                        // Centered by their own shape, the dots would leave the crumbs' baseline.
                        self.crumbLink(ui, more_id, collapsed_crumbs_glyph, "Show the hidden levels", .vertical);
                        const trail = ui.state(id, Trail);
                        if (self.menu(ui, id.child("folded"), more_id, &trail.folded_open, .{ .label = "Hidden levels" })) |hidden| {
                            for (crumbs[1 .. last - 1], 1..) |hidden_crumb, hidden_index| {
                                if (hidden.item(ui, hidden_crumb, .{})) chosen = hidden_index;
                            }
                            hidden.end(ui);
                        }
                        self.icon(ui, .chevron_right, separator);
                    }
                    continue;
                }
                if (index == last) {
                    const current = self.style(ui, .crumb_current, .idle);
                    ui.open(.{
                        .semantics = .{ .role = .label, .label = crumb, .state = .{ .selected = true } },
                        .layout = .{ .sizing = .{ .height = .fixed(current.size[1]) }, .padding = current.padding, .child_alignment = .{ .y = .center } },
                    });
                    centeredText(ui, crumb, singleLine(current.text), .vertical);
                    ui.close();
                } else {
                    self.crumbLink(ui, id.indexedChild("crumb", index), crumb, crumb, .both);
                    self.icon(ui, .chevron_right, separator);
                }
            }
            ui.close();
            return chosen;
        }

        fn crumbLink(self: Self, ui: *Ui, crumb_id: zui.Id, content: []const u8, accessible_name: []const u8, axes: InkAxes) void {
            const look = self.style(ui, .crumb, ui.widgetState(crumb_id));
            ui.open(.{
                .id = crumb_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .link, .label = accessible_name },
                .decoration = decorationOf(Ui, look, focusShown(ui, crumb_id)),
                .layout = .{
                    .sizing = .{ .width = .fitBetween(look.size[1], std.math.inf(f32)), .height = .fixed(look.size[1]) },
                    .padding = look.padding,
                    .child_alignment = .{ .x = .center, .y = .center },
                },
            });
            centeredText(ui, content, singleLine(look.text), axes);
            ui.close();
        }

        pub fn RadioGroupOptions(comptime Enum: type) type {
            return struct {
                label: []const u8 = "",
                direction: zui.Direction = .top_to_bottom,
                disabled: bool = false,
                /// Null labels the tags with `labelFromIdentifier`.
                labels: ?TagLabels(Enum) = null,
            };
        }

        /// An option for each named tag of the enum behind `selected`; returns
        /// whether the choice changed.
        ///
        /// ```zig
        /// _ = widgets.radioGroup(ui, .of("delivery"), &order.delivery, .{ .label = "Delivery" });
        /// ```
        pub fn radioGroup(self: Self, ui: *Ui, id: zui.Id, selected: anytype, options: RadioGroupOptions(EnumPointee(@TypeOf(selected), "radioGroup"))) bool {
            const Enum = EnumPointee(@TypeOf(selected), "radioGroup");
            const tags = comptime std.enums.values(Enum);
            const labels = labelsInTagOrder(Enum, options.labels);
            const current = std.mem.indexOfScalar(Enum, tags, selected.*) orelse 0;
            const chosen = if (options.disabled) current else rovingChoice(ui, id, "option", current, tags.len, .horizontal_and_vertical, false);
            const changed = chosen != current;
            if (changed) selected.* = tags[chosen];

            const horizontal = options.direction == .left_to_right;
            const group = self.style(ui, if (horizontal) .radio_group_horizontal else .radio_group, .idle);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = options.label },
                .layout = .{ .direction = options.direction, .child_gap = group.gap },
            });
            for (labels, 0..) |option_label, index| {
                const option_id = id.indexedChild("option", index);
                const is_selected = index == chosen;
                const state = stateOf(ui, option_id, options.disabled);
                const row = self.style(ui, .radio, state);
                const circle_off = self.style(ui, .radio_circle, state);
                const dotted = animate(ui, option_id.child("dot"), f32, if (is_selected) 1 else 0, circle_off.motion);
                const circle = blendedStyle(Ui, circle_off, self.style(ui, .radio_circle_selected, state), dotted);
                ui.open(.{
                    .id = option_id,
                    .interactive = true,
                    .focusable = is_selected,
                    .disabled = options.disabled,
                    .cursor = if (options.disabled) null else .pointer,
                    .semantics = .{ .role = .radio, .label = option_label, .state = .{ .checked = .of(is_selected) } },
                    .hit_size = row.hit_size,
                    .decoration = .{ .border = if (focusShown(ui, option_id)) row.focus_ring else null, .corner_radius = row.corner_radius, .corner_shape = row.corner_shape },
                    .layout = .{
                        .sizing = .{ .width = .fitBetween(row.size[0], std.math.inf(f32)), .height = .fixed(row.size[1]) },
                        .child_gap = row.gap,
                        .child_alignment = .{ .y = .center },
                    },
                });
                ui.box(.{
                    .decoration = decorationOf(Ui, circle, false),
                    .layout = .{ .sizing = .{ .width = .fixed(circle.size[0]), .height = .fixed(circle.size[1]) } },
                });
                centeredText(ui, option_label, singleLine(row.text), .vertical);
                ui.close();
            }
            ui.close();
            return changed;
        }

        const RovingAxes = enum { horizontal, horizontal_and_vertical };

        /// The option among `count` children named `child_name` that a click,
        /// an arrow key or, with `home_end`, Home or End chooses; focus follows
        /// a changed choice.
        fn rovingChoice(ui: *Ui, id: zui.Id, comptime child_name: []const u8, current: usize, count: usize, comptime axes: RovingAxes, comptime home_end: bool) usize {
            var chosen = current;
            for (0..count) |index| {
                if (ui.clicked(id.indexedChild(child_name, index))) chosen = index;
            }
            const current_id = id.indexedChild(child_name, current);
            if (ui.navigated(current_id)) |direction| {
                const mirrored = ui.mirrored();
                const forward: ?bool = switch (direction) {
                    .right => !mirrored,
                    .left => mirrored,
                    .down => if (axes == .horizontal_and_vertical) true else null,
                    .up => if (axes == .horizontal_and_vertical) false else null,
                };
                if (forward) |next| chosen = if (next) (current + 1) % count else (current + count - 1) % count;
            }
            if (home_end and ui.focused(current_id)) {
                if (ui.keyPressed(.home)) chosen = 0;
                if (ui.keyPressed(.end)) chosen = count - 1;
            }
            if (chosen != current) ui.requestFocus(id.indexedChild(child_name, chosen));
            return chosen;
        }

        pub fn SegmentedOptions(comptime Enum: type) type {
            return struct {
                label: []const u8 = "",
                /// Null labels the tags with `labelFromIdentifier`.
                labels: ?TagLabels(Enum) = null,
            };
        }

        /// A segment for each named tag of the enum behind `selected`; returns
        /// whether the selection changed.
        ///
        /// ```zig
        /// _ = widgets.segmented(ui, .of("layout"), &app.layout, .{ .label = "Layout" });
        /// ```
        pub fn segmented(self: Self, ui: *Ui, id: zui.Id, selected: anytype, options: SegmentedOptions(EnumPointee(@TypeOf(selected), "segmented"))) bool {
            const Enum = EnumPointee(@TypeOf(selected), "segmented");
            const tags = comptime std.enums.values(Enum);
            const labels = labelsInTagOrder(Enum, options.labels);
            const current = std.mem.indexOfScalar(Enum, tags, selected.*) orelse 0;
            const chosen = self.segmentsOf(ui, id, current, &labels, options.label);
            if (chosen == current) return false;
            selected.* = tags[chosen];
            return true;
        }

        fn segmentsOf(self: Self, ui: *Ui, id: zui.Id, current: usize, labels: []const []const u8, group_label: []const u8) usize {
            const chosen = rovingChoice(ui, id, "segment", current, labels.len, .horizontal, false);
            const groove = self.style(ui, .segmented, .idle);
            const separator = self.style(ui, .segmented_separator, .idle);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = group_label },
                .decoration = decorationOf(Ui, groove, false),
                .layout = .{ .sizing = .{ .height = .fixed(groove.size[1]) }, .padding = groove.padding, .child_alignment = .{ .y = .center } },
            });
            self.slidingIndicator(ui, id, id.indexedChild("segment", chosen), .segmented_thumb, 0, .center_left);
            for (labels, 0..) |segment_label, index| {
                if (index != 0) {
                    const between_unselected = index != chosen and index - 1 != chosen;
                    ui.box(.{
                        .decoration = .{ .background = if (between_unselected) separator.background else null },
                        .layout = .{ .sizing = .{ .width = .fixed(separator.size[0]), .height = .fixed(@round((groove.size[1] - groove.padding.total(.y)) * separator.size[1])) } },
                    });
                }
                const segment_id = id.indexedChild("segment", index);
                const is_selected = index == chosen;
                const look = self.style(ui, if (is_selected) .segment_selected else .segment, ui.widgetState(segment_id));
                const steady_width = self.segmentWidth(ui, segment_label);
                ui.open(.{
                    .id = segment_id,
                    .interactive = true,
                    .focusable = is_selected,
                    .cursor = .pointer,
                    .semantics = .{ .role = .radio, .label = segment_label, .state = .{ .checked = .of(is_selected), .selected = is_selected } },
                    .decoration = decorationOf(Ui, look, focusShown(ui, segment_id)),
                    .layout = .{ .sizing = .{ .width = .fitPreferring(steady_width), .height = .fixed(look.size[1]) }, .padding = look.padding, .child_alignment = .{ .x = .center, .y = .center } },
                });
                centeredText(ui, segment_label, singleLine(look.text), .both);
                ui.close();
            }
            ui.close();
            return chosen;
        }

        /// The most options `choice` draws as segments by default.
        pub const choice_most_segments = 4;

        pub fn ChoiceOptions(comptime Enum: type) type {
            return struct {
                label: []const u8 = "",
                /// Null labels the tags with `labelFromIdentifier`.
                labels: ?TagLabels(Enum) = null,
                /// More options than this are listed in a dropdown.
                most_segments: usize = choice_most_segments,
                /// The width the control may take; segments wider than it become a
                /// dropdown. Null is what the viewport leaves on the side the
                /// control grows toward from where it was last drawn.
                room: ?f32 = null,
                /// The dropdown's width, as `DropdownOptions.width`.
                width: zui.Sizing = .fit,
                /// Whether the dropdown wraps a label wider than itself, as
                /// `DropdownOptions.wraps_label`.
                wraps_label: bool = false,
            };
        }

        /// A `segmented` control for at most `most_segments` options whose
        /// labels fit as segments in `room`, and a `dropdownEnum` otherwise.
        /// Only the labels and the room decide, never the selection, so the
        /// form holds as the choice changes; returns whether the selection
        /// changed.
        ///
        /// ```zig
        /// _ = widgets.choice(ui, .of("units"), &app.units, .{ .label = "Units" });
        /// ```
        pub fn choice(self: Self, ui: *Ui, id: zui.Id, selected: anytype, options: ChoiceOptions(EnumPointee(@TypeOf(selected), "choice"))) bool {
            const Enum = EnumPointee(@TypeOf(selected), "choice");
            const labels = labelsInTagOrder(Enum, options.labels);
            if (labels.len <= options.most_segments and self.segmentsFit(ui, id, &labels, options.room)) {
                return self.segmented(ui, id, selected, .{ .label = options.label, .labels = options.labels });
            }
            return self.dropdownEnum(ui, id, selected, .{ .label = options.label, .labels = options.labels, .width = options.width, .wraps_label = options.wraps_label });
        }

        pub const ChoiceIndexOptions = struct {
            label: []const u8 = "",
            /// As `ChoiceOptions.most_segments`.
            most_segments: usize = choice_most_segments,
            /// As `ChoiceOptions.room`.
            room: ?f32 = null,
            /// As `ChoiceOptions.width`.
            width: zui.Sizing = .fit,
            /// As `ChoiceOptions.wraps_label`.
            wraps_label: bool = false,
        };

        /// `choice` over `labels`, with the chosen index in `selected`; no
        /// labels is a dropdown.
        ///
        /// ```zig
        /// _ = widgets.choiceIndex(ui, .of("speed"), &app.speed_index, &.{ "Slow", "Normal", "Fast" }, .{ .label = "Speed" });
        /// ```
        pub fn choiceIndex(self: Self, ui: *Ui, id: zui.Id, selected: *usize, labels: []const []const u8, options: ChoiceIndexOptions) bool {
            if (labels.len != 0 and labels.len <= options.most_segments and self.segmentsFit(ui, id, labels, options.room)) {
                const current = @min(selected.*, labels.len - 1);
                const chosen = self.segmentsOf(ui, id, current, labels, options.label);
                if (chosen == current) return false;
                selected.* = chosen;
                return true;
            }
            return self.dropdown(ui, id, selected, labels, .{ .label = options.label, .width = options.width, .wraps_label = options.wraps_label });
        }

        fn segmentsFit(self: Self, ui: *Ui, id: zui.Id, labels: []const []const u8, given_room: ?f32) bool {
            const room = given_room orelse blk: {
                const rect = ui.rectOf(id) orelse break :blk std.math.inf(f32);
                break :blk if (ui.mirrored()) rect.x + rect.width else ui.viewport()[0] - rect.x;
            };
            return self.segmentsWidth(ui, labels) <= room;
        }

        /// The width of segments for `labels` whichever is selected.
        fn segmentsWidth(self: Self, ui: *Ui, labels: []const []const u8) f32 {
            const groove = self.style(ui, .segmented, .idle);
            const separator = self.style(ui, .segmented_separator, .idle);
            var width = groove.padding.total(.x) + separator.size[0] * @as(f32, @floatFromInt(labels.len -| 1));
            for (labels) |segment_label| width += self.segmentWidth(ui, segment_label);
            return width;
        }

        /// A segment's width whether or not it is selected.
        fn segmentWidth(self: Self, ui: *Ui, segment_label: []const u8) f32 {
            var widest: f32 = 0;
            inline for (.{ Part.segment, Part.segment_selected }) |part| {
                const look = self.style(ui, part, .idle);
                widest = @max(widest, look.padding.total(.x) + ui.measureText(segment_label, singleLine(look.text))[0]);
            }
            return widest;
        }

        pub const NumberStepperOptions = struct {
            min: f64 = -std.math.inf(f64),
            max: f64 = std.math.inf(f64),
            step: f64 = 1,
            /// Shown after the value.
            unit: []const u8 = "",
            label: []const u8 = "",
            disabled: bool = false,
        };

        const StepperEntry = struct {
            typed: [stepper_typed_capacity]u8,
            typed_len: u8,
            was_focused: bool,
            scrubbing: bool,
            scrub_start_x: f32,
            scrub_start_value: f64,
            held: HeldStep,
            stepped_while_held: bool,
            repeats_at: zui.Instant,
        };

        const HeldStep = enum(u8) { none, decrement, increment };

        const stepper_typed_capacity = 24;

        const stepper_repeats_at_once = 4;

        /// Steps due this frame by the environment's key repeat.
        fn heldSteps(ui: *Ui, entry: *StepperEntry, decrement_id: zui.Id, increment_id: zui.Id, at_min: bool, at_max: bool) f64 {
            const held: HeldStep = if (ui.pressed(decrement_id)) .decrement else if (ui.pressed(increment_id)) .increment else .none;
            if (held != entry.held) entry.stepped_while_held = false;
            const just_pressed = held != entry.held;
            entry.held = held;
            if (held == .none) return 0;
            const settings = ui.environment();
            if (!(settings.key_repeat_interval_seconds > 0)) return 0;
            const now = ui.now();
            const over = ui.hovered(if (held == .decrement) decrement_id else increment_id);
            const at_limit = if (held == .decrement) at_min else at_max;
            if (just_pressed or !over or at_limit) entry.repeats_at = now.addSeconds(settings.key_repeat_delay_seconds);
            if (!over or at_limit) return 0;
            var steps: f64 = 0;
            while (!now.isBefore(entry.repeats_at)) {
                if (steps == stepper_repeats_at_once) {
                    entry.repeats_at = now.addSeconds(settings.key_repeat_interval_seconds);
                    break;
                }
                steps += 1;
                entry.repeats_at = entry.repeats_at.addSeconds(settings.key_repeat_interval_seconds);
                entry.stepped_while_held = true;
            }
            ui.requestFrameAt(entry.repeats_at);
            return if (held == .decrement) -steps else steps;
        }

        /// Edits the integer or float behind `value` between − and + buttons,
        /// which swap sides right to left while the number and its unit still
        /// read left to right; returns whether it changed.
        ///
        /// ```zig
        /// _ = widgets.numberStepper(ui, .of("nights"), &booking.nights, .{ .min = 1, .max = 30, .unit = "nights", .label = "Nights" });
        /// ```
        pub fn numberStepper(self: Self, ui: *Ui, id: zui.Id, value: anytype, options: NumberStepperOptions) bool {
            const Value = NumberPointee(@TypeOf(value), "numberStepper");
            const entry = ui.state(id, StepperEntry);
            const value_id = id.child("value");
            const decrement_id = id.child("decrement");
            const increment_id = id.child("increment");
            const focused = ui.focused(id);
            const previous: f64 = numberToFloat(value.*);
            var proposed = previous;

            if (!focused or !entry.was_focused) entry.typed_len = 0;
            entry.was_focused = focused;
            if (!options.disabled) {
                const released_after_repeating = entry.stepped_while_held;
                proposed += options.step * heldSteps(ui, entry, decrement_id, increment_id, previous <= options.min, previous >= options.max);
                if (!released_after_repeating) {
                    if (ui.clicked(decrement_id)) proposed -= options.step;
                    if (ui.clicked(increment_id)) proposed += options.step;
                }
                if (ui.adjusted(id)) |steps| {
                    proposed += options.step * @as(f64, @floatFromInt(steps));
                    entry.typed_len = 0;
                }
                if (focused) {
                    var edited = false;
                    for (ui.keyEvents()) |key_event| switch (key_event.key) {
                        .backspace => if (entry.typed_len > 0) {
                            entry.typed_len -= 1;
                            edited = true;
                        },
                        .enter, .numpad_enter, .escape => entry.typed_len = 0,
                        else => {},
                    };
                    for (ui.typedText()) |byte| {
                        const numeric = std.ascii.isDigit(byte) or byte == '-' or (byte == '.' and @typeInfo(Value) == .float);
                        if (!numeric or entry.typed_len == stepper_typed_capacity) continue;
                        entry.typed[entry.typed_len] = byte;
                        entry.typed_len += 1;
                        edited = true;
                    }
                    if (edited and entry.typed_len != 0) if (std.fmt.parseFloat(f64, entry.typed[0..entry.typed_len])) |typed| {
                        proposed = typed;
                    } else |_| {};
                }
                if (ui.pressed(value_id)) {
                    if (ui.primaryPointer()) |pointer| {
                        if (!entry.scrubbing) {
                            entry.scrubbing = true;
                            entry.scrub_start_x = pointer.position[0];
                            entry.scrub_start_value = previous;
                        }
                        const steps: f64 = @trunc((pointer.position[0] - entry.scrub_start_x) / stepper_scrub_distance);
                        proposed = entry.scrub_start_value + steps * options.step;
                    }
                } else entry.scrubbing = false;
            }

            var changed = false;
            if (proposed != previous) {
                const stored = floatToNumber(Value, std.math.clamp(proposed, options.min, options.max));
                changed = stored != value.*;
                value.* = stored;
            }
            const current: f64 = numberToFloat(value.*);

            const state = textEntryStateOf(ui, id, options.disabled);
            const container = self.style(ui, .number_stepper, state);
            const shown = self.style(ui, .number_stepper_value, state);
            const value_style = singleLine(shown.text);
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .semantics = .{
                    .role = .slider,
                    .label = options.label,
                    .value = .{ .range = .{ .value = current, .min = options.min, .max = options.max, .step = options.step } },
                    .actions = .initOne(.adjust),
                },
                .decoration = decorationOf(Ui, container, ui.focused(id)),
                .layout = .{ .sizing = .{ .height = .fitBetween(container.size[1], std.math.inf(f32)) }, .child_alignment = .{ .y = .center } },
            });
            self.stepperButton(ui, decrement_id, .number_stepper_decrement, .minus, options.disabled or current <= options.min, "Decrease");
            var digits: [32]u8 = undefined;
            const text = if (entry.typed_len != 0) entry.typed[0..entry.typed_len] else formatNumber(&digits, value.*);
            ui.open(.{
                .id = value_id,
                .interactive = !options.disabled,
                .cursor = if (options.disabled) null else .resize_horizontal,
                .gestures = .{ .pan = .horizontal },
                .layout = .{
                    .sizing = .{ .width = .fitBetween(ui.measureText(stepper_value_widest, value_style)[0] + shown.padding.total(.x), std.math.inf(f32)), .height = .grow },
                    .padding = shown.padding,
                    .child_gap = shown.padding.left,
                    .child_alignment = .{ .x = .center, .y = .center },
                    .mirrored = .no,
                },
            });
            centeredText(ui, text, value_style, if (options.unit.len == 0) .both else .vertical);
            if (options.unit.len != 0) textOnBaseline(ui, options.unit, singleLine(self.style(ui, .number_stepper_unit, state).text), value_style);
            ui.close();
            self.stepperButton(ui, increment_id, .number_stepper_increment, .plus, options.disabled or current >= options.max, "Increase");
            ui.close();
            return changed;
        }

        fn stepperButton(self: Self, ui: *Ui, id: zui.Id, part: Part, sign: zui.design.Icon, disabled: bool, accessible_name: []const u8) void {
            const look = self.style(ui, part, stateOf(ui, id, disabled));
            ui.open(.{
                .id = id,
                .interactive = true,
                .disabled = disabled,
                .cursor = if (disabled) null else .pointer,
                .semantics = .{ .role = .button, .label = accessible_name },
                .decoration = decorationOf(Ui, look, false),
                .layout = .{ .sizing = .{ .width = .fixed(look.size[1]), .height = .fixed(look.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            self.icon(ui, sign, look);
            ui.close();
        }

        pub const SearchFieldOptions = struct {
            placeholder: []const u8 = "Search",
            /// Shown while the field is empty and unfocused; the application
            /// handles the keys.
            shortcut: []const u8 = "",
            /// The placeholder when empty.
            label: []const u8 = "",
            disabled: bool = false,
            width: zui.Sizing = .grow,
        };

        /// A text field for a query with a clear button; Escape clears it, and
        /// a second Escape leaves it.
        ///
        /// ```zig
        /// if (ui.chordPressed(.{ .key = .k, .modifiers = .{ .control = true } })) ui.requestFocus(.of("search"));
        /// if (widgets.searchField(ui, .of("search"), &app.query, .{ .shortcut = "Ctrl K" }).changed) app.refilter();
        /// ```
        pub fn searchField(self: Self, ui: *Ui, id: zui.Id, text: *EditableText, options: SearchFieldOptions) TextFieldResult {
            var escaped = false;
            if (!options.disabled and ui.focused(id) and ui.keyPressed(.escape)) {
                if (text.len != 0) {
                    text.set("");
                    escaped = true;
                } else ui.requestFocus(.none);
            }
            var result = self.editableLine(ui, id, text, .{
                .field = .search_field,
                .placeholder = options.placeholder,
                .label = options.label,
                .leading_icon = .search,
                .leading_part = .search_field_icon,
                .shortcut = options.shortcut,
                .clearable = true,
                .purpose = .search,
                .disabled = options.disabled,
                .width = options.width,
            });
            result.changed = result.changed or escaped;
            return result;
        }

        pub const IconButtonOptions = struct {
            /// Also its tooltip.
            label: []const u8,
            variant: IconButtonVariant = .tertiary,
            size: zui.design.ControlSize = .medium,
            disabled: bool = false,
        };

        /// A square button showing `name`, true in the frame it is clicked.
        /// Without an icon font it draws no icon, counted in
        /// `Diagnostics.missing_icons`.
        ///
        /// ```zig
        /// if (widgets.iconButton(ui, .of("close"), .close, .{ .label = "Close" })) app.closePanel();
        /// ```
        pub fn iconButton(self: Self, ui: *Ui, id: zui.Id, name: zui.design.Icon, options: IconButtonOptions) bool {
            const state = stateOf(ui, id, options.disabled);
            const look = self.style(ui, options.variant.part(), state);
            const control = self.style(ui, controlSizePart(options.size), state);
            const scale = pressScale(ui, id, look);
            const effects: Ui.Effects = .{ .transform = .{ .scale = @splat(scale) } };
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .semantics = .{ .role = .button, .label = options.label },
                .decoration = decorationOf(Ui, look, focusShown(ui, id)),
                .effects = if (scale != 1) &effects else null,
                .layout = .{ .sizing = .{ .width = .fixed(control.size[1]), .height = .fixed(control.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            var icon_look = look;
            icon_look.size[0] = control.size[0];
            icon_look.glyph = "";
            self.icon(ui, name, icon_look);
            ui.close();
            self.tooltip(ui, id, options.label, .{});
            return ui.clicked(id);
        }

        /// Underlined text that wraps in its parent's width, true in the frame
        /// it is clicked; the application opens `url`.
        ///
        /// ```zig
        /// if (widgets.link(ui, .of("policy"), "Cancellation policy", "https://example.com/cancellation")) try services.open_url(url);
        /// ```
        pub fn link(self: Self, ui: *Ui, id: zui.Id, content: []const u8, url: []const u8) bool {
            const state = ui.widgetState(id);
            const look = self.style(ui, .link, state);
            const underline = self.style(ui, .link_underline, state);
            ui.open(.{
                .id = id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .link, .label = content, .value = .{ .text = url } },
                .hit_size = look.hit_size,
                .decoration = .{ .border = if (focusShown(ui, id)) look.focus_ring else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .layout = .{
                    .sizing = .{ .width = .fitBetween(look.size[0], std.math.inf(f32)), .height = .fitBetween(look.size[1], std.math.inf(f32)) },
                    .child_alignment = .{ .x = .center, .y = .center },
                },
            });
            var text_style = look.text;
            if (underline.background) |line| text_style.decoration = .{ .line = .underline, .color = line, .thickness = underline.size[1] };
            ui.text(content, text_style);
            ui.close();
            return ui.clicked(id);
        }

        pub const ChipOptions = struct {
            /// Toggled when clicked; null for a chip that is not selectable.
            selected: ?*bool = null,
            /// Draws a close button.
            closable: bool = false,
            leading_icon: ?zui.design.Icon = null,
            /// `content` when empty.
            label: []const u8 = "",
            disabled: bool = false,
        };

        pub const ChipResult = struct {
            toggled: bool = false,
            /// The application stops declaring it.
            closed: bool = false,
        };

        /// A compact choice, filter or tag; a selected one leads with a check.
        ///
        /// ```zig
        /// for (app.filters, 0..) |*filter, index| {
        ///     if (widgets.chip(ui, .indexed("filter", index), filter.name, .{ .selected = &filter.on }).toggled) app.refilter();
        /// }
        /// if (widgets.chip(ui, .of("tag.urgent"), "Urgent", .{ .closable = true }).closed) app.removeTag(.urgent);
        /// ```
        pub fn chip(self: Self, ui: *Ui, id: zui.Id, content: []const u8, options: ChipOptions) ChipResult {
            const close_id = id.child("close");
            var result: ChipResult = .{};
            if (!options.disabled) {
                if (options.closable and (ui.clicked(close_id) or ui.dismissed(id) or
                    (ui.focused(id) and (ui.keyPressed(.delete) or ui.keyPressed(.backspace)))))
                {
                    result.closed = true;
                } else if (options.selected) |selected| if (ui.clicked(id)) {
                    selected.* = !selected.*;
                    result.toggled = true;
                };
            }
            const is_selected = if (options.selected) |selected| selected.* else false;
            const state = stateOf(ui, id, options.disabled);
            const check = self.style(ui, .chip_check, state);
            const grown = if (options.selected != null) animate(ui, id.child("check"), f32, if (is_selected) 1 else 0, check.motion) else 0;
            const look = blendedStyle(Ui, self.style(ui, .chip, state), self.style(ui, .chip_selected, state), grown);
            const accessible_name = if (options.label.len != 0) options.label else content;
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .semantics = .{
                    .role = if (options.selected != null) .checkbox else .button,
                    .label = accessible_name,
                    .state = .{ .checked = .of(if (options.selected != null) is_selected else null) },
                    .actions = if (options.closable) .initOne(.dismiss) else .initEmpty(),
                },
                .decoration = decorationOf(Ui, look, focusShown(ui, id)),
                .layout = .{
                    .sizing = .{ .height = .fixed(look.size[1]) },
                    .padding = look.padding,
                    .child_gap = look.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            if (grown > 0) {
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(check.size[0] * grown) }, .child_alignment = .{ .x = .center } }, .clip = .both });
                self.iconCentered(ui, .check, check, .vertical);
                ui.close();
            }
            if (options.leading_icon) |name| self.icon(ui, name, self.style(ui, .chip_icon, state));
            centeredText(ui, content, singleLine(look.text), if (grown > 0 or options.leading_icon != null or options.closable) .vertical else .both);
            if (options.closable) {
                const close = self.style(ui, .chip_close, if (options.disabled) .disabled else nestedState(ui, close_id, state));
                ui.open(.{
                    .id = close_id,
                    .interactive = !options.disabled,
                    .cursor = if (options.disabled) null else .pointer,
                    .semantics = .{ .role = .button, .label = "Remove" },
                    .hit_size = close.hit_size,
                    .decoration = decorationOf(Ui, close, false),
                    .layout = .{ .sizing = .{ .width = .fixed(close.size[1]), .height = .fixed(close.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
                });
                self.icon(ui, .close, close);
                ui.close();
            }
            ui.close();
            return result;
        }

        pub const ToggleOptions = struct {
            disabled: bool = false,
            /// `content` when empty.
            label: []const u8 = "",
            /// Where a switch drawn alone sits on its line: the line's end by
            /// default, the right left to right and the left right to left.
            alignment: zui.Alignment = .end,
        };

        /// A switch after its label, true in the frame it flips `on`. An empty
        /// `content` draws the switch alone, against the end of its line in
        /// the room its container gives it, for the end of a settings row.
        ///
        /// ```zig
        /// widgets.labeledRowWith(ui, "Breakfast", .{ .description = "Served from 7 to 10." });
        /// _ = widgets.toggle(ui, .of("breakfast"), "", &booking.breakfast, .{ .label = "Breakfast" });
        /// ui.close();
        /// ```
        pub fn toggle(self: Self, ui: *Ui, id: zui.Id, content: []const u8, on: *bool, options: ToggleOptions) bool {
            const toggled = !options.disabled and ui.clicked(id);
            if (toggled) on.* = !on.*;
            const state = stateOf(ui, id, options.disabled);
            const row = self.style(ui, .toggle, state);
            const thumb_off = self.style(ui, .toggle_thumb, state);
            const switched = animate(ui, id.child("switched"), f32, if (on.*) 1 else 0, thumb_off.motion);
            const track = blendedStyle(Ui, self.style(ui, .toggle_track, state), self.style(ui, .toggle_track_on, state), switched);
            const thumb = blendedStyle(Ui, thumb_off, self.style(ui, .toggle_thumb_on, state), switched);
            const inset = (track.size[1] - thumb.size[1]) / 2;
            const widening = if (state == .pressed) thumb.gap else 0;
            const travel = track.size[0] - 2 * inset - thumb.size[0] - widening;
            const placed = animate(ui, id.child("thumb"), [2]f32, .{ if (on.*) travel else 0, thumb.size[0] + widening }, thumb.motion);
            const alone = content.len == 0;
            if (alone) ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_alignment = .{ .x = options.alignment } } });
            ui.open(.{
                .id = id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .semantics = .{ .role = .toggle, .label = if (options.label.len != 0) options.label else content, .state = .{ .checked = .of(on.*) } },
                .hit_size = track.hit_size,
                .layout = .{ .sizing = .{ .height = .fixed(row.size[1]) }, .child_gap = row.gap, .child_alignment = .{ .y = .center } },
            });
            if (content.len != 0) centeredText(ui, content, singleLine(row.text), .vertical);
            ui.open(.{
                .decoration = decorationOf(Ui, track, focusShown(ui, id)),
                .layout = .{ .sizing = .{ .width = .fixed(track.size[0]), .height = .fixed(track.size[1]) } },
            });
            const effects: Ui.Effects = .{ .shadow = thumb.shadow };
            ui.box(.{
                .floating = .{ .attach_to = .parent, .anchor = .center_left, .attach_point = .center_left, .offset = .{ inset + placed[0], 0 }, .z = 1, .capture = false },
                .decoration = decorationOf(Ui, thumb, false),
                .effects = if (thumb.shadow != null) &effects else null,
                .layout = .{ .sizing = .{ .width = .fixed(placed[1]), .height = .fixed(thumb.size[1]) } },
            });
            ui.close();
            ui.close();
            if (alone) ui.close();
            return toggled;
        }

        pub const TooltipOptions = struct {
            /// The keys that do the same; none when empty.
            shortcut: []const u8 = "",
            placement: Placement = .below,
        };

        const TooltipState = struct {
            waiting: bool,
            shown: bool,
            escaped: bool,
            hovered_since: zui.Instant,
        };

        const TooltipWarmth = struct { closed: bool, closed_at: zui.Instant };
        const tooltip_warmth_id: zui.Id = .of("zui_widgets.tooltip_warmth");

        /// Shows `content` beside `anchor_id`, an element declared before it,
        /// while it is hovered or shows focus.
        ///
        /// ```zig
        /// if (widgets.button(ui, .of("share"), "Share", .{})) app.share();
        /// widgets.tooltip(ui, .of("share"), "Copy a link to this page", .{ .shortcut = "Ctrl+Shift+S" });
        /// ```
        pub fn tooltip(self: Self, ui: *Ui, anchor_id: zui.Id, content: []const u8, options: TooltipOptions) void {
            const bubble_id = anchor_id.child("tooltip");
            const tip = ui.state(bubble_id, TooltipState);
            const warmth = ui.state(tooltip_warmth_id, TooltipWarmth);
            const now = ui.now();
            const hovering = ui.hovered(anchor_id) and !ui.pressed(anchor_id);
            const keyboard_focus = focusShown(ui, anchor_id);
            if (!hovering and !keyboard_focus) {
                tip.escaped = false;
            } else if (ui.keyPressed(.escape)) tip.escaped = true;
            if (!(hovering or keyboard_focus) or tip.escaped) {
                if (tip.shown) warmth.* = .{ .closed = true, .closed_at = now };
                tip.shown = false;
                tip.waiting = false;
                return;
            }
            const opening = !tip.shown;
            if (opening) {
                const warm = warmth.closed and now.isBefore(warmth.closed_at.addSeconds(tooltip_warm_seconds));
                if (!keyboard_focus and !warm) {
                    if (!tip.waiting) {
                        tip.waiting = true;
                        tip.hovered_since = now;
                    }
                    const due = tip.hovered_since.addSeconds(tooltip_delay_seconds);
                    if (now.isBefore(due)) return ui.requestFrameAt(due);
                }
                tip.shown = true;
            }

            const look = self.style(ui, .tooltip, .idle);
            const shortcut = self.style(ui, .tooltip_shortcut, .idle);
            const placed = placeBeside(ui, anchor_id, bubble_id, options.placement, look.gap, .center);
            const entered = entrance(ui, bubble_id.child("enter"), opening, look.motion);
            const effects = overlayEffects(look, enteredScale(entered), placed.origin);
            ui.open(.{
                .id = bubble_id,
                .floating = slid(placed, entered, look.layer, false, .frame),
                .semantics = .{ .role = .tooltip, .label = content },
                .decoration = overlayDecorationOf(look),
                .effects = effectsOrNull(&effects),
                .exit = look.exit,
                .layout = .{
                    .sizing = .{ .width = .fitBetween(0, look.size[0]) },
                    .padding = look.padding,
                    .child_gap = shortcut.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            const fits_one_line = ui.measureText(content, singleLine(look.text))[0] + look.padding.total(.x) <= look.size[0];
            const label_style = if (fits_one_line) singleLine(look.text) else look.text;
            centeredText(ui, content, label_style, if (options.shortcut.len == 0) .both else .vertical);
            if (options.shortcut.len != 0) textOnBaseline(ui, options.shortcut, singleLine(shortcut.text), label_style);
            ui.close();
        }

        pub const MenuOptions = struct {
            label: []const u8 = "",
            /// A context menu ignores it and opens at the pointer.
            placement: Placement = .below,
        };

        pub const MenuItemOptions = struct {
            /// The keys that do the same; none when empty.
            shortcut: []const u8 = "",
            /// Drawn only for an item that is not checkable.
            icon: ?zui.design.Icon = null,
            /// Null for an item that is not checkable.
            checked: ?bool = null,
            /// Drawn in the danger colors.
            danger: bool = false,
            disabled: bool = false,
        };

        const MenuState = struct {
            was_open: bool,
            at_point: bool,
            point: [2]f32,
            focus_on_close: u64,
            item_count: u8,
            disabled_items: u64,
            leading_column: bool,
            declared: u8,
            declared_disabled: u64,
            declared_leading: bool,
            focused_item: u8,
            typed: u8,
            typed_after_focus: u8,
            typed_first: u8,
        };

        const no_item = std.math.maxInt(u8);

        /// What `menu` and `contextMenu` opened: declare its items, then call
        /// `end`.
        pub const Menu = struct {
            widgets: Self,
            id: zui.Id,
            open: *bool,
            state: *MenuState,

            /// True in the frame the item is chosen, which closes the menu.
            pub fn item(opened: Menu, ui: *Ui, content: []const u8, options: MenuItemOptions) bool {
                return opened.widgets.menuItem(ui, opened, content, options);
            }

            pub fn separator(opened: Menu, ui: *Ui) void {
                const line = opened.widgets.style(ui, .menu_separator, .idle);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = line.padding } });
                ui.box(.{ .decoration = .{ .background = line.background }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(line.size[1]) } } });
                ui.close();
            }

            /// A heading above the items after it.
            pub fn section(opened: Menu, ui: *Ui, content: []const u8) void {
                const heading = opened.widgets.style(ui, .menu_section, .idle);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = heading.padding } });
                centeredText(ui, content, singleLine(heading.text), .vertical);
                ui.close();
            }

            pub fn end(opened: Menu, ui: *Ui) void {
                ui.close();
                const state = opened.state;
                if (state.declared_leading != state.leading_column) ui.requestFrame();
                state.item_count = state.declared;
                state.disabled_items = state.declared_disabled;
                state.leading_column = state.declared_leading;
                const jump = if (state.typed_after_focus != no_item) state.typed_after_focus else state.typed_first;
                if (jump != no_item) ui.requestFocus(menuItemId(opened.id, jump));
            }
        };

        /// A menu beside `anchor_id`, an element declared before it, while
        /// `open` is true; clicking the anchor toggles it. Returns the menu
        /// while it is open and in the frame it closes, so it fades out.
        ///
        /// ```zig
        /// _ = widgets.button(ui, .of("file"), "File", .{ .variant = .tertiary });
        /// if (widgets.menu(ui, .of("file.menu"), .of("file"), &app.file_menu_open, .{ .label = "File" })) |file| {
        ///     if (file.item(ui, "Open", .{ .shortcut = "Ctrl+O" })) app.open();
        ///     if (file.item(ui, "Autosave", .{ .checked = app.autosave })) app.autosave = !app.autosave;
        ///     file.separator(ui);
        ///     if (file.item(ui, "Delete", .{ .danger = true })) app.delete();
        ///     file.end(ui);
        /// }
        /// ```
        pub fn menu(self: Self, ui: *Ui, id: zui.Id, anchor_id: zui.Id, open: *bool, options: MenuOptions) ?Menu {
            const state = ui.state(id, MenuState);
            if (ui.clicked(anchor_id)) {
                open.* = !open.*;
                state.at_point = false;
            }
            return self.openMenu(ui, id, anchor_id, open, state, options);
        }

        /// A `menu` at the pointer when the user asks for `region_id`'s context
        /// menu. The region must take the pointer; a long press opens it only
        /// if the region declares `.gestures.long_press`.
        ///
        /// ```zig
        /// _ = widgets.card(ui, row_id, .{ .interactive = true, .label = file.name });
        /// ui.close();
        /// if (widgets.contextMenu(ui, row_id.child("menu"), row_id, &app.row_menu_open, .{ .label = file.name })) |row_menu| {
        ///     if (row_menu.item(ui, "Rename", .{ .shortcut = "F2" })) app.rename(file);
        ///     row_menu.end(ui);
        /// }
        /// ```
        pub fn contextMenu(self: Self, ui: *Ui, id: zui.Id, region_id: zui.Id, open: *bool, options: MenuOptions) ?Menu {
            const state = ui.state(id, MenuState);
            if (ui.contextRequested(region_id)) {
                open.* = true;
                state.at_point = true;
                state.point = contextPoint(ui, region_id, ui.keyPressed(.menu));
            }
            return self.openMenu(ui, id, region_id, open, state, options);
        }

        fn contextPoint(ui: *const Ui, region_id: zui.Id, from_key: bool) [2]f32 {
            const rect = ui.rectOf(region_id) orelse return .{ 0, 0 };
            if (!from_key) if (ui.primaryPointer()) |pointer| {
                const at = pointer.position;
                if (at[0] >= rect.x and at[1] >= rect.y and at[0] < rect.x + rect.width and at[1] < rect.y + rect.height) return at;
            };
            return .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
        }

        fn openMenu(self: Self, ui: *Ui, id: zui.Id, opener_id: zui.Id, open: *bool, state: *MenuState, options: MenuOptions) ?Menu {
            const panel_id = id.child("panel");
            const backdrop_id = id.child("backdrop");
            const opening = open.* and !state.was_open;
            const closing = open.* and !opening and (ui.clicked(backdrop_id) or ui.dismissed(panel_id));
            if (closing) open.* = false;
            if (!open.* and !closing) {
                if (state.was_open) ui.requestFocus(.{ .hash = state.focus_on_close });
                state.was_open = false;
                return null;
            }
            if (closing) {
                state.was_open = false;
                ui.requestFocus(.{ .hash = state.focus_on_close });
            } else if (opening) {
                const focused_before = ui.focusedId();
                state.was_open = true;
                state.focus_on_close = if (state.at_point and !focused_before.isNone()) focused_before.hash else opener_id.hash;
                ui.requestFocus(menuItemId(id, if (state.item_count != 0) enabledItem(state, 0, .forward) else 0));
            }
            state.declared = 0;
            state.declared_disabled = 0;
            state.declared_leading = false;
            state.focused_item = no_item;
            state.typed_after_focus = no_item;
            state.typed_first = no_item;
            state.typed = 0;
            if (!opening and !closing) {
                for (0..state.item_count) |index| {
                    if (ui.focused(menuItemId(id, index))) state.focused_item = @intCast(index);
                }
                if (state.focused_item != no_item) menuKeys(ui, id, state);
                for (ui.typedText()) |byte| if (std.ascii.isAlphanumeric(byte)) {
                    state.typed = std.ascii.toLower(byte);
                    break;
                };
            }

            const look = self.style(ui, .menu, .idle);
            const backdrop_layer = look.layer;
            const panel_layer = backdrop_layer +| 1;
            const viewport = ui.viewport();
            if (!closing) ui.box(.{
                .id = backdrop_id,
                .interactive = true,
                .floating = .{ .attach_to = .root, .z = backdrop_layer },
                .layout = .{ .sizing = .{ .width = .fixed(viewport[0]), .height = .fixed(viewport[1]) } },
            });
            const placed = if (state.at_point) placeAtPoint(ui, panel_id, state.point) else placeBeside(ui, opener_id, panel_id, options.placement, look.gap, .start);
            const entered = entrance(ui, panel_id.child("enter"), opening, look.motion);
            const effects = overlayEffects(look, enteredScale(entered), placed.origin);
            ui.open(.{
                .id = panel_id,
                .focus_scope = true,
                .semantics = .{ .role = .menu, .label = options.label, .actions = .initOne(.dismiss) },
                .floating = slid(placed, entered, panel_layer, true, .context),
                .decoration = overlayDecorationOf(look),
                .effects = effectsOrNull(&effects),
                .exit = look.exit,
                .layout = .{
                    .direction = .top_to_bottom,
                    .padding = look.padding,
                    .sizing = .{ .width = .fitBetween(look.size[0], look.size[1]) },
                },
            });
            return .{ .widgets = self, .id = id, .open = open, .state = state };
        }

        fn menuItemId(menu_id: zui.Id, index: usize) zui.Id {
            return menu_id.indexedChild("item", index);
        }

        fn menuKeys(ui: *Ui, id: zui.Id, state: *const MenuState) void {
            const count: usize = state.item_count;
            var target: usize = state.focused_item;
            for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .down => target = enabledItem(state, target + 1, .forward),
                .up => target = enabledItem(state, target + count - 1, .backward),
                .home => target = enabledItem(state, 0, .forward),
                .end => target = enabledItem(state, count - 1, .backward),
                else => {},
            };
            if (target != state.focused_item) ui.requestFocus(menuItemId(id, target));
        }

        /// Skips items disabled in the previous frame.
        fn enabledItem(state: *const MenuState, start: usize, toward: Toward) usize {
            const count: usize = state.item_count;
            var index = start % count;
            for (0..count) |_| {
                const disabled = index < menu_items_tracked and state.disabled_items & (@as(u64, 1) << @intCast(index)) != 0;
                if (!disabled) return index;
                index = if (toward == .forward) (index + 1) % count else (index + count - 1) % count;
            }
            return start % count;
        }

        fn menuItem(self: Self, ui: *Ui, opened: Menu, content: []const u8, options: MenuItemOptions) bool {
            const state = opened.state;
            const index: usize = state.declared;
            if (state.declared < no_item - 1) state.declared += 1;
            const item_id = menuItemId(opened.id, index);
            if (options.disabled and index < menu_items_tracked) state.declared_disabled |= @as(u64, 1) << @intCast(index);
            const leading = options.checked != null or options.icon != null;
            if (leading) state.declared_leading = true;
            if (state.typed != 0 and !options.disabled and content.len != 0 and std.ascii.toLower(content[0]) == state.typed) {
                if (state.typed_first == no_item) state.typed_first = @intCast(index);
                if (state.typed_after_focus == no_item and (state.focused_item == no_item or index > state.focused_item)) state.typed_after_focus = @intCast(index);
            }
            const chosen = !options.disabled and ui.clicked(item_id);
            if (chosen) {
                opened.open.* = false;
                state.was_open = false;
                ui.requestFocus(.{ .hash = state.focus_on_close });
            }

            const item_state = stateOf(ui, item_id, options.disabled);
            const look = self.style(ui, if (options.danger) .menu_item_danger else .menu_item, item_state);
            ui.open(.{
                .id = item_id,
                .focusable = true,
                .disabled = options.disabled,
                .cursor = if (options.disabled) null else .pointer,
                .semantics = .{ .role = .menu_item, .label = content, .state = .{ .checked = .of(options.checked) } },
                .decoration = decorationOf(Ui, look, focusShown(ui, item_id)),
                .layout = .{
                    .sizing = .{ .width = .grow, .height = .fixed(look.size[1]) },
                    .padding = look.padding,
                    .child_gap = look.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            if (state.leading_column or leading) {
                var check = self.style(ui, .menu_check, item_state);
                check.size[0] = @max(check.size[0], look.text.size);
                check.text.size = look.text.size;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(check.size[0]) }, .child_alignment = .{ .x = .center, .y = .center } } });
                if (options.checked orelse false) {
                    self.icon(ui, .check, check);
                } else if (options.checked == null) {
                    if (options.icon) |name| self.icon(ui, name, self.style(ui, .menu_icon, item_state));
                }
                ui.close();
            }
            centeredText(ui, content, singleLine(look.text), .vertical);
            if (options.shortcut.len != 0) {
                const shortcut = self.style(ui, .menu_shortcut, item_state);
                var room: zui.Sizing = .grow;
                room.min = shortcut.gap;
                ui.box(.{ .layout = .{ .sizing = .{ .width = room } } });
                var shortcut_style = singleLine(shortcut.text);
                if (options.danger) shortcut_style.color = look.text.color;
                textOnBaseline(ui, options.shortcut, shortcut_style, look.text);
            }
            ui.close();
            return chosen;
        }

        pub const PopoverOptions = struct {
            placement: Placement = .below,
            label: []const u8 = "",
            /// A click outside does not close it, and Tab moves in and out of
            /// it.
            pinned: bool = false,
        };

        /// What `popover` opened: declare its content, then call `end`.
        ///
        /// ```zig
        /// if (widgets.popover(ui, .of("view.panel"), .of("view"), &app.view_open, .{ .label = "View" })) |view| {
        ///     _ = widgets.dropdownEnum(ui, .of("view.sort"), &app.sort, .{ .label = "Sort by" });
        ///     _ = widgets.toggle(ui, .of("view.compact"), "Compact rows", &app.compact, .{});
        ///     view.end(ui);
        /// }
        /// ```
        pub const Popover = struct {
            pub fn end(_: Popover, ui: *Ui) void {
                ui.close();
            }
        };

        const PopoverState = struct { was_open: bool };

        /// A panel beside `anchor_id`, an element declared before it, while
        /// `open` is true; clicking the anchor toggles it. Returns the popover
        /// while it is open and in the frame it closes, so it fades out.
        ///
        /// ```zig
        /// _ = widgets.button(ui, .of("filters"), "Filters", .{ .variant = .secondary });
        /// if (widgets.popover(ui, .of("filters.panel"), .of("filters"), &app.filters_open, .{ .label = "Filters" })) |panel| {
        ///     _ = widgets.checkbox(ui, .of("filters.unread"), "Unread only", &app.unread_only, .{});
        ///     panel.end(ui);
        /// }
        /// ```
        pub fn popover(self: Self, ui: *Ui, id: zui.Id, anchor_id: zui.Id, open: *bool, options: PopoverOptions) ?Popover {
            const state = ui.state(id, PopoverState);
            const panel_id = id.child("panel");
            const backdrop_id = id.child("backdrop");
            if (ui.clicked(anchor_id)) open.* = !open.*;
            var closed_itself = false;
            if (open.* and state.was_open) {
                const outside = !options.pinned and ui.clicked(backdrop_id);
                if (outside or ui.dismissed(panel_id) or (ui.focused(anchor_id) and ui.keyPressed(.escape))) {
                    open.* = false;
                    closed_itself = true;
                }
            }
            if (!open.*) {
                if (state.was_open and (closed_itself or !options.pinned)) ui.requestFocus(anchor_id);
                state.was_open = false;
                if (!closed_itself) return null;
            }
            const opening = open.* and !state.was_open;
            if (open.*) state.was_open = true;

            const look = self.style(ui, .popover, .idle);
            const backdrop_layer = look.layer;
            const panel_layer = backdrop_layer +| 1;
            if (!options.pinned and !closed_itself) {
                const viewport = ui.viewport();
                ui.box(.{
                    .id = backdrop_id,
                    .interactive = true,
                    .floating = .{ .attach_to = .root, .z = backdrop_layer },
                    .layout = .{ .sizing = .{ .width = .fixed(viewport[0]), .height = .fixed(viewport[1]) } },
                });
            }
            const placed = placeBeside(ui, anchor_id, panel_id, options.placement, look.gap, .start);
            const entered = entrance(ui, panel_id.child("enter"), opening, look.motion);
            const effects = overlayEffects(look, enteredScale(entered), placed.origin);
            ui.open(.{
                .id = panel_id,
                .focus_scope = !options.pinned,
                .semantics = .{ .role = .dialog, .label = options.label, .actions = .initOne(.dismiss) },
                .floating = slid(placed, entered, panel_layer, true, .context),
                .decoration = overlayDecorationOf(look),
                .effects = effectsOrNull(&effects),
                .exit = look.exit,
                .layout = .{
                    .direction = .top_to_bottom,
                    .sizing = .{ .width = .fitBetween(0, look.size[0]) },
                    .padding = look.padding,
                    .child_gap = look.gap,
                },
            });
            return .{};
        }

        pub const DialogOptions = struct {
            title: []const u8,
            /// None when empty.
            description: []const u8 = "",
            /// False for a dialog the user must answer, which only the
            /// application closes.
            dismissible: bool = true,
            /// Its close button when none; a dialog that is not dismissible
            /// names one, or nothing is focused.
            initial_focus: zui.Id = .none,
        };

        /// What `dialog` opened: declare its content and its `actions`, then
        /// call `end`.
        pub const Dialog = struct {
            widgets: Self,

            /// Opens the row of its actions: declare cancel, then confirm, then
            /// call `ui.close()`.
            pub fn actions(opened: Dialog, ui: *Ui) void {
                const row = opened.widgets.style(ui, .dialog_actions, .idle);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = row.gap, .child_alignment = .{ .x = .end, .y = .center } } });
            }

            pub fn end(_: Dialog, ui: *Ui) void {
                ui.close();
            }
        };

        const DialogState = struct { was_open: bool, focus_on_close: u64, sheet: bool };

        /// A modal panel over a scrim while `open` is true, a bottom sheet when
        /// opened by touch in a narrow window. Returns the dialog while it is
        /// open and in the frame it is dismissed, so it fades out.
        ///
        /// ```zig
        /// if (widgets.dialog(ui, .of("delete"), &app.confirming_delete, .{ .title = "Delete the project?", .description = "Its 12 boards go too.", .initial_focus = .of("delete.confirm") })) |confirm| {
        ///     confirm.actions(ui);
        ///     if (widgets.button(ui, .of("delete.cancel"), "Cancel", .{ .variant = .secondary })) app.confirming_delete = false;
        ///     if (widgets.button(ui, .of("delete.confirm"), "Delete", .{ .variant = .danger })) app.deleteProject();
        ///     ui.close();
        ///     confirm.end(ui);
        /// }
        /// ```
        pub fn dialog(self: Self, ui: *Ui, id: zui.Id, open: *bool, options: DialogOptions) ?Dialog {
            const state = ui.state(id, DialogState);
            const panel_id = id.child("panel");
            const scrim_id = id.child("scrim");
            const close_id = id.child("close");
            const dismissed = open.* and state.was_open and options.dismissible and
                (ui.clicked(scrim_id) or ui.clicked(close_id) or ui.dismissed(panel_id));
            if (dismissed) open.* = false;
            if (!open.*) {
                if (state.was_open) ui.requestFocus(.{ .hash = state.focus_on_close });
                state.was_open = false;
                if (!dismissed) return null;
            }
            const viewport = ui.viewport();
            const opening = open.* and !state.was_open;
            if (opening) {
                const narrow_window = viewport[0] < bottom_sheet_below_width;
                state.* = .{ .was_open = true, .focus_on_close = ui.focusedId().hash, .sheet = narrow_window and ui.lastPressDevice() == .touch };
                ui.requestFocus(if (!options.initial_focus.isNone()) options.initial_focus else if (options.dismissible) close_id else .none);
            }

            const scrim_look = self.style(ui, .dialog_scrim, .idle);
            const look = self.style(ui, .dialog, .idle);
            const panel_layer = @max(look.layer, scrim_look.layer);
            scrim(ui, scrim_id, scrim_look, opening, dismissed);
            const sheet = state.sheet;
            const margin = look.padding.left;
            var decoration = overlayDecorationOf(look);
            if (sheet) decoration.corner_radius = .{ .top_left = look.corner_radius.top_left, .top_right = look.corner_radius.top_right };
            const point: zui.AnchorPoint = if (sheet) .bottom_center else .center;
            const entered = entrance(ui, panel_id.child("enter"), opening, look.motion);
            const rise: f32 = if (sheet) toast_enter_slide else enter_slide;
            const effects = overlayEffects(look, enteredScale(entered), .{ 0.5, if (sheet) 1 else 0.5 });
            ui.open(.{
                .id = panel_id,
                .focus_scope = true,
                .semantics = .{ .role = .dialog, .label = options.title, .actions = if (options.dismissible) .initOne(.dismiss) else .initEmpty() },
                .floating = .{ .attach_to = .root, .anchor = point, .attach_point = point, .offset = .{ 0, (1 - entered) * rise }, .z = panel_layer, .stack = .frame },
                .decoration = decoration,
                .effects = effectsOrNull(&effects),
                .exit = look.exit,
                .layout = .{
                    .direction = .top_to_bottom,
                    .sizing = .{ .width = .fixed(if (sheet) viewport[0] else @min(look.size[0], @max(viewport[0] - 2 * margin, 0))) },
                    .padding = look.padding,
                    .child_gap = look.gap,
                },
            });
            const close = self.style(ui, .dialog_close, ui.widgetState(close_id));
            if (options.dismissible) self.dialogClose(ui, close_id, close);
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = .{ .right = if (options.dismissible) close.size[1] else 0 } } });
            ui.text(options.title, self.style(ui, .dialog_title, .idle).text);
            ui.close();
            if (options.description.len != 0) ui.text(options.description, self.style(ui, .dialog_description, .idle).text);
            return .{ .widgets = self };
        }

        fn dialogClose(self: Self, ui: *Ui, close_id: zui.Id, close: SkinStyle) void {
            ui.open(.{
                .id = close_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = "Close" },
                .floating = .{ .attach_to = .parent, .anchor = .top_right, .attach_point = .top_right, .offset = .{ -close.padding.right, close.padding.top }, .z = 0 },
                .decoration = decorationOf(Ui, close, focusShown(ui, close_id)),
                .layout = .{ .sizing = .{ .width = .fixed(close.size[1]), .height = .fixed(close.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            self.icon(ui, .close, close);
            ui.close();
        }

        pub const ToastsOptions = struct {
            /// How wide every toast of the stack is, the same for each.
            width: ToastStackWidth = .widest,
        };

        /// The toasts of `queue`, each leaving after a few seconds; returns the
        /// `tag` of the toast whose action was chosen this frame.
        ///
        /// ```zig
        /// if (widgets.toasts(ui, .of("notices"), &app.notices)) |booking_id| app.undoBooking(booking_id);
        /// ```
        pub fn toasts(self: Self, ui: *Ui, id: zui.Id, queue: *ToastQueue) ?u32 {
            return self.toastsWith(ui, id, queue, .{});
        }

        /// `toasts`, with the stack's width chosen by `options`.
        ///
        /// ```zig
        /// _ = widgets.toastsWith(ui, .of("notices"), &app.notices, .{ .width = .fixed });
        /// ```
        pub fn toastsWith(self: Self, ui: *Ui, id: zui.Id, queue: *ToastQueue, options: ToastsOptions) ?u32 {
            var index: usize = 0;
            while (index < queue.len) {
                if (queue.entries[index].leaving) queue.remove(index) else index += 1;
            }
            var chosen: ?u32 = null;
            for (queue.entries[0..@min(queue.len, toasts_shown_most)]) |*entry| {
                const toast_id = id.indexedChild("toast", entry.key);
                const action_id = toast_id.child("action");
                const acted = entry.action_len != 0 and ui.clicked(action_id);
                if (acted) chosen = entry.tag;
                if (acted or ui.dismissed(toast_id) or (ui.focused(action_id) and ui.keyPressed(.escape))) leave(ui, entry);
            }

            const now = ui.now();
            const spread_area_id = id.child("spread_area");
            var held = ui.hovered(spread_area_id);
            for (queue.entries[0..@min(queue.len, toasts_shown_most)]) |*entry| {
                const toast_id = id.indexedChild("toast", entry.key);
                if (ui.hovered(toast_id) or ui.focused(toast_id.child("action"))) held = true;
            }
            for (queue.entries[0..@min(queue.len, toasts_shown_most)]) |*entry| {
                if (!entry.shown or entry.leaving) continue;
                if (held) {
                    if (!entry.paused) entry.paused_seconds_left = @max(entry.deadline.secondsSince(now), 0);
                    entry.paused = true;
                } else {
                    if (entry.paused) entry.deadline = now.addSeconds(entry.paused_seconds_left);
                    entry.paused = false;
                    if (!now.isBefore(entry.deadline)) leave(ui, entry);
                }
            }

            const shown_count = @min(queue.len, toasts_shown_most);
            if (shown_count == 0) return chosen;
            const shown = queue.entries[0..shown_count];
            const stack = self.style(ui, .toast_stack, .idle);
            const look = self.style(ui, .toast, .idle);
            const width = self.toastStackWidth(ui, shown, look, options.width);
            const spread: f32 = if (shown_count > 1) std.math.clamp(animate(ui, id.child("spread"), f32, if (held) 1 else 0, look.motion), 0, 1) else 0;

            var rises: [toasts_shown_most]f32 = undefined;
            var spread_rise: f32 = 0;
            var spread_height: f32 = 0;
            var position = shown_count;
            while (position > 0) {
                position -= 1;
                const tucked_rise = @as(f32, @floatFromInt(shown_count - 1 - position)) * stack.gap;
                rises[position] = tucked_rise + spread * (spread_rise - tucked_rise);
                if (spread == 0) continue;
                const height = if (ui.rectOf(id.indexedChild("toast", shown[position].key))) |rect| rect.height else height: {
                    ui.requestFrame();
                    break :height 0;
                };
                spread_rise += height + stack.gap;
                spread_height = @max(spread_height, rises[position] + height);
            }
            if (spread > 0) ui.box(.{
                .id = spread_area_id,
                .interactive = true,
                .floating = .{ .attach_to = .root, .anchor = .bottom_center, .attach_point = .bottom_center, .offset = .{ 0, -stack.padding.bottom }, .z = stack.layer, .stack = .frame },
                .layout = .{ .sizing = .{ .width = .fixed(width), .height = .fixed(spread_height) } },
            });

            for (shown, 0..) |*entry, shown_position| {
                const opening = !entry.shown;
                if (opening) {
                    entry.shown = true;
                    entry.deadline = now.addSeconds(toast_seconds);
                }
                if (!entry.paused and !entry.leaving) ui.requestFrameAt(entry.deadline);
                const depth: f32 = @floatFromInt(shown_count - 1 - shown_position);
                const scale = if (Ui.draws_transforms) std.math.pow(f32, look.scale, depth * (1 - spread)) else 1;
                self.declareToast(ui, id.indexedChild("toast", entry.key), entry, .{
                    .look = look,
                    .z = stack.layer + @as(i16, @intCast(shown_position)),
                    .width = width,
                    .rise = stack.padding.bottom + rises[shown_position],
                    .scale = scale,
                    .opening = opening,
                });
            }
            return chosen;
        }

        fn leave(ui: *Ui, entry: *ToastEntry) void {
            entry.leaving = true;
            ui.requestFrame();
        }

        fn toastStackWidth(self: Self, ui: *Ui, shown: []const ToastEntry, look: SkinStyle, mode: ToastStackWidth) f32 {
            const room = @min(look.size[0], @max(ui.viewport()[0] - 2 * viewport_margin, 0));
            if (mode == .fixed) return room;
            const action_text = singleLine(self.style(ui, .toast_action, .idle).text);
            var widest: f32 = 0;
            for (shown) |*entry| {
                var content = look.padding.total(.x) + ui.measureText(entry.message(), look.text)[0];
                const tone_icon, const tone_part = toastToneIcon(entry.tone);
                if (self.iconWidth(ui, tone_icon, self.style(ui, tone_part, .idle))) |icon_width| content += look.gap + icon_width;
                if (entry.action_len != 0) content += look.gap + ui.measureText(entry.action(), action_text)[0];
                widest = @max(widest, content);
            }
            return @min(room, @ceil(widest));
        }

        fn toastToneIcon(tone: ToastTone) struct { zui.design.Icon, Part } {
            return switch (tone) {
                .neutral => .{ .info, .toast_icon },
                .success => .{ .success, .toast_icon_success },
                .danger => .{ .danger, .toast_icon_danger },
            };
        }

        const ToastPlacement = struct {
            look: SkinStyle,
            z: i16,
            width: f32,
            /// From the window's bottom edge to the toast's, before it has risen in.
            rise: f32,
            scale: f32,
            opening: bool,
        };

        fn declareToast(self: Self, ui: *Ui, toast_id: zui.Id, entry: *const ToastEntry, placement: ToastPlacement) void {
            const look = placement.look;
            const risen = entrance(ui, toast_id.child("enter"), placement.opening, look.motion);
            const effects = overlayEffects(look, placement.scale, .{ 0.5, 0 });
            ui.open(.{
                .id = toast_id,
                .interactive = true,
                .semantics = .{ .role = .status, .label = entry.message(), .actions = .initOne(.dismiss) },
                .floating = .{
                    .attach_to = .root,
                    .anchor = .bottom_center,
                    .attach_point = .bottom_center,
                    .offset = .{ 0, (1 - risen) * toast_enter_slide - placement.rise },
                    .z = placement.z,
                    .stack = .frame,
                },
                .decoration = overlayDecorationOf(look),
                .effects = effectsOrNull(&effects),
                .exit = look.exit,
                .layout = .{
                    .sizing = .{ .width = .fixed(placement.width) },
                    .padding = look.padding,
                    .child_gap = look.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            const tone_icon, const tone_part = toastToneIcon(entry.tone);
            self.icon(ui, tone_icon, self.style(ui, tone_part, .idle));
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
            centeredText(ui, entry.message(), look.text, .vertical);
            ui.close();
            if (entry.action_len != 0) self.toastAction(ui, toast_id.child("action"), entry.action());
            ui.close();
        }

        fn toastAction(self: Self, ui: *Ui, action_id: zui.Id, content: []const u8) void {
            const state = ui.widgetState(action_id);
            const look = self.style(ui, .toast_action, state);
            const underline = self.style(ui, .toast_action_underline, state);
            ui.open(.{
                .id = action_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = content },
                .hit_size = look.hit_size,
                .decoration = .{ .border = if (focusShown(ui, action_id)) look.focus_ring else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape, .nested_corners = look.nested_corners },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .height = .fitBetween(look.size[1], std.math.inf(f32)) }, .child_alignment = .{ .y = .center } },
            });
            ui.text(content, singleLine(look.text));
            ui.box(.{ .decoration = .{ .background = underline.background }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(underline.size[1]) } } });
            ui.close();
        }

        pub const BannerOptions = struct {
            tone: BannerTone = .info,
            /// None when empty.
            title: []const u8 = "",
            message: []const u8 = "",
            /// The label of its one action; none when empty.
            action: []const u8 = "",
            /// Draws a close button.
            dismissible: bool = false,
        };

        pub const BannerResult = struct {
            acted: bool = false,
            /// The application stops declaring it.
            dismissed: bool = false,
        };

        /// A message across the page in the tone's colors, announced to an
        /// assistive technology as it appears.
        ///
        /// ```zig
        /// if (app.offline_banner) {
        ///     const shown = widgets.banner(ui, .of("offline"), .{ .tone = .warning, .title = "You are offline", .message = "Changes are saved here and sent when you reconnect.", .action = "Retry", .dismissible = true });
        ///     if (shown.acted) app.reconnect();
        ///     if (shown.dismissed) app.offline_banner = false;
        /// }
        /// ```
        pub fn banner(self: Self, ui: *Ui, id: zui.Id, options: BannerOptions) BannerResult {
            const action_id = id.child("action");
            const close_id = id.child("close");
            const result: BannerResult = .{
                .acted = options.action.len != 0 and ui.clicked(action_id),
                .dismissed = options.dismissible and (ui.clicked(close_id) or ui.dismissed(id) or ui.dismissed(close_id) or ui.dismissed(action_id)),
            };
            const look = self.style(ui, options.tone.part(), .idle);
            const ink = look.text.color;
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .status, .label = if (options.title.len != 0) options.title else options.message, .actions = if (options.dismissible) .initOne(.dismiss) else .initEmpty() },
                .decoration = decorationOf(Ui, look, false),
                .layout = .{ .sizing = .{ .width = .grow }, .padding = look.padding, .child_gap = look.gap, .child_alignment = .{ .y = .center } },
            });
            var icon_look = look;
            icon_look.size[0] = self.style(ui, .banner_icon, .idle).size[0];
            self.icon(ui, options.tone.icon(), icon_look);
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            if (options.title.len != 0) {
                var title_style = self.style(ui, .banner_title, .idle).text;
                title_style.color = ink;
                title_style.wrap = .words;
                ui.text(options.title, title_style);
            }
            if (options.message.len != 0) {
                var message_style = look.text;
                message_style.wrap = .words;
                if (options.title.len == 0) centeredText(ui, options.message, message_style, .vertical) else ui.text(options.message, message_style);
            }
            ui.close();
            if (options.action.len != 0) self.bannerAction(ui, action_id, options.action, ink);
            if (options.dismissible) self.bannerClose(ui, close_id, ink);
            ui.close();
            return result;
        }

        fn bannerAction(self: Self, ui: *Ui, action_id: zui.Id, content: []const u8, ink: Ui.Color) void {
            const state = ui.widgetState(action_id);
            const look = self.style(ui, .banner_action, state);
            var label_style = singleLine(look.text);
            label_style.color = ink;
            const hovered = state == .hovered or state == .pressed;
            ui.open(.{
                .id = action_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = content },
                .hit_size = look.hit_size,
                .decoration = .{ .border = if (focusShown(ui, action_id)) ringIn(look, ink) else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .height = .fitBetween(look.size[1], std.math.inf(f32)) }, .child_alignment = .{ .y = .center } },
            });
            ui.text(content, label_style);
            ui.box(.{ .decoration = .{ .background = if (hovered) ink else faded(ink, link_underline_resting_share) }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(link_underline_thickness) } } });
            ui.close();
        }

        fn bannerClose(self: Self, ui: *Ui, close_id: zui.Id, ink: Ui.Color) void {
            const state = ui.widgetState(close_id);
            var close = self.style(ui, .banner_close, state);
            close.text.color = ink;
            const hovered = state == .hovered or state == .pressed;
            ui.open(.{
                .id = close_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = "Dismiss" },
                .hit_size = close.hit_size,
                .decoration = .{
                    .background = if (hovered) faded(ink, banner_close_hover_share) else null,
                    .border = if (focusShown(ui, close_id)) ringIn(close, ink) else null,
                    .corner_radius = close.corner_radius,
                    .corner_shape = close.corner_shape,
                    .nested_corners = close.nested_corners,
                },
                .layout = .{ .sizing = .{ .width = .fixed(close.size[1]), .height = .fixed(close.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            self.icon(ui, .close, close);
            ui.close();
        }

        /// The focus color may not stand out from the container, so the ring
        /// takes its text color.
        fn ringIn(look: SkinStyle, ink: Ui.Color) ?Ui.Border {
            var ring = look.focus_ring orelse return null;
            ring.color = ink;
            return ring;
        }

        pub const BadgeOptions = struct {
            tone: BadgeTone = .neutral,
            /// Its text when empty; a dot needs one.
            label: []const u8 = "",
        };

        /// A short label in a pill; without text, a dot to sit over a corner.
        ///
        /// ```zig
        /// widgets.badge(ui, .of("plan"), "Beta", .{ .tone = .accent });
        /// widgets.badge(ui, .of("unread"), "", .{ .tone = .danger, .label = "Unread messages" });
        /// ```
        pub fn badge(self: Self, ui: *Ui, id: zui.Id, content: []const u8, options: BadgeOptions) void {
            if (content.len == 0) return self.badgeDot(ui, id, options);
            const look = self.style(ui, options.tone.part(), .idle);
            badgePill(ui, id, content, singleLine(look.text), look, if (options.label.len != 0) options.label else content);
        }

        /// A count in a badge, capped with a "+".
        ///
        /// ```zig
        /// widgets.badgeCount(ui, .of("inbox.unread"), app.unread, .{ .tone = .accent, .label = "Unread" });
        /// ```
        pub fn badgeCount(self: Self, ui: *Ui, id: zui.Id, count: u32, options: BadgeOptions) void {
            var digits: [16]u8 = undefined;
            const shown = if (count > badge_count_most) badge_count_overflow else std.fmt.bufPrint(&digits, "{d}", .{count}) catch badge_count_overflow;
            const look = self.style(ui, options.tone.part(), .idle);
            var numerals = singleLine(look.text);
            numerals.font = self.style(ui, .label_numeric, .idle).text.font;
            var label_bytes: [64]u8 = undefined;
            const accessible_label = if (options.label.len != 0) std.fmt.bufPrint(&label_bytes, "{s}: {s}", .{ options.label, shown }) catch shown else shown;
            badgePill(ui, id, shown, numerals, look, accessible_label);
        }

        fn badgePill(ui: *Ui, id: zui.Id, content: []const u8, text_style: TextStyle, look: SkinStyle, accessible_label: []const u8) void {
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .label, .label = accessible_label },
                .decoration = decorationOf(Ui, look, false),
                .layout = .{
                    .sizing = .{ .width = .fitBetween(look.size[1], std.math.inf(f32)), .height = .fitBetween(look.size[1], std.math.inf(f32)) },
                    .padding = look.padding,
                    .child_alignment = .{ .x = .center, .y = .center },
                },
            });
            centeredText(ui, content, text_style, .both);
            ui.close();
        }

        fn badgeDot(self: Self, ui: *Ui, id: zui.Id, options: BadgeOptions) void {
            const dot = self.style(ui, options.tone.dotPart(), .idle);
            ui.box(.{
                .id = id,
                .semantics = .{ .role = .label, .label = options.label },
                .decoration = decorationOf(Ui, dot, false),
                .layout = .{ .sizing = .{ .width = .fixed(dot.size[0]), .height = .fixed(dot.size[1]) } },
            });
        }

        pub const ReadoutOptions = struct {
            /// The widest text the format can make, such as "23:59:59"; it sets
            /// the slot's width.
            widest: []const u8,
            /// Such as "ms"; none when empty.
            unit: []const u8 = "",
            /// The least time between two changes of the shown text.
            hold_seconds: f32 = 0.25,
            /// Shown in place of a value wider than the slot; `widest` when
            /// null.
            overflow: ?[]const u8 = null,
            /// Read before the value; the application draws its own label.
            label: []const u8 = "",
            /// The part whose line the value stands on, for a readout beside
            /// text; null centers the value.
            beside: ?Part = null,
        };

        const ReadoutState = struct {
            formatted: [readout_value_capacity]u8,
            formatted_len: u8,
            overflowed: bool,
            started: bool,
            changed_at: zui.Instant,
        };

        /// A live value in a fixed-width slot, so it never moves what is beside
        /// it. A value wider than the slot, or longer than
        /// `readout_value_capacity` bytes, shows the overflow text.
        ///
        /// ```zig
        /// widgets.readout(ui, .of("frame_time"), .{ .widest = "999.99", .unit = "ms", .overflow = "999+", .label = "Frame time" }, "{d:.2}", .{milliseconds});
        /// widgets.readout(ui, .of("clock"), .{ .widest = "23:59:59" }, "{d:0>2}:{d:0>2}:{d:0>2}", .{ hours, minutes, seconds });
        /// ```
        pub fn readout(self: Self, ui: *Ui, id: zui.Id, options: ReadoutOptions, comptime format: []const u8, arguments: anytype) void {
            const held = ui.state(id, ReadoutState);
            var latest: [readout_value_capacity]u8 = undefined;
            const formatted: ?[]const u8 = std.fmt.bufPrint(&latest, format, arguments) catch null;
            const changed = if (formatted) |value| held.overflowed or !std.mem.eql(u8, value, held.formatted[0..held.formatted_len]) else !held.overflowed;
            if (!held.started or changed) {
                const due = held.changed_at.addSeconds(options.hold_seconds);
                if (!held.started or !ui.now().isBefore(due)) {
                    held.started = true;
                    held.changed_at = ui.now();
                    held.overflowed = formatted == null;
                    const kept = formatted orelse "";
                    @memcpy(held.formatted[0..kept.len], kept);
                    held.formatted_len = @intCast(kept.len);
                } else ui.requestFrameAt(due);
            }

            const value_style = singleLine(self.style(ui, .readout, .idle).text);
            const unit_look = self.style(ui, .readout_unit, .idle);
            const overflow = options.overflow orelse options.widest;
            const slot_width = @max(ui.measureText(options.widest, value_style)[0], ui.measureText(overflow, value_style)[0]);
            const held_value = if (held.overflowed) overflow else held.formatted[0..held.formatted_len];
            const shown = if (ui.measureText(held_value, value_style)[0] > slot_width) overflow else held_value;
            var spoken_bytes: [readout_value_capacity + 64]u8 = undefined;
            const spoken = if (options.unit.len == 0) shown else std.fmt.bufPrint(&spoken_bytes, "{s} {s}", .{ shown, options.unit }) catch shown;
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .label, .label = options.label, .value = .{ .text = spoken } },
                .layout = .{ .child_gap = unit_look.gap, .child_alignment = .{ .y = .center } },
            });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(slot_width) }, .child_alignment = .{ .x = .end } } });
            const lead_style = if (options.beside) |part| self.style(ui, part, .idle).text else value_style;
            textOnBaseline(ui, shown, value_style, lead_style);
            ui.close();
            if (options.unit.len != 0) textOnBaseline(ui, options.unit, singleLine(unit_look.text), lead_style);
            ui.close();
        }

        pub const SpinnerOptions = struct {
            size: zui.design.ControlSize = .medium,
            label: []const u8 = "Loading",
        };

        /// A turning arc for work of no known length; it asks for every frame
        /// unless motion is reduced.
        ///
        /// ```zig
        /// if (app.saving) widgets.spinner(ui, .of("saving"), .{ .size = .small, .label = "Saving" });
        /// ```
        pub fn spinner(self: Self, ui: *Ui, id: zui.Id, options: SpinnerOptions) void {
            const side = self.style(ui, controlSizePart(options.size), .idle).size[0];
            const stroke = side / 8;
            const track = self.style(ui, .spinner_track, .idle);
            const arc = self.style(ui, .spinner_arc, .idle);
            const turning = !ui.environment().dropsMotion(.slow);
            const turned: f32 = if (turning) loopPhase(ui, spinner_period_seconds) else 0;
            if (turning) ui.requestFrame();
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .progress_bar, .label = options.label },
                .decoration = .{ .border = if (track.background) |color| .{ .color = color, .widths = .all(stroke) } else null, .corner_radius = .all(side / 2) },
                .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) } },
            });
            const radius = (side - stroke) / 2;
            for (0..spinner_arc_dots) |dot| {
                const along = @as(f32, @floatFromInt(dot)) / (spinner_arc_dots - 1);
                const angle = (turned + spinner_sweep_turns * (along - 0.5)) * 2 * std.math.pi;
                ui.box(.{
                    .floating = .{ .attach_to = .parent, .anchor = .center, .attach_point = .center, .offset = .{ radius * @sin(angle), -radius * @cos(angle) }, .z = 1, .capture = false },
                    .decoration = .{ .background = arc.background, .corner_radius = .all(stroke / 2) },
                    .layout = .{ .sizing = .{ .width = .fixed(stroke), .height = .fixed(stroke) } },
                });
            }
            ui.close();
        }

        pub const SkeletonOptions = struct {
            shape: SkeletonShape = .{ .lines = 3 },
            /// The text the lines stand in for.
            role: zui.design.TypeRole = .body,
            /// Ignored by a circle.
            width: zui.Sizing = .grow,
            label: []const u8 = "Loading",
        };

        /// A shimmering stand-in for content that is loading; it asks for every
        /// frame unless motion is reduced.
        ///
        /// ```zig
        /// switch (ui.source(.profile).status()) {
        ///     .ready => |profile| showProfile(ui, profile),
        ///     else => {
        ///         widgets.skeleton(ui, .of("profile.photo"), .{ .shape = .{ .circle_diameter = 48 } });
        ///         widgets.skeleton(ui, .of("profile.bio"), .{ .shape = .{ .lines = 3 } });
        ///     },
        /// }
        /// ```
        pub fn skeleton(self: Self, ui: *Ui, id: zui.Id, options: SkeletonOptions) void {
            const shimmering = !ui.environment().dropsMotion(.slow);
            if (shimmering) ui.requestFrame();
            const semantics: zui.Semantics = .{ .role = .progress_bar, .label = options.label };
            switch (options.shape) {
                .lines => |count| {
                    const line = self.style(ui, .skeleton_line, .idle);
                    const type_style = self.style(ui, labelPartOf(options.role), .idle).text;
                    const thickness = @round(type_style.size * skeleton_line_share);
                    const spacing = @max(type_style.line_height - thickness, 0);
                    ui.open(.{ .id = id, .semantics = semantics, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width }, .padding = .symmetric(0, spacing / 2), .child_gap = spacing } });
                    for (0..count) |index| {
                        const shortened = count > 1 and index + 1 == count;
                        const width: zui.Sizing = if (shortened) .percent(skeleton_last_line_share) else .grow;
                        self.sweptPiece(ui, id.indexedChild("line", index), line, width, .fixed(thickness), null, shimmering);
                    }
                    ui.close();
                },
                .block_aspect => |aspect| self.sweptPiece(ui, id, self.style(ui, .skeleton_block, .idle), options.width, .aspectRatio(aspect), semantics, shimmering),
                .circle_diameter => |diameter| {
                    var circle = self.style(ui, .skeleton_circle, .idle);
                    if (shimmering) circle.background = self.pulsed(ui, circle.background);
                    ui.box(.{ .id = id, .semantics = semantics, .decoration = decorationOf(Ui, circle, false), .layout = .{ .sizing = .{ .width = .fixed(diameter), .height = .fixed(diameter) } } });
                },
            }
        }

        fn sweptPiece(self: Self, ui: *Ui, piece_id: zui.Id, look: SkinStyle, width: zui.Sizing, height: zui.Sizing, semantics: ?zui.Semantics, shimmering: bool) void {
            ui.open(.{ .id = piece_id, .semantics = semantics, .clip = .both, .decoration = decorationOf(Ui, look, false), .layout = .{ .sizing = .{ .width = width, .height = height } } });
            if (shimmering) self.shimmerOver(ui, piece_id);
            ui.close();
        }

        /// Sized from `piece_id`'s width in the previous frame.
        fn shimmerOver(self: Self, ui: *Ui, piece_id: zui.Id) void {
            const rect = ui.rectOf(piece_id) orelse return;
            const shimmer = self.style(ui, .skeleton_shimmer, .idle);
            const band = rect.width * shimmer.size[0];
            const phase = loopPhase(ui, skeleton_shimmer_period_seconds);
            ui.box(.{
                .floating = .{ .attach_to = .parent, .anchor = .top_left, .attach_point = .top_left, .offset = .{ phase * (rect.width + band) - band, 0 }, .z = 1, .capture = false },
                .decoration = .{ .background = shimmer.background },
                .layout = .{ .sizing = .{ .width = .fixed(band), .height = .fixed(rect.height) } },
            });
        }

        fn pulsed(self: Self, ui: *Ui, color: ?Ui.Color) ?Ui.Color {
            const base = color orelse return null;
            var highlight = self.style(ui, .skeleton_shimmer, .idle).background orelse return base;
            highlight.a = base.a;
            const wave = 0.5 - 0.5 * @cos(loopPhase(ui, skeleton_shimmer_period_seconds) * 2 * std.math.pi);
            return base.mix(highlight, wave * shimmer_alpha);
        }

        pub const ProgressBarOptions = struct {
            label: []const u8 = "Progress",
            width: zui.Sizing = .grow,
        };

        /// How much of a piece of work is done, `value` from 0 to 1, or null
        /// when unknown. An indeterminate bar asks for every frame.
        ///
        /// ```zig
        /// widgets.progressBar(ui, .of("upload"), app.uploaded_bytes / app.total_bytes, .{ .label = "Uploading" });
        /// widgets.progressBar(ui, .of("connecting"), null, .{ .label = "Connecting" });
        /// ```
        pub fn progressBar(self: Self, ui: *Ui, id: zui.Id, value: ?f32, options: ProgressBarOptions) void {
            const track = self.style(ui, .progress_track, .idle);
            var fill = self.style(ui, .progress_fill, .idle);
            const done: ?f32 = if (value) |fraction| std.math.clamp(fraction, 0, 1) else null;
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .progress_bar, .label = options.label, .value = if (done) |fraction| .{ .range = .{ .value = fraction } } else .none },
                .decoration = decorationOf(Ui, track, false),
                .layout = .{ .sizing = .{ .width = options.width, .height = .fixed(track.size[1]) } },
            });
            if (done) |fraction| {
                const shown = animate(ui, id.child("fill"), f32, fraction, fill.motion);
                if (shown > 0) ui.box(.{ .decoration = decorationOf(Ui, fill, false), .layout = .{ .sizing = .{ .width = .percent(shown), .height = .grow } } });
            } else {
                ui.requestFrame();
                const phase = loopPhase(ui, progress_period_seconds);
                const room: f32 = 1 - progress_indeterminate_share;
                const reduced = ui.environment().dropsMotion(.slow);
                const lead = if (reduced) room / 2 else room * zui.motion.Easing.ease_in_out.apply(1 - @abs(2 * phase - 1));
                if (reduced) if (fill.background) |color| {
                    const wave = 0.5 + 0.5 * @cos(phase * 2 * std.math.pi);
                    fill.background = faded(color, progress_pulse_least_alpha + (1 - progress_pulse_least_alpha) * wave);
                };
                ui.box(.{ .layout = .{ .sizing = .{ .width = .percent(lead), .height = .grow } } });
                ui.box(.{ .decoration = decorationOf(Ui, fill, false), .layout = .{ .sizing = .{ .width = .percent(progress_indeterminate_share), .height = .grow } } });
            }
            ui.close();
        }

        pub const EmptyStateOptions = struct {
            icon: ?zui.design.Icon = null,
            title: []const u8,
            message: []const u8 = "",
            /// The label of its one action; none when empty.
            action: []const u8 = "",
            action_variant: ButtonVariant = .primary,
        };

        /// What stands in a view with nothing to show; true in the frame its
        /// action is chosen.
        ///
        /// ```zig
        /// if (app.results.len == 0) {
        ///     if (widgets.emptyState(ui, .of("no_results"), .{ .icon = .search, .title = "No matches", .message = "Try fewer filters or another word.", .action = "Clear filters", .action_variant = .secondary })) app.clearFilters();
        /// }
        /// ```
        pub fn emptyState(self: Self, ui: *Ui, id: zui.Id, options: EmptyStateOptions) bool {
            const look = self.style(ui, .empty_state, .idle);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = options.title },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = look.padding, .child_gap = look.gap, .child_alignment = .{ .x = .center } },
            });
            if (options.icon) |name| {
                const circle = self.style(ui, .empty_state_illustration, .idle);
                ui.open(.{
                    .decoration = decorationOf(Ui, circle, false),
                    .layout = .{ .sizing = .{ .width = .fixed(circle.size[0]), .height = .fixed(circle.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
                });
                self.icon(ui, name, self.style(ui, .empty_state_icon, .idle));
                ui.close();
            }
            var title_style = self.style(ui, .empty_state_title, .idle).text;
            title_style.wrap = .words;
            title_style.alignment = .center;
            ui.text(options.title, title_style);
            const message = self.style(ui, .empty_state_message, .idle);
            if (options.message.len != 0) {
                var message_style = message.text;
                message_style.wrap = .words;
                message_style.alignment = .center;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fitBetween(0, message.size[0]) } } });
                ui.text(options.message, message_style);
                ui.close();
            }
            var acted = false;
            if (options.action.len != 0) {
                ui.open(.{ .layout = .{ .padding = .{ .top = @max(message.gap - look.gap, 0) } } });
                acted = self.button(ui, id.child("action"), options.action, .{ .variant = options.action_variant });
                ui.close();
            }
            ui.close();
            return acted;
        }

        pub const AvatarOptions = struct {
            /// Gives the initials and their colors.
            name: []const u8,
            /// Drawn in place of the initials.
            image: ?ImageHandle = null,
            size: AvatarSize = .medium,
            presence: ?Presence = null,
        };

        /// A person, as their picture or their initials, in colors that are the
        /// same for a name wherever it is drawn.
        ///
        /// ```zig
        /// widgets.avatar(ui, .of("author"), .{ .name = "Ana Ribeiro", .image = app.portraits.get("ana"), .size = .large, .presence = .online });
        /// ```
        pub fn avatar(self: Self, ui: *Ui, id: zui.Id, options: AvatarOptions) void {
            self.declareAvatar(ui, id, options, null);
        }

        /// Large text is drawn smaller to stay clear of the circle's edge.
        fn centeredInCircle(ui: *Ui, content: []const u8, text_style: Ui.TextStyle, diameter: f32) void {
            const room = diameter * avatar_text_most_share;
            const share = @min(1, room / @max(ui.measureText(content, text_style)[0], 1));
            var fitted = text_style;
            fitted.size *= share;
            fitted.line_height *= share;
            fitted.letter_spacing *= share;
            centeredText(ui, content, fitted, .both);
        }

        fn declareAvatar(self: Self, ui: *Ui, id: zui.Id, options: AvatarOptions, ring: ?Ui.Border) void {
            const sized_look = self.style(ui, options.size.part(), .idle);
            const side = sized_look.size[0];
            const colors = self.style(ui, categoryPart(.of(options.name)), .idle);
            const pictured = Ui.has_image and options.image != null;
            var label_bytes: [128]u8 = undefined;
            const accessible_label = if (options.presence) |presence| std.fmt.bufPrint(&label_bytes, "{s}, {t}", .{ options.name, presence }) catch options.name else options.name;
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .image, .label = accessible_label },
                .decoration = .{ .background = if (pictured) null else colors.background, .border = ring, .corner_radius = colors.corner_radius, .corner_shape = colors.corner_shape },
                .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            if (comptime Ui.has_image) if (options.image) |handle| {
                ui.image(.{ .handle = handle, .corner_radius = colors.corner_radius, .corner_shape = colors.corner_shape }, .{ .layout = .{ .sizing = .grow_both } });
            };
            if (!pictured) {
                var initials_style = singleLine(sized_look.text);
                initials_style.color = colors.text.color;
                var initials: [8]u8 = undefined;
                centeredInCircle(ui, initialsOf(options.name, &initials), initials_style, side);
            }
            if (options.presence) |presence| {
                const dot = self.style(ui, presence.part(), .idle);
                const ringed_width = if (dot.border) |border| border.widths.left else 0;
                const dot_side = @max(side / 4, avatar_presence_least_side) + 2 * ringed_width;
                ui.box(.{
                    .floating = .{ .attach_to = .parent, .anchor = .bottom_right, .attach_point = .bottom_right, .z = 1, .capture = false },
                    .decoration = decorationOf(Ui, dot, false),
                    .layout = .{ .sizing = .{ .width = .fixed(dot_side), .height = .fixed(dot_side) } },
                });
            }
            ui.close();
        }

        pub const AvatarStackOptions = struct {
            size: AvatarSize = .small,
            /// The rest are counted in a last circle.
            most_shown: usize = 3,
            /// "N people" when empty.
            label: []const u8 = "",
        };

        /// The avatars of `names`, overlapping, the rest past `most_shown`
        /// counted at the end.
        ///
        /// ```zig
        /// widgets.avatarStack(ui, .of("editors"), &.{ "Ana Ribeiro", "Kofi Mensah", "Mei Chen", "Lars Berg" }, .{ .label = "Editing now" });
        /// ```
        pub fn avatarStack(self: Self, ui: *Ui, id: zui.Id, names: []const []const u8, options: AvatarStackOptions) void {
            const side = self.style(ui, options.size.part(), .idle).size[0];
            const overlapped = side - side / 4;
            const ring = self.style(ui, .avatar_stack, .idle).border;
            var label_bytes: [32]u8 = undefined;
            const accessible_label = if (options.label.len != 0) options.label else std.fmt.bufPrint(&label_bytes, "{d} people", .{names.len}) catch "";
            const shown = @min(names.len, options.most_shown);
            const counted = names.len - shown;
            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = accessible_label }, .layout = .{ .child_alignment = .{ .y = .center } } });
            for (names[0..shown], 0..) |name, index| {
                const covered = index + 1 < shown or counted != 0;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(if (covered) overlapped else side), .height = .fixed(side) } } });
                self.declareAvatar(ui, id.indexedChild("avatar", index), .{ .name = name, .size = options.size }, ring);
                ui.close();
            }
            if (counted != 0) {
                const overflow = self.style(ui, .avatar_overflow, .idle);
                var count_bytes: [16]u8 = undefined;
                ui.open(.{
                    .decoration = .{ .background = overflow.background, .border = ring, .corner_radius = overflow.corner_radius, .corner_shape = overflow.corner_shape },
                    .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) }, .child_alignment = .{ .x = .center, .y = .center } },
                });
                centeredInCircle(ui, std.fmt.bufPrint(&count_bytes, "+{d}", .{counted}) catch "+", singleLine(overflow.text), side);
                ui.close();
            }
            ui.close();
        }

        pub const AsyncImageOptions = struct {
            /// Width over height.
            aspect: f32 = 16.0 / 9.0,
            width: zui.Sizing = .grow,
            label: []const u8 = "",
        };

        /// An image that arrives later: `source` is a
        /// `zui.Status(ImageHandle)`, or a value whose `status()` returns one.
        ///
        /// ```zig
        /// widgets.asyncImage(ui, .of("cover"), ui.source(.cover), .{ .aspect = 3.0 / 2.0, .label = "The book's cover" });
        /// widgets.asyncImage(ui, .indexed("thumbnail", index), ui.source(.thumbnails).get(index), .{ .aspect = 1 });
        /// ```
        pub fn asyncImage(self: Self, ui: *Ui, id: zui.Id, source: anytype, options: AsyncImageOptions) void {
            const status = imageStatusOf(source);
            const phase = imagePhaseOf(status);
            const frame = self.style(ui, .async_image, .idle);
            const ready = phase == .ready;
            const opacity = animate(ui, id.child("fade"), f32, if (ready) 1 else 0, frame.motion);
            const pictured = Ui.has_image and ready;
            ui.open(.{
                .id = id,
                .clip = .both,
                .semantics = .{ .role = .image, .label = options.label },
                .decoration = .{ .background = if (pictured and opacity == 1) null else frame.background, .corner_radius = frame.corner_radius, .corner_shape = frame.corner_shape },
                .layout = .{ .sizing = .{ .width = options.width, .height = .aspectRatio(options.aspect) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            switch (phase) {
                .loading => if (!ui.environment().dropsMotion(.slow)) {
                    ui.requestFrame();
                    self.shimmerOver(ui, id);
                },
                .ready => if (comptime Ui.has_image) {
                    const tint: Ui.Color = .white;
                    ui.image(.{ .handle = readyImageOf(status), .tint = if (opacity < 1) faded(tint, opacity) else tint, .corner_radius = frame.corner_radius, .corner_shape = frame.corner_shape }, .{ .layout = .{ .sizing = .grow_both } });
                },
                .failed => self.icon(ui, .broken_image, self.style(ui, .async_image_failed, .idle)),
            }
            ui.close();
        }

        const ImagePhase = enum { loading, ready, failed };

        fn imageStatusOf(source: anytype) ImageStatusOf(@TypeOf(source)) {
            if (comptime isImageStatus(@TypeOf(source))) return source;
            return source.status();
        }

        fn ImageStatusOf(comptime Source: type) type {
            if (isImageStatus(Source)) return checkedImageStatus(Source);
            const Holder = switch (@typeInfo(Source)) {
                .pointer => |pointer| pointer.child,
                else => Source,
            };
            const holds_declarations = switch (@typeInfo(Holder)) {
                .@"struct", .@"union", .@"enum", .@"opaque" => true,
                else => false,
            };
            if (holds_declarations and @hasDecl(Holder, "status")) {
                const Status = @typeInfo(@TypeOf(Holder.status)).@"fn".return_type.?;
                if (isImageStatus(Status)) return checkedImageStatus(Status);
            }
            @compileError("zui_widgets: asyncImage needs a source with a status, a tagged union with a `ready` field or a value whose `status()` returns one, got " ++ @typeName(Source));
        }

        fn isImageStatus(comptime Status: type) bool {
            return @typeInfo(Status) == .@"union" and @typeInfo(Status).@"union".tag_type != null and @hasField(Status, "ready");
        }

        fn checkedImageStatus(comptime Status: type) type {
            const Ready = @FieldType(Status, "ready");
            if (Ui.has_image and Ready != ImageHandle)
                @compileError("zui_widgets: asyncImage's source is ready with " ++ @typeName(Ready) ++ ", not the context's ImageHandle, " ++ @typeName(ImageHandle));
            return Status;
        }

        fn imagePhaseOf(status: anytype) ImagePhase {
            return switch (status) {
                inline else => |_, tag| comptime imagePhaseNamed(@TypeOf(status), @tagName(tag)),
            };
        }

        fn imagePhaseNamed(comptime Status: type, comptime name: []const u8) ImagePhase {
            if (std.mem.eql(u8, name, "ready")) return .ready;
            if (std.mem.eql(u8, name, "idle") or std.mem.eql(u8, name, "running")) return .loading;
            if (std.mem.eql(u8, name, "failed") or std.mem.eql(u8, name, "canceled")) return .failed;
            @compileError("zui_widgets: asyncImage's source status " ++ @typeName(Status) ++ " has `" ++ name ++ "`, which is none of idle, running, ready, failed and canceled");
        }

        fn readyImageOf(status: anytype) ImageHandle {
            return switch (status) {
                .ready => |handle| handle,
                else => unreachable,
            };
        }

        /// Timed by when the frame is expected on screen, so every looping part
        /// of a frame agrees.
        fn loopPhase(ui: *const Ui, period_seconds: f64) f32 {
            const period: u64 = @intFromFloat(period_seconds * std.time.ns_per_s);
            const into = ui.expectedOnScreen().nanoseconds % period;
            return @floatCast(@as(f64, @floatFromInt(into)) / @as(f64, @floatFromInt(period)));
        }

        const Alignment = enum { start, center };

        const Side = enum {
            below,
            above,
            left,
            right,

            fn opposite(side: Side) Side {
                return switch (side) {
                    .below => .above,
                    .above => .below,
                    .left => .right,
                    .right => .left,
                };
            }

            fn isVertical(side: Side) bool {
                return side == .below or side == .above;
            }
        };

        /// Which edges of a panel and its anchor line up along the side it
        /// is on: the left or top ones, the middles, or the right or bottom ones.
        const Flush = enum {
            near,
            middle,
            far,

            fn opposite(flush: Flush) Flush {
                return switch (flush) {
                    .near => .far,
                    .middle => .middle,
                    .far => .near,
                };
            }
        };

        const Beside = struct {
            floating: zui.Floating,
            /// Away from the anchor.
            away: [2]f32,
            origin: [2]f32,

            /// The placement that mirrored layout, reflecting it across its
            /// target, turns back into this one, whose positions are physical.
            /// The origin is kept: it is a fraction of the panel as painted,
            /// which mirroring does not reflect.
            fn unmirrored(beside: Beside) Beside {
                var floating = beside.floating;
                floating.anchor = reflectedPoint(floating.anchor);
                floating.attach_point = reflectedPoint(floating.attach_point);
                floating.offset[0] = -floating.offset[0];
                return .{ .floating = floating, .away = .{ -beside.away[0], beside.away[1] }, .origin = beside.origin };
            }

            fn reflectedPoint(point: zui.AnchorPoint) zui.AnchorPoint {
                const index = @intFromEnum(point);
                const column = index % 3;
                return @enumFromInt(index - column + (2 - column));
            }
        };

        /// The panel's size comes from the previous frame, so in its first
        /// frame it takes whichever of its first two sides has more room.
        fn placeBeside(ui: *const Ui, anchor_id: zui.Id, panel_id: zui.Id, placement: Placement, gap: f32, alignment: Alignment) Beside {
            const viewport = ui.viewport();
            const mirrored = ui.mirrored();
            const order = fallbackOrder(placement, mirrored);
            const panel = ui.rectOf(panel_id);
            const anchor = ui.rectOf(anchor_id);
            const side = if (anchor) |rect| sideThatFits(order, rect, panel, viewport, gap) else order[0];
            const vertical = side.isVertical();
            var flush: Flush = switch (alignment) {
                .center => .middle,
                .start => if (vertical and mirrored) .far else .near,
            };
            var offset: [2]f32 = .{ 0, 0 };
            const across: usize = if (vertical) 0 else 1;
            const own = 1 - across;
            offset[own] = switch (side) {
                .below, .right => gap,
                .above, .left => -gap,
            };
            if (anchor) |rect| if (panel) |size| {
                const anchor_start = if (vertical) rect.x else rect.y;
                const anchor_length = if (vertical) rect.width else rect.height;
                const length = if (vertical) size.width else size.height;
                const keeps_far = across == 0 and mirrored;
                if (!liesOnStage(flushStart(flush, anchor_start, anchor_length, length), length, viewport[across]) and
                    liesOnStage(flushStart(flush.opposite(), anchor_start, anchor_length, length), length, viewport[across]))
                    flush = flush.opposite();
                offset[across] = shiftOntoStage(flushStart(flush, anchor_start, anchor_length, length), length, viewport[across], keeps_far);
                const own_length = if (vertical) size.height else size.width;
                const own_start = switch (side) {
                    .below => rect.y + rect.height + gap,
                    .above => rect.y - gap - own_length,
                    .right => rect.x + rect.width + gap,
                    .left => rect.x - gap - own_length,
                };
                offset[own] += shiftOntoStage(own_start, own_length, viewport[own], own == 0 and mirrored);
            };
            const panel_point: zui.AnchorPoint, const anchor_point: zui.AnchorPoint = switch (side) {
                .below => switch (flush) {
                    .near => .{ .top_left, .bottom_left },
                    .middle => .{ .top_center, .bottom_center },
                    .far => .{ .top_right, .bottom_right },
                },
                .above => switch (flush) {
                    .near => .{ .bottom_left, .top_left },
                    .middle => .{ .bottom_center, .top_center },
                    .far => .{ .bottom_right, .top_right },
                },
                .right => switch (flush) {
                    .near => .{ .top_left, .top_right },
                    .middle => .{ .center_left, .center_right },
                    .far => .{ .bottom_left, .bottom_right },
                },
                .left => switch (flush) {
                    .near => .{ .top_right, .top_left },
                    .middle => .{ .center_right, .center_left },
                    .far => .{ .bottom_right, .bottom_left },
                },
            };
            const away: [2]f32 = switch (side) {
                .below => .{ 0, 1 },
                .above => .{ 0, -1 },
                .right => .{ 1, 0 },
                .left => .{ -1, 0 },
            };
            const beside: Beside = .{
                .floating = .{
                    .attach_to = .{ .element = anchor_id },
                    .anchor = panel_point,
                    .attach_point = anchor_point,
                    .offset = offset,
                },
                .away = away,
                .origin = panel_point.fractions(),
            };
            return if (mirrored) beside.unmirrored() else beside;
        }

        /// The sides a panel tries, in order: the one asked for, its
        /// opposite, then the two across it, the line's end before its start
        /// and below before above.
        fn fallbackOrder(placement: Placement, mirrored: bool) [4]Side {
            const leading: Side = if (mirrored) .right else .left;
            const trailing = leading.opposite();
            return switch (placement) {
                .below => .{ .below, .above, trailing, leading },
                .above => .{ .above, .below, trailing, leading },
                .leading => .{ leading, trailing, .below, .above },
                .trailing => .{ trailing, leading, .below, .above },
            };
        }

        /// The first side of `order` with room for the panel that leaves it
        /// whole along the stage too, else the first with room, else the one
        /// it runs over least.
        fn sideThatFits(order: [4]Side, anchor: zui.Rect, panel: ?zui.Rect, viewport: [2]f32, gap: f32) Side {
            const size = panel orelse {
                const first_room = roomOn(order[0], anchor, viewport, gap);
                return if (roomOn(order[1], anchor, viewport, gap) > first_room) order[1] else order[0];
            };
            for (order) |side| if (overrunOn(side, anchor, size, viewport, gap) <= 0 and fitsAlong(side, size, viewport)) return side;
            for (order) |side| if (overrunOn(side, anchor, size, viewport, gap) <= 0) return side;
            var least = order[0];
            for (order[1..]) |side| {
                if (overrunOn(side, anchor, size, viewport, gap) < overrunOn(least, anchor, size, viewport, gap)) least = side;
            }
            return least;
        }

        fn overrunOn(side: Side, anchor: zui.Rect, panel: zui.Rect, viewport: [2]f32, gap: f32) f32 {
            const length = if (side.isVertical()) panel.height else panel.width;
            return length - roomOn(side, anchor, viewport, gap);
        }

        fn fitsAlong(side: Side, panel: zui.Rect, viewport: [2]f32) bool {
            const along_stage = if (side.isVertical()) panel.width else panel.height;
            const stage_length = if (side.isVertical()) viewport[0] else viewport[1];
            return along_stage <= stage_length - 2 * viewport_margin;
        }

        fn flushStart(flush: Flush, anchor_start: f32, anchor_length: f32, length: f32) f32 {
            return switch (flush) {
                .near => anchor_start,
                .middle => anchor_start + (anchor_length - length) / 2,
                .far => anchor_start + anchor_length - length,
            };
        }

        fn liesOnStage(start: f32, length: f32, viewport_length: f32) bool {
            return start >= viewport_margin and start + length <= viewport_length - viewport_margin;
        }

        /// How far a span starting at `start` moves to lie on the stage within
        /// its margins; one longer than the stage keeps its near edge on it,
        /// or its far edge when `keeps_far`.
        fn shiftOntoStage(start: f32, length: f32, viewport_length: f32, keeps_far: bool) f32 {
            const lowest: f32 = viewport_margin;
            const highest = viewport_length - viewport_margin - length;
            const moved = if (keeps_far) @min(@max(start, lowest), highest) else @max(@min(start, highest), lowest);
            return moved - start;
        }

        fn roomOn(side: Side, anchor: zui.Rect, viewport: [2]f32, gap: f32) f32 {
            const room = switch (side) {
                .below => viewport[1] - (anchor.y + anchor.height),
                .above => anchor.y,
                .right => viewport[0] - (anchor.x + anchor.width),
                .left => anchor.x,
            };
            return room - gap - viewport_margin;
        }

        fn placeAtPoint(ui: *const Ui, panel_id: zui.Id, point: [2]f32) Beside {
            const viewport = ui.viewport();
            const mirrored = ui.mirrored();
            var flips: [2]bool = .{ (point[0] > viewport[0] / 2) != mirrored, point[1] > viewport[1] / 2 };
            var offset = point;
            if (ui.rectOf(panel_id)) |rect| {
                const size: [2]f32 = .{ rect.width, rect.height };
                for (0..2) |axis| {
                    var after = viewport[axis] - viewport_margin - point[axis];
                    var before = point[axis] - viewport_margin;
                    if (axis == 0 and mirrored) std.mem.swap(f32, &after, &before);
                    flips[axis] = size[axis] > after and (size[axis] <= before or before > after);
                    const backward = if (axis == 0) flips[0] != mirrored else flips[1];
                    const start = if (backward) point[axis] - size[axis] else point[axis];
                    offset[axis] += shiftOntoStage(start, size[axis], viewport[axis], axis == 0 and mirrored);
                }
            }
            const leftward = flips[0] != mirrored;
            const corner: zui.AnchorPoint = if (flips[1])
                (if (leftward) .bottom_right else .bottom_left)
            else
                (if (leftward) .top_right else .top_left);
            const beside: Beside = .{
                .floating = .{ .attach_to = .root, .anchor = corner, .attach_point = .top_left, .offset = offset },
                .away = .{ 0, if (flips[1]) -1 else 1 },
                .origin = corner.fractions(),
            };
            return if (mirrored) beside.unmirrored() else beside;
        }

        fn slid(beside: Beside, entered: f32, z: i16, capture: bool, stack: zui.Stack) zui.Floating {
            var floating = beside.floating;
            const short = (1 - entered) * enter_slide;
            floating.offset = .{ floating.offset[0] - beside.away[0] * short, floating.offset[1] - beside.away[1] * short };
            floating.z = z;
            floating.capture = capture;
            floating.stack = stack;
            return floating;
        }

        /// A full-window backdrop in `look` behind a dialog-like overlay, fading
        /// in while it enters and letting clicks through once it is dismissed.
        pub fn scrim(ui: *Ui, id: zui.Id, look: SkinStyle, opening: bool, dismissed: bool) void {
            const viewport = ui.viewport();
            const shown = entrance(ui, id.child("enter"), opening, look.motion);
            ui.box(.{
                .id = id,
                .interactive = !dismissed,
                .floating = .{ .attach_to = .root, .z = look.layer, .stack = .frame },
                .decoration = .{ .background = if (look.background) |color| (if (shown < 1) faded(color, shown) else color) else null },
                .exit = look.exit,
                .layout = .{ .sizing = .{ .width = .fixed(viewport[0]), .height = .fixed(viewport[1]) } },
            });
        }

        /// How far an overlay has entered through `motion`: 0 in the frame it
        /// opens, then toward 1.
        pub fn entrance(ui: *Ui, id: zui.Id, opening: bool, motion: Motion) f32 {
            if (opening) _ = switch (motion) {
                .spring => animate(ui, id, f32, 0, motion),
                .none, .tween => animate(ui, id, f32, 0, .{ .tween = .{ .duration = 0 } }),
            };
            return animate(ui, id, f32, 1, motion);
        }

        fn enteredScale(entered: f32) f32 {
            return if (Ui.draws_transforms) enter_scale + (1 - enter_scale) * entered else 1;
        }

        fn overlayEffects(look: SkinStyle, scale: f32, origin: [2]f32) Ui.Effects {
            return .{ .shadow = look.shadow, .backdrop_blur = look.backdropBlur(), .transform = if (scale != 1) .{ .scale = @splat(scale), .origin = origin } else null };
        }

        fn overlayDecorationOf(look: SkinStyle) Ui.Decoration {
            var decoration = decorationOf(Ui, look, false);
            decoration.background = look.backgroundOverBackdrop();
            return decoration;
        }

        fn effectsOrNull(effects: *const Ui.Effects) ?*const Ui.Effects {
            return if (effects.shadow != null or effects.backdrop_blur != null or effects.transform != null) effects else null;
        }

        /// `target`, reached through `motion` from where `id` last was.
        pub fn animate(ui: *Ui, id: zui.Id, comptime T: type, target: T, motion: Motion) T {
            return switch (motion) {
                .none => target,
                .tween => |options| zui.motion.tween(ui, id, T, target, options),
                .spring => |options| zui.motion.spring(ui, id, T, target, options),
            };
        }

        /// `widgetState` learns of a disabled control a frame late.
        fn stateOf(ui: *const Ui, id: zui.Id, disabled: bool) zui.WidgetState {
            if (disabled) return .disabled;
            return ui.widgetState(id);
        }

        /// A button inside a control sits on the control's fill, so it shows
        /// the control's focus.
        fn nestedState(ui: *const Ui, id: zui.Id, outer: zui.WidgetState) zui.WidgetState {
            const own = ui.widgetState(id);
            return if (own == .idle and outer == .focused) outer else own;
        }

        fn textEntryStateOf(ui: *const Ui, id: zui.Id, disabled: bool) zui.WidgetState {
            const own = stateOf(ui, id, disabled);
            return if (own == .idle and ui.focused(id)) .focused else own;
        }

        /// Excludes keyboard activation, which says nothing about where the
        /// pointer is.
        fn pointerActivated(ui: *const Ui, id: zui.Id) bool {
            if (ui.pressed(id)) return true;
            if (!ui.clicked(id)) return false;
            const local = ui.pointerLocal(id) orelse return false;
            const rect = ui.rectOf(id) orelse return false;
            return local[0] >= 0 and local[1] >= 0 and local[0] < rect.width and local[1] < rect.height;
        }
    };
}

/// Each component's permutations for review: its `zuiPreviews` and a `declare`
/// that draws one through any `Widgets`.
///
/// ```zig
/// const Glance = zui_design.Permutations(zui_widgets.previews.Tabs, .glance);
/// const permutation = Glance.at(index);
/// zui_widgets.previews.Tabs.declare(widgets, ui, Glance.preview(permutation));
/// ```
pub const previews = struct {
    pub const Card = struct {
        pub const Content = struct { title: []const u8, body: []const u8, interactive: bool = false };

        pub const zuiPreviews = .{
            .short = Content{ .title = "Storage", .body = "12 GB of 50 GB used." },
            .long = Content{
                .title = "Every deployment this week, in every region",
                .body = "Each service rolled out without a failed health check, and two rolled themselves back when their error rate rose.",
            },
            .interactive = Content{ .title = "Release notes", .body = "Version 2.4 adds offline sync.", .interactive = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            _ = widgets.card(ui, .of("preview.card"), .{ .interactive = content.interactive, .label = content.title });
            widgets.cardTitle(ui, content.title);
            widgets.cardBody(ui, content.body);
            ui.close();
        }
    };

    pub const Divider = struct {
        pub const Content = struct { label: ?[]const u8 = null, axis: DividerAxis = .horizontal, inset: DividerInset = .none };

        pub const zuiPreviews = .{
            .plain = Content{},
            .labeled = Content{ .label = "or continue with" },
            .inset = Content{ .inset = .leading },
            .vertical = Content{ .axis = .vertical },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            ui.open(.{ .layout = .{
                .direction = if (content.axis == .horizontal) .top_to_bottom else .left_to_right,
                .sizing = .{ .width = .grow, .height = .fixed(preview_height) },
                .child_gap = 8,
                .child_alignment = .{ .x = .center, .y = .center },
            } });
            widgets.label(ui, "Above");
            widgets.divider(ui, .{ .axis = content.axis, .inset = content.inset, .label = content.label });
            widgets.label(ui, "Below");
            ui.close();
        }
    };

    pub const ScrollArea = struct {
        pub const Content = struct { rows: []const []const u8 };

        pub const zuiPreviews = .{
            .overflowing = Content{ .rows = &preview_rows },
            .fitting = Content{ .rows = preview_rows[0..2] },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const area = widgets.scrollArea(ui, .of("preview.scroll_area"), .{ .height = .fixed(preview_height), .child_gap = 8, .label = "Messages" });
            for (content.rows) |row| widgets.label(ui, row);
            area.end(ui);
        }
    };

    pub const GroupBox = struct {
        pub const Content = struct { title: []const u8, description: []const u8 = "" };

        pub const zuiPreviews = .{
            .plain = Content{ .title = "Account" },
            .described = Content{ .title = "Notifications", .description = "Sent to the address on your account, at most once a day." },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const group = widgets.groupBox(ui, .of("preview.group_box"), content.title, .{ .description = content.description });
            widgets.label(ui, "Display name");
            widgets.divider(ui, .{});
            widgets.label(ui, "Email");
            group.end(ui);
        }
    };

    pub const Tabs = struct {
        pub const Section = enum { overview, activity, settings };
        pub const Content = struct { style: TabsStyle, selected: Section };

        pub const zuiPreviews = .{
            .underline = Content{ .style = .underline, .selected = .overview },
            .pill = Content{ .style = .pill, .selected = .activity },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var selected = content.selected;
            _ = widgets.tabs(ui, .of("preview.tabs"), &selected, .{ .style = content.style, .label = "Sections" });
        }
    };

    pub const NavigationList = struct {
        pub const Content = struct { items: []const NavigationItem, selected: usize };

        pub const zuiPreviews = .{
            .sections = Content{ .items = &.{
                .{ .label = "Mail", .heading = true },
                .{ .label = "Inbox", .count = "12" },
                .{ .label = "Drafts", .count = "2" },
                .{ .label = "Sent" },
                .{ .label = "Labels", .heading = true },
                .{ .label = "Receipts" },
            }, .selected = 1 },
            .flat = Content{ .items = &.{ .{ .label = "General" }, .{ .label = "Appearance" }, .{ .label = "Privacy and security" } }, .selected = 2 },
            .shortcuts = Content{ .items = &.{
                .{ .label = "Inbox", .count = "12", .shortcut = "Ctrl+1" },
                .{ .label = "Drafts", .shortcut = "Ctrl+2" },
                .{ .label = "Sent", .shortcut = "Ctrl+3" },
            }, .selected = 0 },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var selected = content.selected;
            _ = widgets.navigationList(ui, .of("preview.navigation_list"), content.items, &selected, .{ .label = "Places" });
        }
    };

    pub const Breadcrumbs = struct {
        pub const Content = struct { crumbs: []const []const u8 };

        pub const zuiPreviews = .{
            .short = Content{ .crumbs = &.{ "Home", "Projects", "Harbor" } },
            .collapsed = Content{ .crumbs = &.{ "Home", "Projects", "Harbor", "Services", "Orders", "Settings" } },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            _ = widgets.breadcrumbs(ui, .of("preview.breadcrumbs"), content.crumbs, .{ .label = "Location" });
        }
    };

    pub const Label = struct {
        pub const Content = struct { text: []const u8, role: zui.design.TypeRole = .body, tone: LabelTone = .default };

        pub const zuiPreviews = .{
            .body = Content{ .text = "Your changes are saved." },
            .title = Content{ .text = "Storage", .role = .title },
            .muted_caption = Content{ .text = "Updated 2 minutes ago", .role = .caption, .tone = .muted },
            .accent = Content{ .text = "3 new", .role = .label_strong, .tone = .accent },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            widgets.labelWith(ui, content.text, .{ .role = content.role, .tone = content.tone });
        }
    };

    pub const LabeledRow = struct {
        pub const Content = struct { label: []const u8, description: []const u8 = "" };

        pub const zuiPreviews = .{
            .plain = Content{ .label = "Volume" },
            .described = Content{ .label = "Wi-Fi only", .description = "Waits for Wi-Fi before uploading photos." },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const group = widgets.groupBox(ui, .of("preview.labeled_row"), "Sync", .{});
            widgets.labeledRowWith(ui, content.label, .{ .description = content.description });
            var on = true;
            _ = widgets.toggle(ui, .of("preview.labeled_row.first"), "", &on, .{ .label = content.label });
            ui.close();
            widgets.labeledRowWith(ui, "Photos", .{ .divider_above = true });
            _ = widgets.toggle(ui, .of("preview.labeled_row.second"), "", &on, .{ .label = "Photos" });
            ui.close();
            group.end(ui);
        }
    };

    pub const Disclosure = struct {
        pub const Content = struct { title: []const u8, expanded: bool };

        pub const zuiPreviews = .{
            .collapsed = Content{ .title = "Advanced", .expanded = false },
            .expanded = Content{ .title = "Advanced", .expanded = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var expanded = content.expanded;
            _ = widgets.disclosure(ui, .of("preview.disclosure"), content.title, &expanded);
            if (expanded) widgets.label(ui, "Proxy and certificates");
        }
    };

    pub const Button = struct {
        pub const Content = struct {
            label: []const u8,
            variant: ButtonVariant = .primary,
            size: zui.design.ControlSize = .medium,
            leading_icon: ?zui.design.Icon = null,
            disabled: bool = false,
        };

        pub const zuiPreviews = .{
            .primary = Content{ .label = "Save" },
            .secondary = Content{ .label = "Cancel", .variant = .secondary },
            .tonal = Content{ .label = "Share", .variant = .tonal },
            .tertiary = Content{ .label = "Learn more", .variant = .tertiary },
            .danger = Content{ .label = "Delete project", .variant = .danger },
            .small_with_icon = Content{ .label = "Export", .variant = .secondary, .size = .small, .leading_icon = .arrow_down },
            .large = Content{ .label = "Continue to payment", .size = .large },
            .disabled = Content{ .label = "Save", .disabled = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            _ = widgets.button(ui, .of("preview.button"), content.label, .{ .variant = content.variant, .size = content.size, .leading_icon = content.leading_icon, .disabled = content.disabled });
        }
    };

    pub const Checkbox = struct {
        pub const Content = struct { label: []const u8, checked: bool };

        pub const zuiPreviews = .{
            .unchecked = Content{ .label = "Send me a weekly summary", .checked = false },
            .checked = Content{ .label = "Remember this device", .checked = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var checked = content.checked;
            _ = widgets.checkbox(ui, .of("preview.checkbox"), content.label, &checked, .{});
        }
    };

    pub const Slider = struct {
        pub const Content = struct { value: f32, step: ?f64 = null, ticks: bool = false };

        pub const zuiPreviews = .{
            .continuous = Content{ .value = 0.4 },
            .ticked = Content{ .value = 0.5, .step = 0.125, .ticks = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var value = content.value;
            _ = widgets.slider(ui, .of("preview.slider"), &value, .{ .step = content.step, .ticks = content.ticks, .label = "Volume" });
        }
    };

    pub const TextField = struct {
        pub const Content = struct {
            text: []const u8 = "",
            placeholder: []const u8 = "",
            label: []const u8,
            help: []const u8 = "",
            error_message: []const u8 = "",
            trailing: []const u8 = "",
        };

        pub const zuiPreviews = .{
            .empty = Content{ .placeholder = "ada@example.com", .label = "Email" },
            .labeled = Content{ .text = "Ada Lovelace", .label = "Name", .help = "As it appears on your card." },
            .errored = Content{ .text = "ada@", .label = "Email", .error_message = "Enter an address like ada@example.com." },
            .unit = Content{ .text = "72", .label = "Weight", .trailing = "kg" },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var bytes: [64]u8 = undefined;
            var text: EditableText = .init(&bytes, content.text);
            _ = widgets.textField(ui, .of("preview.text_field"), &text, .{
                .placeholder = content.placeholder,
                .label = content.label,
                .show_label = true,
                .help = content.help,
                .error_message = content.error_message,
                .trailing = content.trailing,
            });
        }
    };

    pub const Dropdown = struct {
        pub const Content = struct { options: []const []const u8, selected: usize };

        pub const zuiPreviews = .{
            .short = Content{ .options = &.{ "Low", "Medium", "High" }, .selected = 1 },
            .long = Content{ .options = &.{ "Every hour", "Every day at 9:00", "Every Monday morning" }, .selected = 2 },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var selected = content.selected;
            _ = widgets.dropdown(ui, .of("preview.dropdown"), &selected, content.options, .{ .label = "Frequency" });
        }
    };

    pub const SlidingColumn = struct {
        pub const Content = struct { treatment: ColumnTreatment };

        pub const zuiPreviews = .{
            .fade = Content{ .treatment = .fade },
            .drum = Content{ .treatment = .drum },
            .band = Content{ .treatment = .band },
        };

        const Picked = struct { index: usize, started: bool };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const id: zui.Id = .of("preview.sliding_column");
            const picked = ui.state(id.child("picked"), Picked);
            if (!picked.started) picked.* = .{ .index = 2, .started = true };
            const panel = widgets.style(ui, .dropdown_popup, .idle);
            ui.open(.{ .decoration = .{ .background = panel.background, .corner_radius = panel.corner_radius, .corner_shape = panel.corner_shape } });
            _ = widgets.slidingColumn(ui, id, &picked.index, &.{ "Hourly", "Daily", "Weekly", "Monthly", "Yearly" }, .{ .label = "Repeat", .treatment = content.treatment, .selected = 2 });
            ui.close();
        }
    };

    pub const RadioGroup = struct {
        pub const Room = enum { single, double, family_suite };
        pub const Content = struct { selected: Room, direction: zui.Direction = .top_to_bottom };

        pub const zuiPreviews = .{
            .stacked = Content{ .selected = .double },
            .row = Content{ .selected = .single, .direction = .left_to_right },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var selected = content.selected;
            _ = widgets.radioGroup(ui, .of("preview.radio_group"), &selected, .{ .label = "Room", .direction = content.direction });
        }
    };

    pub const Segmented = struct {
        pub const View = enum { list, grid, map };
        pub const Content = struct { selected: View };

        pub const zuiPreviews = .{
            .first = Content{ .selected = .list },
            .middle = Content{ .selected = .grid },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var selected = content.selected;
            _ = widgets.segmented(ui, .of("preview.segmented"), &selected, .{ .label = "View" });
        }
    };

    pub const NumberStepper = struct {
        pub const Content = struct { value: i32, unit: []const u8 = "" };

        pub const zuiPreviews = .{
            .nights = Content{ .value = 3, .unit = "nights" },
            .at_limit = Content{ .value = 1 },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var value = content.value;
            _ = widgets.numberStepper(ui, .of("preview.number_stepper"), &value, .{ .min = 1, .max = 30, .unit = content.unit, .label = "Nights" });
        }
    };

    pub const SearchField = struct {
        pub const Content = struct { query: []const u8 = "", shortcut: []const u8 = "Ctrl K" };

        pub const zuiPreviews = .{
            .empty = Content{},
            .typed = Content{ .query = "lisbon" },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var bytes: [64]u8 = undefined;
            var query: EditableText = .init(&bytes, content.query);
            _ = widgets.searchField(ui, .of("preview.search_field"), &query, .{ .shortcut = content.shortcut, .label = "Search stays" });
        }
    };

    pub const IconButton = struct {
        pub const Content = struct { icon: zui.design.Icon, label: []const u8, variant: IconButtonVariant = .tertiary, size: zui.design.ControlSize = .medium };

        pub const zuiPreviews = .{
            .tertiary = Content{ .icon = .close, .label = "Close" },
            .filled = Content{ .icon = .check, .label = "Done", .variant = .filled },
            .tonal_small = Content{ .icon = .info, .label = "About", .variant = .tonal, .size = .small },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            _ = widgets.iconButton(ui, .of("preview.icon_button"), content.icon, .{ .label = content.label, .variant = content.variant, .size = content.size });
        }
    };

    pub const Link = struct {
        pub const Content = struct { text: []const u8, url: []const u8 };

        pub const zuiPreviews = .{
            .short = Content{ .text = "Help", .url = "https://example.com/help" },
            .long = Content{ .text = "Read the cancellation policy", .url = "https://example.com/cancellation" },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            _ = widgets.link(ui, .of("preview.link"), content.text, content.url);
        }
    };

    pub const Chip = struct {
        pub const Content = struct { label: []const u8, selected: ?bool = null, closable: bool = false };

        pub const zuiPreviews = .{
            .filter = Content{ .label = "Sea view", .selected = false },
            .selected = Content{ .label = "Breakfast", .selected = true },
            .tag = Content{ .label = "Lisbon", .closable = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var selected = content.selected orelse false;
            _ = widgets.chip(ui, .of("preview.chip"), content.label, .{ .selected = if (content.selected != null) &selected else null, .closable = content.closable });
        }
    };

    pub const Toggle = struct {
        pub const Content = struct { label: []const u8, on: bool };

        pub const zuiPreviews = .{
            .off = Content{ .label = "Pets allowed", .on = false },
            .on = Content{ .label = "Free cancellation", .on = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var on = content.on;
            _ = widgets.toggle(ui, .of("preview.toggle"), content.label, &on, .{});
        }
    };

    pub const Tooltip = struct {
        pub const Content = struct { text: []const u8, shortcut: []const u8 = "" };

        pub const zuiPreviews = .{
            .short = Content{ .text = "Copy a link" },
            .shortcut = Content{ .text = "Copy a link to this page", .shortcut = "Ctrl+Shift+S" },
            .long = Content{ .text = "Shares the board with everyone in the workspace, who can comment but not edit it." },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const anchor: zui.Id = .of("preview.tooltip.anchor");
            _ = widgets.button(ui, anchor, "Share", .{ .variant = .secondary });
            widgets.tooltip(ui, anchor, content.text, .{ .shortcut = content.shortcut });
        }
    };

    pub const Menu = struct {
        pub const Content = struct { section: []const u8 = "", checkable: bool = false, shortcuts: bool = true, danger: bool = true, icons: bool = false };

        pub const zuiPreviews = .{
            .actions = Content{},
            .checkable = Content{ .section = "Show", .checkable = true, .shortcuts = false, .danger = false },
            .icons = Content{ .icons = true, .danger = false },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const anchor: zui.Id = .of("preview.menu.anchor");
            _ = widgets.button(ui, anchor, "Actions", .{ .variant = .secondary });
            var open = true;
            const shown = widgets.menu(ui, .of("preview.menu"), anchor, &open, .{ .label = "Actions" }) orelse return;
            if (content.section.len != 0) shown.section(ui, content.section);
            _ = shown.item(ui, "Copy link", .{ .shortcut = if (content.shortcuts) "Ctrl+C" else "", .checked = if (content.checkable) true else null, .icon = if (content.icons) .arrow_up else null });
            _ = shown.item(ui, "Duplicate", .{ .shortcut = if (content.shortcuts) "Ctrl+D" else "", .checked = if (content.checkable) false else null, .icon = if (content.icons) .arrow_down else null });
            _ = shown.item(ui, "Archive", .{ .disabled = true });
            if (content.danger) {
                shown.separator(ui);
                _ = shown.item(ui, "Delete", .{ .danger = true });
            }
            shown.end(ui);
        }
    };

    pub const Popover = struct {
        pub const Content = struct { title: []const u8, body: []const u8, placement: Placement = .below };

        pub const zuiPreviews = .{
            .below = Content{ .title = "Filters", .body = "Show only the stays you can cancel for free." },
            .beside = Content{ .title = "About this cabin", .body = "Sleeps four, with a wood stove and a view of the bay.", .placement = .trailing },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const anchor: zui.Id = .of("preview.popover.anchor");
            _ = widgets.button(ui, anchor, content.title, .{ .variant = .secondary });
            var open = true;
            const shown = widgets.popover(ui, .of("preview.popover"), anchor, &open, .{ .placement = content.placement, .label = content.title }) orelse return;
            widgets.labelWith(ui, content.title, .{ .role = .title });
            widgets.labelWith(ui, content.body, .{ .wrap = .words });
            _ = widgets.button(ui, .of("preview.popover.apply"), "Apply", .{ .size = .small });
            shown.end(ui);
        }
    };

    pub const Dialog = struct {
        pub const Content = struct { title: []const u8, description: []const u8, confirm: []const u8, danger: bool = false };

        pub const zuiPreviews = .{
            .confirm = Content{ .title = "Book this cabin?", .description = "Three nights from Friday, for two guests.", .confirm = "Book" },
            .destructive = Content{ .title = "Delete the project?", .description = "Its 12 boards and their history go too. This cannot be undone.", .confirm = "Delete", .danger = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var open = true;
            const shown = widgets.dialog(ui, .of("preview.dialog"), &open, .{ .title = content.title, .description = content.description, .initial_focus = .of("preview.dialog.confirm") }) orelse return;
            shown.actions(ui);
            _ = widgets.button(ui, .of("preview.dialog.cancel"), "Cancel", .{ .variant = .secondary });
            _ = widgets.button(ui, .of("preview.dialog.confirm"), content.confirm, .{ .variant = if (content.danger) .danger else .primary });
            ui.close();
            shown.end(ui);
        }
    };

    pub const Toasts = struct {
        pub const Content = struct { message: []const u8, action: []const u8 = "", tone: ToastTone = .neutral, stacked: bool = false, width: ToastStackWidth = .widest };

        pub const zuiPreviews = .{
            .neutral = Content{ .message = "Link copied" },
            .undo = Content{ .message = "Booking confirmed for three nights", .action = "Undo", .tone = .success },
            .failed = Content{ .message = "Could not reach the server", .action = "Retry", .tone = .danger },
            .stacked = Content{ .message = "Two cabins saved", .action = "View", .stacked = true },
            .stacked_fixed_width = Content{ .message = "Two cabins saved", .action = "View", .stacked = true, .width = .fixed },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var storage: [toasts_shown_most]ToastEntry = undefined;
            var queue: ToastQueue = .init(&storage);
            if (content.stacked) {
                _ = queue.push(.{ .message = "Lisbon cabin saved" });
                _ = queue.push(.{ .message = "Porto loft saved" });
            }
            _ = queue.push(.{ .message = content.message, .action = content.action, .tone = content.tone });
            _ = widgets.toastsWith(ui, .of("preview.toasts"), &queue, .{ .width = content.width });
        }
    };

    pub const Banner = struct {
        pub const Content = struct { tone: BannerTone, title: []const u8 = "", message: []const u8, action: []const u8 = "", dismissible: bool = false };

        pub const zuiPreviews = .{
            .info = Content{ .tone = .info, .title = "A new version is ready", .message = "Restart to update; your work is kept.", .action = "Restart" },
            .success = Content{ .tone = .success, .message = "Your changes are published." },
            .warning = Content{ .tone = .warning, .title = "You are offline", .message = "Changes are saved here and sent when you reconnect.", .action = "Retry", .dismissible = true },
            .danger = Content{ .tone = .danger, .title = "Payment failed", .message = "The card was declined. Update it to keep your plan.", .action = "Update card", .dismissible = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            _ = widgets.banner(ui, .of("preview.banner"), .{ .tone = content.tone, .title = content.title, .message = content.message, .action = content.action, .dismissible = content.dismissible });
        }
    };

    pub const Badge = struct {
        pub const Content = struct { text: []const u8 = "", tone: BadgeTone = .neutral, count: ?u32 = null };

        pub const zuiPreviews = .{
            .neutral = Content{ .text = "Draft" },
            .accent = Content{ .text = "Beta", .tone = .accent },
            .success = Content{ .text = "Paid", .tone = .success },
            .warning = Content{ .text = "Due soon", .tone = .warning },
            .danger = Content{ .text = "Overdue", .tone = .danger },
            .count = Content{ .tone = .accent, .count = 128 },
            .dot = Content{ .tone = .danger },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            if (content.count) |count| return widgets.badgeCount(ui, .of("preview.badge"), count, .{ .tone = content.tone, .label = "Unread" });
            widgets.badge(ui, .of("preview.badge"), content.text, .{ .tone = content.tone, .label = if (content.text.len == 0) "Unread" else "" });
        }
    };

    pub const Spinner = struct {
        pub const Content = struct { size: zui.design.ControlSize };

        pub const zuiPreviews = .{
            .small = Content{ .size = .small },
            .medium = Content{ .size = .medium },
            .large = Content{ .size = .large },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            widgets.spinner(ui, .of("preview.spinner"), .{ .size = content.size });
        }
    };

    pub const Skeleton = struct {
        pub const Content = struct { shape: SkeletonShape };

        pub const zuiPreviews = .{
            .lines = Content{ .shape = .{ .lines = 3 } },
            .block = Content{ .shape = .{ .block_aspect = 16.0 / 9.0 } },
            .circle = Content{ .shape = .{ .circle_diameter = 48 } },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            widgets.skeleton(ui, .of("preview.skeleton"), .{ .shape = content.shape });
        }
    };

    pub const Readout = struct {
        pub const Content = struct { value: f32, unit: []const u8 = "" };

        pub const zuiPreviews = .{
            .short = Content{ .value = 9.8, .unit = "ms" },
            .widest = Content{ .value = 999.99, .unit = "ms" },
            .overflowing = Content{ .value = 123456.7, .unit = "ms" },
            .unitless = Content{ .value = 42.5 },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            widgets.readout(ui, .of("preview.readout"), .{ .widest = "999.99", .unit = content.unit, .overflow = "999+", .label = "Frame time" }, "{d:.2}", .{content.value});
        }
    };

    pub const ProgressBar = struct {
        pub const Content = struct { value: ?f32 };

        pub const zuiPreviews = .{
            .started = Content{ .value = 0.3 },
            .nearly_done = Content{ .value = 0.9 },
            .indeterminate = Content{ .value = null },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            widgets.progressBar(ui, .of("preview.progress_bar"), content.value, .{ .label = "Uploading" });
        }
    };

    pub const EmptyState = struct {
        pub const Content = struct { icon: ?zui.design.Icon = null, title: []const u8, message: []const u8 = "", action: []const u8 = "" };

        pub const zuiPreviews = .{
            .plain = Content{ .title = "No messages", .message = "New messages show up here." },
            .with_action = Content{ .icon = .search, .title = "No matches", .message = "Try fewer filters, or search for another word.", .action = "Clear filters" },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            _ = widgets.emptyState(ui, .of("preview.empty_state"), .{ .icon = content.icon, .title = content.title, .message = content.message, .action = content.action, .action_variant = .secondary });
        }
    };

    pub const Avatar = struct {
        pub const Content = struct { name: []const u8, size: AvatarSize = .medium, presence: ?Presence = null };

        pub const zuiPreviews = .{
            .initials = Content{ .name = "Ana Ribeiro" },
            .online = Content{ .name = "Kofi Mensah", .size = .large, .presence = .online },
            .away = Content{ .name = "Mei Chen", .size = .xlarge, .presence = .away },
            .small = Content{ .name = "Lars Berg", .size = .small, .presence = .offline },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            widgets.avatar(ui, .of("preview.avatar"), .{ .name = content.name, .size = content.size, .presence = content.presence });
        }
    };

    pub const AvatarStack = struct {
        pub const Content = struct { names: []const []const u8, size: AvatarSize = .small };

        pub const zuiPreviews = .{
            .few = Content{ .names = preview_people[0..3] },
            .counted = Content{ .names = &preview_people, .size = .medium },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            widgets.avatarStack(ui, .of("preview.avatar_stack"), content.names, .{ .size = content.size, .label = "Editing now" });
        }
    };

    /// A review has no image of its own, so only these states show.
    pub const AsyncImage = struct {
        pub const Shown = enum { loading, failed };
        pub const Content = struct { shown: Shown, aspect: f32 = 16.0 / 9.0 };

        pub const zuiPreviews = .{
            .loading = Content{ .shown = .loading },
            .failed = Content{ .shown = .failed, .aspect = 1 },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const Status = zui.Status(error{NotFound}!@TypeOf(widgets).ImageHandle);
            const status: Status = switch (content.shown) {
                .loading => .{ .running = {} },
                .failed => .{ .failed = error.NotFound },
            };
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(preview_image_width) } } });
            widgets.asyncImage(ui, .of("preview.async_image"), status, .{ .aspect = content.aspect, .label = "The cabin from the shore" });
            ui.close();
        }
    };

    pub const containers = .{ Card, Divider, ScrollArea, GroupBox, Tabs, NavigationList, Breadcrumbs };
    pub const inputs = .{ Label, LabeledRow, Disclosure, Button, Checkbox, Slider, TextField, Dropdown, SlidingColumn, RadioGroup, Segmented, NumberStepper, SearchField, IconButton, Link, Chip, Toggle };
    pub const overlays = .{ Tooltip, Menu, Popover, Dialog, Toasts };
    pub const feedback = .{ Banner, Badge, Readout, Spinner, Skeleton, ProgressBar, EmptyState };
    pub const media = .{ Avatar, AvatarStack, AsyncImage };
    pub const all = containers ++ inputs ++ overlays ++ feedback ++ media;

    const preview_height = 160;
    const preview_image_width = 240;
    const preview_people = [_][]const u8{ "Ana Ribeiro", "Kofi Mensah", "Mei Chen", "Lars Berg", "Priya Nair" };
    const preview_rows = [_][]const u8{
        "Invoice 2041 was paid",
        "Ada commented on the release plan",
        "The nightly build passed",
        "Grace joined the design team",
        "Storage is 80% full",
        "Backup finished in 4 minutes",
        "Two new sign-ins from Lisbon",
        "The quarterly report is ready",
        "A reviewer approved your change",
        "Your trial ends in 9 days",
    };
};

fn NumberPointee(comptime Pointer: type, comptime widget: []const u8) type {
    const info = @typeInfo(Pointer);
    if (info == .pointer and info.pointer.size == .one and !info.pointer.is_const) {
        switch (@typeInfo(info.pointer.child)) {
            .int, .float => return info.pointer.child,
            else => {},
        }
    }
    @compileError("zui_widgets: " ++ widget ++ " needs a pointer to an integer or float, got " ++ @typeName(Pointer));
}

fn EnumPointee(comptime Pointer: type, comptime widget: []const u8) type {
    const info = @typeInfo(Pointer);
    if (info == .pointer and info.pointer.size == .one and !info.pointer.is_const and @typeInfo(info.pointer.child) == .@"enum") {
        if (@typeInfo(info.pointer.child).@"enum".fields.len == 0) @compileError("zui_widgets: " ++ widget ++ " needs an enum with at least one named tag, got " ++ @typeName(info.pointer.child));
        return info.pointer.child;
    }
    @compileError("zui_widgets: " ++ widget ++ " needs a pointer to an enum, got " ++ @typeName(Pointer));
}

fn tagLabels(comptime Enum: type) [@typeInfo(Enum).@"enum".fields.len][]const u8 {
    const tags = @typeInfo(Enum).@"enum".fields;
    var labels: [tags.len][]const u8 = undefined;
    for (tags, &labels) |tag, *label| label.* = labelFromIdentifier(tag.name);
    return labels;
}

fn labelsInTagOrder(comptime Enum: type, given: ?TagLabels(Enum)) [@typeInfo(Enum).@"enum".fields.len][]const u8 {
    const chosen = given orelse return comptime tagLabels(Enum);
    const tags = @typeInfo(Enum).@"enum".fields;
    var labels: [tags.len][]const u8 = undefined;
    inline for (tags, 0..) |tag, index| labels[index] = @field(chosen, tag.name);
    return labels;
}

fn numberToFloat(number: anytype) f64 {
    return switch (@typeInfo(@TypeOf(number))) {
        .int => @floatFromInt(number),
        .float => @floatCast(number),
        else => comptime unreachable,
    };
}

fn formatNumber(buffer: []u8, number: anytype) []const u8 {
    return switch (@typeInfo(@TypeOf(number))) {
        .int => std.fmt.bufPrint(buffer, "{d}", .{number}) catch "",
        .float => if (@round(number) == number)
            std.fmt.bufPrint(buffer, "{d}", .{number}) catch ""
        else
            std.fmt.bufPrint(buffer, "{d:.2}", .{number}) catch "",
        else => comptime unreachable,
    };
}

fn floatToNumber(comptime Number: type, float: f64) Number {
    return switch (@typeInfo(Number)) {
        .int => std.math.lossyCast(Number, @round(float)),
        .float => @floatCast(float),
        else => comptime unreachable,
    };
}

fn characterCount(text: []const u8) usize {
    var count: usize = 0;
    for (text) |byte| {
        if (!isContinuationByte(byte)) count += 1;
    }
    return count;
}

fn isContinuationByte(byte: u8) bool {
    return byte & 0b1100_0000 == 0b1000_0000;
}

fn previousBoundary(text: []const u8, position: usize) usize {
    if (position == 0) return 0;
    var index = position - 1;
    while (index > 0 and isContinuationByte(text[index])) index -= 1;
    return index;
}

fn nextBoundary(text: []const u8, position: usize) usize {
    if (position >= text.len) return text.len;
    var index = position + 1;
    while (index < text.len and isContinuationByte(text[index])) index += 1;
    return index;
}

/// Pulls a position kept across frames back inside the text and onto a
/// character start.
fn boundaryAtOrBefore(text: []const u8, position: usize) usize {
    var index = @min(position, text.len);
    while (index > 0 and index < text.len and isContinuationByte(text[index])) index -= 1;
    return index;
}

test {
    _ = @import("tests.zig");
    _ = @import("containers_tests.zig");
    _ = @import("inputs_tests.zig");
    _ = @import("overlays_tests.zig");
    _ = @import("feedback_tests.zig");
    _ = @import("control_heights_tests.zig");
    _ = @import("padding_tests.zig");
}
