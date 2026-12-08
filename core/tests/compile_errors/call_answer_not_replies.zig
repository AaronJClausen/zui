const zui = @import("zui");
const zui_async = @import("zui_async");

const Quotes = zui_async.Stream(u64, .{ .capacity = 4 });
const Ui = zui.Context(.{ .limits = .{ .max_service_calls = 4 }, .Sources = struct { quotes: Quotes = .{} } });

export fn entry(ui: *Ui) void {
    _ = ui.call(.read_clipboard, .quotes);
}
