const zui_assist = @import("zui_assist");

const Vessel = struct { id: u32, berth: u8 };

const VesselTable = struct {
    rows: [8]Vessel,

    pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id };
};

const App = struct {
    vessels: VesselTable,

    pub fn zuiJournal(app: *App) struct { vessels: *VesselTable } {
        return .{ .vessels = &app.vessels };
    }
};

comptime {
    zui_assist.checkJournal(App);
}
