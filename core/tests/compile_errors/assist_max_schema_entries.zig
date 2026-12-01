const zui_assist = @import("zui_assist");

const App = struct {
    tides: [4]u8,

    pub fn zuiJournal(app: *App) struct { tides: *[4]u8 } {
        return .{ .tides = &app.tides };
    }
};

export fn size() usize {
    return @sizeOf(zui_assist.Journal(App, .{ .max_schema_entries = 8 }));
}
