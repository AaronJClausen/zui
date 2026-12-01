const zui_assist = @import("zui_assist");

const Person = struct { name: []const u8 };
const Schedule = struct { week: u16, owner: *Person };

const App = struct {
    schedule: Schedule,

    pub fn zuiJournal(app: *App) struct { schedule: *Schedule } {
        return .{ .schedule = &app.schedule };
    }
};

comptime {
    zui_assist.checkJournal(App);
}
