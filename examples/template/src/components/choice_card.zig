const std = @import("std");
const zui = @import("zui");
const Kit = @import("../kit.zig").Kit;
const Ui = @import("../ui.zig").Ui;

/// The look in roles, so it follows every theme, contrast and text size.
const ChoiceCard = struct {
    pub const Part = enum { container, container_selected, title, title_selected, detail, detail_selected };

    pub const zuiAppearance = zui.design.Appearance(Part, .{
        .container = .{ .surface = .surface_raised, .outline = .outline, .shape = .container, .padding = .{ .x = .l, .y = .m }, .gap = .xs, .target = .pointer },
        .container_selected = .{ .surface = .accent_container, .outline = .accent, .shape = .container, .padding = .{ .x = .l, .y = .m }, .gap = .xs, .target = .pointer, .cue = "the word Chosen under its detail" },
        .title = .{ .text = .on_surface, .type = .body_strong, .on = .container },
        .title_selected = .{ .text = .on_accent_container, .type = .body_strong, .on = .container_selected },
        .detail = .{ .text = .on_surface_muted, .type = .label, .on = .container },
        .detail_selected = .{ .text = .on_accent_container, .type = .label, .on = .container_selected },
    });

    pub const zuiDistinguish = .{
        .{ .container, .container_selected },
    };
};

pub const Options = struct {
    title: []const u8,
    detail: []const u8,
    selected: bool,
};

/// One of a few choices that each need a line of explanation. True in the
/// frame it is chosen, by a click, Enter or Space, or an assistive
/// technology.
///
/// ```zig
/// if (choice_card.declare(ui, kit, .of("plan.team"), .{ .title = "Team", .detail = "Up to 20 people.", .selected = screen.plan == .team })) screen.plan = .team;
/// ```
pub fn declare(ui: *Ui, kit: Kit, id: zui.Id, options: Options) bool {
    const look = kit.tokens.look(ChoiceCard, if (options.selected) .container_selected else .container, ui.widgetState(id));
    ui.open(.{
        .id = id,
        .focusable = true,
        .cursor = .pointer,
        .semantics = .{ .role = .radio, .label = options.title, .state = .{ .checked = options.selected } },
        .decoration = look.decoration,
        .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = look.padding, .child_gap = look.gap },
    });
    defer ui.close();
    ui.text(options.title, kit.tokens.look(ChoiceCard, if (options.selected) .title_selected else .title, .idle).text);
    const detail = kit.tokens.look(ChoiceCard, if (options.selected) .detail_selected else .detail, .idle).text;
    ui.text(options.detail, detail);
    if (options.selected) ui.text("Chosen", detail);
    return ui.clicked(id);
}

pub fn preview(ui: *Ui, kit: Kit) void {
    _ = declare(ui, kit, .of("preview.choice_card.one"), .{ .title = "Just me", .detail = "One person, on every device.", .selected = true });
    _ = declare(ui, kit, .of("preview.choice_card.team"), .{ .title = "Team", .detail = "Up to 20 people, with shared folders and one bill for everyone.", .selected = false });
}
