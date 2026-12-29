//! Components for data-heavy tools, drawn through any `zui_widgets.Widgets` and
//! styled by its skin.
//!
//! ```zig
//! const data = zui_widgets_data.of(widgets);
//! const browser = data.splitPane(ui, .of("browser"), &app.sidebar_width, .{ .least_pane_size = 200 });
//! _ = data.tree(ui, .of("folders"), Folder, &app.folders, .{ .expanded = &app.open_folders, .selection = &app.chosen_folder, .label = Folder.name, .children = Folder.subfolders, .key = Folder.key });
//! browser.second(ui);
//! _ = data.table(ui, .of("files"), File, app.files(), .{ .columns = &file_columns, .sort = &app.sort, .selection = &app.chosen_files });
//! browser.end(ui);
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const decorationOf = zui_widgets.decorationOf;
const decorationOfSelected = zui_widgets.decorationOfSelected;
const faded = zui_widgets.faded;
const focusShown = zui_widgets.focusShown;
const singleLine = zui_widgets.singleLine;
const centeredText = zui_widgets.centeredText;
const textOnBaseline = zui_widgets.textOnBaseline;
const wholeSteps = zui_widgets.wholeSteps;
const actionSteps = zui_widgets.actionSteps;
const rowsBefore = zui_widgets.VisibleRows.rowsBefore;
const heightOf = zui_widgets.VisibleRows.heightOf;
const zui_color = @import("zui_color");

const daylight = @import("daylight.zig");
const time_zone = @import("time_zone.zig");
pub const Place = daylight.Place;
pub const SunSpan = daylight.SunSpan;
pub const SunOnDay = daylight.SunOnDay;
pub const sunOn = daylight.sunOn;
pub const Daylight = daylight.Daylight;
pub const LightSpan = daylight.LightSpan;
pub const minutesFrom = daylight.minutesFrom;
pub const TimeZone = time_zone.TimeZone;
pub const YearlyRule = time_zone.YearlyRule;
pub const LocalTime = time_zone.LocalTime;

/// Keys in storage the application owns, kept in order, such as a table's
/// selected rows or a tree's expanded nodes. A full set refuses a key and
/// counts it in `refused`.
///
/// ```zig
/// var selected_storage: [256]u64 = undefined;
/// var selected: zui_widgets_data.KeySet = .init(&selected_storage);
/// ```
pub const KeySet = struct {
    storage: []u64,
    len: usize = 0,
    refused: u32 = 0,

    pub fn init(storage: []u64) KeySet {
        return .{ .storage = storage };
    }

    /// In ascending order.
    pub fn keys(set: *const KeySet) []const u64 {
        return set.storage[0..set.len];
    }

    pub fn contains(set: *const KeySet, key: u64) bool {
        const at = set.lowerBound(key);
        return at < set.len and set.storage[at] == key;
    }

    /// False when the set is full and `key` is not in it.
    pub fn insert(set: *KeySet, key: u64) bool {
        const at = set.lowerBound(key);
        if (at < set.len and set.storage[at] == key) return true;
        if (set.len == set.storage.len) {
            set.refused +|= 1;
            return false;
        }
        std.mem.copyBackwards(u64, set.storage[at + 1 .. set.len + 1], set.storage[at..set.len]);
        set.storage[at] = key;
        set.len += 1;
        return true;
    }

    pub fn remove(set: *KeySet, key: u64) void {
        const at = set.lowerBound(key);
        if (at == set.len or set.storage[at] != key) return;
        std.mem.copyForwards(u64, set.storage[at .. set.len - 1], set.storage[at + 1 .. set.len]);
        set.len -= 1;
    }

    /// Whether `key` is in the set afterwards.
    pub fn toggle(set: *KeySet, key: u64) bool {
        if (set.contains(key)) {
            set.remove(key);
            return false;
        }
        return set.insert(key);
    }

    pub fn clear(set: *KeySet) void {
        set.len = 0;
    }

    /// Leaves `key` alone in the set.
    pub fn only(set: *KeySet, key: u64) void {
        set.clear();
        _ = set.insert(key);
    }

    fn lowerBound(set: *const KeySet, key: u64) usize {
        var low: usize = 0;
        var high = set.len;
        while (low < high) {
            const middle = low + (high - low) / 2;
            if (set.storage[middle] < key) low = middle + 1 else high = middle;
        }
        return low;
    }
};

/// The column a table's rows are sorted by, and in which order. The table
/// changes it as a column's title is chosen; the application sorts.
pub const Sort = struct {
    /// Null for rows in their own order.
    column: ?usize = null,
    descending: bool = false,
};

pub const cell_text_capacity = 128;

const ellipsis = "…";

/// `text_style` on one line, ending in an ellipsis where it has no room, and
/// what is left of it at the end of a `numeric` column.
fn cutToFit(text_style: anytype, numeric: bool) @TypeOf(text_style) {
    var cut_text = text_style;
    cut_text.wrap = .ellipsis;
    cut_text.alignment = if (numeric) .end else .start;
    return cut_text;
}

/// One column of a table of `Row`s.
///
/// ```zig
/// const file_columns = [_]zui_widgets_data.Column(File){
///     .{ .title = "Name", .text = File.name },
///     .{ .title = "Size", .text = File.formattedSize, .width = 96, .numeric = true },
/// };
/// ```
pub fn Column(comptime Row: type) type {
    return struct {
        title: []const u8,
        /// The cell's text, from the row or written into `buffer`.
        text: *const fn (row: *const Row, buffer: *[cell_text_capacity]u8) []const u8,
        /// Null shares the width left over with the other columns without one.
        /// Text longer than its column ends in an ellipsis.
        width: ?f32 = null,
        /// In numerals, at the column's trailing edge.
        numeric: bool = false,
        sortable: bool = true,
        /// The narrowest a resize or a small window makes it.
        least_width: f32 = 48,
    };
}

