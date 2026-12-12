const std = @import("std");
const zui = @import("zui");
const zui_appearance = @import("zui_appearance");
const zui_widgets_data = @import("zui_widgets_data");
const entries = @import("entries.zig");
const producer = @import("producer.zig");
const ui_types = @import("ui.zig");

const Entry = entries.Entry;
const Level = entries.Level;

/// A live feed: what a producer on another thread publishes, in a list that
/// only declares the rows in view, which can be paused and filtered.
/// It points into itself, so it stays where `init` found it.
pub const App = struct {
    pub const Ui = ui_types.Ui;
    pub const Text = ui_types.Text;

    pub const pause_id: zui.Id = .of("feed.pause");
    pub const outage_id: zui.Id = .of("feed.outage");
    pub const search_id: zui.Id = .of("feed.search");
    pub const retry_id: zui.Id = zui.Id.of("feed.failed").child("action");
    pub const clear_id: zui.Id = zui.Id.of("feed.no_matches").child("action");

    sources: producer.Sources,
    work: producer.Work,
    running_work: std.Io.Group,
    connection: producer.Connection,
    log: entries.Log,
    filter: entries.Filter,
    paused: bool,
    /// While paused, the entries before this place are the ones the list shows.
    shown_through: u64,
    /// The places of the entries that pass the filter, newest first.
    matching: [entries.Log.capacity]u64,
    matching_count: usize,
    designs: [1]zui.design.Design,
    appearance: zui_appearance.State(ui_types.Tokens),

    pub fn init(app: *App, text: *ui_types.Text) !void {
        app.* = .{
            .sources = .{},
            .work = .{},
            .running_work = .init,
            .connection = .connecting,
            .log = .{},
            .filter = undefined,
            .paused = false,
            .shown_through = 0,
            .matching = undefined,
            .matching_count = 0,
            .designs = .{try ui_types.design(text)},
            .appearance = .{ .designs = &app.designs },
        };
        app.filter.init();
    }

    pub fn deinit(app: *App, io: std.Io) void {
        app.running_work.cancel(io);
    }

    /// Runs between frames, where work may start.
    pub fn startWork(app: *App, io: std.Io, waker: zui.Waker) void {
        app.work.start(&app.sources, &app.running_work, io, waker);
    }

    pub fn declare(app: *App, ui: *Ui) void {
        _ = app.appearance.follow(ui.environment());
        app.receive(ui);
        const tokens = &app.appearance.tokens;
        const widgets: ui_types.Widgets = .{ .skin = .{ .tokens = tokens } };
        if (ui.chordPressed(.{ .key = .f, .modifiers = .{ .control = true } })) ui.requestFocus(search_id);

        ui.open(.{
            .id = .of("window"),
            .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(tokens.space(.l)), .child_gap = tokens.space(.m) },
            .decoration = .{ .background = tokens.colors.get(.idle).get(.background) },
        });
        defer ui.close();
        app.declareHeading(ui, widgets);
        app.declareToolbar(ui, widgets);
        if (app.declareFilter(ui, widgets)) app.select();
        app.declareList(ui, widgets);
        app.declareFooter(ui, widgets);
    }

    /// Takes what the producer published since the last frame.
    fn receive(app: *App, ui: *Ui) void {
        if (ui.source(.connection).get()) |connection| app.connection = connection;
        var arrived = ui.source(.entries).items();
        while (arrived.next()) |entry| app.log.append(entry.*);
        if (!app.paused) app.shown_through = app.log.total;
        app.select();
    }

    fn select(app: *App) void {
        app.matching_count = 0;
        var place = app.shown_through;
        while (place > app.log.oldestKept()) {
            place -= 1;
            if (!app.filter.matches(app.log.at(place))) continue;
            app.matching[app.matching_count] = place;
            app.matching_count += 1;
        }
    }

    fn declareHeading(app: *App, ui: *Ui, widgets: ui_types.Widgets) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = app.appearance.tokens.space(.m), .child_alignment = .{ .y = .center } } });
        defer ui.close();
        ui.open(.{ .semantics = .{ .role = .heading, .label = "Feed" }, .layout = .{ .sizing = .{ .width = .grow } } });
        widgets.labelWith(ui, "Feed", .{ .role = .headline });
        ui.close();
        const state: struct { []const u8, zui_widgets_tone } = if (app.work.unavailable) .{ "Stopped", .danger } else if (app.paused) .{ "Paused", .warning } else switch (app.connection) {
            .connecting => .{ "Connecting", .neutral },
            .connected => .{ "Live", .success },
            .failed => .{ "Disconnected", .danger },
        };
        widgets.badge(ui, .of("feed.state"), state[0], .{ .tone = state[1] });
    }

    fn declareToolbar(app: *App, ui: *Ui, widgets: ui_types.Widgets) void {
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = app.appearance.tokens.space(.s), .child_alignment = .{ .y = .center } } });
        defer ui.close();
        if (widgets.button(ui, pause_id, if (app.paused) "Resume" else "Pause", .{ .variant = .secondary })) {
            app.paused = !app.paused;
            app.shown_through = app.log.total;
        }
        if (widgets.button(ui, outage_id, "Simulate outage", .{ .variant = .secondary, .disabled = app.connection != .connected })) app.work.simulateOutage();
    }

    /// Whether the filter changed.
    fn declareFilter(app: *App, ui: *Ui, widgets: ui_types.Widgets) bool {
        var changed = widgets.searchField(ui, search_id, &app.filter.query, .{ .placeholder = "Filter messages", .shortcut = "Ctrl F" }).changed;
        ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = app.appearance.tokens.space(.s) } });
        defer ui.close();
        inline for (.{ .{ Level.info, "Info" }, .{ Level.warning, "Warnings" }, .{ Level.failure, "Failures" } }) |level| {
            const shown = widgets.chip(ui, .of("feed.level." ++ @tagName(level[0])), level[1], .{ .selected = &app.filter.shows_level.values[@intFromEnum(level[0])] });
            if (shown.toggled) changed = true;
        }
        return changed;
    }

    fn declareList(app: *App, ui: *Ui, widgets: ui_types.Widgets) void {
        const data = zui_widgets_data.of(widgets);
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = app.appearance.tokens.space(.m) } });
        defer ui.close();
        if (app.work.unavailable) {
            _ = widgets.banner(ui, .of("feed.unavailable"), .{ .tone = .warning, .title = "No feed", .message = "This system cannot run the producer in the background." });
            return;
        }
        if (app.connection == .failed) {
            const lost = widgets.banner(ui, .of("feed.failed"), .{ .tone = .danger, .title = "Connection lost", .message = "The feed stopped. What arrived before is kept.", .action = "Try again" });
            if (lost.acted) app.work.reconnect();
        }
        if (app.log.total == 0) {
            switch (app.connection) {
                .connecting => widgets.skeleton(ui, .of("feed.loading"), .{ .shape = .{ .lines = 5 }, .label = "Connecting" }),
                .connected => _ = widgets.emptyState(ui, .of("feed.empty"), .{ .icon = .info, .title = "Waiting for events", .message = "They appear here as they arrive." }),
                .failed => {},
            }
        } else if (app.matching_count == 0) {
            const cleared = widgets.emptyState(ui, .of("feed.no_matches"), .{ .icon = .search, .title = "No matches", .message = "Nothing received matches the filter.", .action = "Clear filters", .action_variant = .secondary });
            if (cleared) {
                app.filter.clear();
                app.select();
            }
        } else {
            _ = data.table(ui, .of("feed.entries"), Entry, Rows{ .log = &app.log, .places = app.matching[0..app.matching_count] }, .{ .columns = &columns, .label = "Entries" });
        }
    }

    fn declareFooter(app: *App, ui: *Ui, widgets: ui_types.Widgets) void {
        var text: [64]u8 = undefined;
        const shown = std.fmt.bufPrint(&text, "{d} of {d} shown{s}", .{ app.matching_count, app.log.total -| app.log.oldestKept(), if (app.paused) ", paused" else "" }) catch unreachable;
        widgets.labelWith(ui, shown, .{ .role = .caption, .tone = .muted });
    }
};

const zui_widgets_tone = @import("zui_widgets").BadgeTone;

/// The rows of the list: the entries at `places`, as the table asks for them.
const Rows = struct {
    log: *const entries.Log,
    places: []const u64,

    pub fn count(rows: Rows) usize {
        return rows.places.len;
    }

    pub fn row(rows: Rows, index: usize) Entry {
        return rows.log.at(rows.places[index]).*;
    }
};

const columns = [_]zui_widgets_data.Column(Entry){
    .{ .title = "#", .text = numberText, .width = 64, .numeric = true, .sortable = false },
    .{ .title = "Level", .text = levelText, .width = 88, .sortable = false },
    .{ .title = "Message", .text = messageText, .sortable = false },
};

fn numberText(entry: *const Entry, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}", .{entry.number}) catch unreachable;
}

fn levelText(entry: *const Entry, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return switch (entry.level) {
        .info => "Info",
        .warning => "Warning",
        .failure => "Failure",
    };
}

fn messageText(entry: *const Entry, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
    return entry.message_bytes[0..entry.message_len];
}
