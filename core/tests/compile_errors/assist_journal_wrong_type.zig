const zui_assist = @import("zui_assist");

const App = struct {
    pub fn zuiJournal(_: *App) void {}
};

comptime {
    zui_assist.checkJournal(App);
}