/// The components of the data module, drawn through `widgets`.
pub fn Data(comptime UiType: type, comptime Skin: type) type {
    return struct {
        const Self = @This();
        pub const Widgets = zui_widgets.Widgets(UiType, Skin);
        pub const Ui = UiType;
        const SkinStyle = Widgets.SkinStyle;

        widgets: Widgets,

        pub fn TableOptions(comptime Row: type) type {
            return struct {
                columns: []const Column(Row),
                /// Null for a table that does not sort.
                sort: ?*Sort = null,
                /// The keys of the selected rows; null for a table that does
                /// not select.
                selection: ?*KeySet = null,
                /// Each column's resized width, 0 for its own `width`; null for
                /// columns without resize handles.
                widths: ?[]f32 = null,
                /// A row's key in `selection`; null keys each by its index,
                /// which a sort changes.
                key: ?*const fn (row: *const Row) u64 = null,
                /// Every second row on the alternate rows' surface.
                alternate_rows: bool = false,
                label: []const u8 = "",
                width: zui.Sizing = .grow,
                height: zui.Sizing = .grow,
            };
        }

        pub const TableResult = struct {
            sorted: bool = false,
            selection_changed: bool = false,
            resized: bool = false,
            /// The index of the row Enter was pressed on or double-clicked.
            activated: ?usize = null,
        };

        const TableState = struct {
            keyboard_row_plus_one: usize,
            range_anchor_plus_one: usize,
            resized_column_plus_one: usize,
            width_at_grab: f32,
            pointer_at_grab: f32,
        };

        /// Rows under a header that stays as they scroll, of which only
        /// those in view are declared. `rows` is a slice of `Row` or a
        /// value with `count()` and `row(index)`; the application owns
        /// them, and sorts them when `sorted` is returned. A click selects a
        /// row, a click with Ctrl or Command held adds it to the selection or
        /// takes it away, and a click with Shift held selects the rows from
        /// the last one clicked.
        ///
        /// ```zig
        /// const shown = data.table(ui, .of("files"), File, app.files, .{ .columns = &file_columns, .sort = &app.sort, .selection = &app.selected, .widths = &app.column_widths, .key = File.id });
        /// if (shown.sorted) app.sortFiles();
        /// if (shown.activated) |index| app.open(app.files[index]);
        /// ```
        pub fn table(self: Self, ui: *Ui, id: zui.Id, comptime Row: type, rows: anytype, options: TableOptions(Row)) TableResult {
            comptime checkRows(Row, @TypeOf(rows));
            var result: TableResult = .{};
            const state = ui.state(id, TableState);
            const count = RowSource(Row).count(rows);
            const body_id = id.child("body");
            const rows_id = id.child("rows");
            const row_look = self.widgets.style(ui, .table_row, .idle);
            const numeric = self.widgets.style(ui, .table_cell_numeric, .idle).text;
            const least_width = self.leastWidthShown(ui, row_look.text, numeric, options.sort != null);
            const line_height = @max(zui_widgets.heightOnBaseline(ui, row_look.text, row_look.text), zui_widgets.heightOnBaseline(ui, numeric, row_look.text));
            const row_height = wholeSteps(ui, @max(row_look.size[1], line_height, 1), .y);
            const view_height = if (ui.rectOf(body_id)) |rect| rect.height else ui.viewport()[1];
            if (state.keyboard_row_plus_one > count) state.keyboard_row_plus_one = count;
            if (ui.focused(body_id) and count != 0) tableKeys(ui, body_id, Row, rows, count, options, state, row_height, view_height, &result);

            const offset = ui.scrollOffset(body_id)[1];
            const visible = zui_widgets.visibleRows(count, offset, view_height, row_height);
            const columns_id = id.child("columns");

            ui.open(.{ .id = id, .scroll = .{ .horizontal = true, .vertical = false }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width, .height = options.height } } });
            ui.open(.{ .id = columns_id, .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both } });
            self.tableHeader(ui, id, Row, options, state, row_look, least_width, &result);
            ui.open(.{
                .id = body_id,
                .focusable = count != 0,
                .scroll = .{ .vertical = true },
                .semantics = .{ .role = .list_box, .label = options.label },
                .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both },
            });
            ui.open(.{ .id = rows_id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            ui.padWhenOverflowing(body_id, .y, self.widgets.scrollbarRoom(ui));
            ui.padWhenOverflowing(id, .x, self.widgets.style(ui, .scroll_track, .idle).size[0]);
            visible.spaceBefore(ui);
            const keyboard_on_rows = ui.focused(body_id) and ui.focusVisible();
            for (visible.first..visible.last) |index| {
                const row = RowSource(Row).at(rows, index);
                self.tableRow(ui, id, Row, rows, &row, index, options, state, keyboard_on_rows, row_height, row_look, least_width, &result);
            }
            visible.spaceAfter(ui);
            ui.close();
            self.widgets.scrollbar(ui, body_id, rows_id, .y, .{});
            ui.close();
            ui.close();
            self.widgets.scrollbar(ui, id, columns_id, .x, .{});
            ui.close();
            return result;
        }

        fn tableKeys(ui: *Ui, body_id: zui.Id, comptime Row: type, rows: anytype, count: usize, options: TableOptions(Row), state: *TableState, row_height: f32, view_height: f32, result: *TableResult) void {
            const page = @max(rowsBefore(view_height, row_height, .down), 2) - 1;
            const offset = ui.scrollOffset(body_id)[1];
            var cursor = if (state.keyboard_row_plus_one == 0) @min(rowsBefore(offset, row_height, .up), count - 1) else state.keyboard_row_plus_one - 1;
            const had_cursor = state.keyboard_row_plus_one != 0;
            var moved = false;
            var answered = false;
            for (ui.keyEvents()) |key_event| {
                const only_cursor = key_event.modifiers.control or key_event.modifiers.super;
                const from = cursor;
                switch (key_event.key) {
                    .down => cursor = if (had_cursor or moved) @min(cursor + 1, count - 1) else cursor,
                    .up => cursor = if (had_cursor or moved) cursor -| 1 else cursor,
                    .page_down => cursor = @min(cursor + page, count - 1),
                    .page_up => cursor = cursor -| page,
                    .home => cursor = 0,
                    .end => cursor = count - 1,
                    .space => if (options.selection) |selection| {
                        const key = keyOf(Row, options, &RowSource(Row).at(rows, cursor), cursor);
                        if (only_cursor) _ = selection.toggle(key) else selection.only(key);
                        state.range_anchor_plus_one = cursor + 1;
                        result.selection_changed = true;
                        answered = true;
                        continue;
                    } else continue,
                    .enter, .numpad_enter => {
                        result.activated = cursor;
                        answered = true;
                        continue;
                    },
                    else => continue,
                }
                moved = true;
                if (only_cursor) continue;
                if (options.selection) |selection| {
                    const key = keyOf(Row, options, &RowSource(Row).at(rows, cursor), cursor);
                    if (from != cursor or !selection.contains(key) or selection.len != 1) {
                        selection.only(key);
                        state.range_anchor_plus_one = cursor + 1;
                        result.selection_changed = true;
                    }
                }
            }
            if (moved or answered) state.keyboard_row_plus_one = cursor + 1;
            if (!moved) return;
            const top = heightOf(cursor, row_height);
            if (top < offset) ui.setScrollOffset(body_id, .{ 0, top });
            if (top + row_height > offset + view_height) ui.setScrollOffset(body_id, .{ 0, top + row_height - view_height });
        }

        fn tableHeader(self: Self, ui: *Ui, id: zui.Id, comptime Row: type, options: TableOptions(Row), state: *TableState, row_look: SkinStyle, least_width: f32, result: *TableResult) void {
            const header = self.widgets.style(ui, .table_header, .idle);
            ui.open(.{
                .id = id.child("header"),
                .decoration = .{ .background = header.background, .border = header.border },
                .layout = .{ .sizing = .{ .width = .grow, .height = .fitBetween(header.size[1], std.math.inf(f32)) }, .padding = .{ .left = row_look.padding.left, .right = row_look.padding.right }, .child_gap = row_look.gap, .child_alignment = .{ .y = .center } },
            });
            ui.padWhenOverflowing(id.child("body"), .y, self.widgets.scrollbarRoom(ui));
            for (options.columns, 0..) |column, column_index| {
                const cell_id = id.indexedChild("column", column_index);
                const sortable = column.sortable and options.sort != null;
                if (sortable and ui.clicked(cell_id)) {
                    const sort = options.sort.?;
                    if (sort.column == column_index) sort.descending = !sort.descending else sort.* = .{ .column = column_index };
                    result.sorted = true;
                }
                const sorted = if (options.sort) |sort| sort.column == column_index else false;
                const descending = sorted and options.sort.?.descending;
                const look = self.widgets.style(ui, .table_header_cell, if (sortable) ui.widgetState(cell_id) else .idle);
                var label_buffer: [cell_text_capacity]u8 = undefined;
                const label = if (!sorted) column.title else std.fmt.bufPrint(&label_buffer, "{s}, sorted {s}", .{ column.title, if (descending) "descending" else "ascending" }) catch column.title;
                ui.open(.{
                    .id = cell_id,
                    .focusable = sortable,
                    .cursor = if (sortable) .pointer else null,
                    .semantics = .{ .role = if (sortable) .button else .label, .label = label, .state = .{ .selected = sorted } },
                    .decoration = decorationOf(Ui, look, sortable and focusShown(ui, cell_id)),
                    .layout = .{
                        .sizing = .{ .width = columnSizing(ui, Row, options, column_index, least_width), .height = .grow },
                        .child_gap = look.gap,
                        .child_alignment = .{ .x = if (column.numeric) .end else .start, .y = .center },
                    },
                });
                centeredText(ui, column.title, cutToFit(look.text, column.numeric), .vertical);
                if (sorted) self.widgets.icon(ui, if (descending) .arrow_down else .arrow_up, self.widgets.style(ui, if (descending) .table_sort_descending else .table_sort_ascending, .idle));
                if (options.widths) |widths| self.resizeHandle(ui, id, column, column_index, widths, state, row_look.gap, @max(column.least_width, least_width), result);
                ui.close();
            }
            ui.close();
        }

        fn resizeHandle(self: Self, ui: *Ui, id: zui.Id, column: anytype, column_index: usize, widths: []f32, state: *TableState, gap: f32, least_width: f32, result: *TableResult) void {
            if (column_index >= widths.len) return;
            const handle_id = id.indexedChild("resize", column_index);
            const declared = widths[column_index];
            const drawn = if (ui.rectOf(id.indexedChild("column", column_index))) |rect| rect.width else column.width orelse least_width;
            const current = if (declared > 0) declared else drawn;
            const toward_end: f32 = if (ui.mirrored()) -1 else 1;
            if (ui.pressed(handle_id)) {
                if (ui.primaryPointer()) |pointer| {
                    if (state.resized_column_plus_one != column_index + 1) state.* = .{ .keyboard_row_plus_one = state.keyboard_row_plus_one, .range_anchor_plus_one = state.range_anchor_plus_one, .resized_column_plus_one = column_index + 1, .width_at_grab = current, .pointer_at_grab = pointer.position[0] };
                    const resized = @max(least_width, state.width_at_grab + toward_end * (pointer.position[0] - state.pointer_at_grab));
                    if (resized != declared) {
                        widths[column_index] = resized;
                        result.resized = true;
                    }
                }
            } else if (state.resized_column_plus_one == column_index + 1) state.resized_column_plus_one = 0;
            if (ui.adjusted(handle_id)) |steps| {
                widths[column_index] = @max(least_width, current + toward_end * @as(f32, @floatFromInt(steps)) * keyboard_step);
                result.resized = true;
            }

            const look = self.widgets.style(ui, .table_resize_handle, ui.widgetState(handle_id));
            var label_buffer: [cell_text_capacity]u8 = undefined;
            ui.open(.{
                .id = handle_id,
                .focusable = true,
                .cursor = .resize_horizontal,
                .semantics = .{
                    .role = .slider,
                    .label = std.fmt.bufPrint(&label_buffer, "Width of {s}", .{column.title}) catch column.title,
                    .value = .{ .range = .{ .value = current, .min = least_width, .max = std.math.floatMax(f32), .step = keyboard_step } },
                },
                .floating = .{ .attach_to = .parent, .anchor = .center, .attach_point = .center_right, .offset = .{ gap / 2, 0 }, .z = 1 },
                .decoration = .{ .border = if (focusShown(ui, handle_id)) look.focus_ring else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .layout = .{ .sizing = .{ .width = .fixed(look.size[0]), .height = .grow }, .child_alignment = .{ .x = .center } },
            });
            if (look.background) |line| ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(look.size[1]), .height = .grow } }, .decoration = .{ .background = line } });
            ui.close();
        }

        fn tableRow(self: Self, ui: *Ui, id: zui.Id, comptime Row: type, rows: anytype, row: *const Row, index: usize, options: TableOptions(Row), state: *TableState, keyboard_on_rows: bool, row_height: f32, row_look: SkinStyle, least_width: f32, result: *TableResult) void {
            const row_id = id.indexedChild("row", index);
            const key = keyOf(Row, options, row, index);
            if (ui.click(row_id)) |click| if (click.button == .primary) {
                state.keyboard_row_plus_one = index + 1;
                if (options.selection) |selection| {
                    const adds = click.modifiers.control or click.modifiers.super;
                    if (click.modifiers.shift and state.range_anchor_plus_one != 0) {
                        if (!adds) selection.clear();
                        selectRange(Row, rows, options, selection, state.range_anchor_plus_one - 1, index);
                    } else {
                        if (adds) _ = selection.toggle(key) else selection.only(key);
                        state.range_anchor_plus_one = index + 1;
                    }
                    result.selection_changed = true;
                }
                if (click.count == 2) result.activated = index;
                ui.requestFocus(id.child("body"));
            };
            const selected = if (options.selection) |selection| selection.contains(key) else false;
            const part: zui_widgets.Part = if (selected) .table_row_selected else if (options.alternate_rows and index % 2 == 1) .table_row_alternate else .table_row;
            const look = self.widgets.style(ui, part, ui.widgetState(row_id));
            var numeric = self.widgets.style(ui, .table_cell_numeric, .idle).text;
            numeric.color = look.text.color;
            var label_buffer: [cell_text_capacity]u8 = undefined;
            ui.open(.{
                .id = row_id,
                .interactive = true,
                .semantics = .{ .role = .option, .label = if (options.columns.len != 0) options.columns[0].text(row, &label_buffer) else "", .state = .{ .selected = selected } },
                .decoration = decorationOf(Ui, look, keyboard_on_rows and state.keyboard_row_plus_one == index + 1),
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(row_height) }, .padding = .{ .left = row_look.padding.left, .right = row_look.padding.right }, .child_gap = row_look.gap, .child_alignment = .{ .y = .center } },
            });
            for (options.columns, 0..) |column, column_index| {
                var buffer: [cell_text_capacity]u8 = undefined;
                ui.open(.{
                    .clip = .horizontal,
                    .layout = .{ .sizing = .{ .width = columnSizing(ui, Row, options, column_index, least_width), .height = .grow }, .child_alignment = .{ .x = if (column.numeric) .end else .start, .y = .center } },
                });
                const content = column.text(row, &buffer);
                if (column.numeric) textOnBaseline(ui, content, cutToFit(numeric, true), look.text) else centeredText(ui, content, cutToFit(look.text, false), .vertical);
                ui.close();
            }
            ui.close();
        }

        /// The narrowest any column is: a cell or a title is never narrower than
        /// an ellipsis, with the sort arrow after a title's, so a narrower
        /// column would be wider in one row than in another.
        fn leastWidthShown(self: Self, ui: *Ui, cell_text: Ui.TextStyle, numeric: Ui.TextStyle, sorts: bool) f32 {
            const title = self.widgets.style(ui, .table_header_cell, .idle);
            const cell_width = @max(ui.measureText(ellipsis, cell_text)[0], ui.measureText(ellipsis, numeric)[0]);
            var title_width = ui.measureText(ellipsis, title.text)[0];
            if (sorts) {
                const arrow = self.widgets.style(ui, .table_sort_ascending, .idle);
                title_width += title.gap + @max(arrow.size[0], ui.measureText(arrow.glyph, arrow.text)[0]);
            }
            const room_for_rounding = 2 / ui.pixelsPerUnit()[0];
            return @max(cell_width, title_width) + room_for_rounding;
        }

        /// A column's own width grows with the text scale; a resized one does not.
        fn columnSizing(ui: *const Ui, comptime Row: type, options: TableOptions(Row), column_index: usize, least_width: f32) zui.Sizing {
            const column = options.columns[column_index];
            if (options.widths) |widths| if (column_index < widths.len and widths[column_index] > 0) return .fixed(@max(widths[column_index], least_width));
            const text_scale = ui.environment().text_scale;
            if (column.width) |width| return .fixed(@max(width * text_scale, least_width));
            return .{ .rule = .grow_from_min, .amount = 1, .min = @max(column.least_width * text_scale, least_width) };
        }

        /// `from` and `to` in either order.
        fn selectRange(comptime Row: type, rows: anytype, options: TableOptions(Row), selection: *KeySet, from: usize, to: usize) void {
            const last = @min(@max(from, to), RowSource(Row).count(rows) -| 1);
            for (@min(from, to)..last + 1) |index| {
                if (!selection.insert(keyOf(Row, options, &RowSource(Row).at(rows, index), index))) return;
            }
        }

        fn keyOf(comptime Row: type, options: TableOptions(Row), row: *const Row, index: usize) u64 {
            return if (options.key) |key| key(row) else index;
        }

        pub fn TreeOptions(comptime Node: type) type {
            return struct {
                expanded: *KeySet,
                /// The keys of the selected nodes; null for a tree that does
                /// not select.
                selection: ?*KeySet = null,
                label: *const fn (node: *const Node) []const u8,
                children: *const fn (node: *const Node) []const Node,
                /// Unique among the tree's nodes.
                key: *const fn (node: *const Node) u64,
                accessible_label: []const u8 = "",
                width: zui.Sizing = .grow,
            };
        }

        pub const TreeResult = struct {
            selection_changed: bool = false,
            expansion_changed: bool = false,
            /// The key of the node Enter was pressed on.
            activated: ?u64 = null,
        };

        const TreeState = struct {
            keyboard_key: u64,
            has_keyboard_key: bool,
        };

        /// Nodes under the `roots` the application owns, each row with
        /// children opening and closing by its chevron.
        ///
        /// ```zig
        /// const folders = data.tree(ui, .of("folders"), Folder, &app.folders, .{ .expanded = &app.open_folders, .selection = &app.chosen, .label = Folder.name, .children = Folder.subfolders, .key = Folder.key });
        /// if (folders.selection_changed) app.showChosenFolder();
        /// ```
        pub fn tree(self: Self, ui: *Ui, id: zui.Id, comptime Node: type, roots: []const Node, options: TreeOptions(Node)) TreeResult {
            var result: TreeResult = .{};
            const state = ui.state(id, TreeState);
            const Walk = TreeWalk(Node);
            if (roots.len != 0 and !state.has_keyboard_key) state.* = .{ .keyboard_key = options.key(&roots[0]), .has_keyboard_key = true };
            var found = Walk.locate(roots, options, state.keyboard_key);
            if (roots.len != 0 and found.node == null) {
                state.keyboard_key = options.key(&roots[0]);
                found = Walk.locate(roots, options, state.keyboard_key);
            }
            if (ui.focused(id) and found.node != null) treeKeys(ui, Node, roots, options, state, &found, &result);

            ui.open(.{
                .id = id,
                .focusable = roots.len != 0,
                .semantics = .{ .role = .list_box, .label = options.accessible_label },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = options.width } },
            });
            const branch: ?u64 = if (found.parent) |parent| options.key(parent) else null;
            self.treeRows(ui, id, Node, roots, options, state, 0, branch, null, ui.focused(id) and ui.focusVisible(), &result);
            ui.close();
            return result;
        }

        fn treeKeys(ui: *Ui, comptime Node: type, roots: []const Node, options: TreeOptions(Node), state: *TreeState, found: *TreeWalk(Node).Found, result: *TreeResult) void {
            const Walk = TreeWalk(Node);
            const mirrored = ui.mirrored();
            for (ui.keyEvents()) |key_event| {
                const node = found.node orelse return;
                const only_cursor = key_event.modifiers.control or key_event.modifiers.super;
                const has_children = options.children(node).len != 0;
                const expanded = has_children and options.expanded.contains(state.keyboard_key);
                const key = if (mirrored) switch (key_event.key) {
                    .left => zui.Key.right,
                    .right => zui.Key.left,
                    else => key_event.key,
                } else key_event.key;
                var target: ?*const Node = null;
                switch (key) {
                    .down => target = found.next,
                    .up => target = found.previous,
                    .home => target = found.first,
                    .end => target = found.last,
                    .right => if (expanded) {
                        target = &options.children(node)[0];
                    } else if (has_children) {
                        _ = options.expanded.insert(state.keyboard_key);
                        result.expansion_changed = true;
                    },
                    .left => if (expanded) {
                        options.expanded.remove(state.keyboard_key);
                        result.expansion_changed = true;
                    } else {
                        target = found.parent;
                    },
                    .space => if (options.selection) |selection| {
                        if (only_cursor) _ = selection.toggle(state.keyboard_key) else selection.only(state.keyboard_key);
                        result.selection_changed = true;
                    },
                    .enter, .numpad_enter => result.activated = state.keyboard_key,
                    else => {},
                }
                if (target) |moved_to| {
                    state.keyboard_key = options.key(moved_to);
                    if (!only_cursor) if (options.selection) |selection| {
                        selection.only(state.keyboard_key);
                        result.selection_changed = true;
                    };
                }
                found.* = Walk.locate(roots, options, state.keyboard_key);
            }
            if (std.mem.indexOfScalar(u8, ui.typedText(), '*') != null) {
                for (found.siblings) |*sibling| {
                    if (options.children(sibling).len != 0 and !options.expanded.contains(options.key(sibling))) {
                        _ = options.expanded.insert(options.key(sibling));
                        result.expansion_changed = true;
                    }
                }
            }
        }

        fn treeRows(self: Self, ui: *Ui, id: zui.Id, comptime Node: type, nodes: []const Node, options: TreeOptions(Node), state: *TreeState, depth: usize, branch: ?u64, guide_depth: ?usize, keyboard_on_rows: bool, result: *TreeResult) void {
            for (nodes) |*node| {
                const key = options.key(node);
                const children = options.children(node);
                const row_id = treeRowId(id, key);
                const chevron_id = row_id.child("chevron");
                if (ui.clicked(row_id)) {
                    if (children.len != 0 and pointerWithin(ui, chevron_id)) {
                        _ = options.expanded.toggle(key);
                        result.expansion_changed = true;
                    } else if (options.selection) |selection| {
                        selection.only(key);
                        result.selection_changed = true;
                    }
                    state.keyboard_key = key;
                    ui.requestFocus(id);
                }
                const expanded = children.len != 0 and options.expanded.contains(key);
                const selected = if (options.selection) |selection| selection.contains(key) else false;
                const row_state = ui.widgetState(row_id);
                const look = self.widgets.style(ui, if (selected) .tree_row_selected else .tree_row, row_state);
                const indent = look.size[0] * @as(f32, @floatFromInt(depth));
                ui.open(.{
                    .id = row_id,
                    .interactive = true,
                    .semantics = .{ .role = .option, .label = options.label(node), .state = .{ .selected = selected, .expanded = .of(if (children.len != 0) expanded else null) } },
                    .decoration = if (selected) decorationOfSelected(Ui, look, self.widgets.style(ui, .tree_row, .idle), keyboard_on_rows and state.keyboard_key == key) else decorationOf(Ui, look, keyboard_on_rows and state.keyboard_key == key),
                    .layout = .{
                        .sizing = .{ .width = .grow, .height = .fixed(look.size[1]) },
                        .padding = .{ .left = look.padding.left + indent, .right = look.padding.right },
                        .child_gap = look.gap,
                        .child_alignment = .{ .y = .center },
                    },
                });
                if (guide_depth) |level| self.treeGuide(ui, look, level);
                self.treeChevron(ui, chevron_id, children.len != 0, expanded, row_state, if (selected) look.text.color else null);
                centeredText(ui, options.label(node), singleLine(look.text), .vertical);
                ui.close();
                if (expanded) self.treeRows(ui, id, Node, children, options, state, depth + 1, branch, if (guide_depth == null and branch != null and branch.? == key) depth else guide_depth, keyboard_on_rows, result);
            }
        }

        fn treeChevron(self: Self, ui: *Ui, chevron_id: zui.Id, has_children: bool, expanded: bool, row_state: zui.WidgetState, selected_color: ?Ui.Color) void {
            var collapsed_look = self.widgets.style(ui, .tree_chevron_collapsed, row_state);
            var expanded_look = self.widgets.style(ui, .tree_chevron_expanded, row_state);
            if (selected_color) |color| {
                collapsed_look.text.color = color;
                expanded_look.text.color = color;
            }
            ui.open(.{ .id = chevron_id, .layout = .{ .sizing = .{ .width = .fixed(collapsed_look.size[0]), .height = .fixed(collapsed_look.size[0]) }, .child_alignment = .{ .x = .center, .y = .center } } });
            if (has_children) self.widgets.turningChevron(ui, chevron_id.child("turn"), expanded, collapsed_look, expanded_look);
            ui.close();
        }

        fn treeGuide(self: Self, ui: *Ui, row: SkinStyle, level: usize) void {
            const guide = self.widgets.style(ui, .tree_guide, .idle);
            const chevron = self.widgets.style(ui, .tree_chevron_collapsed, .idle);
            const at = row.padding.left + row.size[0] * @as(f32, @floatFromInt(level)) + (chevron.size[0] - guide.size[0]) / 2;
            ui.box(.{
                .floating = .{ .attach_to = .parent, .anchor = .top_left, .attach_point = .top_left, .offset = .{ at, 0 }, .z = 0, .capture = false },
                .decoration = .{ .background = guide.background },
                .layout = .{ .sizing = .{ .width = .fixed(guide.size[0]), .height = .grow } },
            });
        }

        pub const SplitPaneOptions = struct {
            axis: SplitAxis = .horizontal,
            least_pane_size: f32 = 200,
            label: []const u8 = "",
            width: zui.Sizing = .grow,
            height: zui.Sizing = .grow,
        };

        /// What `splitPane` opened: declare the first pane's content,
        /// call `second`, declare the second's, then call `end`.
        pub const SplitPane = struct {
            data: Self,
            id: zui.Id,
            options: SplitPaneOptions,
            /// The first pane's size changed this frame.
            resized: bool,

            /// Closes the first pane, declares the divider and opens the
            /// second pane.
            pub fn second(pane: SplitPane, ui: *Ui) void {
                ui.close();
                pane.data.splitDivider(ui, pane.id, pane.options);
                const across = pane.options.axis == .horizontal;
                ui.open(.{ .id = pane.id.child("second"), .clip = .both, .layout = .{ .sizing = .{ .width = if (across) .grow_equal else .grow, .height = if (across) .grow else .grow_equal } } });
            }

            pub fn end(_: SplitPane, ui: *Ui) void {
                ui.close();
                ui.close();
            }
        };

        const DividerState = struct {
            dragging: bool,
            hovered: bool,
            hovered_since: zui.Instant,
            grab_offset_in_divider: f32,
        };

        /// Two panes parted by a divider that the pointer and the arrows move,
        /// each pane kept at least `least_pane_size` long. `size` is the
        /// first pane's length along the axis, which the application keeps.
        ///
        /// ```zig
        /// const panes = data.splitPane(ui, .of("mail"), &app.list_width, .{ .least_pane_size = 240 });
        /// declareMessageList(ui);
        /// panes.second(ui);
        /// declareMessage(ui);
        /// panes.end(ui);
        /// ```
        pub fn splitPane(self: Self, ui: *Ui, id: zui.Id, size: *f32, options: SplitPaneOptions) SplitPane {
            const across = options.axis == .horizontal;
            const along: usize = if (across) 0 else 1;
            const hit_id = id.child("divider");
            const state = ui.state(hit_id, DividerState);
            const container = ui.rectOf(id);
            const length: ?f32 = if (container) |rect| (if (across) rect.width else rect.height) else null;
            const thickness = self.widgets.style(ui, .split_divider, .idle).size[0];
            const before = size.*;
            if (ui.pressed(hit_id)) {
                if (ui.primaryPointer()) |pointer| if (container) |rect| {
                    var reach = pointer.position[along] - (if (across) rect.x else rect.y);
                    if (across and ui.mirrored()) reach = rect.width - reach;
                    if (!state.dragging) {
                        state.dragging = true;
                        state.grab_offset_in_divider = reach - size.*;
                    }
                    size.* = reach - state.grab_offset_in_divider;
                };
            } else state.dragging = false;
            if (ui.adjusted(hit_id)) |steps| {
                const toward_end: f32 = if (!across) -1 else if (ui.mirrored()) -1 else 1;
                size.* += toward_end * @as(f32, @floatFromInt(steps)) * keyboard_step;
            }
            const most = if (length) |room| room - thickness - options.least_pane_size else std.math.floatMax(f32);
            size.* = @max(@min(size.*, most), options.least_pane_size);

            ui.open(.{
                .id = id,
                .layout = .{ .direction = if (across) .left_to_right else .top_to_bottom, .sizing = .{ .width = options.width, .height = options.height } },
            });
            ui.open(.{ .id = id.child("first"), .clip = .both, .layout = .{ .sizing = .{ .width = if (across) .fixed(size.*) else .grow, .height = if (across) .grow else .fixed(size.*) } } });
            return .{ .data = self, .id = id, .options = options, .resized = size.* != before };
        }

        fn splitDivider(self: Self, ui: *Ui, id: zui.Id, options: SplitPaneOptions) void {
            const across = options.axis == .horizontal;
            const hit_id = id.child("divider");
            const state = ui.state(hit_id, DividerState);
            const now = ui.now();
            const hovered = ui.hovered(hit_id);
            if (hovered and !state.hovered) state.hovered_since = now;
            state.hovered = hovered;
            const lingered_at = state.hovered_since.addSeconds(divider_hover_seconds);
            const lingered = hovered and !now.isBefore(lingered_at);
            if (hovered and !lingered) ui.requestFrameAt(lingered_at);
            const active = state.dragging or ui.focused(hit_id) or lingered;
            const look = self.widgets.style(ui, .split_divider, .idle);
            const line = self.widgets.style(ui, .split_divider_active, ui.widgetState(hit_id));
            const size = if (ui.rectOf(id.child("first"))) |rect| (if (across) rect.width else rect.height) else options.least_pane_size;
            ui.open(.{
                .decoration = .{ .background = look.background },
                .layout = .{ .sizing = if (across) .{ .width = .fixed(look.size[0]), .height = .grow } else .{ .width = .grow, .height = .fixed(look.size[0]) } },
            });
            ui.open(.{
                .id = hit_id,
                .focusable = true,
                .cursor = if (across) .resize_horizontal else .resize_vertical,
                .semantics = .{
                    .role = .slider,
                    .label = if (options.label.len != 0) options.label else "Divider",
                    .value = .{ .range = .{ .value = size, .min = options.least_pane_size, .max = std.math.floatMax(f32), .step = keyboard_step } },
                },
                .floating = .{ .attach_to = .parent, .anchor = .center, .attach_point = .center, .z = 1 },
                .decoration = .{ .border = if (focusShown(ui, hit_id)) line.focus_ring else null },
                .layout = .{
                    .sizing = if (across) .{ .width = .fixed(look.size[1]), .height = .grow } else .{ .width = .grow, .height = .fixed(look.size[1]) },
                    .child_alignment = .{ .x = .center, .y = .center },
                },
            });
            if (active) ui.box(.{
                .decoration = .{ .background = line.background },
                .layout = .{ .sizing = if (across) .{ .width = .fixed(line.size[0]), .height = .grow } else .{ .width = .grow, .height = .fixed(line.size[0]) } },
            });
            ui.close();
            ui.close();
        }

        pub const ToolbarItemOptions = struct {
            /// Drawn alone as an icon button, with the label as its tooltip
            /// and accessible name; null draws a text button.
            icon: ?zui.design.Icon = null,
            disabled: bool = false,
        };

        const ToolbarState = struct {
            menu_open: bool,
            /// Answered by its `item` in the next frame.
            chosen_in_menu: u64,
            all_items_width_last_frame: f32,
        };

        const OverflowEntry = struct { id: zui.Id, label: []const u8, disabled: bool };

        /// What `toolbar` opened: declare its items and separators,
        /// then call `end`.
        pub const Toolbar = struct {
            data: Self,
            id: zui.Id,
            /// The bar's room in the last frame; null in its first.
            room: ?f32,
            gap: f32,
            placed: f32 = 0,
            needed: f32 = 0,
            spilling: bool = false,
            overflow: [toolbar_overflow_most]OverflowEntry = undefined,
            overflow_count: usize = 0,

            /// A button in the bar, or in its overflow menu once the bar has no
            /// room for it. True when chosen; from the menu, a frame later.
            pub fn item(bar: *Toolbar, ui: *Ui, id: zui.Id, label: []const u8, options: ToolbarItemOptions) bool {
                const widgets = bar.data.widgets;
                const remembered = ui.state(id.child("width"), struct { width: f32 });
                if (ui.rectOf(id)) |rect| remembered.width = rect.width;
                const width = if (remembered.width > 0) remembered.width else widgets.style(ui, .control_medium, .idle).size[1];
                const lead = if (bar.needed > 0) bar.gap else 0;
                bar.needed += lead + width;
                if (bar.room) |room| {
                    const state = ui.state(bar.id, ToolbarState);
                    const kept_room = if (state.all_items_width_last_frame > room) room - bar.overflowButtonWidth(ui) - bar.gap else room;
                    if (bar.spilling or bar.placed + lead + width > kept_room) {
                        bar.spilling = true;
                        if (bar.overflow_count < bar.overflow.len) {
                            bar.overflow[bar.overflow_count] = .{ .id = id, .label = label, .disabled = options.disabled };
                            bar.overflow_count += 1;
                        }
                        if (state.chosen_in_menu != id.hash) return false;
                        state.chosen_in_menu = 0;
                        return !options.disabled;
                    }
                }
                bar.placed += lead + width;
                if (options.icon) |icon| return widgets.iconButton(ui, id, icon, .{ .label = label, .disabled = options.disabled });
                return widgets.button(ui, id, label, .{ .variant = .tertiary, .disabled = options.disabled });
            }

            /// The line between two groups of items, left out once the
            /// items after it spill into the overflow menu.
            pub fn separator(bar: *Toolbar, ui: *Ui) void {
                const line = bar.data.widgets.style(ui, .toolbar_separator, .idle);
                const width = line.size[0] + line.padding.left + line.padding.right;
                bar.needed += bar.gap + width;
                if (bar.spilling) return;
                bar.placed += bar.gap + width;
                ui.open(.{ .layout = .{ .padding = .{ .left = line.padding.left, .right = line.padding.right }, .child_alignment = .{ .y = .center } } });
                ui.box(.{ .decoration = .{ .background = line.background }, .layout = .{ .sizing = .{ .width = .fixed(line.size[0]), .height = .fixed(line.size[1]) } } });
                ui.close();
            }

            fn overflowButtonWidth(bar: *const Toolbar, ui: *Ui) f32 {
                if (ui.rectOf(bar.id.child("more"))) |rect| return rect.width;
                return 2 * bar.data.widgets.style(ui, .control_medium, .idle).size[1];
            }

            /// Declares the overflow menu, when items spilled into it, and
            /// closes the bar.
            pub fn end(bar: *Toolbar, ui: *Ui) void {
                const state = ui.state(bar.id, ToolbarState);
                state.all_items_width_last_frame = bar.needed;
                if (bar.overflow_count != 0) {
                    const more_id = bar.id.child("more");
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    _ = bar.data.widgets.button(ui, more_id, overflow_label, .{ .variant = .tertiary });
                    if (bar.data.widgets.menu(ui, bar.id.child("overflow"), more_id, &state.menu_open, .{ .label = "More" })) |menu| {
                        for (bar.overflow[0..bar.overflow_count]) |entry| {
                            if (menu.item(ui, entry.label, .{ .disabled = entry.disabled })) {
                                state.chosen_in_menu = entry.id.hash;
                                ui.requestFrame();
                            }
                        }
                        menu.end(ui);
                    }
                } else state.menu_open = false;
                ui.close();
            }
        };

        /// A bar of tertiary buttons and icon buttons, in groups parted by
        /// a line; the items that do not fit move into a menu at its
        /// trailing end. Declare its items through what it returns, then
        /// call `end`:
        ///
        /// ```zig
        /// var bar = data.toolbar(ui, .of("editor.toolbar"), .{ .label = "Editor" });
        /// if (bar.item(ui, .of("editor.undo"), "Undo", .{})) app.undo();
        /// if (bar.item(ui, .of("editor.redo"), "Redo", .{ .disabled = !app.canRedo() })) app.redo();
        /// bar.separator(ui);
        /// if (bar.item(ui, .of("editor.export"), "Export", .{})) app.exportDocument();
        /// bar.end(ui);
        /// ```
        pub fn toolbar(self: Self, ui: *Ui, id: zui.Id, options: BarOptions) Toolbar {
            const look = self.widgets.style(ui, .toolbar, .idle);
            const effects: Ui.Effects = .{ .backdrop_blur = look.backdropBlur() };
            // Scrolling sideways keeps the bar as wide as its parent gives it,
            // whatever its items ask for, so it knows its room; once items
            // spill into the menu there is nothing to scroll.
            ui.open(.{
                .id = id,
                .scroll = .{ .horizontal = true, .vertical = false },
                .semantics = .{ .role = .group, .label = options.label },
                .decoration = .{ .background = look.backgroundOverBackdrop(), .border = look.border },
                .effects = if (effects.backdrop_blur != null) &effects else null,
                .layout = .{
                    .sizing = .{ .width = options.width, .height = .fitBetween(look.size[1], std.math.inf(f32)) },
                    .padding = .{ .left = look.padding.left, .right = look.padding.right },
                    .child_gap = look.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
            const room: ?f32 = if (ui.rectOf(id)) |rect| rect.width - look.padding.left - look.padding.right else null;
            return .{ .data = self, .id = id, .room = room, .gap = look.gap };
        }

        pub const BarOptions = struct {
            label: []const u8 = "",
            width: zui.Sizing = .grow,
        };

        /// A bar along the bottom of a window or a pane, of short texts in
        /// the caption role: declare them with `statusText` and close
        /// the bar with `ui.close()`.
        ///
        /// ```zig
        /// data.statusBar(ui, .of("status"), .{ .label = "Status" });
        /// data.statusText(ui, "12 files");
        /// data.statusText(ui, "Saved");
        /// ui.close();
        /// ```
        pub fn statusBar(self: Self, ui: *Ui, id: zui.Id, options: BarOptions) void {
            const look = self.widgets.style(ui, .status_bar, .idle);
            const effects: Ui.Effects = .{ .backdrop_blur = look.backdropBlur() };
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = options.label },
                .decoration = .{ .background = look.backgroundOverBackdrop(), .border = look.border },
                .effects = if (effects.backdrop_blur != null) &effects else null,
                .layout = .{
                    .sizing = .{ .width = options.width, .height = .fitBetween(look.size[1], std.math.inf(f32)) },
                    .padding = .{ .left = look.padding.left, .right = look.padding.right },
                    .child_gap = look.gap,
                    .child_alignment = .{ .y = .center },
                },
            });
        }

        /// Text in a status bar, in its color and type, on the baseline of
        /// the bar's readouts.
        pub fn statusText(self: Self, ui: *Ui, content: []const u8) void {
            textOnBaseline(ui, content, singleLine(self.widgets.style(ui, .status_bar, .idle).text), self.widgets.style(ui, .readout, .idle).text);
        }

        /// What `commandPalette` edits as the user types.
        pub const EditableTextPointer = @typeInfo(@TypeOf(Widgets.textField)).@"fn".params[3].type.?;

        pub const CommandPaletteOptions = struct {
            /// What has been typed, which the palette empties as it opens.
            query: EditableTextPointer,
            placeholder: []const u8 = "Type a command",
            label: []const u8 = "Commands",
        };

        const PaletteState = struct {
            was_open: bool,
            opener: u64,
            /// Among the commands that match.
            selected: usize,
        };

        /// A panel over a scrim listing the commands whose label holds what is
        /// typed. Choosing one closes it and returns its index in `commands`.
        ///
        /// ```zig
        /// if (ui.chordPressed(.{ .key = .k, .modifiers = .{ .control = true } })) app.palette_open = true;
        /// if (data.commandPalette(ui, .of("palette"), &app.palette_open, &app.commands, .{ .query = &app.palette_query })) |index| app.run(index);
        /// ```
        pub fn commandPalette(self: Self, ui: *Ui, id: zui.Id, open: *bool, commands: []const Command, options: CommandPaletteOptions) ?usize {
            const state = ui.state(id, PaletteState);
            const panel_id = id.child("panel");
            const scrim_id = id.child("scrim");
            const query_id = id.child("query");
            const dismissed = open.* and state.was_open and (ui.clicked(scrim_id) or ui.dismissed(panel_id));
            if (dismissed) open.* = false;
            if (!open.*) {
                if (state.was_open) ui.requestFocus(.{ .hash = state.opener });
                state.was_open = false;
                if (!dismissed) return null;
            }
            const opening = open.* and !state.was_open;
            if (opening) {
                state.* = .{ .was_open = true, .opener = ui.focusedId().hash, .selected = 0 };
                options.query.set("");
                ui.requestFocus(query_id);
            }

            var chosen: ?usize = null;
            const query = options.query.slice();
            const match_count = matchCount(commands, query);
            if (ui.focused(query_id) and match_count != 0) {
                for (ui.keyEvents()) |key_event| switch (key_event.key) {
                    .down => state.selected = (state.selected + 1) % match_count,
                    .up => state.selected = (state.selected + match_count - 1) % match_count,
                    else => {},
                };
            }
            state.selected = if (match_count == 0) 0 else @min(state.selected, match_count - 1);

            const viewport = ui.viewport();
            const scrim = self.widgets.style(ui, .command_palette_scrim, .idle);
            const look = self.widgets.style(ui, .command_palette, .idle);
            const panel_layer = @max(look.layer, scrim.layer);
            Widgets.scrim(ui, scrim_id, scrim, opening, dismissed);
            const entered = Widgets.entrance(ui, panel_id.child("enter"), opening, look.motion);
            const margin = look.padding.left + look.padding.right;
            const effects: Ui.Effects = .{ .shadow = look.shadow, .backdrop_blur = look.backdropBlur() };
            ui.open(.{
                .id = panel_id,
                .focus_scope = true,
                .semantics = .{ .role = .dialog, .label = options.label, .actions = .initOne(.dismiss) },
                .floating = .{ .attach_to = .root, .anchor = .top_center, .attach_point = .top_center, .offset = .{ 0, viewport[1] * palette_top_share - (1 - entered) * palette_enter_slide }, .z = panel_layer, .stack = .frame },
                .decoration = .{ .background = look.backgroundOverBackdrop(), .border = look.border, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape, .nested_corners = look.nested_corners },
                .effects = if (effects.shadow != null or effects.backdrop_blur != null) &effects else null,
                .exit = look.exit,
                .layout = .{
                    .direction = .top_to_bottom,
                    .sizing = .{ .width = .fixed(@min(look.size[0], @max(viewport[0] - 2 * margin, 0))) },
                    .padding = look.padding,
                    .child_gap = look.gap,
                },
            });
            if (self.widgets.textField(ui, query_id, options.query, .{ .placeholder = options.placeholder, .label = options.label }).submitted and match_count != 0) {
                chosen = commandAt(commands, query, state.selected);
            }
            const first = state.selected -| (palette_results_most - 1);
            ui.open(.{ .id = id.child("results"), .semantics = .{ .role = .list_box, .label = options.label }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            var position: usize = 0;
            var heading: []const u8 = "";
            for (commands, 0..) |command, index| {
                const span = matchOf(command.label, query) orelse continue;
                defer position += 1;
                if (position < first or position >= first + palette_results_most) continue;
                if (command.group.len != 0 and !std.mem.eql(u8, command.group, heading)) {
                    const title = self.widgets.style(ui, .command_palette_heading, .idle);
                    ui.open(.{ .layout = .{ .padding = title.padding } });
                    centeredText(ui, command.group, singleLine(title.text), .vertical);
                    ui.close();
                }
                heading = command.group;
                if (self.paletteResult(ui, id.indexedChild("result", index), command, span, position == state.selected)) chosen = index;
            }
            if (match_count == 0) {
                const title = self.widgets.style(ui, .command_palette_heading, .idle);
                ui.open(.{ .layout = .{ .padding = title.padding } });
                centeredText(ui, "No command matches", singleLine(title.text), .vertical);
                ui.close();
            }
            ui.close();
            ui.close();
            if (chosen != null) open.* = false;
            return chosen;
        }

        fn paletteResult(self: Self, ui: *Ui, result_id: zui.Id, command: Command, span: [2]usize, selected: bool) bool {
            const clicked = ui.clicked(result_id);
            const look = self.widgets.style(ui, if (selected) .command_palette_result_selected else .command_palette_result, ui.widgetState(result_id));
            var match = self.widgets.style(ui, .command_palette_match, .idle).text;
            if (selected) match.color = look.text.color;
            ui.open(.{
                .id = result_id,
                .interactive = true,
                .cursor = .pointer,
                .semantics = .{ .role = .option, .label = command.label, .state = .{ .selected = selected } },
                .decoration = .{ .background = look.background, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape, .nested_corners = if (selected) self.widgets.style(ui, .command_palette_result, .idle).nested_corners else look.nested_corners },
                .layout = .{ .sizing = .{ .width = .grow, .height = .fitBetween(look.size[1], std.math.inf(f32)) }, .padding = .{ .left = look.padding.left, .right = look.padding.right }, .child_gap = look.gap, .child_alignment = .{ .y = .center } },
            });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_alignment = .{ .y = .center } } });
            const plain = singleLine(look.text);
            if (span[0] != 0) centeredText(ui, command.label[0..span[0]], plain, .vertical);
            if (span[1] != span[0]) textOnBaseline(ui, command.label[span[0]..span[1]], singleLine(match), plain);
            if (span[1] != command.label.len) centeredText(ui, command.label[span[1]..], plain, .vertical);
            ui.close();
            if (command.shortcut.len != 0) {
                const keycap = self.widgets.style(ui, .command_palette_shortcut, .idle);
                ui.open(.{
                    .decoration = .{ .background = keycap.background, .corner_radius = keycap.corner_radius, .corner_shape = keycap.corner_shape },
                    .layout = .{ .padding = .{ .left = keycap.padding.left, .right = keycap.padding.right } },
                });
                centeredText(ui, command.shortcut, singleLine(keycap.text), .both);
                ui.close();
            }
            ui.close();
            return clicked;
        }

        /// The fields of `value.*` in rows of a name and an editor chosen by
        /// the field's type. It honours the struct's `zui_inspector` labels,
        /// hidden fields and ranges, and returns whether any editor changed
        /// the value this frame.
        ///
        /// ```zig
        /// if (data.propertyGrid(ui, .of("layer.properties"), &app.selected_layer)) app.redraw();
        /// ```
        pub fn propertyGrid(self: Self, ui: *Ui, id: zui.Id, value: anytype) bool {
            const T = PropertiesOf(@TypeOf(value));
            ui.open(.{ .id = id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            const changed = self.properties(ui, id, T, value, 0);
            ui.close();
            return changed;
        }

        fn properties(self: Self, ui: *Ui, id: zui.Id, comptime T: type, value: *T, depth: usize) bool {
            var changed = false;
            inline for (@typeInfo(T).@"struct".fields) |field| {
                const options = comptime declaredOptions(T, field.name);
                if (!comptime optionOf(options, "hidden", false)) {
                    const label = comptime optionOf(options, "label", @as(?[]const u8, null)) orelse labelOf(field.name);
                    if (self.property(ui, id.child(field.name), label, field.type, &@field(value, field.name), comptime field.defaultValue(), options, depth)) changed = true;
                }
            }
            return changed;
        }

        const PropertyGroup = struct { collapsed: bool };

        fn property(self: Self, ui: *Ui, id: zui.Id, label: []const u8, comptime Field: type, field: *Field, comptime default: ?Field, comptime options: anytype, depth: usize) bool {
            const widgets = self.widgets;
            if (comptime @typeInfo(Field) == .@"struct" and Field != EditableText) {
                const group = ui.state(id, PropertyGroup);
                var expanded = !group.collapsed;
                if (widgets.disclosure(ui, id, label, &expanded)) group.collapsed = !expanded;
                if (!expanded) return false;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = .{ .left = self.widgets.style(ui, .tree_row, .idle).size[0] } } });
                defer ui.close();
                return self.properties(ui, id, Field, field, depth + 1);
            }
            propertyRow(widgets, ui, label, changedFromDefault(Field, field.*, default));
            defer ui.close();
            if (Field == EditableText) return widgets.textField(ui, id, field, .{ .label = label, .placeholder = comptime optionOf(options, "placeholder", @as([]const u8, "")) }).changed;
            switch (@typeInfo(Field)) {
                .bool => return widgets.toggle(ui, id, "", field, .{ .label = label }),
                .int, .float => {
                    const min = comptime optionOf(options, "min", @as(?f64, null));
                    const max = comptime optionOf(options, "max", @as(?f64, null));
                    const step = comptime optionOf(options, "step", @as(?f64, null));
                    if (min != null and max != null) return widgets.slider(ui, id, field, .{ .min = min.?, .max = max.?, .step = step, .label = label });
                    return widgets.numberStepper(ui, id, field, .{
                        .min = min orelse -std.math.inf(f64),
                        .max = max orelse std.math.inf(f64),
                        .step = step orelse if (@typeInfo(Field) == .float) 0.1 else 1,
                        .label = label,
                    });
                },
                .@"enum" => return widgets.dropdownEnum(ui, id, field, .{ .label = label }),
                .pointer => {
                    textOnBaseline(ui, field.*, singleLine(widgets.style(ui, .label, .idle).text), widgets.style(ui, .property_label, .idle).text);
                    return false;
                },
                else => comptime unreachable,
            }
        }

        /// The widgets' editable text, for a property grid's text fields and a
        /// command palette's query.
        pub const EditableText = @typeInfo(EditableTextPointer).pointer.child;

        fn PropertiesOf(comptime Pointer: type) type {
            const info = @typeInfo(Pointer);
            if (info == .pointer and info.pointer.size == .one and !info.pointer.is_const and @typeInfo(info.pointer.child) == .@"struct") {
                checkProperties(info.pointer.child);
                return info.pointer.child;
            }
            @compileError("zui_widgets_data: propertyGrid needs a mutable pointer to a struct, got " ++ @typeName(Pointer));
        }

        fn checkProperties(comptime T: type) void {
            for (@typeInfo(T).@"struct".fields) |field| {
                const options = declaredOptions(T, field.name);
                if (optionOf(options, "hidden", false)) continue;
                const editable = field.type == EditableText or switch (@typeInfo(field.type)) {
                    .bool, .int, .float => true,
                    .@"enum" => |enum_info| enum_info.is_exhaustive and enum_info.fields.len != 0,
                    .pointer => field.type == []const u8,
                    .@"struct" => |struct_info| struct_info.layout != .@"packed",
                    else => false,
                };
                if (!editable) @compileError("zui_widgets_data: propertyGrid cannot edit " ++ @typeName(T) ++ "." ++ field.name ++ ", a " ++ @typeName(field.type) ++ "; hide it with `.fields." ++ field.name ++ " = .{ .hidden = true }` in its zui_inspector");
            }
        }

        pub const ColorPickerOptions = struct {
            /// A strip of opacity beneath the hue's.
            alpha: bool = true,
            /// Colors offered in a row beneath, such as a document's own.
            swatches: []const zui.Color = &.{},
            label: []const u8 = "Color",
        };

        const ColorPickerState = struct {
            /// Kept through greys, whose own hue means nothing.
            hue: f32,
            last_written_or_given: zui.Color,
            started: bool,
        };

        /// An OKLCh field of lightness and chroma at the chosen hue, with
        /// strips of hue and opacity, swatches, and hex and OKLCh fields. A
        /// color outside sRGB keeps its lightness and hue and loses chroma.
        /// `color` is a `*zui.Color` or a `*zui.ExtendedColor`; it returns
        /// whether the color changed this frame.
        ///
        /// ```zig
        /// if (data.colorPicker(ui, .of("label.color"), &app.label_color, .{ .swatches = &app.recent_colors })) app.redraw();
        /// ```
        pub fn colorPicker(self: Self, ui: *Ui, id: zui.Id, color: anytype, options: ColorPickerOptions) bool {
            comptime checkColorPointer(@TypeOf(color));
            const Pointee = @typeInfo(@TypeOf(color)).pointer.child;
            const given: zui.Color = if (Pointee == zui.Color) color.* else color.*.toColor();
            const state = ui.state(id, ColorPickerState);
            var picked = zui_color.Oklch.fromColor(given);
            if (!state.started or !given.eql(state.last_written_or_given)) {
                if (!state.started or picked.chroma >= achromatic_chroma) state.hue = picked.hue_degrees;
                state.* = .{ .hue = state.hue, .last_written_or_given = given, .started = true };
            }
            picked.hue_degrees = state.hue;
            const before = picked;
            const plane = self.widgets.style(ui, .color_plane, .idle);

            colorPlaneInput(ui, id.child("plane"), &picked);
            colorStripInput(ui, id.child("hue"), &picked.hue_degrees, 360, hue_key_step);
            if (options.alpha) colorStripInput(ui, id.child("alpha"), &picked.alpha, 1, alpha_key_step);
            var chosen: ?zui.Color = null;
            for (options.swatches, 0..) |swatch, index| {
                if (ui.clicked(id.indexedChild("swatch", index))) chosen = swatch;
            }

            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = options.label }, .layout = .{ .direction = .top_to_bottom, .child_gap = plane.gap } });
            self.colorPlane(ui, id.child("plane"), plane, picked);
            self.colorStrip(ui, id.child("hue"), .color_hue_strip, plane.size[0], picked, .hue);
            if (options.alpha) self.colorStrip(ui, id.child("alpha"), .color_alpha_strip, plane.size[0], picked, .alpha);
            if (options.swatches.len != 0) self.colorSwatches(ui, id, options.swatches, given, plane.size[0]);
            if (self.colorFields(ui, id, given, picked, plane.size[0])) |typed| chosen = typed;
            ui.close();

            var written = given;
            if (chosen) |exact| {
                written = exact;
                const typed = zui_color.Oklch.fromColor(exact);
                if (typed.chroma >= achromatic_chroma) state.hue = typed.hue_degrees;
            } else if (!std.meta.eql(picked, before)) {
                state.hue = picked.hue_degrees;
                written = inGamut(picked);
            }
            if (written.eql(given)) return false;
            state.last_written_or_given = written;
            color.* = if (Pointee == zui.Color) written else zui.ExtendedColor.fromColor(written);
            return true;
        }

        fn checkColorPointer(comptime Pointer: type) void {
            const info = @typeInfo(Pointer);
            if (info == .pointer and info.pointer.size == .one and !info.pointer.is_const and (info.pointer.child == zui.Color or info.pointer.child == zui.ExtendedColor)) return;
            @compileError("zui_widgets_data: colorPicker needs a *zui.Color or a *zui.ExtendedColor, got " ++ @typeName(Pointer));
        }

        fn colorPlaneInput(ui: *Ui, plane_id: zui.Id, picked: *zui_color.Oklch) void {
            if (ui.pressed(plane_id) or ui.clicked(plane_id)) if (ui.primaryPointer()) |pointer| if (ui.rectOf(plane_id)) |rect| {
                var across = std.math.clamp((pointer.position[0] - rect.x) / @max(rect.width, 1), 0, 1);
                if (ui.mirrored()) across = 1 - across;
                picked.chroma = across * plane_chroma_most;
                picked.lightness = 1 - std.math.clamp((pointer.position[1] - rect.y) / @max(rect.height, 1), 0, 1);
            };
            const mirrored: f32 = if (ui.mirrored()) -1 else 1;
            if (ui.focused(plane_id)) for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .right => picked.chroma += mirrored * chroma_key_step,
                .left => picked.chroma -= mirrored * chroma_key_step,
                .up => picked.lightness += lightness_key_step,
                .down => picked.lightness -= lightness_key_step,
                .page_up => picked.lightness += 10 * lightness_key_step,
                .page_down => picked.lightness -= 10 * lightness_key_step,
                .home => picked.chroma = 0,
                .end => picked.chroma = plane_chroma_most,
                else => {},
            };
            if (actionSteps(ui, plane_id)) |steps| picked.lightness += @as(f32, @floatFromInt(steps)) * lightness_key_step;
            picked.chroma = std.math.clamp(picked.chroma, 0, plane_chroma_most);
            picked.lightness = std.math.clamp(picked.lightness, 0, 1);
        }

        fn colorStripInput(ui: *Ui, strip_id: zui.Id, value: *f32, most: f32, key_step: f32) void {
            if (ui.pressed(strip_id) or ui.clicked(strip_id)) if (ui.primaryPointer()) |pointer| if (ui.rectOf(strip_id)) |rect| {
                var along = std.math.clamp((pointer.position[0] - rect.x) / @max(rect.width, 1), 0, 1);
                if (ui.mirrored()) along = 1 - along;
                value.* = along * most;
            };
            if (actionSteps(ui, strip_id)) |steps| value.* += @as(f32, @floatFromInt(steps)) * key_step;
            if (ui.focused(strip_id)) for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .right, .up => value.* += key_step,
                .left, .down => value.* -= key_step,
                .page_up => value.* += 10 * key_step,
                .page_down => value.* -= 10 * key_step,
                .home => value.* = 0,
                .end => value.* = most,
                else => {},
            };
            value.* = std.math.clamp(value.*, 0, most);
        }

        fn colorPlane(self: Self, ui: *Ui, plane_id: zui.Id, plane: SkinStyle, picked: zui_color.Oklch) void {
            var value_buffer: [cell_text_capacity]u8 = undefined;
            ui.open(.{
                .id = plane_id,
                .focusable = true,
                .interactive = true,
                .cursor = .crosshair,
                .semantics = .{
                    .role = .slider,
                    .label = "Lightness and chroma",
                    .value = .{ .text = std.fmt.bufPrint(&value_buffer, "Lightness {d:.0}%, chroma {d:.3}", .{ picked.lightness * 100, picked.chroma }) catch "" },
                },
                .decoration = .{ .border = if (focusShown(ui, plane_id)) plane.focus_ring else plane.border, .corner_radius = plane.corner_radius, .corner_shape = plane.corner_shape, .nested_corners = plane.nested_corners },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(plane.size[0]), .height = .fixed(plane.size[1]) } },
            });
            for (0..plane_rows) |row| {
                const top = 1 - @as(f32, @floatFromInt(row)) / plane_rows;
                const bottom = 1 - @as(f32, @floatFromInt(row + 1)) / plane_rows;
                ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .grow_both } });
                for (0..plane_columns) |column| {
                    const chroma = (@as(f32, @floatFromInt(column)) + 0.5) / plane_columns * plane_chroma_most;
                    const from = inGamut(.{ .lightness = top, .chroma = chroma, .hue_degrees = picked.hue_degrees });
                    const to = inGamut(.{ .lightness = bottom, .chroma = chroma, .hue_degrees = picked.hue_degrees });
                    const effects: Ui.Effects = .{ .gradient = .{ .from = contextColor(from), .to = contextColor(to), .angle = std.math.pi / 2.0 } };
                    ui.box(.{ .effects = &effects, .layout = .{ .sizing = .grow_both } });
                }
                ui.close();
            }
            self.gamutEdge(ui, plane, picked.hue_degrees);
            var opaque_color = inGamut(picked);
            opaque_color.a = 255;
            const across = picked.chroma / plane_chroma_most;
            self.colorHandle(ui, .{ across * plane.size[0], (1 - picked.lightness) * plane.size[1] }, opaque_color);
            ui.close();
        }

        /// A line at the lightest and the darkest sRGB shows in each column
        /// of chroma, where the field's color starts to lose chroma.
        fn gamutEdge(self: Self, ui: *Ui, plane: SkinStyle, hue: f32) void {
            const edge = self.widgets.style(ui, .color_gamut_edge, .idle);
            const column_width = plane.size[0] / plane_columns;
            for (0..plane_columns) |column| {
                const chroma = (@as(f32, @floatFromInt(column)) + 0.5) / plane_columns * plane_chroma_most;
                const reach = gamutReach(hue, chroma) orelse continue;
                const x = @as(f32, @floatFromInt(column)) * column_width;
                for ([_]f32{ reach[1], reach[0] }) |lightness| {
                    if (lightness <= 0 or lightness >= 1) continue;
                    ui.box(.{
                        .floating = .{ .attach_to = .parent, .anchor = .top_left, .attach_point = .top_left, .offset = .{ x, (1 - lightness) * plane.size[1] - edge.size[0] / 2 }, .z = 1, .capture = false },
                        .decoration = .{ .background = edge.background },
                        .layout = .{ .sizing = .{ .width = .fixed(column_width), .height = .fixed(edge.size[0]) } },
                    });
                }
            }
        }

        fn colorHandle(self: Self, ui: *Ui, center: [2]f32, fill: zui.Color) void {
            const handle = self.widgets.style(ui, .color_handle, .idle);
            const side = handle.size[0];
            const effects: Ui.Effects = .{ .shadow = handle.shadow };
            ui.box(.{
                .floating = .{ .attach_to = .parent, .anchor = .top_left, .attach_point = .top_left, .offset = .{ center[0] - side / 2, center[1] - side / 2 }, .z = 2, .capture = false },
                .decoration = .{ .background = contextColor(fill), .border = handle.border, .corner_radius = .all(side / 2) },
                .effects = if (handle.shadow != null) &effects else null,
                .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) } },
            });
        }

        const StripKind = enum { hue, alpha };

        fn colorStrip(self: Self, ui: *Ui, strip_id: zui.Id, comptime part: zui_widgets.Part, width: f32, picked: zui_color.Oklch, kind: StripKind) void {
            const look = self.widgets.style(ui, part, ui.widgetState(strip_id));
            const track_height = look.size[1];
            const mirrored = ui.mirrored();
            ui.open(.{
                .id = strip_id,
                .focusable = true,
                .interactive = true,
                .cursor = .pointer,
                .semantics = .{
                    .role = .slider,
                    .label = if (kind == .hue) "Hue" else "Opacity",
                    .value = .{ .range = if (kind == .hue) .{ .value = picked.hue_degrees, .min = 0, .max = 360, .step = hue_key_step } else .{ .value = picked.alpha, .min = 0, .max = 1, .step = alpha_key_step } },
                },
                .decoration = .{ .border = if (focusShown(ui, strip_id)) look.focus_ring else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .layout = .{ .sizing = .{ .width = .fixed(width), .height = .fixed(@max(look.size[0], track_height)) }, .child_alignment = .{ .y = .center } },
            });
            ui.open(.{
                .decoration = .{ .background = look.background, .border = look.border, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .clip = .both,
                .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .grow, .height = .fixed(track_height) } },
            });
            switch (kind) {
                .hue => for (0..hue_segments) |segment| {
                    const from_hue = @as(f32, @floatFromInt(segment)) * 360 / hue_segments;
                    const to_hue = from_hue + 360 / @as(f32, hue_segments);
                    const from = inGamut(.{ .lightness = hue_strip_lightness, .chroma = hue_strip_chroma, .hue_degrees = if (mirrored) to_hue else from_hue });
                    const to = inGamut(.{ .lightness = hue_strip_lightness, .chroma = hue_strip_chroma, .hue_degrees = if (mirrored) from_hue else to_hue });
                    const effects: Ui.Effects = .{ .gradient = .{ .from = contextColor(from), .to = contextColor(to) } };
                    ui.box(.{ .effects = &effects, .layout = .{ .sizing = .grow_both } });
                },
                .alpha => {
                    self.checkerboard(ui, width, track_height);
                    var clear = inGamut(picked);
                    clear.a = 0;
                    var solid = clear;
                    solid.a = 255;
                    const effects: Ui.Effects = .{ .gradient = .{ .from = contextColor(if (mirrored) solid else clear), .to = contextColor(if (mirrored) clear else solid) } };
                    ui.box(.{
                        .floating = .{ .attach_to = .parent, .anchor = .top_left, .attach_point = .top_left, .z = 0, .capture = false },
                        .effects = &effects,
                        .layout = .{ .sizing = .{ .width = .fixed(width), .height = .fixed(track_height) } },
                    });
                },
            }
            ui.close();
            const along = if (kind == .hue) picked.hue_degrees / 360 else picked.alpha;
            var fill = if (kind == .hue) inGamut(.{ .lightness = hue_strip_lightness, .chroma = hue_strip_chroma, .hue_degrees = picked.hue_degrees }) else inGamut(picked);
            fill.a = 255;
            self.colorHandle(ui, .{ along * width, @max(look.size[0], track_height) / 2 }, fill);
            ui.close();
        }

        fn checkerboard(self: Self, ui: *Ui, width: f32, height: f32) void {
            const checker = self.widgets.style(ui, .color_checker, .idle);
            const side = @max(checker.size[0], 1);
            const columns: usize = @intFromFloat(@ceil(width / side));
            const rows: usize = @intFromFloat(@ceil(height / side));
            for (0..rows) |row| for (0..columns) |column| {
                if ((row + column) % 2 != 0) continue;
                ui.box(.{
                    .floating = .{ .attach_to = .parent, .anchor = .top_left, .attach_point = .top_left, .offset = .{ @as(f32, @floatFromInt(column)) * side, @as(f32, @floatFromInt(row)) * side }, .z = 0, .capture = false },
                    .decoration = .{ .background = checker.background },
                    .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) } },
                });
            };
        }

        fn colorSwatches(self: Self, ui: *Ui, id: zui.Id, swatches: []const zui.Color, given: zui.Color, width: f32) void {
            const look = self.widgets.style(ui, .color_swatch, .idle);
            ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .fixed(width) }, .child_gap = look.gap } });
            for (swatches, 0..) |swatch, index| {
                const swatch_id = id.indexedChild("swatch", index);
                const selected = swatch.eql(given);
                const swatch_look = self.widgets.style(ui, if (selected) .color_swatch_selected else .color_swatch, ui.widgetState(swatch_id));
                var hex_buffer: [hex_capacity]u8 = undefined;
                ui.box(.{
                    .id = swatch_id,
                    .focusable = true,
                    .cursor = .pointer,
                    .semantics = .{ .role = .button, .label = hexText(swatch, &hex_buffer), .state = .{ .selected = selected } },
                    .decoration = .{
                        .background = contextColor(swatch),
                        .border = if (focusShown(ui, swatch_id)) swatch_look.focus_ring else swatch_look.border,
                        .corner_radius = swatch_look.corner_radius,
                        .corner_shape = swatch_look.corner_shape,
                    },
                    .layout = .{ .sizing = .{ .width = .fixed(swatch_look.size[0]), .height = .fixed(swatch_look.size[1]) } },
                });
            }
            ui.close();
        }

        /// The color typed into either field, once it reads as one.
        fn colorFields(self: Self, ui: *Ui, id: zui.Id, given: zui.Color, picked: zui_color.Oklch, width: f32) ?zui.Color {
            var hex_buffer: [hex_capacity]u8 = undefined;
            var oklch_buffer: [field_capacity]u8 = undefined;
            const gap = self.widgets.style(ui, .color_swatch, .idle).gap;
            ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .fixed(width) }, .child_gap = gap } });
            defer ui.close();
            var typed: ?zui.Color = null;
            if (self.heldField(ui, id.child("hex"), hexText(given, &hex_buffer), .{ .label = "Hex", .placeholder = "#rrggbb", .width = .{ .rule = .grow_from_min, .amount = 2, .min = 0 } })) |text| {
                if (parseHex(text)) |parsed| typed = parsed;
            }
            if (self.heldField(ui, id.child("oklch"), oklchText(picked, &oklch_buffer), .{ .label = "OKLCH", .placeholder = "L C H", .width = .{ .rule = .grow_from_min, .amount = 3, .min = 0 } })) |text| {
                if (parseOklch(text, picked.alpha)) |parsed| typed = inGamut(parsed);
            }
            return typed;
        }

        const HeldText = struct { bytes: [field_capacity]u8, len: u8 };

        /// Shows `shown` while not focused; returns what it holds after an edit.
        fn heldField(self: Self, ui: *Ui, id: zui.Id, shown: []const u8, options: Widgets.TextFieldOptions) ?[]const u8 {
            const held = ui.state(id.child("text"), HeldText);
            var text: EditableText = .{ .buffer = &held.bytes, .len = held.len };
            if (!ui.focused(id)) text.set(shown);
            const result = self.widgets.textField(ui, id, &text, options);
            held.len = @intCast(text.len);
            return if (result.changed or result.submitted) text.slice() else null;
        }

        pub const CalendarOptions = struct {
            /// From a first choice to a second; null chooses a single day.
            range: ?*DateRange = null,
            /// Marked as `today_mark` says, over a chosen day or a range's band too.
            today: ?Date = null,
            today_mark: TodayMark = .{},
            /// Days before it cannot be chosen.
            earliest: ?Date = null,
            /// Days after it cannot be chosen.
            latest: ?Date = null,
            names: *const DateNames = &english_date_names,
            /// Empty: the month shown.
            label: []const u8 = "",
            /// How the days between a range's ends are drawn.
            range_band: RangeBand = .{},
            /// A row under the heading of buttons that show today, the chosen day and a range's ends, each only while out of view; its height is kept whichever show.
            jump_buttons: bool = true,
        };

        const CalendarView = enum { days, months, years };

        fn insetCorners(radius: zui.CornerRadius, inset: f32) zui.CornerRadius {
            return .{
                .top_left = @max(0, radius.top_left - inset),
                .top_right = @max(0, radius.top_right - inset),
                .bottom_left = @max(0, radius.bottom_left - inset),
                .bottom_right = @max(0, radius.bottom_right - inset),
            };
        }

        const CalendarJump = enum {
            today,
            chosen_day,
            range_start,
            range_end,

            fn buttonId(comptime jump: CalendarJump, calendar_id: zui.Id) zui.Id {
                return calendar_id.child("jump_" ++ @tagName(jump));
            }

            fn word(jump: CalendarJump, names: *const DateNames) []const u8 {
                return switch (jump) {
                    .today => names.show_today,
                    .chosen_day => names.show_chosen_day,
                    .range_start => names.show_range_start,
                    .range_end => names.show_range_end,
                };
            }
        };

        const CalendarState = struct {
            shown_month_since_year_zero: i64,
            keyboard_day_number: i64,
            given_day_number: i64,
            /// A range's start is chosen and its end comes next.
            choosing_end: bool,
            started: bool,
            view: CalendarView = .days,
            /// A month's index in the year, or a year, whichever the open picker shows.
            picker_cursor: i64 = 0,
            years_page_start: i64 = 0,
            typed_year: i64 = 0,
            typed_year_digits: u8 = 0,
        };

        /// A month of days in weeks under the weekdays' names, with buttons to
        /// the months either side. The heading's month and year are buttons
        /// that open a grid of the twelve months and a grid of years in
        /// pages, which a choice closes; typing digits in the years' grid
        /// goes to that year. Returns whether a day was chosen; `date` is the
        /// last one chosen.
        ///
        /// ```zig
        /// if (data.calendar(ui, .of("voyage.dates"), &app.last_chosen, .{ .range = &app.voyage, .today = app.today })) app.replan();
        /// ```
        pub fn calendar(self: Self, ui: *Ui, id: zui.Id, date: *Date, options: CalendarOptions) bool {
            const state = ui.state(id, CalendarState);
            const grid_id = id.child("grid");
            const given = date.dayNumber();
            if (!state.started or given != state.given_day_number) {
                state.* = .{ .shown_month_since_year_zero = monthsSinceYearZero(date.*), .keyboard_day_number = given, .given_day_number = given, .choosing_end = state.started and state.choosing_end, .started = true };
            }
            var chosen: ?i64 = null;
            const previous_clicked = ui.clicked(id.child("previous"));
            const next_clicked = ui.clicked(id.child("next"));
            if (ui.clicked(id.child("month_button"))) togglePicker(ui, id, state, .months);
            if (ui.clicked(id.child("year_button"))) togglePicker(ui, id, state, .years);
            inline for (comptime std.enums.values(CalendarJump)) |jump| {
                if (calendarJumpTarget(jump, date.*, state, options)) |target| {
                    if (ui.clicked(jump.buttonId(id))) showDay(ui, id, state, target);
                }
            }
            switch (state.view) {
                .days => {
                    const first_shown = firstShownDay(state.shown_month_since_year_zero, options.names.first_weekday);
                    for (0..calendar_days_shown) |cell| {
                        const day = first_shown + @as(i64, @intCast(cell));
                        if (!ui.clicked(id.indexedChild("day", cell)) or !isChoosable(day, options)) continue;
                        chosen = day;
                        state.keyboard_day_number = day;
                        ui.requestFocus(grid_id);
                    }
                    if (previous_clicked) moveShownMonth(state, -1, options);
                    if (next_clicked) moveShownMonth(state, 1, options);
                    if (ui.focused(grid_id)) calendarKeys(ui, state, options, &chosen);
                },
                .months, .years => calendarPickerInput(ui, id, state, options, previous_clicked, next_clicked),
            }
            if (chosen) |day| chooseDay(state, date, day, options);

            self.calendarMonth(ui, id, date.*, state, options);
            return chosen != null;
        }

        fn calendarKeys(ui: *Ui, state: *CalendarState, options: CalendarOptions, chosen: *?i64) void {
            const forward: i64 = if (ui.mirrored()) -1 else 1;
            for (ui.keyEvents()) |key_event| {
                const cursor = Date.fromDayNumber(state.keyboard_day_number);
                const column: i64 = weekColumn(cursor.weekday(), options.names.first_weekday);
                const years: i32 = if (key_event.modifiers.shift) 12 else 1;
                state.keyboard_day_number = switch (key_event.key) {
                    .right => state.keyboard_day_number + forward,
                    .left => state.keyboard_day_number - forward,
                    .down => state.keyboard_day_number + 7,
                    .up => state.keyboard_day_number - 7,
                    .home => state.keyboard_day_number - column,
                    .end => state.keyboard_day_number + 6 - column,
                    .page_down => cursor.addMonths(years).dayNumber(),
                    .page_up => cursor.addMonths(-years).dayNumber(),
                    .enter, .numpad_enter, .space => {
                        if (isChoosable(state.keyboard_day_number, options)) chosen.* = state.keyboard_day_number;
                        continue;
                    },
                    else => continue,
                };
                state.keyboard_day_number = clampedDay(state.keyboard_day_number, options);
                state.shown_month_since_year_zero = monthsSinceYearZero(Date.fromDayNumber(state.keyboard_day_number));
            }
        }

        fn moveShownMonth(state: *CalendarState, months: i32, options: CalendarOptions) void {
            state.shown_month_since_year_zero += months;
            state.keyboard_day_number = clampedDay(Date.fromDayNumber(state.keyboard_day_number).addMonths(months).dayNumber(), options);
        }

        fn showMonth(state: *CalendarState, months_since_year_zero: i64, options: CalendarOptions) void {
            const moved = std.math.clamp(months_since_year_zero - state.shown_month_since_year_zero, std.math.minInt(i32), std.math.maxInt(i32));
            const day = Date.fromDayNumber(state.keyboard_day_number).addMonths(@intCast(moved)).dayNumber();
            state.keyboard_day_number = clampedDay(day, options);
            state.shown_month_since_year_zero = monthsSinceYearZero(Date.fromDayNumber(state.keyboard_day_number));
        }

        /// The day a jump button shows the month of, or null while the button is hidden.
        fn calendarJumpTarget(jump: CalendarJump, date: Date, state: *const CalendarState, options: CalendarOptions) ?Date {
            if (!options.jump_buttons) return null;
            const target: Date = switch (jump) {
                .today => options.today orelse return null,
                .chosen_day => if (options.range == null) date else return null,
                .range_start => (options.range orelse return null).start,
                .range_end => blk: {
                    const range = options.range orelse return null;
                    if (monthsSinceYearZero(range.end) == monthsSinceYearZero(range.start)) return null;
                    break :blk range.end;
                },
            };
            if (monthsSinceYearZero(target) == state.shown_month_since_year_zero) return null;
            return if (isChoosable(target.dayNumber(), options)) target else null;
        }

        fn showDay(ui: *Ui, id: zui.Id, state: *CalendarState, target: Date) void {
            closePicker(ui, id, state);
            state.keyboard_day_number = target.dayNumber();
            state.shown_month_since_year_zero = monthsSinceYearZero(target);
        }

        fn togglePicker(ui: *Ui, id: zui.Id, state: *CalendarState, view: CalendarView) void {
            if (state.view == view) return closePicker(ui, id, state);
            const shown = monthStart(state.shown_month_since_year_zero);
            state.view = view;
            state.picker_cursor = if (view == .months) shown.month - 1 else shown.year;
            state.years_page_start = @as(i64, shown.year) - calendar_years_before_shown;
            state.typed_year_digits = 0;
            ui.requestFocus(pickerId(id, view));
        }

        fn closePicker(ui: *Ui, id: zui.Id, state: *CalendarState) void {
            state.view = .days;
            ui.requestFocus(id.child("grid"));
        }

        fn pickerId(id: zui.Id, view: CalendarView) zui.Id {
            return switch (view) {
                .months => id.child("month_picker"),
                .years => id.child("year_picker"),
                .days => unreachable,
            };
        }

        fn pickerCellId(id: zui.Id, view: CalendarView, cell: usize) zui.Id {
            return switch (view) {
                .months => id.indexedChild("month", cell),
                .years => id.indexedChild("year", cell),
                .days => unreachable,
            };
        }

        fn pickerColumns(view: CalendarView) i64 {
            return if (view == .months) 3 else 4;
        }

        fn pickerValue(state: *const CalendarState, cell: usize) i64 {
            return if (state.view == .months) @intCast(cell) else state.years_page_start + @as(i64, @intCast(cell));
        }

        fn yearBounds(options: CalendarOptions) [2]i64 {
            const least: i64 = if (options.earliest) |earliest| earliest.year else -calendar_year_limit;
            const most: i64 = if (options.latest) |latest| latest.year else calendar_year_limit;
            return .{ std.math.clamp(least, -calendar_year_limit, calendar_year_limit), std.math.clamp(most, -calendar_year_limit, calendar_year_limit) };
        }

        fn isPickerValueChoosable(state: *const CalendarState, options: CalendarOptions, value: i64) bool {
            const least_year, const most_year = yearBounds(options);
            if (state.view == .years) return value >= least_year and value <= most_year;
            const month = @as(i64, monthStart(state.shown_month_since_year_zero).year) * 12 + value;
            const first_day = monthStart(month).dayNumber();
            const last_day = monthStart(month + 1).dayNumber() - 1;
            const nearest = clampedDay(first_day, options);
            return nearest >= first_day and nearest <= last_day and isChoosable(nearest, options);
        }

        fn calendarPickerInput(ui: *Ui, id: zui.Id, state: *CalendarState, options: CalendarOptions, previous_clicked: bool, next_clicked: bool) void {
            const years = state.view == .years;
            const picker_id = pickerId(id, state.view);
            const columns = pickerColumns(state.view);
            const least_year, const most_year = yearBounds(options);
            var picked: ?i64 = null;
            if (previous_clicked or next_clicked) {
                const direction: i64 = if (next_clicked) 1 else -1;
                if (years) {
                    state.years_page_start += direction * calendar_picker_cells;
                    state.picker_cursor += direction * calendar_picker_cells;
                } else showMonth(state, state.shown_month_since_year_zero + direction * 12, options);
            }
            for (0..calendar_picker_cells) |cell| {
                const value = pickerValue(state, cell);
                if (ui.clicked(pickerCellId(id, state.view, cell)) and isPickerValueChoosable(state, options, value)) picked = value;
            }
            if (ui.focused(picker_id)) {
                const forward: i64 = if (ui.mirrored()) -1 else 1;
                for (ui.keyEvents()) |key_event| {
                    const cursor = state.picker_cursor;
                    const row_start = if (years) state.years_page_start + @divFloor(cursor - state.years_page_start, columns) * columns else @divFloor(cursor, columns) * columns;
                    switch (key_event.key) {
                        .right => state.picker_cursor = cursor + forward,
                        .left => state.picker_cursor = cursor - forward,
                        .down => state.picker_cursor = cursor + columns,
                        .up => state.picker_cursor = cursor - columns,
                        .home => state.picker_cursor = row_start,
                        .end => state.picker_cursor = row_start + columns - 1,
                        .page_down, .page_up => {
                            const direction: i64 = if (key_event.key == .page_down) 1 else -1;
                            if (years) {
                                state.picker_cursor = cursor + direction * calendar_picker_cells;
                            } else showMonth(state, state.shown_month_since_year_zero + direction * 12, options);
                        },
                        .enter, .numpad_enter, .space => {
                            if (isPickerValueChoosable(state, options, cursor)) picked = cursor;
                            break;
                        },
                        .escape => return closePicker(ui, id, state),
                        else => continue,
                    }
                    state.typed_year_digits = 0;
                    state.picker_cursor = if (years) std.math.clamp(state.picker_cursor, least_year, most_year) else std.math.clamp(state.picker_cursor, 0, 11);
                }
                if (years) for (ui.typedText()) |byte| {
                    if (byte < '0' or byte > '9') continue;
                    const start_over = state.typed_year_digits >= calendar_year_digits;
                    state.typed_year = if (start_over) byte - '0' else state.typed_year * 10 + (byte - '0');
                    state.typed_year_digits = if (start_over) 1 else state.typed_year_digits + 1;
                    state.picker_cursor = std.math.clamp(state.typed_year, least_year, most_year);
                };
            }
            if (years) {
                state.picker_cursor = std.math.clamp(state.picker_cursor, least_year, most_year);
                state.years_page_start += @divFloor(state.picker_cursor - state.years_page_start, calendar_picker_cells) * calendar_picker_cells;
            }
            const value = picked orelse return;
            const shown_year: i64 = monthStart(state.shown_month_since_year_zero).year;
            showMonth(state, if (years) state.shown_month_since_year_zero + (value - shown_year) * 12 else shown_year * 12 + value, options);
            closePicker(ui, id, state);
        }

        fn chooseDay(state: *CalendarState, date: *Date, day: i64, options: CalendarOptions) void {
            const picked = Date.fromDayNumber(day);
            date.* = picked;
            state.given_day_number = day;
            state.shown_month_since_year_zero = monthsSinceYearZero(picked);
            const range = options.range orelse return;
            if (rangeEndMovedBy(range.*, day)) |moved| {
                switch (moved) {
                    .start => range.start = picked,
                    .end => range.end = picked,
                }
                return;
            }
            if (!state.choosing_end) {
                range.* = .{ .start = picked, .end = picked };
            } else if (day < range.start.dayNumber()) {
                const first_chosen = range.start;
                range.* = .{ .start = picked, .end = first_chosen };
            } else range.end = picked;
            state.choosing_end = !state.choosing_end;
        }

        const RangeEnd = enum { start, end };

        /// The end a click on `day` moves when it lies inside the range:
        /// the nearer, and the end when both are as near.
        fn rangeEndMovedBy(range: DateRange, day: i64) ?RangeEnd {
            const start = range.start.dayNumber();
            const end = range.end.dayNumber();
            if (day <= start or day >= end) return null;
            return if (day - start < end - day) .start else .end;
        }

        fn rangeEndDimmed(ui: *Ui, id: zui.Id, first_shown: i64, options: CalendarOptions) ?i64 {
            const range = options.range orelse return null;
            for (0..calendar_days_shown) |cell| {
                const day = first_shown + @as(i64, @intCast(cell));
                if (!ui.hovered(id.indexedChild("day", cell)) or !isChoosable(day, options)) continue;
                const moved = rangeEndMovedBy(range.*, day) orelse return null;
                return switch (moved) {
                    .start => range.start.dayNumber(),
                    .end => range.end.dayNumber(),
                };
            }
            return null;
        }

        fn calendarMonth(self: Self, ui: *Ui, id: zui.Id, date: Date, state: *const CalendarState, options: CalendarOptions) void {
            const names = options.names;
            const header = self.widgets.style(ui, .calendar_header, .idle);
            const side = self.widgets.style(ui, .calendar_day, .idle).size[0];
            const shown = monthStart(state.shown_month_since_year_zero);
            var title_buffer: [cell_text_capacity]u8 = undefined;
            const title = std.fmt.bufPrint(&title_buffer, "{s} {d}", .{ names.months[shown.month - 1], shown.year }) catch "";
            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = if (options.label.len != 0) options.label else title }, .layout = .{ .direction = .top_to_bottom, .child_gap = header.gap } });
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(side * 7) }, .child_gap = header.gap, .child_alignment = .{ .y = .center } } });
            ui.open(.{ .clip = .horizontal, .layout = .{ .sizing = .{ .width = .grow } } });
            var year_buffer: [12]u8 = undefined;
            self.calendarHeadingButton(ui, id.child("month_button"), names.months[shown.month - 1], names.choose_month, state.view == .months);
            self.calendarHeadingButton(ui, id.child("year_button"), std.fmt.bufPrint(&year_buffer, "{d}", .{shown.year}) catch "", names.choose_year, state.view == .years);
            ui.close();
            const previous_label, const next_label = switch (state.view) {
                .days => .{ names.previous_month, names.next_month },
                .months => .{ names.previous_year, names.next_year },
                .years => .{ names.previous_years, names.next_years },
            };
            const mirrored = ui.mirrored();
            self.calendarNavigation(ui, id.child("previous"), .calendar_previous, if (mirrored) .chevron_right else .chevron_left, previous_label);
            self.calendarNavigation(ui, id.child("next"), .calendar_next, if (mirrored) .chevron_left else .chevron_right, next_label);
            ui.close();
            if (options.jump_buttons) self.calendarJumps(ui, id, date, state, options, side);

            const weekday_look = self.widgets.style(ui, .calendar_weekday, .idle);
            if (state.view != .days) {
                self.calendarPicker(ui, id, state, options, side, weekday_look.size[1] + header.gap + side * calendar_weeks_shown);
                ui.close();
                return;
            }
            ui.open(.{ .layout = .{ .direction = .left_to_right } });
            for (0..7) |column| {
                const weekday = (@intFromEnum(names.first_weekday) + column) % 7;
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(weekday_look.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } } });
                centeredText(ui, names.weekdays_short[weekday], singleLine(weekday_look.text), .both);
                ui.close();
            }
            ui.close();

            const grid_id = id.child("grid");
            ui.open(.{
                .id = grid_id,
                .focusable = true,
                .semantics = .{ .role = .list_box, .label = title },
                .layout = .{ .direction = .top_to_bottom },
            });
            const keyboard_on_days = ui.focused(grid_id) and ui.focusVisible();
            const first_shown = firstShownDay(state.shown_month_since_year_zero, names.first_weekday);
            const dimmed_end = rangeEndDimmed(ui, id, first_shown, options);
            for (0..calendar_weeks_shown) |week| {
                ui.open(.{ .layout = .{ .direction = .left_to_right } });
                const week_start = first_shown + @as(i64, @intCast(week * 7));
                if (options.range) |range| self.rangeBand(ui, id.indexedChild("band", week), range.*, week_start, options.range_band, side);
                for (0..7) |column| {
                    const cell = week * 7 + column;
                    const day = first_shown + @as(i64, @intCast(cell));
                    self.calendarDay(ui, id.indexedChild("day", cell), day, date, state, options, side, keyboard_on_days and day == state.keyboard_day_number, dimmed_end == day);
                }
                ui.close();
            }
            ui.close();
            ui.close();
        }

        fn calendarJumps(self: Self, ui: *Ui, id: zui.Id, date: Date, state: *const CalendarState, options: CalendarOptions, side: f32) void {
            const header = self.widgets.style(ui, .calendar_header, .idle);
            const row_height = self.widgets.style(ui, .calendar_previous, .idle).size[1];
            ui.open(.{ .clip = .horizontal, .layout = .{ .sizing = .{ .width = .fixed(side * 7), .height = .fixed(row_height) }, .child_gap = header.gap, .child_alignment = .{ .y = .center } } });
            inline for (comptime std.enums.values(CalendarJump)) |jump| {
                if (calendarJumpTarget(jump, date, state, options)) |target| {
                    var iso_buffer: [iso_date_text_capacity]u8 = undefined;
                    const word = jump.word(options.names);
                    const button_id = jump.buttonId(id);
                    const look = self.widgets.style(ui, .calendar_previous, ui.widgetState(button_id));
                    ui.open(.{
                        .id = button_id,
                        .focusable = true,
                        .cursor = .pointer,
                        .semantics = .{ .role = .button, .label = word, .value = .{ .text = target.isoText(&iso_buffer) } },
                        .decoration = decorationOf(Ui, look, focusShown(ui, button_id)),
                        .layout = .{ .sizing = .{ .height = .fixed(row_height) }, .padding = .{ .left = header.gap, .right = header.gap }, .child_alignment = .{ .x = .center, .y = .center } },
                    });
                    centeredText(ui, word, singleLine(look.text), .both);
                    ui.close();
                }
            }
            ui.close();
        }

        fn calendarHeadingButton(self: Self, ui: *Ui, button_id: zui.Id, text: []const u8, label: []const u8, expanded: bool) void {
            const header = self.widgets.style(ui, .calendar_header, .idle);
            const look = self.widgets.style(ui, .calendar_previous, ui.widgetState(button_id));
            ui.open(.{
                .id = button_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = label, .value = .{ .text = text }, .state = .{ .expanded = .of(expanded) } },
                .decoration = decorationOf(Ui, look, focusShown(ui, button_id)),
                .layout = .{ .sizing = .{ .height = .fixed(look.size[1]) }, .padding = .{ .left = header.gap, .right = header.gap }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            centeredText(ui, text, singleLine(header.text), .both);
            ui.close();
        }

        fn calendarPicker(self: Self, ui: *Ui, id: zui.Id, state: *const CalendarState, options: CalendarOptions, side: f32, height: f32) void {
            const names = options.names;
            const view = state.view;
            const picker_id = pickerId(id, view);
            const columns: usize = @intCast(pickerColumns(view));
            const rows = calendar_picker_cells / columns;
            const shown = monthStart(state.shown_month_since_year_zero);
            const keyboard_on_cells = ui.focused(picker_id) and ui.focusVisible();
            ui.open(.{
                .id = picker_id,
                .focusable = true,
                .semantics = .{ .role = .list_box, .label = if (view == .months) names.choose_month else names.choose_year },
                .layout = .{ .direction = .top_to_bottom },
            });
            for (0..rows) |row| {
                ui.open(.{ .layout = .{ .direction = .left_to_right } });
                for (0..columns) |column| {
                    const cell = row * columns + column;
                    const value = pickerValue(state, cell);
                    var year_buffer: [12]u8 = undefined;
                    const text = if (view == .months) names.months[cell] else std.fmt.bufPrint(&year_buffer, "{d}", .{value}) catch "";
                    const shown_value: i64 = if (view == .months) shown.month - 1 else shown.year;
                    const is_today = if (options.today) |today| (if (view == .months) today.year == shown.year and today.month - 1 == value else today.year == value) else false;
                    const part: zui_widgets.Part = if (value == shown_value) .calendar_day_selected else if (is_today) .calendar_today else .calendar_day;
                    const choosable = isPickerValueChoosable(state, options, value);
                    const cell_id = pickerCellId(id, view, cell);
                    const look = self.widgets.style(ui, part, if (choosable) ui.widgetState(cell_id) else .disabled);
                    ui.open(.{
                        .id = cell_id,
                        .interactive = choosable,
                        .disabled = !choosable,
                        .cursor = if (choosable) .pointer else null,
                        .semantics = .{ .role = .option, .label = text, .state = .{ .selected = value == shown_value } },
                        .decoration = if (value == shown_value) decorationOfSelected(Ui, look, self.widgets.style(ui, .calendar_day, .idle), keyboard_on_cells and value == state.picker_cursor) else decorationOf(Ui, look, keyboard_on_cells and value == state.picker_cursor),
                        .layout = .{ .sizing = .{ .width = .fixed(side * 7 / @as(f32, @floatFromInt(columns))), .height = .fixed(height / @as(f32, @floatFromInt(rows))) }, .child_alignment = .{ .x = .center, .y = .center } },
                    });
                    centeredText(ui, text, singleLine(look.text), .both);
                    ui.close();
                }
                ui.close();
            }
            ui.close();
        }

        fn calendarNavigation(self: Self, ui: *Ui, button_id: zui.Id, comptime part: zui_widgets.Part, icon: zui.design.Icon, label: []const u8) void {
            const look = self.widgets.style(ui, part, ui.widgetState(button_id));
            ui.open(.{
                .id = button_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = label },
                .decoration = decorationOf(Ui, look, focusShown(ui, button_id)),
                .layout = .{ .sizing = .{ .width = .fixed(look.size[1]), .height = .fixed(look.size[1]) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            self.widgets.icon(ui, icon, look);
            ui.close();
            self.widgets.tooltip(ui, button_id, label, .{});
        }

        fn calendarDay(self: Self, ui: *Ui, day_id: zui.Id, day: i64, date: Date, state: *const CalendarState, options: CalendarOptions, side: f32, keyboard_here: bool, dimmed: bool) void {
            const shown = Date.fromDayNumber(day);
            const in_month = monthsSinceYearZero(shown) == state.shown_month_since_year_zero;
            const choosable = isChoosable(day, options);
            const is_today = if (options.today) |today| today.dayNumber() == day else false;
            const range_ends, const in_range = if (options.range) |range| .{
                day == range.start.dayNumber() or day == range.end.dayNumber(),
                day > range.start.dayNumber() and day < range.end.dayNumber(),
            } else .{ day == date.dayNumber(), false };
            const part: zui_widgets.Part = if (range_ends) .calendar_day_selected else if (in_range) .calendar_day_in_range else if (in_month or is_today) .calendar_day else .calendar_day_outside;
            const day_state = if (choosable) ui.widgetState(day_id) else .disabled;
            const look = self.widgets.style(ui, part, day_state);
            const pointed_in_range = in_range and (day_state == .hovered or day_state == .pressed);
            var decoration = decorationOf(Ui, if (pointed_in_range) self.widgets.style(ui, .calendar_day, day_state) else look, keyboard_here);
            if (range_ends) decoration.nested_corners = self.widgets.style(ui, .calendar_day, .idle).nested_corners;
            if (in_range and !pointed_in_range) decoration.background = null;
            if (in_range and !keyboard_here) decoration.border = null;
            if (dimmed) if (decoration.background) |fill| {
                const band_fill = self.widgets.style(ui, .calendar_day_in_range, .idle).background orelse fill;
                decoration.background = fill.mixOklab(band_fill, range_end_dimmed_share);
            };
            if (range_ends and options.range != null and options.range_band.bordered and !keyboard_here) {
                decoration.border = self.widgets.style(ui, .calendar_day_in_range, .idle).border;
            }
            const names = options.names;
            var label_buffer: [cell_text_capacity]u8 = undefined;
            var number_buffer: [4]u8 = undefined;
            ui.open(.{
                .id = day_id,
                .interactive = choosable,
                .disabled = !choosable,
                .cursor = if (choosable) .pointer else null,
                .semantics = .{
                    .role = .option,
                    .label = std.fmt.bufPrint(&label_buffer, "{s} {d} {s} {d}", .{ names.weekdays[@intFromEnum(shown.weekday())], shown.day, names.months[shown.month - 1], shown.year }) catch "",
                    .state = .{ .selected = range_ends or in_range },
                },
                .decoration = decoration,
                .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            const number = std.fmt.bufPrint(&number_buffer, "{d}", .{shown.day}) catch "";
            const number_text = if (is_today) self.calendarTodayMark(ui, look, day_state, range_ends or in_range, options.today_mark, side) else look.text;
            centeredText(ui, number, singleLine(number_text), .both);
            ui.close();
            if (is_today and options.today_mark.tooltip) self.widgets.tooltip(ui, day_id, names.today, .{});
        }

        /// Draws the mark behind the day's number and returns the text style the number takes over it.
        fn calendarTodayMark(self: Self, ui: *Ui, day_look: zui_widgets.Style(Ui), day_state: zui.WidgetState, over_chosen_or_range: bool, mark: TodayMark, side: f32) @TypeOf(day_look.text) {
            const ring_look = self.widgets.style(ui, .calendar_today, day_state);
            const filled = mark.look != .ring;
            const fill_look = if (filled) self.widgets.style(ui, .calendar_today_filled, day_state) else ring_look;
            const ring_width = if (ring_look.border) |border| border.widths.top else 0;
            const inset = ring_width + ring_look.gap;
            const inner_side = @max(0, side - 2 * inset);
            var ring: ?Ui.Border = null;
            if (mark.look != .fill) if (ring_look.border) |border| {
                ring = border;
                if (over_chosen_or_range) ring.?.color = day_look.text.color;
            };
            ui.box(.{
                .floating = .{ .anchor = .center, .attach_point = .center, .z = 0, .capture = false, .clip = .target },
                .decoration = .{
                    .background = if (filled) fill_look.background else null,
                    .border = ring,
                    .corner_radius = insetCorners(ring_look.corner_radius, inset),
                    .corner_shape = ring_look.corner_shape,
                },
                .layout = .{ .sizing = .{ .width = .fixed(inner_side), .height = .fixed(inner_side) } },
            });
            return if (filled or !over_chosen_or_range) fill_look.text else day_look.text;
        }

        /// One band behind a week's days in the range, from the start's
        /// center or the row's edge to the end's center or the row's edge,
        /// in pieces laid side by side so no gap opens between them.
        fn rangeBand(self: Self, ui: *Ui, band_id: zui.Id, range: DateRange, week_start: i64, band: RangeBand, side: f32) void {
            const first = @min(range.start.dayNumber(), range.end.dayNumber());
            const last = @max(range.start.dayNumber(), range.end.dayNumber());
            const week_end = week_start + 7;
            if (first == last or last < week_start or first >= week_end) return;
            const continues_before = first < week_start;
            const continues_after = last >= week_end;
            const start_column: f32 = if (continues_before) 0 else @as(f32, @floatFromInt(first - week_start)) + 0.5;
            const end_column: f32 = if (continues_after) 7 else @as(f32, @floatFromInt(last - week_start)) + 0.5;
            const look = self.widgets.style(ui, .calendar_day_in_range, .idle);
            const fill = look.background orelse return;
            const height_share = std.math.clamp(band.height, range_band_least_height, 1);
            const pieces: BandPieces = .{
                .height = .percent(height_share),
                .radius = height_share * side / 2,
                .outline = if (band.bordered) if (look.border) |border| .{ .color = border.color, .widths = .{ .top = border.widths.top, .bottom = border.widths.bottom } } else null else null,
                .mirrored = ui.mirrored(),
            };
            const edge_columns = @min(range_band_edge_columns, (end_column - start_column) / 2);
            const end_fill = self.widgets.style(ui, .calendar_day_selected, .idle).background orelse fill;
            ui.open(.{
                .id = band_id,
                .floating = .{ .z = 0, .capture = false, .clip = .target },
                .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .percent(1), .height = .percent(1) }, .child_alignment = .{ .y = .center } },
            });
            defer ui.close();
            if (start_column > 0) ui.box(.{ .layout = .{ .sizing = .{ .width = .percent(start_column / 7) } } });
            pieces.edge(ui, edge_columns, .start, continues_before, band, fill, end_fill);
            pieces.solid(ui, end_column - start_column - 2 * edge_columns, fill, pieces.outline, .zero);
            pieces.edge(ui, edge_columns, .end, continues_after, band, fill, end_fill);
        }

        const BandSide = enum { start, end };

        const BandPieces = struct {
            height: zui.Sizing,
            radius: f32,
            outline: ?Ui.Border,
            mirrored: bool,

            fn edge(pieces: BandPieces, ui: *Ui, columns: f32, side: BandSide, continues: bool, band: RangeBand, fill: Ui.Color, end_fill: Ui.Color) void {
                const outer_color = if (continues) faded(fill, 0) else end_fill;
                const from, const to = if (side == .start) .{ outer_color, fill } else .{ fill, outer_color };
                if (!continues) {
                    if (band.blend_ends) pieces.ramp(ui, columns, from, to, pieces.outline) else pieces.solid(ui, columns, fill, pieces.outline, .zero);
                    return;
                }
                switch (band.across_rows) {
                    .fade => pieces.ramp(ui, columns, from, to, null),
                    .short_fade => {
                        const faded_columns = columns * range_band_short_fade_share;
                        if (side == .end) pieces.ramp(ui, faded_columns, from, to, null);
                        pieces.gap(ui, columns - faded_columns);
                        if (side == .start) pieces.ramp(ui, faded_columns, from, to, null);
                    },
                    .square => pieces.solid(ui, columns, fill, pieces.outline, .zero),
                    .round => {
                        const outer_is_left = (side == .start) != pieces.mirrored;
                        const r = pieces.radius;
                        const corners: zui.CornerRadius = if (outer_is_left) .{ .top_left = r, .bottom_left = r } else .{ .top_right = r, .bottom_right = r };
                        var rounded_outline = pieces.outline;
                        if (rounded_outline) |*outline| {
                            if (outer_is_left) outline.widths.left = outline.widths.top else outline.widths.right = outline.widths.top;
                        }
                        pieces.solid(ui, columns, fill, rounded_outline, corners);
                    },
                }
            }

            fn gap(pieces: BandPieces, ui: *Ui, columns: f32) void {
                if (columns <= 0) return;
                ui.box(.{ .layout = .{ .sizing = .{ .width = .percent(columns / 7), .height = pieces.height } } });
            }

            fn solid(pieces: BandPieces, ui: *Ui, columns: f32, color: Ui.Color, outline: ?Ui.Border, corners: zui.CornerRadius) void {
                if (columns <= 0) return;
                ui.box(.{
                    .decoration = .{ .background = color, .border = outline, .corner_radius = corners },
                    .layout = .{ .sizing = .{ .width = .percent(columns / 7), .height = pieces.height } },
                });
            }

            /// From `from` at the piece's start to `to` at its end, in reading
            /// order: a gradient where the context draws one, else steps.
            fn ramp(pieces: BandPieces, ui: *Ui, columns: f32, from: Ui.Color, to: Ui.Color, outline: ?Ui.Border) void {
                if (columns <= 0) return;
                if (comptime Ui.RenderCommand.commands.contains(.gradient)) {
                    const left, const right = if (pieces.mirrored) .{ to, from } else .{ from, to };
                    const effects: Ui.Effects = .{ .gradient = .{ .from = left, .to = right } };
                    ui.box(.{
                        .decoration = .{ .border = outline },
                        .effects = &effects,
                        .layout = .{ .sizing = .{ .width = .percent(columns / 7), .height = pieces.height } },
                    });
                    return;
                }
                for (0..range_band_ramp_steps) |step| {
                    const along = (@as(f32, @floatFromInt(step)) + 0.5) / range_band_ramp_steps;
                    pieces.solid(ui, columns / range_band_ramp_steps, from.mixOklab(to, along), outline, .zero);
                }
            }
        };

        fn isChoosable(day: i64, options: CalendarOptions) bool {
            if (options.earliest) |earliest| if (day < earliest.dayNumber()) return false;
            if (options.latest) |latest| if (day > latest.dayNumber()) return false;
            return true;
        }

        fn clampedDay(day: i64, options: CalendarOptions) i64 {
            var kept = day;
            if (options.earliest) |earliest| kept = @max(kept, earliest.dayNumber());
            if (options.latest) |latest| kept = @min(kept, latest.dayNumber());
            return kept;
        }

        pub const DatePickerOptions = struct {
            /// Marked in its calendar as `today_mark` says.
            today: ?Date = null,
            today_mark: TodayMark = .{},
            earliest: ?Date = null,
            latest: ?Date = null,
            names: *const DateNames = &english_date_names,
            label: []const u8 = "Date",
            width: zui.Sizing = .fit,
        };

        const DatePickerState = struct { open: bool, was_open: bool };

        /// A text field holding the date as "2026-11-27", with a button that
        /// opens a popover of its `calendar`. Typing a whole date, or
        /// choosing a day, sets `date` and returns true.
        ///
        /// ```zig
        /// if (data.datePicker(ui, .of("voyage.sails"), &app.sails_on, .{ .label = "Sails on" })) app.replan();
        /// ```
        pub fn datePicker(self: Self, ui: *Ui, id: zui.Id, date: *Date, options: DatePickerOptions) bool {
            const state = ui.state(id, DatePickerState);
            const field_id = id.child("field");
            const button_id = id.child("open");
            const calendar_id = id.child("calendar");
            var changed = false;
            if (ui.focused(field_id)) for (ui.keyEvents()) |key_event| {
                if (key_event.key == .down and key_event.modifiers.alt) state.open = true;
            };
            const field = self.widgets.style(ui, .text_field, .idle);
            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = options.label }, .layout = .{ .sizing = .{ .width = options.width }, .child_gap = field.gap, .child_alignment = .{ .y = .center } } });
            var iso_buffer: [iso_date_text_capacity]u8 = undefined;
            if (self.heldField(ui, field_id, date.isoText(&iso_buffer), .{ .label = options.label, .placeholder = "YYYY-MM-DD", .width = .fixed(date_field_width * ui.environment().text_scale) })) |typed| {
                if (Date.parseIso(typed)) |parsed| if (isChoosable(parsed.dayNumber(), .{ .earliest = options.earliest, .latest = options.latest }) and !parsed.eql(date.*)) {
                    date.* = parsed;
                    changed = true;
                };
            }
            self.openButton(ui, button_id, options.names.choose_date, .medium);
            ui.close();
            if (self.widgets.popover(ui, id.child("popover"), button_id, &state.open, .{ .label = options.names.choose_date })) |shown| {
                if (!state.was_open) ui.requestFocus(calendar_id.child("grid"));
                if (self.calendar(ui, calendar_id, date, .{ .today = options.today, .today_mark = options.today_mark, .earliest = options.earliest, .latest = options.latest, .names = options.names })) {
                    changed = true;
                    state.open = false;
                }
                shown.end(ui);
            }
            state.was_open = state.open;
            return changed;
        }

        pub const TimePickerOptions = struct {
            /// The list's times are this many minutes apart, and the minutes'
            /// arrows, steppers and column step by it; from 1 to 60.
            step_minutes: u8 = 15,
            label: []const u8 = "Time",
            mode: TimeEntry = .typed,
            /// How `.columns` counts the hours; `.typed` and `.steps` keep
            /// a 24-hour clock.
            hour_cycle: HourCycle = .h24,
            /// The halves of the day a 12-hour column of `.columns` names,
            /// such as a locale's `day_periods`.
            day_periods: [2][]const u8 = .{ "AM", "PM" },
            /// A clock of the time chosen beside the list, or beside the
            /// columns.
            clock: bool = false,
            /// The light of the day the time is on, which the clock follows.
            daylight: ?Daylight = null,
            day_phase_names: *const DayPhaseNames = &english_day_phase_names,
        };

        const TimePickerState = struct {
            open: bool,
            was_open: bool,
            keyboard_row: u16,
            pending_digit_plus_one: u8,
            /// The wheel's and a drag's motion over each segment, in rows,
            /// not yet a whole step.
            rows_moved: [2]f32,
        };

        const TimeSegment = enum { hour, minute };

        /// Hours and minutes taken as `options.mode` says: in two segments
        /// of a field, on a 24-hour clock, with a button that opens a list of
        /// the day's times `step_minutes` apart, and in `.steps` a button
        /// either side of each segment; or in `.columns` as sliding columns.
        /// Each takes typed digits and the arrow keys, and in a context with
        /// `Config.features.gestures` the wheel and a drag. Returns whether
        /// `time` changed.
        ///
        /// ```zig
        /// _ = data.timePicker(ui, .of("voyage.departs"), &app.departs_at, .{ .step_minutes = 30, .label = "Departs at" });
        /// _ = data.timePicker(ui, .of("voyage.arrives"), &app.arrives_at, .{ .mode = .columns, .hour_cycle = .h12, .label = "Arrives at" });
        /// ```
        pub fn timePicker(self: Self, ui: *Ui, id: zui.Id, time: *Time, options: TimePickerOptions) bool {
            const state = ui.state(id, TimePickerState);
            const step: u16 = std.math.clamp(options.step_minutes, 1, 60);
            const before = time.*;
            switch (options.mode) {
                .typed, .steps => self.timeField(ui, id, state, time, step, options),
                .columns => self.timeColumns(ui, id, state, time, step, options),
            }
            state.was_open = state.open;
            return !std.meta.eql(before, time.*);
        }

        fn timeField(self: Self, ui: *Ui, id: zui.Id, state: *TimePickerState, time: *Time, step: u16, options: TimePickerOptions) void {
            const hour_id = id.child("hour");
            const minute_id = id.child("minute");
            const button_id = id.child("open");
            if (ui.focused(hour_id)) timeSegmentKeys(ui, state, time, .hour, step, minute_id);
            if (ui.focused(minute_id)) timeSegmentKeys(ui, state, time, .minute, step, hour_id);
            if (actionSteps(ui, hour_id)) |steps| stepTime(time, .hour, step, steps);
            if (actionSteps(ui, minute_id)) |steps| stepTime(time, .minute, step, steps);
            segmentMotion(ui, state, time, .hour, step, hour_id);
            segmentMotion(ui, state, time, .minute, step, minute_id);
            const steppers = options.mode == .steps;
            if (steppers) for ([_]TimeSegment{ .hour, .minute }, [_]zui.Id{ hour_id, minute_id }) |segment, segment_id| {
                if (ui.clicked(segment_id.child("later"))) stepTime(time, segment, step, 1);
                if (ui.clicked(segment_id.child("earlier"))) stepTime(time, segment, step, -1);
            };
            if (!ui.focused(hour_id) and !ui.focused(minute_id)) state.pending_digit_plus_one = 0;

            const field = self.widgets.style(ui, .time_field, .idle);
            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = options.label }, .layout = .{ .child_gap = field.gap, .child_alignment = .{ .y = .center } } });
            ui.open(.{
                .decoration = .{ .background = field.background, .border = field.border, .corner_radius = field.corner_radius, .corner_shape = field.corner_shape },
                .layout = .{ .sizing = .{ .height = .fitBetween(field.size[1], std.math.inf(f32)) }, .padding = .{ .left = field.padding.left, .right = field.padding.right }, .child_alignment = .{ .y = .center } },
            });
            if (steppers) self.stepperButton(ui, hour_id.child("earlier"), .minus, "Earlier hour");
            self.timeSegment(ui, hour_id, "Hours", time.hour, 23, 1);
            if (steppers) self.stepperButton(ui, hour_id.child("later"), .plus, "Later hour");
            textOnBaseline(ui, ":", singleLine(self.widgets.style(ui, .time_separator, .idle).text), self.widgets.style(ui, .time_segment, .idle).text);
            if (steppers) self.stepperButton(ui, minute_id.child("earlier"), .minus, "Earlier minutes");
            self.timeSegment(ui, minute_id, "Minutes", time.minute, 59, step);
            if (steppers) self.stepperButton(ui, minute_id.child("later"), .plus, "Later minutes");
            ui.close();
            self.openButton(ui, button_id, "Choose a time", .small);
            ui.close();
            if (self.widgets.popover(ui, id.child("popover"), button_id, &state.open, .{ .label = options.label })) |shown| {
                if (options.clock) {
                    ui.open(.{ .layout = .{ .child_gap = field.gap, .child_alignment = .{ .y = .center } } });
                    self.clock(ui, id.child("clock"), time.*, .{ .label = options.label, .names = options.day_phase_names, .daylight = options.daylight });
                }
                if (self.timeList(ui, id.child("times"), state, time, step)) state.open = false;
                if (options.clock) ui.close();
                shown.end(ui);
            }
        }

        /// Moves `segment` by `steps` of its own: an hour, or `step`
        /// minutes.
        fn stepTime(time: *Time, segment: TimeSegment, step: u16, steps: i32) void {
            const unit: i32 = if (segment == .hour) 60 else step;
            time.* = .fromMinutes(@as(i32, time.minutesOfDay()) + steps * unit);
        }

        /// A segment follows the wheel and a vertical drag a step a row of
        /// its height, a later time upward, as a column does.
        fn segmentMotion(ui: *Ui, state: *TimePickerState, time: *Time, segment: TimeSegment, step: u16, segment_id: zui.Id) void {
            if (comptime !Ui.features.gestures) return;
            const moved = ui.manipulation(segment_id) orelse return;
            const rect = ui.rectOf(segment_id) orelse return;
            const rows = &state.rows_moved[@intFromEnum(segment)];
            rows.* -= moved.translation[1] / @max(rect.height, 1);
            const whole = @trunc(rows.*);
            if (whole == 0) return;
            rows.* -= whole;
            stepTime(time, segment, step, @intFromFloat(whole));
        }

        fn stepperButton(self: Self, ui: *Ui, button_id: zui.Id, icon: zui.design.Icon, label: []const u8) void {
            const state = ui.widgetState(button_id);
            const look = self.widgets.style(ui, zui_widgets.IconButtonVariant.tertiary.part(), state);
            const sign = self.widgets.style(ui, .dropdown_indicator, state);
            const side = @max(self.widgets.style(ui, .time_segment, .idle).size[1], sign.text.line_height);
            ui.open(.{
                .id = button_id,
                .interactive = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = label },
                .decoration = decorationOf(Ui, look, false),
                .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            self.widgets.icon(ui, icon, sign);
            ui.close();
        }

        fn timeColumns(self: Self, ui: *Ui, id: zui.Id, state: *TimePickerState, time: *Time, step: u16, options: TimePickerOptions) void {
            const twelve_hour = options.hour_cycle == .h12;
            const ids = [_]zui.Id{ id.child("hour"), id.child("minute"), id.child("period") };
            const shown_ids = ids[0..if (twelve_hour) 3 else 2];
            var focused_column: ?usize = null;
            for (shown_ids, 0..) |column_id, index| {
                if (ui.focused(column_id)) focused_column = index;
            }
            if (focused_column) |at| {
                for (ui.keyEvents()) |key_event| switch (key_event.key) {
                    .left, .right => {
                        state.pending_digit_plus_one = 0;
                        const later = (key_event.key == .right) != ui.mirrored();
                        if (later and at + 1 < shown_ids.len) ui.requestFocus(shown_ids[at + 1]);
                        if (!later and at > 0) ui.requestFocus(shown_ids[at - 1]);
                    },
                    else => {},
                };
                switch (at) {
                    0 => if (twelve_hour) {
                        var on_dial: u8 = if (time.hour % 12 == 0) 12 else time.hour % 12;
                        const complete = typeDigits(ui, state, &on_dial, 1, 12);
                        time.hour = on_dial % 12 + if (time.hour >= 12) @as(u8, 12) else 0;
                        if (complete) ui.requestFocus(ids[1]);
                    } else if (typeDigits(ui, state, &time.hour, 0, 23)) ui.requestFocus(ids[1]),
                    1 => _ = typeDigits(ui, state, &time.minute, 0, 59),
                    else => {},
                }
            } else state.pending_digit_plus_one = 0;

            const field = self.widgets.style(ui, .time_field, .idle);
            const bed = @TypeOf(self.widgets).ColumnBed.within(field);
            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = options.label }, .layout = .{ .child_gap = field.gap, .child_alignment = .{ .y = .center } } });
            ui.open(.{
                .decoration = .{ .background = field.background, .border = field.border, .corner_radius = bed.corner_radius, .corner_shape = bed.corner_shape },
                .layout = .{ .padding = field.padding, .child_gap = field.gap, .child_alignment = .{ .y = .center } },
            });
            const column_options: @TypeOf(self.widgets).SlidingColumnOptions = .{ .treatment = .drum, .bed = bed };
            var hour_row: usize = if (twelve_hour) time.hour % 12 else time.hour;
            var hour_options = column_options;
            hour_options.label = "Hours";
            _ = self.widgets.slidingColumn(ui, ids[0], &hour_row, if (twelve_hour) &twelve_hour_labels else two_digit_labels[0..24], hour_options);
            time.hour = @intCast(hour_row + if (twelve_hour and time.hour >= 12) @as(usize, 12) else 0);
            textOnBaseline(ui, ":", singleLine(self.widgets.style(ui, .time_separator, .idle).text), self.widgets.style(ui, .time_segment, .idle).text);
            const minute_row_before: usize = time.minute / step;
            var minute_row = minute_row_before;
            var minute_options = column_options;
            minute_options.label = "Minutes";
            _ = self.widgets.slidingColumn(ui, ids[1], &minute_row, minute_labels_by_step[step - 1], minute_options);
            if (minute_row != minute_row_before) time.minute = @intCast(minute_row * step);
            if (twelve_hour) {
                var period_row: usize = @intFromBool(time.hour >= 12);
                var period_options = column_options;
                period_options.label = "Half of the day";
                _ = self.widgets.slidingColumn(ui, ids[2], &period_row, &options.day_periods, period_options);
                time.hour = time.hour % 12 + @as(u8, @intCast(period_row)) * 12;
            }
            ui.close();
            if (options.clock) self.clock(ui, id.child("clock"), time.*, .{ .label = options.label, .names = options.day_phase_names, .daylight = options.daylight });
            ui.close();
        }

        fn timeSegmentKeys(ui: *Ui, state: *TimePickerState, time: *Time, segment: TimeSegment, step: u16, other_id: zui.Id) void {
            const unit: i32 = if (segment == .hour) 60 else step;
            for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .up => time.* = .fromMinutes(@divFloor(@as(i32, time.minutesOfDay()), unit) * unit + unit + if (segment == .hour) time.minute else 0),
                .down => time.* = .fromMinutes(if (segment == .hour) @as(i32, time.minutesOfDay()) - unit else @divFloor(@as(i32, time.minutesOfDay()) + unit - 1, unit) * unit - unit),
                .left, .right => {
                    const toward_other = (key_event.key == .right) == (segment == .hour);
                    if (toward_other != ui.mirrored()) ui.requestFocus(other_id);
                    state.pending_digit_plus_one = 0;
                },
                else => {},
            };
            const value = if (segment == .hour) &time.hour else &time.minute;
            if (typeDigits(ui, state, value, 0, if (segment == .hour) 23 else 59) and segment == .hour) ui.requestFocus(other_id);
        }

        /// Takes this frame's typed digits into `value`, from `least` to
        /// `most`; a first digit that could begin a larger value waits for
        /// a second. Returns whether a value was completed.
        fn typeDigits(ui: *Ui, state: *TimePickerState, value: *u8, least: u8, most: u8) bool {
            var completed = false;
            for (ui.typedText()) |byte| {
                if (byte < '0' or byte > '9') continue;
                const digit = byte - '0';
                const typed = if (state.pending_digit_plus_one != 0) @min((state.pending_digit_plus_one - 1) * 10 + digit, most) else digit;
                value.* = @max(typed, least);
                if (state.pending_digit_plus_one == 0 and digit * 10 <= most) {
                    state.pending_digit_plus_one = digit + 1;
                } else {
                    state.pending_digit_plus_one = 0;
                    completed = true;
                }
            }
            return completed;
        }

        fn timeSegment(self: Self, ui: *Ui, segment_id: zui.Id, label: []const u8, value: u8, most: u8, step: u16) void {
            const look = self.widgets.style(ui, .time_segment, ui.widgetState(segment_id));
            var digits: [4]u8 = undefined;
            ui.open(.{
                .id = segment_id,
                .focusable = true,
                .cursor = .text,
                .gestures = .{ .pan = .vertical },
                .semantics = .{ .role = .slider, .label = label, .value = .{ .range = .{ .value = @floatFromInt(value), .min = 0, .max = @floatFromInt(most), .step = @floatFromInt(step) } } },
                .decoration = decorationOf(Ui, look, focusShown(ui, segment_id)),
                .layout = .{ .sizing = .{ .width = .fitBetween(look.size[0], std.math.inf(f32)), .height = .fitBetween(look.size[1], std.math.inf(f32)) }, .padding = .{ .left = look.padding.left, .right = look.padding.right }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            centeredText(ui, std.fmt.bufPrint(&digits, "{d:0>2}", .{value}) catch "", singleLine(look.text), .both);
            ui.close();
        }

        /// Declares only the rows in view; returns whether one was chosen.
        fn timeList(self: Self, ui: *Ui, list_id: zui.Id, state: *TimePickerState, time: *Time, step: u16) bool {
            const count: usize = (Time.minutes_in_day + step - 1) / step;
            const row_look = self.widgets.style(ui, .dropdown_option, .idle);
            const row_height = wholeSteps(ui, @max(row_look.size[1], ui.measureText(line_sample, row_look.text)[1], 1), .y);
            const view_height = row_height * time_list_rows;
            const nearest: u16 = @intCast(@min((time.minutesOfDay() + step / 2) / step, count - 1));
            const opening = !state.was_open;
            if (opening) {
                state.keyboard_row = nearest;
                ui.setScrollOffset(list_id, .{ 0, @max(heightOf(nearest, row_height) - view_height / 2 + row_height / 2, 0) });
                ui.requestFocus(list_id);
            }
            var chosen = false;
            if (ui.focused(list_id)) for (ui.keyEvents()) |key_event| switch (key_event.key) {
                .down => state.keyboard_row = @intCast(@min(@as(usize, state.keyboard_row) + 1, count - 1)),
                .up => state.keyboard_row -|= 1,
                .home => state.keyboard_row = 0,
                .end => state.keyboard_row = @intCast(count - 1),
                .enter, .numpad_enter, .space => {
                    time.* = .fromMinutes(@as(i32, state.keyboard_row) * step);
                    chosen = true;
                },
                else => {},
            };
            const offset = if (opening) heightOf(nearest, row_height) - view_height / 2 else ui.scrollOffset(list_id)[1];
            const cursor_top = heightOf(state.keyboard_row, row_height);
            if (!opening and ui.focused(list_id)) {
                if (cursor_top < offset) ui.setScrollOffset(list_id, .{ 0, cursor_top });
                if (cursor_top + row_height > offset + view_height) ui.setScrollOffset(list_id, .{ 0, cursor_top + row_height - view_height });
            }
            const visible = zui_widgets.visibleRows(count, offset, view_height, row_height);
            const panel = self.widgets.style(ui, .dropdown_popup, .idle);
            var panel_decoration = decorationOf(Ui, panel, false);
            panel_decoration.background = panel.backgroundOverBackdrop();
            ui.open(.{ .id = list_id.child("panel"), .decoration = panel_decoration, .layout = .{ .padding = panel.padding } });
            ui.open(.{
                .id = list_id,
                .focusable = true,
                .scroll = .{ .vertical = true },
                .semantics = .{ .role = .list_box, .label = "Times" },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(time_list_width * ui.environment().text_scale), .height = .fixed(view_height) } },
            });
            const times_id = list_id.child("times");
            ui.open(.{ .id = times_id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            visible.spaceBefore(ui);
            const keyboard_on_rows = ui.focused(list_id) and ui.focusVisible();
            for (visible.first..visible.last) |index| {
                const row_id = list_id.indexedChild("time", index);
                const shown_time: Time = .fromMinutes(@intCast(index * step));
                if (ui.clicked(row_id)) {
                    time.* = shown_time;
                    chosen = true;
                }
                const look = self.widgets.style(ui, if (index == nearest) .dropdown_option_selected else .dropdown_option, ui.widgetState(row_id));
                var text_buffer: [time_text_capacity]u8 = undefined;
                const label = shown_time.text(&text_buffer);
                ui.open(.{
                    .id = row_id,
                    .interactive = true,
                    .cursor = .pointer,
                    .semantics = .{ .role = .option, .label = label, .state = .{ .selected = index == nearest } },
                    .decoration = decorationOf(Ui, look, keyboard_on_rows and state.keyboard_row == index),
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(row_height) }, .padding = .{ .left = look.padding.left, .right = look.padding.right }, .child_alignment = .{ .y = .center } },
                });
                centeredText(ui, label, singleLine(look.text), .vertical);
                ui.close();
            }
            visible.spaceAfter(ui);
            ui.close();
            self.widgets.scrollbar(ui, list_id, times_id, .y, .{});
            ui.close();
            ui.close();
            return chosen;
        }

        pub const ClockOptions = struct {
            label: []const u8 = "Clock",
            names: *const DayPhaseNames = &english_day_phase_names,
            /// The light of the day `time` is on, which the phases and the face
            /// follow; null keeps the phases at fixed hours.
            daylight: ?Daylight = null,
        };

        const ClockState = struct {
            /// Minutes past midnight of the hands' target, which keeps
            /// counting past a day so the hands turn the short way round.
            target_minutes: f32,
            minute_of_day: u16,
            started: bool,
        };

        /// An analog face with its hands at `time`, a tick at each hour over a
        /// band that stands for the minute ticks, and beside it the phase of
        /// the day as an icon (sunrise, sun, sunset or moon) and its name. Its
        /// hands move with the design's motion, the short way round midnight,
        /// and land at once under reduced motion; a context that does not
        /// draw transforms shows the four ticks at the quarter hours and no
        /// hands. Right to left, the phase moves to the
        /// face's other side, but the face itself never mirrors.
        ///
        /// Given `daylight`, the phase follows the sun, and the ticks of the
        /// hours in daylight are warm, in the half of the day `time` is in,
        /// with a longer mark at that half's sunrise and sunset where
        /// transforms are drawn.
        ///
        /// ```zig
        /// data.clock(ui, .of("voyage.departs.clock"), app.departs_at, .{ .label = "Departs at" });
        /// data.clock(ui, .of("voyage.sails.clock"), app.departs_at, .{ .daylight = .at(lisbon, app.sails_on, &app.lisbon_zone) });
        /// ```
        pub fn clock(self: Self, ui: *Ui, id: zui.Id, time: Time, options: ClockOptions) void {
            const state = ui.state(id, ClockState);
            const phase: DayPhase = if (options.daylight) |light| .inDaylight(time, light) else .of(time);
            const scale = ui.environment().text_scale;
            const face = self.widgets.style(ui, .time_field, .idle);
            var time_buffer: [time_text_capacity]u8 = undefined;
            var summary_buffer: [clock_summary_capacity]u8 = undefined;
            const sun: LightSpan = if (options.daylight) |light| light.sun else .never;
            const summary = clockSummary(&summary_buffer, time.text(&time_buffer), phase, sun, options.names);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .image, .label = options.label, .value = .{ .text = summary } },
                .layout = .{ .child_gap = face.gap, .child_alignment = .{ .y = .center } },
            });
            self.clockFace(ui, id.child("face"), state, time, sun, face, scale);
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = face.gap, .child_alignment = .{ .x = .center } } });
            self.dayPhaseSymbol(ui, id.indexedChild("symbol", @intFromEnum(phase)), phase, face, scale);
            ui.text(options.names.of(phase), singleLine(self.widgets.style(ui, .muted_label, .idle).text));
            ui.close();
            ui.close();
        }

        /// "09:45, Morning, Sunrise 05:12, Sunset 21:40"
        fn clockSummary(buffer: *[clock_summary_capacity]u8, time_text: []const u8, phase: DayPhase, sun: LightSpan, names: *const DayPhaseNames) []const u8 {
            return switch (sun) {
                .always, .never => std.fmt.bufPrint(buffer, "{s}, {s}", .{ time_text, names.of(phase) }),
                .between => |times| summary: {
                    var sunrise_buffer: [time_text_capacity]u8 = undefined;
                    var sunset_buffer: [time_text_capacity]u8 = undefined;
                    break :summary std.fmt.bufPrint(buffer, "{s}, {s}, {s} {s}, {s} {s}", .{ time_text, names.of(phase), names.sunrise, times.from.text(&sunrise_buffer), names.sunset, times.until.text(&sunset_buffer) });
                },
            } catch "";
        }

        pub const PlaceClocksOptions = struct {
            label: []const u8 = "Here and there",
            names: *const DayPhaseNames = &english_day_phase_names,
            /// Names the day at the second place when it is not the first's.
            date_names: *const DateNames = &english_date_names,
        };

        /// The clocks of two places at one moment, side by side, each under its
        /// name with its time beneath, and the weekday before the second's time
        /// when it is another day there.
        ///
        /// ```zig
        /// const now = app.unix_seconds;
        /// data.placeClocks(
        ///     ui,
        ///     .of("voyage.clocks"),
        ///     .{ .name = "Lisbon", .local = app.lisbon_zone.localAt(now) },
        ///     .{ .name = "Tokyo", .local = app.tokyo_zone.localAt(now), .daylight = .at(tokyo, app.tokyo_zone.localAt(now).date, &app.tokyo_zone) },
        ///     .{},
        /// );
        /// ```
        pub fn placeClocks(self: Self, ui: *Ui, id: zui.Id, here: ClockPlace, there: ClockPlace, options: PlaceClocksOptions) void {
            const gap = self.widgets.style(ui, .time_field, .idle).gap;
            const name_style = self.widgets.style(ui, .label, .idle).text;
            const time_style = self.widgets.style(ui, .muted_label, .idle).text;
            const day_there: ?[]const u8 = if (std.meta.eql(here.local.date, there.local.date)) null else options.date_names.weekdays[@intFromEnum(there.local.date.weekday())];
            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = options.label }, .layout = .{ .child_gap = gap * place_clocks_gap_share } });
            for ([_]ClockPlace{ here, there }, [_]?[]const u8{ null, day_there }, [_]zui.Id{ id.child("here"), id.child("there") }) |place, day, place_id| {
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = gap } });
                ui.text(place.name, singleLine(name_style));
                self.clock(ui, place_id, place.local.time, .{ .label = place.name, .names = options.names, .daylight = place.daylight });
                ui.open(.{ .layout = .{ .child_gap = @max(gap, ui.measureText(" ", time_style)[0]) } });
                if (day) |weekday| ui.text(weekday, singleLine(time_style));
                var time_buffer: [time_text_capacity]u8 = undefined;
                ui.text(place.local.time.text(&time_buffer), singleLine(time_style));
                ui.close();
                ui.close();
            }
            ui.close();
        }

        fn clockFace(self: Self, ui: *Ui, face_id: zui.Id, state: *ClockState, time: Time, sun: LightSpan, face: SkinStyle, scale: f32) void {
            const diameter = clock_diameter * scale;
            ui.open(.{
                .id = face_id,
                .decoration = .{ .background = face.background, .border = face.border, .corner_radius = .all(diameter / 2) },
                .layout = .{ .sizing = .{ .width = .fixed(diameter), .height = .fixed(diameter) }, .mirrored = .no },
            });
            const tick_color = self.widgets.style(ui, .time_separator, .idle).text.color;
            const daylit_color = self.widgets.style(ui, .badge_warning, .idle).text.color;
            const shown_half: ShownHalfDay = .{ .sun = sun, .after_noon = time.hour >= clock_hours };
            const tick = clock_tick_length * scale;
            const inset = clock_hand_thickness * scale;
            const width = clock_hand_thickness * scale / 2;
            const band_width = tick * clock_band_share;
            ui.box(.{
                .decoration = .{
                    .border = .{ .color = tick_color.mixOklab(face.background orelse tick_color, clock_band_fade), .widths = .all(band_width) },
                    .corner_radius = .all(diameter / 2 - inset),
                },
                .floating = .{ .anchor = .center, .attach_point = .center, .capture = false },
                .layout = .{ .sizing = .{ .width = .fixed(diameter - 2 * inset), .height = .fixed(diameter - 2 * inset) } },
            });
            if (Ui.draws_transforms) {
                for (0..clock_hours) |hour| {
                    const turn = @as(f32, @floatFromInt(hour)) / clock_hours * std.math.tau;
                    clockSpoke(ui, face_id.indexedChild("tick", hour), diameter / 2 - inset, tick, width, turn, if (shown_half.isDaylitAt(hour)) daylit_color else tick_color);
                }
                for ([_]zui.Id{ face_id.child("sunrise"), face_id.child("sunset") }, shown_half.sunriseAndSunset()) |mark_id, mark| if (mark) |at| {
                    const turn = @as(f32, @floatFromInt(at.minutesOfDay())) / (Time.minutes_in_day / 2) * std.math.tau;
                    clockSpoke(ui, mark_id, diameter / 2 - inset, tick * clock_sun_mark_share, width, turn, daylit_color);
                };
            } else {
                var quarter_colors: [4]Ui.Color = undefined;
                for (&quarter_colors, 0..) |*color, quarter| color.* = if (shown_half.isDaylitAt(quarter * 3)) daylit_color else tick_color;
                clockPiece(ui, .{ width, tick }, .top_center, .{ 0, inset }, quarter_colors[0], .all(0));
                clockPiece(ui, .{ tick, width }, .center_right, .{ -inset, 0 }, quarter_colors[1], .all(0));
                clockPiece(ui, .{ width, tick }, .bottom_center, .{ 0, -inset }, quarter_colors[2], .all(0));
                clockPiece(ui, .{ tick, width }, .center_left, .{ inset, 0 }, quarter_colors[3], .all(0));
            }
            if (Ui.draws_transforms) {
                const now: i32 = time.minutesOfDay();
                if (!state.started) {
                    state.started = true;
                    state.target_minutes = @floatFromInt(now);
                } else {
                    const half_day = Time.minutes_in_day / 2;
                    state.target_minutes += @floatFromInt(@mod(now - state.minute_of_day + half_day, Time.minutes_in_day) - half_day);
                }
                state.minute_of_day = @intCast(now);
                const shown_minutes = Widgets.animate(ui, face_id.child("hands"), f32, state.target_minutes, self.widgets.style(ui, .disclosure_collapsed, .idle).motion);
                const hour_color = self.widgets.style(ui, .time_segment, .idle).text.color;
                const minute_color = self.widgets.style(ui, .label_accent, .idle).text.color;
                clockSpoke(ui, face_id.child("hour_hand"), diameter * 0.26, diameter * 0.26, inset, shown_minutes / 720 * std.math.tau, hour_color);
                clockSpoke(ui, face_id.child("minute_hand"), diameter * 0.38, diameter * 0.38, width * 1.5, shown_minutes / 60 * std.math.tau, minute_color);
                clockPiece(ui, @splat(inset * 2), .center, .{ 0, 0 }, hour_color, .all(inset));
            }
            ui.close();
        }

        fn clockSpoke(ui: *Ui, spoke_id: zui.Id, reach: f32, length: f32, thickness: f32, turn: f32, color: Ui.Color) void {
            const effects: Ui.Effects = .{ .transform = .{ .rotation = turn } };
            ui.open(.{
                .id = spoke_id,
                .floating = .{ .anchor = .center, .attach_point = .center, .capture = false },
                .effects = &effects,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(thickness), .height = .fixed(2 * reach) } },
            });
            ui.box(.{
                .decoration = .{ .background = color, .corner_radius = .all(thickness / 2) },
                .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(length) } },
            });
            ui.close();
        }

        fn clockPiece(ui: *Ui, size: [2]f32, anchor: zui.AnchorPoint, offset: [2]f32, color: Ui.Color, radius: zui.CornerRadius) void {
            ui.box(.{
                .decoration = .{ .background = color, .corner_radius = radius },
                .floating = .{ .anchor = anchor, .attach_point = anchor, .offset = offset, .capture = false },
                .layout = .{ .sizing = .{ .width = .fixed(size[0]), .height = .fixed(size[1]) } },
            });
        }

        fn dayPhaseSymbol(self: Self, ui: *Ui, symbol_id: zui.Id, phase: DayPhase, chip: SkinStyle, scale: f32) void {
            const side = clock_symbol_side * scale;
            const pale = self.widgets.style(ui, .time_segment, .idle).text.color;
            const warm = self.widgets.style(ui, .badge_warning, .idle);
            const cool = self.widgets.style(ui, .banner, .idle);
            const icon: zui.design.Icon, const color, const background = switch (phase) {
                .morning => .{ .sunrise, warm.text.color, warm.background },
                .day => .{ .sun, warm.text.color, warm.background },
                .twilight => .{ .sunset, cool.text.color, cool.background },
                .night => .{ .moon, pale, chip.background },
            };
            var look = self.widgets.style(ui, .muted_label, .idle);
            look.text.color = color;
            look.size[0] = side * clock_symbol_icon_share;
            ui.open(.{
                .id = symbol_id,
                .decoration = .{ .background = background, .border = chip.border, .corner_radius = .all(side / 2) },
                .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            self.widgets.icon(ui, icon, look);
            ui.close();
        }

        pub const DropZoneOptions = struct {
            /// The files it takes: extensions, as ".png", or families of
            /// media types, as "image/*"; every file when empty.
            accept: []const []const u8 = &.{},
            message: []const u8 = "Drop files here or",
            /// Asks the application to open its file chooser; none when empty.
            browse_link: []const u8 = "choose files",
            /// Drawn as refusing a drop.
            refused_by_application: bool = false,
            /// Empty: the message.
            label: []const u8 = "",
            width: zui.Sizing = .grow,
        };

        const DropZoneState = struct {
            refused_until: zui.Instant,
            refusing: bool,
        };

        /// An area that takes files dropped on it, of the types in `accept`,
        /// and, unless `Payload` is `void`, a dragged `Payload`. A drop with
        /// no file it accepts returns null. Its message ends in a link that
        /// asks the application to choose files. A `Payload` needs a context
        /// with `Config.features.gestures`.
        ///
        /// ```zig
        /// if (data.dropZone(ui, .of("papers.drop"), void, .{ .accept = &.{ "image/*", ".pdf" } })) |drop| switch (drop) {
        ///     .files => |files| {
        ///         var paths = files.paths();
        ///         while (paths.next()) |path| app.attach(path);
        ///     },
        ///     .browse => app.chooseFiles(),
        ///     .payload => {},
        /// };
        /// ```
        pub fn dropZone(self: Self, ui: *Ui, id: zui.Id, comptime Payload: type, options: DropZoneOptions) ?Drop(Payload) {
            if (Payload != void and !Ui.features.gestures) @compileError("zui_widgets_data: dropZone takes a dragged " ++ @typeName(Payload) ++ " only in a context with Config.features.gestures = true; give it void to take files alone");
            const state = ui.state(id, DropZoneState);
            const browse_id = id.child("browse");
            const now = ui.now();
            var taken: ?Drop(Payload) = null;
            if (ui.rectOf(id)) |rect| for (ui.dataDropped()) |dropped| {
                const at = dropped.position;
                if (at[0] < rect.x or at[1] < rect.y or at[0] >= rect.x + rect.width or at[1] >= rect.y + rect.height) continue;
                const files: DroppedFiles = .{ .event = dropped, .accept = options.accept };
                var paths = files.paths();
                if (paths.next() != null) {
                    taken = .{ .files = files };
                } else {
                    state.* = .{ .refused_until = now.addSeconds(drop_refused_seconds), .refusing = true };
                }
            };
            if (Payload != void) {
                if (ui.dropped(id, Payload)) |payload| taken = .{ .payload = payload };
            }
            if (options.browse_link.len != 0 and ui.clicked(browse_id)) taken = .browse;
            if (state.refusing and !now.isBefore(state.refused_until)) state.refusing = false;
            if (state.refusing) ui.requestFrameAt(state.refused_until);
            const over = if (Payload != void) ui.draggedOver(id, Payload) != null else false;
            const part: zui_widgets.Part = if (options.refused_by_application or state.refusing) .drop_zone_rejected else if (over) .drop_zone_dragging_over else .drop_zone;
            const look = self.widgets.style(ui, part, .idle);
            ui.open(.{
                .id = id,
                .interactive = Payload != void,
                .semantics = .{ .role = .group, .label = if (options.label.len != 0) options.label else options.message },
                .decoration = .{ .background = look.background, .border = look.border, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .layout = .{
                    .direction = .top_to_bottom,
                    .sizing = .{ .width = options.width },
                    .padding = look.padding,
                    .child_gap = look.gap,
                    .child_alignment = .{ .x = .center, .y = .center },
                },
            });
            self.widgets.icon(ui, .arrow_down, self.widgets.style(ui, .drop_zone_icon, .idle));
            ui.open(.{ .layout = .{ .child_gap = look.gap, .child_alignment = .{ .y = .center } } });
            centeredText(ui, options.message, singleLine(look.text), .vertical);
            if (options.browse_link.len != 0) self.browseLink(ui, browse_id, options.browse_link);
            ui.close();
            ui.close();
            return taken;
        }

        fn browseLink(self: Self, ui: *Ui, link_id: zui.Id, content: []const u8) void {
            const state = ui.widgetState(link_id);
            const look = self.widgets.style(ui, .link, state);
            const underline = self.widgets.style(ui, .link_underline, state);
            ui.open(.{
                .id = link_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = content },
                .decoration = .{ .border = if (focusShown(ui, link_id)) look.focus_ring else null, .corner_radius = look.corner_radius, .corner_shape = look.corner_shape },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .height = .fitBetween(look.size[1], std.math.inf(f32)) }, .child_alignment = .{ .y = .center } },
            });
            ui.text(content, singleLine(look.text));
            ui.box(.{ .decoration = .{ .background = underline.background }, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(underline.size[1]) } } });
            ui.close();
        }

        /// The popover it anchors answers its click.
        fn openButton(self: Self, ui: *Ui, button_id: zui.Id, label: []const u8, size: zui.design.ControlSize) void {
            const state = ui.widgetState(button_id);
            const look = self.widgets.style(ui, zui_widgets.IconButtonVariant.tertiary.part(), state);
            const side = self.widgets.style(ui, zui_widgets.controlSizePart(size), state).size[1];
            ui.open(.{
                .id = button_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = label },
                .decoration = decorationOf(Ui, look, focusShown(ui, button_id)),
                .layout = .{ .sizing = .{ .width = .fixed(side), .height = .fixed(side) }, .child_alignment = .{ .x = .center, .y = .center } },
            });
            self.widgets.icon(ui, .chevron_down, self.widgets.style(ui, .dropdown_indicator, state));
            ui.close();
            self.widgets.tooltip(ui, button_id, label, .{});
        }

        fn contextColor(color: zui.Color) Ui.Color {
            return if (Ui.Color == zui.Color) color else Ui.Color.fromColor(color);
        }

        /// The pointer, at its last press, inside the element as it was
        /// last laid out.
        fn pointerWithin(ui: *const Ui, id: zui.Id) bool {
            const local = ui.pointerLocal(id) orelse return false;
            const rect = ui.rectOf(id) orelse return false;
            return local[0] >= 0 and local[1] >= 0 and local[0] < rect.width and local[1] < rect.height;
        }
    };
}

