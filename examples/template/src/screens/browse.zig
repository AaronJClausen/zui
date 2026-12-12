const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const Harness = @import("../harness.zig").Harness;
const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

const Item = struct {
    key: u64,
    name: []const u8,
    group: []const u8,
    notes: []const u8,

    fn nameText(item: *const Item, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return item.name;
    }

    fn keyOf(item: *const Item) u64 {
        return item.key;
    }

    fn matches(item: Item, query: []const u8) bool {
        return std.ascii.indexOfIgnoreCase(item.name, query) != null or std.ascii.indexOfIgnoreCase(item.group, query) != null;
    }
};

const sample_items = [_]Item{
    .{ .key = 1, .name = "Alder", .group = "Broadleaf", .notes = "Grows beside water, and its roots feed the soil around it." },
    .{ .key = 2, .name = "Beech", .group = "Broadleaf", .notes = "Casts a deep shade and keeps its dry leaves through winter." },
    .{ .key = 3, .name = "Cedar", .group = "Conifer", .notes = "Its wood is fragrant and lasts outdoors for decades." },
    .{ .key = 4, .name = "Larch", .group = "Conifer", .notes = "Drops its needles each autumn, which few conifers do." },
    .{ .key = 5, .name = "Rowan", .group = "Broadleaf", .notes = "Bears red berries that birds eat before the first frost." },
};

const columns = [_]zui_widgets_data.Column(Item){
    .{ .title = "Name", .text = Item.nameText, .sortable = false },
};

/// A list to search, beside the chosen item's details, or in front of them
/// where both do not fit.
pub const Screen = struct {
    pub const title = "Browse";
    pub const search_id: zui.Id = .of("browse.search");
    pub const clear_id: zui.Id = zui.Id.of("browse.none").child("action");

    query_storage: [64]u8 = undefined,
    query: zui_widgets.EditableText = undefined,
    matching: [sample_items.len]Item = sample_items,
    match_count: usize = sample_items.len,
    selected: ?u64 = null,
    /// Where only one pane fits, whether it is the details.
    reading_details: bool = false,

    pub fn init(screen: *Screen) void {
        screen.query = .init(&screen.query_storage, "");
    }

    pub fn declare(screen: *Screen, ui: *Ui, kit: Kit) void {
        kit.filledPage(ui, .of("browse"), title);
        defer ui.close();
        if (kit.fits(600)) {
            ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = kit.tokens.space(.xl) } });
            defer ui.close();
            screen.declareList(ui, kit, .fixed(260 * kit.text_scale));
            screen.declareDetails(ui, kit);
        } else if (screen.reading_details and screen.selected != null) {
            if (kit.widgets.button(ui, .of("browse.back"), "Back to the list", .{ .variant = .secondary })) screen.reading_details = false;
            screen.declareDetails(ui, kit);
        } else {
            screen.declareList(ui, kit, .grow);
        }
    }

    fn declareList(screen: *Screen, ui: *Ui, kit: Kit, width: zui.Sizing) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = width, .height = .grow }, .child_gap = kit.tokens.space(.m) } });
        defer ui.close();
        if (kit.widgets.searchField(ui, search_id, &screen.query, .{ .label = "Search by name or group" }).changed) screen.filter();
        if (screen.match_count == 0) {
            const no_matches = kit.widgets.emptyState(ui, .of("browse.none"), .{ .icon = .search, .title = "No matches", .message = "Try a shorter word.", .action = "Clear search", .action_variant = .secondary });
            if (no_matches) {
                screen.query.set("");
                screen.filter();
            }
            return;
        }
        var selected_storage: [1]u64 = undefined;
        var selected: zui_widgets_data.KeySet = .init(&selected_storage);
        if (screen.selected) |key| _ = selected.insert(key);
        const list = kit.data().table(ui, .of("browse.list"), Item, screen.matching[0..screen.match_count], .{ .columns = &columns, .selection = &selected, .key = Item.keyOf, .label = title });
        if (list.selection_changed) screen.selected = if (selected.len == 1) selected.keys()[0] else null;
        if (list.activated != null) screen.reading_details = true;
        if (!kit.fits(600)) {
            if (kit.widgets.button(ui, .of("browse.open"), "Show details", .{ .disabled = screen.selected == null, .width = .grow })) screen.reading_details = true;
        }
    }

    fn declareDetails(screen: *Screen, ui: *Ui, kit: Kit) void {
        const details = kit.widgets.scrollArea(ui, .of("browse.details"), .{ .label = "Details", .child_gap = kit.tokens.space(.m) });
        defer details.end(ui);
        const item = screen.selectedItem() orelse {
            _ = kit.widgets.emptyState(ui, .of("browse.unchosen"), .{ .title = "Nothing chosen", .message = "Choose one from the list to read about it." });
            return;
        };
        kit.widgets.labelWith(ui, item.name, .{ .role = .title, .wrap = .words });
        kit.widgets.badge(ui, .of("browse.group"), item.group, .{});
        kit.widgets.labelWith(ui, item.notes, .{ .wrap = .words });
    }

    fn selectedItem(screen: *const Screen) ?Item {
        const key = screen.selected orelse return null;
        for (sample_items) |item| if (item.key == key) return item;
        return null;
    }

    fn filter(screen: *Screen) void {
        screen.match_count = 0;
        for (sample_items) |item| {
            if (!item.matches(screen.query.slice())) continue;
            screen.matching[screen.match_count] = item;
            screen.match_count += 1;
        }
    }
};

test "a search narrows the list, and one that finds nothing can be cleared" {
    var harness: Harness = undefined;
    try harness.init(.browse);
    defer harness.deinit();
    const screen = &harness.app.screens.browse;

    _ = try harness.focus(Screen.search_id);
    _ = try harness.typeText("con");
    try std.testing.expectEqual(2, screen.match_count);
    _ = try harness.typeText("crete");
    try std.testing.expectEqual(0, screen.match_count);
    try harness.settle();
    _ = try harness.click(Screen.clear_id);
    try std.testing.expectEqual(sample_items.len, screen.match_count);
}
