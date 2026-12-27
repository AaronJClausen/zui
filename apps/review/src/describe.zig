const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const examination_file = @import("examination.zig");

const StoredFinding = examination_file.StoredFinding;
const Writer = std.Io.Writer;

/// What was measured, and the token or part to change when the frame
/// tells it.
pub fn writeFinding(writer: *Writer, stored: StoredFinding) Writer.Error!void {
    switch (stored.finding.measured) {
        .text_contrast => |measured| {
            try writer.writeAll("text contrast ");
            try writeContrast(writer, measured);
            try writeRoles(writer, stored);
        },
        .focus_ring_contrast => |measured| {
            try writer.writeAll("focus ring contrast ");
            try writeContrast(writer, measured);
            try writeRoles(writer, stored);
        },
        .target_size => |measured| {
            try writer.print("a target {d:.0}x{d:.0}, under {d:.0}", .{ measured.size[0], measured.size[1], measured.floor });
            try writePart(writer, stored.finding);
        },
        .text_cut_short => |measured| {
            try writer.print("line {d} cut short, {d:.0} of its {d:.0} shown", .{ measured.line + 1, measured.shown_width, measured.line_width });
            try writePart(writer, stored.finding);
        },
        .overlapping_controls => |measured| {
            try writer.print("controls overlapping by {d:.0}x{d:.0}, with element {d}", .{ measured.overlap.width, measured.overlap.height, measured.other_element });
            try writePart(writer, stored.finding);
        },
        .padding_balance => |measured| try writer.print("{s} pads {d:.0} across and {d:.0} down, over {d:.0}:1", .{ measured.part, measured.horizontal, measured.vertical, zui_design.widest_padding_ratio }),
        .misalignment => |measured| {
            try writer.print("{s}, {d:.1} and {d:.1} device pixels {s}", .{ misalignmentWords(measured.kind), measured.drawn[0], measured.drawn[1], if (measured.axis == .x) "across" else "down" });
            if (measured.other_element) |other| try writer.print(", with element {d}", .{other});
            try writePart(writer, stored.finding);
        },
        .distinguish => |measured| try writer.print("{s} {s} and {s} {s} apart by {d:.3} under {t}, under {d:.3}", .{
            measured.first_part,
            @tagName(measured.first_state),
            measured.second_part,
            @tagName(measured.second_state),
            measured.lightness_difference,
            measured.deficiency,
            measured.least,
        }),
    }
}

fn misalignmentWords(kind: zui_design.Misalignment) []const u8 {
    return switch (kind) {
        .inset => "insets that differ",
        .centering, .floating_centering => "a part off the middle",
        .overflow => "a label larger than its box",
        .gap => "a gap unlike its row's",
        .size => "equal parts drawn at two sizes",
        .edge => "edges drawn apart",
        .ink => "ink off the middle of its box",
        .baseline => "neighbors on two baselines",
        .label_edge => "labels that start apart",
        .row_middle => "controls with two middles",
    };
}

fn writeContrast(writer: *Writer, measured: anytype) Writer.Error!void {
    try writer.print("Lc {d:.1} under Lc {d:.0}, {d:.2}:1 under {d:.1}:1", .{
        @abs(measured.measured.lightness_contrast),
        measured.target.lightness_contrast,
        measured.measured.ratio,
        measured.target.ratio,
    });
}

fn writeRoles(writer: *Writer, stored: StoredFinding) Writer.Error!void {
    if (stored.foreground_role == null and stored.background_role == null) {
        try writer.writeAll("; in colors no role holds, at element ");
        return writeElement(writer, stored.finding);
    }
    try writer.writeAll("; change ");
    if (stored.foreground_role) |role| try writer.print("`{t}`", .{role});
    if (stored.foreground_role != null and stored.background_role != null) try writer.writeAll(" or ");
    if (stored.background_role) |role| try writer.print("`{t}`", .{role});
}

fn writePart(writer: *Writer, finding: zui_design.Finding) Writer.Error!void {
    try writer.writeAll("; the part at element ");
    try writeElement(writer, finding);
}

fn writeElement(writer: *Writer, finding: zui_design.Finding) Writer.Error!void {
    if (finding.element) |element| try writer.print("{d}", .{element}) else try writer.writeAll("none");
    if (finding.id != 0) try writer.print(", id 0x{x:0>16}", .{finding.id});
}

/// The axes `axes` sets away from their defaults, as `theme=dark,
/// contrast=high`, or `the defaults`.
pub fn writeAxesAwayFromDefaults(writer: *Writer, axes: zui_design.Axes) Writer.Error!void {
    const defaults: zui_design.Axes = .{};
    var written: usize = 0;
    inline for (std.meta.fields(zui_design.Axes)) |field| {
        const value = @field(axes, field.name);
        if (value != @field(defaults, field.name)) {
            if (written > 0) try writer.writeAll(", ");
            if (field.type == bool) try writer.print("{s}={}", .{ field.name, value }) else try writer.print("{s}={t}", .{ field.name, value });
            written += 1;
        }
    }
    if (written == 0) try writer.writeAll("the defaults");
}