/// A day in the Gregorian calendar, with no time of day or time zone.
///
/// ```zig
/// var sailing: zui_widgets_data.Date = .{ .year = 2026, .month = 11, .day = 27 };
/// const a_week_later = sailing.addDays(7);
/// ```
pub const Date = struct {
    year: i32,
    /// 1 for January.
    month: u8,
    day: u8,

    pub fn isLeapYear(year: i32) bool {
        return @mod(year, 4) == 0 and (@mod(year, 100) != 0 or @mod(year, 400) == 0);
    }

    pub fn daysInMonth(year: i32, month: u8) u8 {
        return switch (month) {
            2 => if (isLeapYear(year)) 29 else 28,
            4, 6, 9, 11 => 30,
            else => 31,
        };
    }

    pub fn isValid(date: Date) bool {
        return date.month >= 1 and date.month <= 12 and date.day >= 1 and date.day <= daysInMonth(date.year, date.month);
    }

    /// Days since 1 January 1970, negative before it.
    pub fn dayNumber(date: Date) i64 {
        const month: i64 = date.month;
        const year: i64 = @as(i64, date.year) - @intFromBool(month <= 2);
        const era = @divFloor(year, 400);
        const year_of_era = year - era * 400;
        const day_of_year = @divFloor(153 * (if (month > 2) month - 3 else month + 9) + 2, 5) + date.day - 1;
        const day_of_era = year_of_era * 365 + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100) + day_of_year;
        return era * days_in_era + day_of_era - days_before_1970;
    }

    pub fn fromDayNumber(day_number: i64) Date {
        const days = day_number + days_before_1970;
        const era = @divFloor(days, days_in_era);
        const day_of_era = days - era * days_in_era;
        const year_of_era = @divFloor(day_of_era - @divFloor(day_of_era, 1460) + @divFloor(day_of_era, 36524) - @divFloor(day_of_era, 146096), 365);
        const day_of_year = day_of_era - (365 * year_of_era + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100));
        const shifted_month = @divFloor(5 * day_of_year + 2, 153);
        const day = day_of_year - @divFloor(153 * shifted_month + 2, 5) + 1;
        const month = if (shifted_month < 10) shifted_month + 3 else shifted_month - 9;
        const year = year_of_era + era * 400 + @intFromBool(month <= 2);
        return .{ .year = @intCast(std.math.clamp(year, std.math.minInt(i32), std.math.maxInt(i32))), .month = @intCast(month), .day = @intCast(day) };
    }

    pub fn addDays(date: Date, days: i64) Date {
        return fromDayNumber(date.dayNumber() + days);
    }

    /// The same day `months` later, or the month's last where it has fewer days.
    pub fn addMonths(date: Date, months: i32) Date {
        const index = @as(i64, date.year) * 12 + date.month - 1 + months;
        const year: i32 = @intCast(@divFloor(index, 12));
        const month: u8 = @intCast(@mod(index, 12) + 1);
        return .{ .year = year, .month = month, .day = @min(date.day, daysInMonth(year, month)) };
    }

    pub fn weekday(date: Date) Weekday {
        return @enumFromInt(@mod(date.dayNumber() + thursday_from_monday, 7));
    }

    pub fn order(date: Date, other: Date) std.math.Order {
        return std.math.order(date.dayNumber(), other.dayNumber());
    }

    pub fn eql(date: Date, other: Date) bool {
        return date.year == other.year and date.month == other.month and date.day == other.day;
    }

    /// As ISO 8601 writes it, "2026-11-27".
    pub fn isoText(date: Date, buffer: *[iso_date_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d:0>4}-{d:0>2}-{d:0>2}", .{ @as(u32, @intCast(std.math.clamp(date.year, 0, 9999))), date.month, date.day }) catch "";
    }

    /// A date written as `isoText` writes it, or null.
    pub fn parseIso(text: []const u8) ?Date {
        const trimmed = std.mem.trim(u8, text, " ");
        if (trimmed.len != 10 or trimmed[4] != '-' or trimmed[7] != '-') return null;
        const date: Date = .{
            .year = std.fmt.parseInt(i32, trimmed[0..4], 10) catch return null,
            .month = std.fmt.parseInt(u8, trimmed[5..7], 10) catch return null,
            .day = std.fmt.parseInt(u8, trimmed[8..10], 10) catch return null,
        };
        return if (date.isValid()) date else null;
    }

    const days_in_era = 146_097;
    const days_before_1970 = 719_468;
    /// 1 January 1970 was a Thursday.
    const thursday_from_monday = 3;
};

