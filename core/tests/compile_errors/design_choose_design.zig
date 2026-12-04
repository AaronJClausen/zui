const zui_design = @import("zui_design");

export fn chooseTheSecondDesign() void {
    var choices: zui_design.Choices = .{};
    zui_design.choose(&choices, zui_design.default.factors, .design, 1);
}
