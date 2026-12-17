const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets.zig");
const zui_design = @import("zui_design");

const testing = std.testing;
const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
const Tokens = zui.design.Tokens(Ui, void);
const Parts = zui_widgets.DesignedParts;
const Part = Parts.Part;

/// A control or a row whose height is a `ControlSize`'s or its own, its
/// label centered in it: its vertical room is the height's, not a tier.
const centered_in_a_height = [_]Part{
    .disclosure,               .button,                   .button_secondary,   .button_tonal,           .button_tertiary,
    .button_danger,            .text_field,               .text_field_error,   .dropdown,               .dropdown_option,
    .dropdown_option_selected, .tab,                      .tab_selected,       .tab_pill,               .tab_pill_selected,
    .navigation_item,          .navigation_item_selected, .crumb,              .crumb_current,          .segment,
    .segment_selected,         .search_field,             .chip,               .chip_selected,          .menu_item,
    .menu_item_danger,         .table_row,                .table_row_selected, .table_row_alternate,    .tree_row,
    .tree_row_selected,        .toolbar,                  .status_bar,         .command_palette_result, .command_palette_result_selected,
    .time_field,
};

/// A mark inside a line of text, as tall as the line.
const inline_marks = [_]Part{
    .badge,                 .badge_accent,             .badge_success,           .badge_warning,        .badge_danger,
    .search_field_shortcut, .command_palette_shortcut, .time_segment,            .number_stepper_value, .toolbar_separator,
    .code_view_gutter,      .code_view_level_error,    .code_view_level_warning, .code_view_level_info,
};

/// A line of text on the page, spaced from its neighbors by a gap.
const text_between_gaps = [_]Part{ .divider, .group_box_title, .group_box_description };

/// A stack with room along one axis, the container beside it giving the other.
const stacks = [_]Part{ .toast_stack, .property_row };

fn isNamed(comptime names: []const Part, part: Part) bool {
    return std.mem.indexOfScalar(Part, names, part) != null;
}

fn padsOneAxisOnly(part: Part) bool {
    return switch (part) {
        inline else => |known| comptime blk: {
            const padding = Parts.zuiAppearance.of(known).padding;
            break :blk (padding.x == .none) != (padding.y == .none);
        },
    };
}

fn padsBothAxes(part: Part) bool {
    return switch (part) {
        inline else => |known| comptime blk: {
            const padding = Parts.zuiAppearance.of(known).padding;
            break :blk padding.x != .none and padding.y != .none;
        },
    };
}

fn spacedAt(spacing: zui.design.Spacing) zui.design.Factors {
    var factors = zui_design.default.factors;
    factors.spacing = spacing;
    return factors;
}

test "every part that pads both axes pads them within 2:1 at every spacing and text scale" {
    for (std.enums.values(zui.design.Spacing)) |spacing| for ([_]f32{ 0.75, 1, 2 }) |text_scale| {
        errdefer std.debug.print("at {t} spacing and a text scale of {d}\n", .{ spacing, text_scale });
        var tokens: Tokens = .{};
        _ = zui_design.resolve(zui_design.default, .{ .factors = spacedAt(spacing), .text_scale = text_scale }, &tokens);
        var room: [8]zui_design.Finding = undefined;
        var findings: zui_design.Findings = .init(&room);
        zui_design.auditPaddingBalance(&tokens, .{Parts}, &findings);
        for (findings.slice()) |finding| {
            const measured = finding.measured.padding_balance;
            std.debug.print("{s}: {d} across and {d} down\n", .{ measured.part, measured.horizontal, measured.vertical });
        }
        try testing.expect(findings.isEmpty());
    };
}

test "a part that pads one axis only is named with the reason, and no part is named that does not" {
    const named = centered_in_a_height ++ inline_marks ++ text_between_gaps ++ stacks;
    for (std.enums.values(Part)) |part| {
        errdefer std.debug.print("{t}\n", .{part});
        try testing.expectEqual(padsOneAxisOnly(part), isNamed(&named, part));
    }
}

test "the unequal pairs of tiers the spacing tables are held to are those the parts pad by" {
    var used: [zui_design.unequal_container_paddings.len]bool = @splat(false);
    for (std.enums.values(Part)) |part| {
        if (!padsBothAxes(part)) continue;
        const padding = switch (part) {
            inline else => |known| comptime Parts.zuiAppearance.of(known).padding,
        };
        if (padding.x == padding.y) continue;
        const index = for (zui_design.unequal_container_paddings, 0..) |pair, index| {
            if (pair[0] == padding.x and pair[1] == padding.y) break index;
        } else {
            std.debug.print("{t} pads by {t} across and {t} down, which no spacing table is held to\n", .{ part, padding.x, padding.y });
            return error.TestUnexpectedResult;
        };
        used[index] = true;
    }
    for (used, zui_design.unequal_container_paddings) |was_used, pair| {
        errdefer std.debug.print("no part pads by {t} across and {t} down\n", .{ pair[0], pair[1] });
        try testing.expect(was_used);
    }
}