pub const iso_date_text_capacity = 16;

pub const Weekday = enum { monday, tuesday, wednesday, thursday, friday, saturday, sunday };

/// How a calendar draws the days between a range's ends: one band a row
/// behind the days, running into each end from its center.
pub const RangeBand = struct {
    /// The band's height as a share of a day's, from a quarter to whole.
    height: f32 = 0.8,
    /// How the band meets a row's edge where the range runs on.
    across_rows: AcrossRows = .short_fade,
    /// Shades from each end's color into the band's under the end.
    blend_ends: bool = false,
    /// Outlines the band and its ends at the design's border width.
    bordered: bool = false,

    pub const AcrossRows = enum {
        /// Cut square at the edge.
        square,
        /// Fades out over the edge day's outer half, and in on the next row.
        fade,
        /// Fades out over the inner half of the edge day's outer half,
        /// leaving its outer quarter empty, and in likewise on the next row.
        short_fade,
        /// Rounded off at the edge.
        round,
    };
};

/// How a calendar marks today's day: a box inset from the day, so it
/// shows over a chosen day and a range's band.
pub const TodayMark = struct {
    look: Look = .fill_and_ring,
    /// Names the day with `DateNames.today` in a tooltip on hover.
    tooltip: bool = true,

    pub const Look = enum {
        /// An accent border alone, in the text's color over a chosen day or a range.
        ring,
        /// A fill of its own, its text chosen for contrast against it.
        fill,
        /// The fill inside the ring, which is the same ring as `ring`.
        fill_and_ring,
    };
};

