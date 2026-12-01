const std = @import("std");
const zui_assist = @import("zui_assist");

const HarbourModel = struct {
    pub fn zuiTurn(_: *HarbourModel, _: std.Io, _: *const zui_assist.Conversation, _: zui_assist.AnswerSink) zui_assist.TurnError!void {}
    pub fn zuiCancel(_: *HarbourModel) void {}
};

comptime {
    zui_assist.checkModel(HarbourModel);
}
