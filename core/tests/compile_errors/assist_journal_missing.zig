const zui_assist = @import("zui_assist");

const App = struct {};

export fn size() usize {
    return @sizeOf(zui_assist.Journal(App, .{}));
}