/// The days from `start` to `end`, both included.
pub const DateRange = struct {
    start: Date,
    end: Date,

    pub fn contains(range: DateRange, date: Date) bool {
        const day = date.dayNumber();
        return day >= range.start.dayNumber() and day <= range.end.dayNumber();
    }
};

/// The words a calendar shows, which the application gives in its
/// language; English when it gives none.
///
/// ```zig
/// const french: zui_widgets_data.DateNames = .{
///     .months = .{ "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre" },
///     .weekdays_short = .{ "lu", "ma", "me", "je", "ve", "sa", "di" },
///     .weekdays = .{ "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche" },
///     .previous_month = "Mois précédent",
///     .next_month = "Mois suivant",
/// };
/// ```
pub const DateNames = struct {
    months: [12][]const u8 = .{ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" },
    /// Above each column, from Monday.
    weekdays_short: [7][]const u8 = .{ "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" },
    /// From Monday.
    weekdays: [7][]const u8 = .{ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" },
    /// The weekday of each week's first column.
    first_weekday: Weekday = .monday,
    previous_month: []const u8 = "Previous month",
    next_month: []const u8 = "Next month",
    choose_month: []const u8 = "Choose a month",
    choose_year: []const u8 = "Choose a year",
    previous_year: []const u8 = "Previous year",
    next_year: []const u8 = "Next year",
    previous_years: []const u8 = "Previous years",
    next_years: []const u8 = "Next years",
    choose_date: []const u8 = "Choose a date",
    /// The buttons that bring a calendar back to each day, named by what they show.
    show_today: []const u8 = "Today",
    show_chosen_day: []const u8 = "Chosen",
    show_range_start: []const u8 = "Start",
    show_range_end: []const u8 = "End",
    /// A tooltip's word for today's day.
    today: []const u8 = "Today",
};

pub const english_date_names: DateNames = .{};

/// A time of day on a 24-hour clock, with no date or time zone.
pub const Time = struct {
    /// From 0 to 23.
    hour: u8,
    /// From 0 to 59.
    minute: u8,

    pub fn minutesOfDay(time: Time) u16 {
        return @as(u16, time.hour) * 60 + time.minute;
    }

    /// `minutes` past midnight, wrapped to one day.
    pub fn fromMinutes(minutes: i32) Time {
        const wrapped: u16 = @intCast(@mod(minutes, minutes_in_day));
        return .{ .hour = @intCast(wrapped / 60), .minute = @intCast(wrapped % 60) };
    }

    /// "09:45".
    pub fn text(time: Time, buffer: *[time_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d:0>2}:{d:0>2}", .{ time.hour, time.minute }) catch "";
    }

    pub const minutes_in_day = 24 * 60;
};

pub const time_text_capacity = 8;

/// How a time picker takes a time.
pub const TimeEntry = enum {
    /// Two segments that take typed digits and the arrow keys, and a button
    /// that opens a list of times.
    typed,
    /// The segments and their list, with a button either side of each
    /// segment that steps it.
    steps,
    /// A sliding column each for the hours, the minutes and, on a 12-hour
    /// clock, the half of the day, the chosen value at their middle.
    columns,
};

/// Whether a clock counts 0 to 23, or 12, 1 to 11 in each half of the day.
pub const HourCycle = enum { h24, h12 };

/// The part of the day a time falls in, by fixed hours: morning from 05:00,
/// day from 12:00, twilight from 18:00 and night from 21:00.
pub const DayPhase = enum {
    morning,
    day,
    twilight,
    night,

    pub fn of(time: Time) DayPhase {
        return switch (time.hour) {
            5...11 => .morning,
            12...17 => .day,
            18...20 => .twilight,
            else => .night,
        };
    }

    /// Morning from the first light to the middle of the sun's day, day until
    /// sunset, twilight until the last light, then night. A sun that never sets
    /// is day, and one that never rises is twilight while there is light.
    ///
    /// ```zig
    /// const light: zui_widgets_data.Daylight = .between(.{ .hour = 8, .minute = 4 }, .{ .hour = 15, .minute = 52 });
    /// const phase: zui_widgets_data.DayPhase = .inDaylight(.{ .hour = 16, .minute = 30 }, light);
    /// ```
    pub fn inDaylight(time: Time, light: Daylight) DayPhase {
        if (light.sun.contains(time)) {
            const noon = light.sun.middle() orelse return .day;
            const from = light.sun.between.from;
            return if (daylight.minutesFrom(from, time) < daylight.minutesFrom(from, noon)) .morning else .day;
        }
        if (!light.twilight.contains(time)) return .night;
        const times = switch (light.sun) {
            .between => |times| times,
            .always, .never => return .twilight,
        };
        const before_sunrise = daylight.minutesFrom(time, times.from);
        const after_sunset = daylight.minutesFrom(times.until, time);
        return if (before_sunrise < after_sunset) .morning else .twilight;
    }
};

/// One of the places whose clocks stand together.
pub const ClockPlace = struct {
    name: []const u8,
    local: LocalTime,
    /// The light of `local.date`; null keeps the phases at fixed hours.
    daylight: ?Daylight = null,
};

/// The twelve hours a clock's face shows, and the sun over them.
const ShownHalfDay = struct {
    sun: LightSpan,
    after_noon: bool,

    fn isDaylitAt(half: ShownHalfDay, hour_on_dial: usize) bool {
        const hour = hour_on_dial + if (half.after_noon) @as(usize, clock_hours) else 0;
        return half.sun.contains(.{ .hour = @intCast(hour), .minute = 0 });
    }

    fn sunriseAndSunset(half: ShownHalfDay) [2]?Time {
        const times = switch (half.sun) {
            .always, .never => return .{ null, null },
            .between => |times| times,
        };
        return .{ half.ifShown(times.from), half.ifShown(times.until) };
    }

    fn ifShown(half: ShownHalfDay, time: Time) ?Time {
        return if ((time.hour >= clock_hours) == half.after_noon) time else null;
    }
};

/// The words a clock shows for each phase of the day, which an application
/// replaces to translate them.
///
/// ```zig
/// const french_phases: zui_widgets_data.DayPhaseNames = .{ .morning = "Matin", .day = "Jour", .twilight = "Crépuscule", .night = "Nuit" };
/// ```
pub const DayPhaseNames = struct {
    morning: []const u8 = "Morning",
    day: []const u8 = "Day",
    twilight: []const u8 = "Twilight",
    night: []const u8 = "Night",
    /// Before their times, for assistive technology.
    sunrise: []const u8 = "Sunrise",
    sunset: []const u8 = "Sunset",

    pub fn of(names: DayPhaseNames, phase: DayPhase) []const u8 {
        return switch (phase) {
            .morning => names.morning,
            .day => names.day,
            .twilight => names.twilight,
            .night => names.night,
        };
    }
};

pub const english_day_phase_names: DayPhaseNames = .{};

/// What a drop zone took this frame.
pub fn Drop(comptime Payload: type) type {
    return union(enum) {
        /// Files dropped on the zone, of which at least one is of a type it
        /// accepts; `paths` reads those.
        files: DroppedFiles,
        /// A dragged `Payload` released over it.
        payload: Payload,
        /// Its "choose files" link was chosen.
        browse,
    };
}

/// Files dropped on a drop zone, read through its `accept` patterns.
pub const DroppedFiles = struct {
    event: zui.DataDropped,
    accept: []const []const u8,

    /// The paths of the files the zone accepts.
    ///
    /// ```zig
    /// var paths = dropped.paths();
    /// while (paths.next()) |path| app.attach(path);
    /// ```
    pub fn paths(dropped: DroppedFiles) AcceptedPaths {
        return .{ .all = dropped.event.iterator(), .accept = dropped.accept };
    }

    pub const AcceptedPaths = struct {
        all: zui.DataItems,
        accept: []const []const u8,

        pub fn next(iterator: *AcceptedPaths) ?[]const u8 {
            while (iterator.all.next()) |item| {
                if (item.kind == .path and accepts(iterator.accept, item.bytes)) return item.bytes;
            }
            return null;
        }
    };
};

/// Whether a file at `path` matches one of `accept`'s patterns: an
/// extension, as ".png", or a family of media types, as "image/*", known by
/// the extensions of its common files; any file when `accept` is empty.
pub fn accepts(accept: []const []const u8, path: []const u8) bool {
    if (accept.len == 0) return true;
    const extension = extensionOf(path);
    for (accept) |pattern| {
        if (std.mem.eql(u8, pattern, "*/*") or std.mem.eql(u8, pattern, "*")) return true;
        if (pattern.len != 0 and pattern[0] == '.') {
            if (std.ascii.eqlIgnoreCase(pattern, extension)) return true;
            continue;
        }
        for (media_families) |family| {
            if (!std.mem.eql(u8, pattern, family.pattern)) continue;
            for (family.extensions) |known| {
                if (std.ascii.eqlIgnoreCase(known, extension)) return true;
            }
        }
    }
    return false;
}

/// From the last dot of the file's name, as ".png"; empty when it has none.
fn extensionOf(path: []const u8) []const u8 {
    const name_start = if (std.mem.lastIndexOfAny(u8, path, "/\\")) |separator| separator + 1 else 0;
    const name = path[name_start..];
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return "";
    return if (dot == 0) "" else name[dot..];
}

const MediaFamily = struct { pattern: []const u8, extensions: []const []const u8 };

const media_families = [_]MediaFamily{
    .{ .pattern = "image/*", .extensions = &.{ ".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".svg", ".tif", ".tiff", ".heic", ".avif" } },
    .{ .pattern = "text/*", .extensions = &.{ ".txt", ".md", ".csv", ".tsv", ".html", ".htm", ".css", ".xml", ".json", ".log" } },
    .{ .pattern = "audio/*", .extensions = &.{ ".wav", ".mp3", ".ogg", ".flac", ".aac", ".m4a", ".opus" } },
    .{ .pattern = "video/*", .extensions = &.{ ".mp4", ".mov", ".webm", ".mkv", ".avi", ".m4v" } },
    .{ .pattern = "application/pdf", .extensions = &.{".pdf"} },
};

/// One command of a command palette.
pub const Command = struct {
    label: []const u8,
    /// Drawn as a keycap at the end of its row; none when empty.
    shortcut: []const u8 = "",
    /// The heading it is listed under, with the commands of the same group
    /// declared before and after it; none when empty.
    group: []const u8 = "",
};

/// The row of the tree `tree_id` showing the node of `key`, whose
/// `child("chevron")` is its chevron.
///
/// ```zig
/// const archive_rect = ui.rectOf(zui_widgets_data.treeRowId(.of("folders"), archive.id));
/// ```
pub fn treeRowId(tree_id: zui.Id, key: u64) zui.Id {
    return tree_id.keyedChild("row", key);
}

/// `widgets`' data components.
///
/// ```zig
/// const data = zui_widgets_data.of(widgets);
/// ```
pub fn of(widgets: anytype) DataOf(@TypeOf(widgets)) {
    return .{ .widgets = widgets };
}

fn DataOf(comptime WidgetsType: type) type {
    if (@typeInfo(WidgetsType) == .@"struct" and @hasDecl(WidgetsType, "Ui") and @hasDecl(WidgetsType, "Skin")) {
        if (WidgetsType == zui_widgets.Widgets(WidgetsType.Ui, WidgetsType.Skin)) return Data(WidgetsType.Ui, WidgetsType.Skin);
    }
    @compileError("zui_widgets_data: of needs a zui_widgets.Widgets(Ui, Skin), got " ++ @typeName(WidgetsType));
}

pub const SplitAxis = enum {
    /// Panes side by side, the divider between them moving across.
    horizontal,
    /// Panes one above the other, the divider moving up and down.
    vertical,
};

/// Each component as review shows it: its `zuiPreviews`, the content it
/// is seen with, and `declare`, which declares it with one of them through
/// any `zui_widgets.Widgets`.
///
/// ```zig
/// const Glance = zui_design.Permutations(zui_widgets_data.previews.Table, .glance);
/// zui_widgets_data.previews.Table.declare(widgets, ui, Glance.preview(Glance.at(index)));
/// ```
pub const previews = struct {
    pub const Table = struct {
        pub const Content = struct { sorted: bool = false, selected: bool = false, resizable: bool = false, alternate_rows: bool = false };

        pub const zuiPreviews = .{
            .plain = Content{},
            .sorted = Content{ .sorted = true, .resizable = true },
            .selected = Content{ .selected = true },
            .alternate_rows = Content{ .alternate_rows = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var sort: Sort = if (content.sorted) .{ .column = 0 } else if (content.selected) .{ .column = 2, .descending = true } else .{};
            var selected_storage: [2]u64 = undefined;
            var selection: KeySet = .init(&selected_storage);
            if (content.selected) _ = selection.insert(1);
            var widths = [_]f32{ 0, 0, 0 };
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(preview_height) } } });
            _ = of(widgets).table(ui, .of("preview.table"), PreviewFile, &preview_files, .{
                .columns = &preview_file_columns,
                .sort = &sort,
                .selection = &selection,
                .widths = if (content.resizable) &widths else null,
                .alternate_rows = content.alternate_rows,
                .label = "Files",
            });
            ui.close();
        }
    };

    pub const Tree = struct {
        pub const Content = struct { expanded: bool = true, selected: bool = false };

        pub const zuiPreviews = .{
            .expanded = Content{},
            .collapsed = Content{ .expanded = false },
            .selected = Content{ .selected = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var expanded_storage: [4]u64 = undefined;
            var expanded: KeySet = .init(&expanded_storage);
            if (content.expanded) {
                _ = expanded.insert(PreviewFolder.key(&preview_folders[0]));
                _ = expanded.insert(PreviewFolder.key(&preview_folders[0].children[1]));
            }
            var selected_storage: [2]u64 = undefined;
            var selection: KeySet = .init(&selected_storage);
            if (content.selected) _ = selection.insert(PreviewFolder.key(&preview_folders[1]));
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(preview_tree_width) } } });
            _ = of(widgets).tree(ui, .of("preview.tree"), PreviewFolder, &preview_folders, .{
                .expanded = &expanded,
                .selection = &selection,
                .label = PreviewFolder.name,
                .children = PreviewFolder.subfolders,
                .key = PreviewFolder.key,
                .accessible_label = "Folders",
            });
            ui.close();
        }
    };

    pub const SplitPane = struct {
        pub const Content = struct { axis: SplitAxis = .horizontal };

        pub const zuiPreviews = .{
            .side_by_side = Content{},
            .stacked = Content{ .axis = .vertical },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var size: f32 = preview_pane_size;
            const panes = of(widgets).splitPane(ui, .of("preview.split_pane"), &size, .{ .axis = content.axis, .least_pane_size = preview_pane_size / 2, .label = "Sidebar width", .height = .fixed(preview_height) });
            widgets.label(ui, "Inbox");
            panes.second(ui);
            widgets.label(ui, "The release notes for 2.4");
            panes.end(ui);
        }
    };

    pub const Toolbar = struct {
        pub const Content = struct { width: zui.Sizing = .grow };

        pub const zuiPreviews = .{
            .roomy = Content{},
            .overflowing = Content{ .width = .fixed(preview_narrow_width) },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var bar = of(widgets).toolbar(ui, .of("preview.toolbar"), .{ .label = "Editing", .width = content.width });
            _ = bar.item(ui, .of("preview.toolbar.undo"), "Undo", .{});
            _ = bar.item(ui, .of("preview.toolbar.redo"), "Redo", .{ .disabled = true });
            bar.separator(ui);
            _ = bar.item(ui, .of("preview.toolbar.crop"), "Crop", .{});
            _ = bar.item(ui, .of("preview.toolbar.rotate"), "Rotate", .{});
            bar.separator(ui);
            _ = bar.item(ui, .of("preview.toolbar.export"), "Export", .{});
            bar.end(ui);
        }
    };

    pub const StatusBar = struct {
        pub const Content = struct { texts: []const []const u8 };

        pub const zuiPreviews = .{
            .short = Content{ .texts = &.{ "6 files", "Saved" } },
            .busy = Content{ .texts = &.{ "1,204 files", "3 selected", "Syncing", "Ln 12, Col 4" } },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const data = of(widgets);
            data.statusBar(ui, .of("preview.status_bar"), .{ .label = "Status" });
            for (content.texts) |text| data.statusText(ui, text);
            ui.close();
        }
    };

    pub const CommandPalette = struct {
        pub const Content = struct { query: []const u8 = "" };

        pub const zuiPreviews = .{
            .every_command = Content{},
            .filtered = Content{ .query = "ex" },
            .no_match = Content{ .query = "zebra" },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            const Shown = @TypeOf(of(widgets));
            var query_bytes: [32]u8 = undefined;
            var query: Shown.EditableText = .init(&query_bytes, content.query);
            var open = true;
            _ = of(widgets).commandPalette(ui, .of("preview.command_palette"), &open, &preview_commands, .{ .query = &query });
        }
    };

    pub const PropertyGrid = struct {
        pub const Content = struct { changed: bool = false };

        pub const zuiPreviews = .{
            .defaults = Content{},
            .changed = Content{ .changed = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var photo: PreviewPhoto = .{};
            if (content.changed) {
                photo.iso = 800;
                photo.raw = true;
            }
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(preview_grid_width) } } });
            _ = of(widgets).propertyGrid(ui, .of("preview.property_grid"), &photo);
            ui.close();
        }
    };

    pub const ColorPicker = struct {
        pub const Content = struct { alpha: bool = true, swatches: bool = true, grey: bool = false };

        pub const zuiPreviews = .{
            .vivid = Content{},
            .grey = Content{ .grey = true, .alpha = false },
            .without_swatches = Content{ .swatches = false },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var color: zui.Color = if (content.grey) preview_swatches[3] else preview_swatches[1];
            _ = of(widgets).colorPicker(ui, .of("preview.color_picker"), &color, .{
                .alpha = content.alpha,
                .swatches = if (content.swatches) &preview_swatches else &.{},
                .label = "Label color",
            });
        }
    };

    pub const Calendar = struct {
        pub const Content = struct {
            range: bool = false,
            band: RangeBand = .{},
            reaching_other_months: bool = false,
            today_over: TodayOver = .nothing,
            today_mark: TodayMark = .{},
        };

        pub const TodayOver = enum { nothing, chosen_day, range_band };

        pub const zuiPreviews = .{
            .single_day = Content{},
            .range = Content{ .range = true },
            .range_full_height_band = Content{ .range = true, .band = .{ .height = 1 } },
            .range_long_fade_across_rows = Content{ .range = true, .band = .{ .across_rows = .fade } },
            .range_square_across_rows = Content{ .range = true, .band = .{ .across_rows = .square } },
            .range_round_across_rows = Content{ .range = true, .band = .{ .across_rows = .round } },
            .range_blended_ends = Content{ .range = true, .band = .{ .blend_ends = true } },
            .range_bordered = Content{ .range = true, .band = .{ .bordered = true } },
            .range_full_height_bordered = Content{ .range = true, .band = .{ .height = 1, .bordered = true } },
            .range_and_today_in_other_months = Content{ .range = true, .reaching_other_months = true },
            .today_ring = Content{ .today_mark = .{ .look = .ring } },
            .today_fill = Content{ .today_mark = .{ .look = .fill } },
            .today_fill_and_ring = Content{ .today_mark = .{ .look = .fill_and_ring } },
            .today_ring_over_chosen_day = Content{ .today_over = .chosen_day, .today_mark = .{ .look = .ring } },
            .today_fill_over_chosen_day = Content{ .today_over = .chosen_day, .today_mark = .{ .look = .fill } },
            .today_fill_and_ring_over_chosen_day = Content{ .today_over = .chosen_day, .today_mark = .{ .look = .fill_and_ring } },
            .today_ring_over_range = Content{ .range = true, .today_over = .range_band, .today_mark = .{ .look = .ring } },
            .today_fill_over_range = Content{ .range = true, .today_over = .range_band, .today_mark = .{ .look = .fill } },
            .today_fill_and_ring_over_range = Content{ .range = true, .today_over = .range_band, .today_mark = .{ .look = .fill_and_ring } },
            .today_ring_over_range_end = Content{ .range = true, .today_over = .chosen_day, .today_mark = .{ .look = .ring } },
            .today_fill_over_range_end = Content{ .range = true, .today_over = .chosen_day, .today_mark = .{ .look = .fill } },
            .today_fill_and_ring_over_range_end = Content{ .range = true, .today_over = .chosen_day, .today_mark = .{ .look = .fill_and_ring } },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var day = preview_day;
            var range: DateRange = if (content.reaching_other_months)
                .{ .start = preview_day.addDays(-23), .end = preview_day.addDays(33) }
            else
                .{ .start = preview_day, .end = preview_day.addDays(12) };
            _ = of(widgets).calendar(ui, .of("preview.calendar"), &day, .{
                .range = if (content.range) &range else null,
                .today = preview_day.addDays(switch (content.today_over) {
                    .nothing => if (content.reaching_other_months) 54 else -2,
                    .chosen_day => 0,
                    .range_band => 5,
                }),
                .today_mark = content.today_mark,
                .label = "Sailing dates",
                .range_band = content.band,
            });
        }
    };

    pub const DatePicker = struct {
        pub const Content = struct { bounded: bool = false };

        pub const zuiPreviews = .{
            .any_day = Content{},
            .from_today = Content{ .bounded = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var day = preview_day;
            _ = of(widgets).datePicker(ui, .of("preview.date_picker"), &day, .{
                .today = preview_day,
                .earliest = if (content.bounded) preview_day else null,
                .label = "Sails on",
            });
        }
    };

    pub const TimePicker = struct {
        pub const Content = struct { step_minutes: u8 = 15, mode: TimeEntry = .typed, hour_cycle: HourCycle = .h24 };

        pub const zuiPreviews = .{
            .quarter_hours = Content{},
            .half_hours = Content{ .step_minutes = 30 },
            .steps = Content{ .mode = .steps },
            .columns = Content{ .mode = .columns, .step_minutes = 5 },
            .columns_12_hour = Content{ .mode = .columns, .step_minutes = 5, .hour_cycle = .h12 },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var time: Time = .{ .hour = 9, .minute = 45 };
            _ = of(widgets).timePicker(ui, .of("preview.time_picker"), &time, .{ .step_minutes = content.step_minutes, .mode = content.mode, .hour_cycle = content.hour_cycle, .label = "Departs at" });
        }
    };

    pub const Clock = struct {
        pub const Content = struct { hour: u8 = 9, minute: u8 = 45, daylight: ?Daylight = null };

        pub const zuiPreviews = .{
            .morning = Content{},
            .day = Content{ .hour = 14, .minute = 10 },
            .twilight = Content{ .hour = 19, .minute = 30 },
            .night = Content{ .hour = 23, .minute = 5 },
            .winter_dusk = Content{ .hour = 16, .minute = 10, .daylight = winter_daylight },
            .summer_evening = Content{ .hour = 20, .minute = 15, .daylight = summer_daylight },
            .midnight_sun = Content{ .hour = 23, .minute = 5, .daylight = .{ .sun = .always, .twilight = .always } },
            .polar_noon = Content{ .hour = 12, .minute = 0, .daylight = .{ .sun = .never, .twilight = .{ .between = .{ .from = .{ .hour = 9, .minute = 40 }, .until = .{ .hour = 14, .minute = 20 } } } } },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            of(widgets).clock(ui, .of("preview.clock"), .{ .hour = content.hour, .minute = content.minute }, .{ .label = "Departs at", .daylight = content.daylight });
        }
    };

    pub const PlaceClocks = struct {
        pub const Content = struct { there: ClockPlace };

        const here: ClockPlace = .{
            .name = "Lisbon",
            .local = .{ .date = preview_day, .time = .{ .hour = 17, .minute = 20 }, .offset_seconds = 0 },
            .daylight = winter_daylight,
        };

        pub const zuiPreviews = .{
            .same_day = Content{ .there = .{
                .name = "New York",
                .local = .{ .date = preview_day, .time = .{ .hour = 12, .minute = 20 }, .offset_seconds = -5 * 3600 },
                .daylight = winter_daylight,
            } },
            .next_day = Content{ .there = .{
                .name = "Auckland",
                .local = .{ .date = preview_day.addDays(1), .time = .{ .hour = 6, .minute = 20 }, .offset_seconds = 13 * 3600 },
                .daylight = summer_daylight,
            } },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            of(widgets).placeClocks(ui, .of("preview.place_clocks"), here, content.there, .{});
        }
    };

    pub const DropZone = struct {
        pub const Content = struct { refused_by_application: bool = false };

        pub const zuiPreviews = .{
            .waiting = Content{},
            .refused = Content{ .refused_by_application = true },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(preview_grid_width) } } });
            _ = of(widgets).dropZone(ui, .of("preview.drop_zone"), void, .{
                .accept = &.{ "image/*", ".pdf" },
                .message = "Drop the bill of lading here or",
                .refused_by_application = content.refused_by_application,
            });
            ui.close();
        }
    };

    pub const all = .{ Table, Tree, SplitPane, Toolbar, StatusBar, CommandPalette, PropertyGrid, ColorPicker, Calendar, DatePicker, TimePicker, Clock, PlaceClocks, DropZone };

    const winter_daylight: Daylight = .{
        .sun = .{ .between = .{ .from = .{ .hour = 8, .minute = 4 }, .until = .{ .hour = 15, .minute = 53 } } },
        .twilight = .{ .between = .{ .from = .{ .hour = 7, .minute = 24 }, .until = .{ .hour = 16, .minute = 33 } } },
    };
    const summer_daylight: Daylight = .{
        .sun = .{ .between = .{ .from = .{ .hour = 4, .minute = 43 }, .until = .{ .hour = 21, .minute = 21 } } },
        .twilight = .{ .between = .{ .from = .{ .hour = 3, .minute = 55 }, .until = .{ .hour = 22, .minute = 9 } } },
    };

    const preview_narrow_width = 240;

    const preview_swatches = [_]zui.Color{ .rgb(0xd94f30), .rgb(0x3366ff), .rgb(0x2e9e6a), .rgb(0x8a8f98), .rgba(0xf2b70080) };
    const preview_day: Date = .{ .year = 2026, .month = 11, .day = 12 };
    const preview_grid_width = 420;

    const preview_commands = [_]Command{
        .{ .label = "Open file", .shortcut = "Ctrl+O", .group = "File" },
        .{ .label = "Export as PNG", .shortcut = "Ctrl+E", .group = "File" },
        .{ .label = "Export as JPEG", .group = "File" },
        .{ .label = "Toggle grid", .shortcut = "Ctrl+G", .group = "View" },
        .{ .label = "Zoom to fit", .group = "View" },
    };

    const PreviewPhoto = struct {
        camera: []const u8 = "X100V",
        exposure: f32 = 0.5,
        iso: u16 = 400,
        mode: enum { auto, manual } = .auto,
        raw: bool = false,
        crop: struct { width: u16 = 6000, height: u16 = 4000 } = .{},

        pub const zui_inspector = .{ .fields = .{ .exposure = .{ .min = 0, .max = 1 }, .iso = .{ .label = "ISO" } } };
    };

    const preview_height = 200;
    const preview_tree_width = 240;
    const preview_pane_size = 120;

    const PreviewFile = struct {
        name: []const u8,
        kind: []const u8,
        kilobytes: u32,

        fn nameOf(file: *const PreviewFile, _: *[cell_text_capacity]u8) []const u8 {
            return file.name;
        }

        fn kindOf(file: *const PreviewFile, _: *[cell_text_capacity]u8) []const u8 {
            return file.kind;
        }

        fn sizeOf(file: *const PreviewFile, buffer: *[cell_text_capacity]u8) []const u8 {
            return std.fmt.bufPrint(buffer, "{d} KB", .{file.kilobytes}) catch "";
        }
    };

    const preview_file_columns = [_]Column(PreviewFile){
        .{ .title = "Name", .text = PreviewFile.nameOf },
        .{ .title = "Kind", .text = PreviewFile.kindOf, .width = 96 },
        .{ .title = "Size", .text = PreviewFile.sizeOf, .width = 88, .numeric = true },
    };

    const preview_files = [_]PreviewFile{
        .{ .name = "release-notes.md", .kind = "Text", .kilobytes = 12 },
        .{ .name = "harbor.png", .kind = "Image", .kilobytes = 840 },
        .{ .name = "budget.csv", .kind = "Table", .kilobytes = 96 },
        .{ .name = "intro.mp4", .kind = "Video", .kilobytes = 20480 },
        .{ .name = "notes.txt", .kind = "Text", .kilobytes = 4 },
        .{ .name = "logo.svg", .kind = "Image", .kilobytes = 18 },
    };

    const PreviewFolder = struct {
        title: []const u8,
        id: u64,
        children: []const PreviewFolder = &.{},

        fn name(folder: *const PreviewFolder) []const u8 {
            return folder.title;
        }

        fn subfolders(folder: *const PreviewFolder) []const PreviewFolder {
            return folder.children;
        }

        fn key(folder: *const PreviewFolder) u64 {
            return folder.id;
        }
    };

    const preview_folders = [_]PreviewFolder{
        .{ .title = "Projects", .id = 1, .children = &.{
            .{ .title = "Harbor", .id = 2 },
            .{ .title = "Field Guide", .id = 3, .children = &.{
                .{ .title = "Drafts", .id = 4 },
                .{ .title = "Photos", .id = 5 },
            } },
        } },
        .{ .title = "Archive", .id = 6, .children = &.{.{ .title = "2025", .id = 7 }} },
        .{ .title = "Shared", .id = 8 },
    };
};

