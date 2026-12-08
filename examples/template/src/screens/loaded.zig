const std = @import("std");
const zui = @import("zui");
const Entries = @import("../work/loaded.zig").Entries;
const Harness = @import("../harness.zig").Harness;
const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

/// What background work fetched: while it loads, when it fails, when there
/// is nothing, and when there is.
pub const Screen = struct {
    pub const title = "Loaded";
    pub const retry_id: zui.Id = zui.Id.of("loaded.failed").child("action");

    pub fn declare(_: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("loaded"), title);
        defer page.end(ui);
        switch (ui.source(.loaded).status()) {
            .idle, .running => kit.widgets.skeleton(ui, .of("loaded.waiting"), .{ .shape = .{ .lines = 4 } }),
            .failed, .canceled => {
                const failed = kit.widgets.banner(ui, .of("loaded.failed"), .{ .tone = .danger, .title = "Could not load", .message = "Check the connection, then try again.", .action = "Try again" });
                if (failed.acted) kit.work.loaded.refresh();
            },
            .ready => |entries| declareEntries(ui, kit, &entries),
        }
    }

    fn declareEntries(ui: *Ui, kit: Kit, entries: *const Entries) void {
        if (entries.count == 0) {
            if (kit.widgets.emptyState(ui, .of("loaded.empty"), .{ .icon = .info, .title = "No entries", .action = "Refresh" })) kit.work.loaded.refresh();
            return;
        }
        for (entries.slice()) |name| kit.widgets.labelWith(ui, name, .{ .wrap = .words });
        if (kit.widgets.button(ui, .of("loaded.refresh"), "Refresh", .{ .variant = .secondary })) kit.work.loaded.refresh();
    }
};

test "a failed load offers to try again" {
    var harness: Harness = undefined;
    try harness.init(.loaded);
    defer harness.deinit();
    harness.app.work.loaded.wanted = false;

    try harness.deliver(.{ .loaded = .{ .failed = error.ConnectionRefused } });
    try harness.settle();
    _ = try harness.click(Screen.retry_id);
    try std.testing.expect(harness.app.work.loaded.wanted);
}
