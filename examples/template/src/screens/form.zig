const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const Harness = @import("../harness.zig").Harness;
const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

/// Fields checked when they are sent, each mistake told beside its field,
/// and what was typed kept until it is saved.
pub const Screen = struct {
    pub const title = "Form";
    pub const name_id: zui.Id = .of("form.name");
    pub const save_id: zui.Id = .of("form.save");

    const Reply = enum { email, phone, none };

    name_storage: [80]u8 = undefined,
    name: zui_widgets.EditableText = undefined,
    email_storage: [120]u8 = undefined,
    email: zui_widgets.EditableText = undefined,
    reply: Reply = .email,
    mistakes_shown: bool = false,
    saved_count: u32 = 0,

    pub fn init(screen: *Screen) void {
        screen.name = .init(&screen.name_storage, "");
        screen.email = .init(&screen.email_storage, "");
    }

    pub fn declare(screen: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("form"), title);
        defer page.end(ui);
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .{ .rule = .grow, .amount = 1, .max = 480 * kit.text_scale } }, .child_gap = kit.tokens.space(.l) } });
        defer ui.close();

        const name = kit.widgets.textField(ui, name_id, &screen.name, .{ .label = "Name", .show_label = true, .error_message = if (screen.mistakes_shown) screen.nameMistake() else "" });
        const email = kit.widgets.textField(ui, .of("form.email"), &screen.email, .{ .label = "Email", .show_label = true, .purpose = .email, .help = "Used only to reply to you.", .error_message = if (screen.mistakes_shown) screen.emailMistake() else "" });
        kit.widgets.labelWith(ui, "Reply by", .{ .role = .label });
        _ = kit.widgets.radioGroup(ui, .of("form.reply"), &screen.reply, .{ .label = "Reply by" });
        const save = kit.widgets.button(ui, save_id, "Save", .{});
        if (save or name.submitted or email.submitted) screen.submit(ui, kit);
    }

    fn submit(screen: *Screen, ui: *Ui, kit: Kit) void {
        screen.mistakes_shown = true;
        if (screen.nameMistake().len != 0) return ui.requestFocus(name_id);
        if (screen.emailMistake().len != 0) return ui.requestFocus(.of("form.email"));
        screen.mistakes_shown = false;
        screen.saved_count += 1;
        _ = kit.notices.push(.{ .message = "Saved", .tone = .success });
    }

    fn nameMistake(screen: *const Screen) []const u8 {
        return if (std.mem.trim(u8, screen.name.slice(), " ").len == 0) "Enter a name." else "";
    }

    fn emailMistake(screen: *const Screen) []const u8 {
        if (screen.reply != .email and screen.email.len == 0) return "";
        return if (std.mem.indexOfScalar(u8, screen.email.slice(), '@') == null) "Enter an address like ada@example.com." else "";
    }
};

test "a mistake keeps the form unsaved and moves focus to its field" {
    var harness: Harness = undefined;
    try harness.init(.form);
    defer harness.deinit();
    const screen = &harness.app.screens.form;

    _ = try harness.click(Screen.save_id);
    try harness.settle();
    try std.testing.expectEqual(0, screen.saved_count);
    try std.testing.expect(harness.ui.focused(Screen.name_id));

    screen.name.set("Ada");
    screen.email.set("ada@example.com");
    try harness.settle();
    _ = try harness.click(Screen.save_id);
    try std.testing.expectEqual(1, screen.saved_count);
}