const toolbar_overflow_most = 32;
const overflow_label = "More";
/// The share of the window's height above a command palette.
const palette_top_share = 0.2;
const palette_enter_slide = 8;
const palette_results_most = 8;
const property_label_share = 0.4;

const plane_rows = 4;
const plane_columns = 12;
/// Past the chroma of sRGB's most vivid colors, so the field reaches them.
const plane_chroma_most = 0.33;
/// A color with less chroma is a grey, whose hue means nothing.
const achromatic_chroma = 0.002;
/// Steps of lightness sampled for the edge of sRGB in each column.
const gamut_samples = 48;
const hue_segments = 12;
const hue_strip_lightness = 0.72;
const hue_strip_chroma = 0.14;
const hue_key_step = 1;
const alpha_key_step = 0.01;
const chroma_key_step = 0.005;
const lightness_key_step = 0.01;
const hex_capacity = 12;
const field_capacity = 40;
const calendar_weeks_shown = 6;
const calendar_picker_cells = 12;
const calendar_years_before_shown = 4;
const calendar_year_digits = 4;
const calendar_year_limit = 1_000_000;
const calendar_days_shown = calendar_weeks_shown * 7;
const range_band_least_height = 0.25;
const range_band_edge_columns = 0.5;
const range_band_short_fade_share = 0.5;
const range_end_dimmed_share = 0.5;
const range_band_ramp_steps = 4;
const date_field_width = 132;
const time_list_rows = 6;
const time_list_width = 112;
const two_digit_labels = labels: {
    var labels: [60][]const u8 = undefined;
    for (&labels, 0..) |*label, value| {
        const digits = [2]u8{ '0' + value / 10, '0' + value % 10 };
        label.* = &digits;
    }
    break :labels labels;
};
const twelve_hour_labels = labels: {
    var labels: [12][]const u8 = undefined;
    for (&labels, 0..) |*label, hour| label.* = if (hour == 0) two_digit_labels[12] else if (hour < 10) two_digit_labels[hour][1..] else two_digit_labels[hour];
    break :labels labels;
};
/// For each step from 1 to 60 minutes, the minutes it reaches in an hour.
const minute_labels_by_step = tables: {
    @setEvalBranchQuota(10_000);
    var tables: [60][]const []const u8 = undefined;
    for (&tables, 1..) |*table, step| {
        var labels: [(60 + step - 1) / step][]const u8 = undefined;
        for (&labels, 0..) |*label, row| label.* = two_digit_labels[row * step];
        const final = labels;
        table.* = &final;
    }
    break :tables tables;
};
const clock_diameter = 88;
const clock_symbol_side = 32;
const clock_hand_thickness = 3;
const clock_tick_length = 6;
const clock_hours = 12;
const clock_band_share = 0.5;
const clock_band_fade = 0.6;
const clock_symbol_icon_share = 0.62;
const clock_sun_mark_share = 2;
const place_clocks_gap_share = 4;
const clock_summary_capacity = 160;
const drop_refused_seconds = 1.5;

