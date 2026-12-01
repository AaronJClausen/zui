const zui_assist = @import("zui_assist");

const Schedule = struct {
    slots: []u8,

    pub fn zuiSnapshot(_: *const Schedule, _: *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void {}
    pub fn zuiRestore(_: *Schedule, _: *zui_assist.SnapshotReader) void {}
};

const App = struct {
    schedule: Schedule,

    pub fn zuiJournal(app: *App) struct { schedule: *Schedule } {
        return .{ .schedule = &app.schedule };
    }
};

comptime {
    zui_assist.checkJournal(App);
}
