const zui_assist = @import("zui_assist");

const App = struct {
    names: []const u8,

    pub fn zuiJournal(app: *App) struct { names: *[]const u8 } {
        return .{ .names = &app.names };
    }
};

comptime {
    zui_assist.checkJournal(App);
}