fn inGamut(color: zui_color.Oklch) zui.Color {
    return zui_color.colorOfLinear(color.toLinearInGamut(), color.alpha);
}

/// The darkest and the lightest at which sRGB shows `chroma` at `hue`, or
/// null where it shows it at no lightness.
fn gamutReach(hue: f32, chroma: f32) ?[2]f32 {
    var darkest: ?f32 = null;
    var lightest: f32 = 0;
    for (0..gamut_samples + 1) |sample| {
        const lightness = @as(f32, @floatFromInt(sample)) / gamut_samples;
        const tried: zui_color.Oklch = .{ .lightness = lightness, .chroma = chroma, .hue_degrees = hue };
        if (!zui_color.isInGamut(tried.toOklab().toLinear())) continue;
        if (darkest == null) darkest = lightness;
        lightest = lightness;
    }
    return if (darkest) |found| .{ found, lightest } else null;
}

/// "#3366ff", or "#3366ff80" for a translucent color.
fn hexText(color: zui.Color, buffer: *[hex_capacity]u8) []const u8 {
    if (color.a == 255) return std.fmt.bufPrint(buffer, "#{x:0>2}{x:0>2}{x:0>2}", .{ color.r, color.g, color.b }) catch "";
    return std.fmt.bufPrint(buffer, "#{x:0>2}{x:0>2}{x:0>2}{x:0>2}", .{ color.r, color.g, color.b, color.a }) catch "";
}

