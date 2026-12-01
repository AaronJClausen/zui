const zui_assist = @import("zui_assist");

const HarbourModel = struct {
    pub fn zuiCancel(_: *HarbourModel, _: zui_assist.TurnId) void {}
};

comptime {
    zui_assist.checkModel(HarbourModel);
}
