const zui_assist = @import("zui_assist");

export fn size() usize {
    return @sizeOf(zui_assist.Answers(100));
}