/// Six or eight hex digits, with or without a leading "#".
fn parseHex(text: []const u8) ?zui.Color {
    const trimmed = std.mem.trim(u8, text, " ");
    const digits = if (std.mem.startsWith(u8, trimmed, "#")) trimmed[1..] else trimmed;
    if (digits.len != 6 and digits.len != 8) return null;
    const value = std.fmt.parseInt(u32, digits, 16) catch return null;
    return if (digits.len == 6) .rgb(@intCast(value)) else .rgba(value);
}

/// "62% 0.140 250": lightness, chroma and hue in degrees.
fn oklchText(color: zui_color.Oklch, buffer: *[field_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.0}% {d:.3} {d:.0}", .{ color.lightness * 100, color.chroma, color.hue_degrees }) catch "";
}

/// What `oklchText` writes, the lightness as a percentage or a fraction.
fn parseOklch(text: []const u8, alpha: f32) ?zui_color.Oklch {
    var numbers: [3]f32 = undefined;
    var lightness_in_percent = false;
    var words = std.mem.tokenizeAny(u8, text, " ,");
    for (&numbers, 0..) |*number, index| {
        var word = words.next() orelse return null;
        if (index == 0 and std.mem.endsWith(u8, word, "%")) {
            lightness_in_percent = true;
            word = word[0 .. word.len - 1];
        }
        number.* = std.fmt.parseFloat(f32, word) catch return null;
        if (!std.math.isFinite(number.*)) return null;
    }
    if (words.next() != null) return null;
    const lightness = if (lightness_in_percent or numbers[0] > 1) numbers[0] / 100 else numbers[0];
    return .{
        .lightness = std.math.clamp(lightness, 0, 1),
        .chroma = std.math.clamp(numbers[1], 0, plane_chroma_most),
        .hue_degrees = @mod(numbers[2], 360),
        .alpha = alpha,
    };
}

fn monthsSinceYearZero(date: Date) i64 {
    return @as(i64, date.year) * 12 + date.month - 1;
}

fn monthStart(months_since_year_zero: i64) Date {
    return .{ .year = @intCast(@divFloor(months_since_year_zero, 12)), .month = @intCast(@mod(months_since_year_zero, 12) + 1), .day = 1 };
}

/// The day in a month's first week's first column, in the month before
/// unless the month starts on the week's first weekday.
fn firstShownDay(months_since_year_zero: i64, first_weekday: Weekday) i64 {
    const start = monthStart(months_since_year_zero);
    return start.dayNumber() - weekColumn(start.weekday(), first_weekday);
}

fn weekColumn(weekday: Weekday, first_weekday: Weekday) u8 {
    return @intCast(@mod(@as(i8, @intFromEnum(weekday)) - @as(i8, @intFromEnum(first_weekday)), 7));
}

/// A label, with a dot when `changed`; declare the editor, then close the row.
fn propertyRow(widgets: anytype, ui: anytype, label: []const u8, changed: bool) void {
    const row = widgets.style(ui, .property_row, .idle);
    var name = widgets.style(ui, .property_label, .idle).text;
    name.wrap = .words;
    ui.open(.{ .layout = .{
        .sizing = .{ .width = .grow, .height = .fitBetween(row.size[1], std.math.inf(f32)) },
        .padding = .{ .top = row.padding.top, .bottom = row.padding.bottom },
        .child_gap = row.gap,
        .child_alignment = .{ .y = .center },
    } });
    ui.open(.{ .layout = .{ .sizing = .{ .width = .{ .rule = .percent, .amount = property_label_share, .min = row.size[0] } }, .child_gap = row.gap / 2, .child_alignment = .{ .y = .center } } });
    centeredText(ui, label, name, .vertical);
    if (changed) {
        const dot = widgets.style(ui, .property_changed, .idle);
        ui.box(.{ .decoration = .{ .background = dot.background, .corner_radius = dot.corner_radius, .corner_shape = dot.corner_shape }, .layout = .{ .sizing = .{ .width = .fixed(dot.size[0]), .height = .fixed(dot.size[0]) } } });
    }
    ui.close();
}

fn changedFromDefault(comptime Field: type, value: Field, comptime default: ?Field) bool {
    const original = default orelse return false;
    return switch (@typeInfo(Field)) {
        .bool, .int, .float, .@"enum" => value != original,
        .pointer => if (Field == []const u8) !std.mem.eql(u8, value, original) else false,
        else => false,
    };
}

/// A field's entry in its struct's `zui_inspector`, or none.
fn declaredOptions(comptime T: type, comptime name: []const u8) DeclaredOptions(T, name) {
    if (DeclaredOptions(T, name) == NoOptions) return .{};
    return @field(T.zui_inspector.fields, name);
}

fn DeclaredOptions(comptime T: type, comptime name: []const u8) type {
    if (!@hasDecl(T, "zui_inspector")) return NoOptions;
    const Fields = @TypeOf(T.zui_inspector.fields);
    return if (@hasField(Fields, name)) @FieldType(Fields, name) else NoOptions;
}

const NoOptions = struct {};

fn optionOf(comptime options: anytype, comptime key: []const u8, comptime fallback: anytype) @TypeOf(fallback) {
    return if (@hasField(@TypeOf(options), key)) @field(options, key) else fallback;
}

/// "max_fps" is "Max fps".
fn labelOf(comptime identifier: []const u8) []const u8 {
    return comptime blk: {
        var bytes: [identifier.len]u8 = identifier[0..identifier.len].*;
        for (&bytes) |*byte| {
            if (byte.* == '_') byte.* = ' ';
        }
        if (bytes.len != 0) bytes[0] = std.ascii.toUpper(bytes[0]);
        const label = bytes;
        break :blk &label;
    };
}

/// Where `query` first falls in `label`, ignoring case; the whole of an
/// empty query matches at the start.
fn matchOf(label: []const u8, query: []const u8) ?[2]usize {
    if (query.len == 0) return .{ 0, 0 };
    const at = std.ascii.indexOfIgnoreCase(label, query) orelse return null;
    return .{ at, at + query.len };
}

fn matchCount(commands: []const Command, query: []const u8) usize {
    var count: usize = 0;
    for (commands) |command| {
        if (matchOf(command.label, query) != null) count += 1;
    }
    return count;
}

/// The index in `commands` of the match at `position` among the matches.
fn commandAt(commands: []const Command, query: []const u8, position: usize) ?usize {
    var seen: usize = 0;
    for (commands, 0..) |command, index| {
        if (matchOf(command.label, query) == null) continue;
        if (seen == position) return index;
        seen += 1;
    }
    return null;
}

/// How far the arrows move a split pane's divider or a column's edge.
const keyboard_step = 16;
const divider_hover_seconds = 0.15;
/// Measured for a row's height, which no text of the row may outgrow.
const line_sample = "Ag";

fn TreeWalk(comptime Node: type) type {
    return struct {
        const Found = struct {
            node: ?*const Node = null,
            parent: ?*const Node = null,
            /// The nodes beside it, under its parent or among the roots.
            siblings: []const Node = &.{},
            previous: ?*const Node = null,
            next: ?*const Node = null,
            first: ?*const Node = null,
            last: ?*const Node = null,
        };

        /// The node of `key` among those shown, and the rows around it.
        fn locate(roots: []const Node, options: anytype, key: u64) Found {
            var found: Found = .{};
            var previous: ?*const Node = null;
            visit(roots, options, key, null, &found, &previous);
            return found;
        }

        fn visit(nodes: []const Node, options: anytype, key: u64, parent: ?*const Node, found: *Found, previous: *?*const Node) void {
            for (nodes) |*node| {
                if (found.first == null) found.first = node;
                found.last = node;
                if (found.node != null and found.next == null) found.next = node;
                const node_key = options.key(node);
                if (found.node == null and node_key == key) found.* = .{ .node = node, .parent = parent, .siblings = nodes, .previous = previous.*, .first = found.first, .last = node };
                previous.* = node;
                const children = options.children(node);
                if (children.len != 0 and options.expanded.contains(node_key)) visit(children, options, key, node, found, previous);
            }
        }
    };
}

fn RowSource(comptime Row: type) type {
    return zui_widgets.ItemSource(Row, "row");
}

fn checkRows(comptime Row: type, comptime Rows: type) void {
    const info = @typeInfo(Rows);
    if (info == .pointer and info.pointer.size == .slice and info.pointer.child == Row) return;
    if (info == .pointer and info.pointer.size == .one and @typeInfo(info.pointer.child) == .array and @typeInfo(info.pointer.child).array.child == Row) return;
    const Source = if (info == .pointer and info.pointer.size == .one) info.pointer.child else Rows;
    if (@typeInfo(Source) == .@"struct" and @hasDecl(Source, "count") and @hasDecl(Source, "row")) return;
    @compileError("zui_widgets_data: table needs its rows as a slice of " ++ @typeName(Row) ++ " or a value with `count()` and `row(index)`, got " ++ @typeName(Rows));
}

test {
    _ = @import("tests.zig");
    _ = @import("daylight_tests.zig");
    _ = @import("time_zone_tests.zig");
}
