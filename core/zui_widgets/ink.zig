const std = @import("std");
const zui = @import("zui");

/// The axes on which `centeredText` centers a line's ink.
pub const InkAxes = enum { both, vertical };

/// A line of text for a box or a row that centers it, padded so that its ink
/// is centered rather than its line box: a line with a letter or a digit from
/// its capitals' top to its baseline, a sign by its own shape, an icon by the
/// square it is drawn on.
/// `.vertical` leaves its start where it is, for a label beside others, and
/// stands a sign on their baseline. Drawn
/// as `ui.text` draws it where `Config.Text` has no `glyphFonts`, and on a
/// grid of cells.
///
/// ```zig
/// ui.open(.{ .id = id, .layout = .{ .sizing = .{ .width = .fixed(36), .height = .fixed(36) }, .child_alignment = .{ .x = .center, .y = .center } } });
/// zui_widgets.centeredText(ui, "12", day_style, .both);
/// ui.close();
/// ```
pub fn centeredText(ui: anytype, content: []const u8, text_style: @TypeOf(ui.*).TextStyle, axes: InkAxes) void {
    const settled = if (axes == .both) offHalfway(ui, content, text_style) else text_style;
    padded(ui, content, settled, inkPadding(ui, content, settled, axes));
}

/// A line of text for a row that centers its children, standing on the
/// baseline of the row's `lead`, a line `centeredText` draws in that style.
///
/// ```zig
/// ui.open(.{ .layout = .{ .child_gap = 8, .child_alignment = .{ .y = .center } } });
/// zui_widgets.centeredText(ui, "Copy", label_style, .vertical);
/// zui_widgets.textOnBaseline(ui, "Ctrl+C", shortcut_style, label_style);
/// ui.close();
/// ```
pub fn textOnBaseline(ui: anytype, content: []const u8, text_style: @TypeOf(ui.*).TextStyle, lead: @TypeOf(ui.*).TextStyle) void {
    padded(ui, content, text_style, baselinePadding(ui, text_style, lead));
}

/// The height of the line `textOnBaseline` draws, for a row that must hold it.
///
/// ```zig
/// const row_height = @max(look.size[1], zui_widgets.heightOnBaseline(ui, number_style, look.text));
/// ```
pub fn heightOnBaseline(ui: anytype, text_style: @TypeOf(ui.*).TextStyle, lead: @TypeOf(ui.*).TextStyle) f32 {
    const padding = baselinePadding(ui, text_style, lead) orelse zui.Edges{};
    return @max(text_style.line_height, ui.measureText("0", text_style)[1]) + padding.total(.y);
}

/// The padding above and below that centers the letters of a row of runs in
/// `text_style`, such as an edited text around its caret.
pub fn linePadding(ui: anytype, text_style: @TypeOf(ui.*).TextStyle) zui.Edges {
    const line = Line.of(ui, text_style) orelse return .{};
    return verticalPadding(line.stepsToCenter(line.capitals(ui)), line.steps_per_unit);
}

/// Null where `centeredText` draws the line as `ui.text` does.
pub fn inkPadding(ui: anytype, content: []const u8, text_style: @TypeOf(ui.*).TextStyle, axes: InkAxes) ?zui.Edges {
    const line = Line.of(ui, text_style) orelse return null;
    const inked = line.endsOf(ui, content);
    const stands_on_a_baseline = hasLetterOrDigit(content) or (axes == .vertical and !startsWithIcon(content));
    const down = if (stands_on_a_baseline) line.capitals(ui) else (inked orelse return null).vertical;
    var padding = verticalPadding(line.stepsToCenter(down), line.steps_per_unit);
    if (axes == .vertical) return padding;
    const ends = inked orelse return padding;
    const width = roundHalfUp(ui.measureText(content, text_style)[0] * line.steps_per_unit);
    const mirrored = ui.mirrored();
    const further_after = ends.horizontal[0] - (width - ends.horizontal[1]);
    const across = stepsToCenterBy(if (mirrored) -further_after else further_after);
    padding.left = across[0] / line.steps_per_unit;
    padding.right = across[1] / line.steps_per_unit;
    return padding;
}

fn baselinePadding(ui: anytype, text_style: @TypeOf(ui.*).TextStyle, lead: @TypeOf(ui.*).TextStyle) ?zui.Edges {
    const line = Line.of(ui, text_style) orelse return null;
    const leading = Line.of(ui, lead) orelse return null;
    const lead_padding = leading.stepsToCenter(leading.capitals(ui));
    const above = lead_padding[0] + leading.baseline - line.baseline;
    const below = lead_padding[0] + leading.height + lead_padding[1] - above - line.height;
    const taller_than_the_lead = @max(-above, -below, 0);
    return verticalPadding(.{ above + taller_than_the_lead, below + taller_than_the_lead }, line.steps_per_unit);
}

fn verticalPadding(steps: [2]f32, steps_per_unit: f32) zui.Edges {
    return .{ .top = steps[0] / steps_per_unit, .bottom = steps[1] / steps_per_unit };
}

fn padded(ui: anytype, content: []const u8, text_style: @TypeOf(ui.*).TextStyle, padding: ?zui.Edges) void {
    const around = padding orelse return ui.text(content, text_style);
    ui.open(.{ .layout = .{ .padding = around } });
    ui.text(content, text_style);
    ui.close();
}

const rounding_noise = 1.0 / 128.0;

/// As the layout rounds a length.
fn roundHalfUp(steps: f32) f32 {
    return @floor(steps + 0.5 + 1.0 / 512.0);
}

/// The style spaced a trace wider where the last glyph's pen lies halfway
/// between two steps: which of them it was drawn at would depend on where the
/// line lies.
fn offHalfway(ui: anytype, content: []const u8, text_style: @TypeOf(ui.*).TextStyle) @TypeOf(ui.*).TextStyle {
    const line = Line.of(ui, text_style) orelse return text_style;
    const last = line.lastGlyph(ui, content) orelse return text_style;
    const steps = last.pen * line.steps_per_unit;
    if (last.index == 0 or @abs(steps - @floor(steps) - 0.5) >= rounding_noise) return text_style;
    var spaced = text_style;
    spaced.letter_spacing += 4 * rounding_noise / (line.steps_per_unit * last.index);
    return spaced;
}

/// Whole steps before and after a line whose ink starts `off` steps further
/// from its box's start than it ends from its end. The box around it leaves
/// an odd step after the line, so the ink may lie up to a step late here.
fn stepsToCenterBy(off: f32) [2]f32 {
    return .{ @max(@ceil(-off - rounding_noise), 0), @max(@ceil(off - 1 - rounding_noise), 0) };
}

/// A line of one style as it is drawn, in device steps from the top left of
/// its line box.
const Line = struct {
    font: u16,
    steps_per_unit: f32,
    size: f32,
    letter_spacing: f32,
    units_per_font_unit: f32,
    height: f32,
    baseline: f32,

    const least_size_with_ink = 4;
    /// A glyph's box is in whole pixels, so it is asked for at a size that
    /// makes them small.
    const outline_size = 2048;

    fn hasGlyphFonts(comptime Ui: type) bool {
        return @hasDecl(Ui.Text, "glyphFonts");
    }

    fn of(ui: anytype, text_style: @TypeOf(ui.*).TextStyle) ?Line {
        if (comptime !hasGlyphFonts(@TypeOf(ui.*))) return null;
        const steps = ui.pixelsPerUnit();
        const size = text_style.size * steps[1];
        if (steps[0] != steps[1] or !(size >= least_size_with_ink)) return null;
        const font: u16 = switch (@typeInfo(@TypeOf(text_style.font))) {
            .@"enum" => @intCast(@intFromEnum(text_style.font)),
            else => @intCast(text_style.font),
        };
        const fonts = ui.text_contract.glyphFonts();
        const metrics = fonts.fontMetrics(font) orelse return null;
        const line_height = if (text_style.line_height > 0) text_style.line_height else metrics.lineHeight(text_style.size);
        const height = roundHalfUp(line_height * steps[1]);
        return .{
            .font = font,
            .steps_per_unit = steps[1],
            .size = size,
            .letter_spacing = text_style.letter_spacing,
            .units_per_font_unit = metrics.scaleFor(text_style.size),
            .height = height,
            .baseline = @round((height - size) / 2 + metrics.ascent * metrics.scaleFor(size)),
        };
    }

    fn stepsToCenter(line: Line, ink: [2]f32) [2]f32 {
        return stepsToCenterBy(ink[0] - (line.height - ink[1]));
    }

    const GlyphInk = struct { horizontal: [2]f32, vertical: [2]f32 };

    fn inkOf(line: Line, ui: anytype, codepoint: u21, pen: f32) ?GlyphInk {
        if (comptime !hasGlyphFonts(@TypeOf(ui.*))) return null;
        const fonts = ui.text_contract.glyphFonts();
        if (isIcon(codepoint)) return line.squareOf(ui, codepoint, pen);
        const box = fonts.glyphBox(line.font, fonts.glyphIndex(line.font, codepoint), outline_size);
        if (box.width == 0 or box.height == 0) return null;
        const steps_per_box_pixel = line.size / outline_size;
        const left = pen + @as(f32, @floatFromInt(box.offset_from_pen[0])) * steps_per_box_pixel;
        const top = line.baseline + @as(f32, @floatFromInt(box.offset_from_pen[1])) * steps_per_box_pixel;
        return .{
            .horizontal = .{ left, left + @as(f32, @floatFromInt(box.width)) * steps_per_box_pixel },
            .vertical = .{ top, top + @as(f32, @floatFromInt(box.height)) * steps_per_box_pixel },
        };
    }

    /// An icon is balanced by eye in the square its font draws it on, which
    /// a play mark, say, does not fill evenly.
    fn squareOf(line: Line, ui: anytype, codepoint: u21, pen: f32) ?GlyphInk {
        const fonts = ui.text_contract.glyphFonts();
        const metrics = fonts.fontMetrics(line.font) orelse return null;
        const top = line.baseline - metrics.ascent * metrics.scaleFor(line.size);
        return .{
            .horizontal = .{ pen, pen + fonts.advance(line.font, codepoint) * metrics.scaleFor(line.size) },
            .vertical = .{ top, top + line.size },
        };
    }

    fn capitals(line: Line, ui: anytype) [2]f32 {
        const capital = line.inkOf(ui, 'H', 0) orelse return .{ 0, line.height };
        return capital.vertical;
    }

    const LastGlyph = struct { codepoint: u21, index: f32, pen: f32 };

    fn lastGlyph(line: Line, ui: anytype, content: []const u8) ?LastGlyph {
        if (comptime !hasGlyphFonts(@TypeOf(ui.*))) return null;
        const fonts = ui.text_contract.glyphFonts();
        var codepoints = (std.unicode.Utf8View.init(content) catch return null).iterator();
        var last: LastGlyph = .{ .codepoint = codepoints.nextCodepoint() orelse return null, .index = 0, .pen = 0 };
        var pen_font_units: f32 = 0;
        while (codepoints.nextCodepoint()) |codepoint| {
            pen_font_units += fonts.advance(line.font, last.codepoint);
            last.index += 1;
            last.codepoint = codepoint;
        }
        last.pen = pen_font_units * line.units_per_font_unit + last.index * line.letter_spacing;
        return last;
    }

    /// The ink of the first and the last glyph of `content` together.
    fn endsOf(line: Line, ui: anytype, content: []const u8) ?GlyphInk {
        const last_glyph = line.lastGlyph(ui, content) orelse return null;
        var codepoints = (std.unicode.Utf8View.init(content) catch return null).iterator();
        const first = line.inkOf(ui, codepoints.nextCodepoint().?, 0) orelse return null;
        const last = line.inkOf(ui, last_glyph.codepoint, @round(last_glyph.pen * line.steps_per_unit)) orelse return null;
        return .{
            .horizontal = .{ @min(first.horizontal[0], last.horizontal[0]), @max(first.horizontal[1], last.horizontal[1]) },
            .vertical = .{ @min(first.vertical[0], last.vertical[0]), @max(first.vertical[1], last.vertical[1]) },
        };
    }
};

fn hasLetterOrDigit(content: []const u8) bool {
    var codepoints = (std.unicode.Utf8View.init(content) catch return false).iterator();
    while (codepoints.nextCodepoint()) |codepoint| {
        if (codepoint < 0x80) {
            if (std.ascii.isAlphanumeric(@intCast(codepoint))) return true;
        } else if ((codepoint >= 0xc0 and codepoint < 0x2000) or (codepoint >= 0x3040 and codepoint < first_private_use)) return true;
    }
    return false;
}

/// Where icon fonts put their icons.
const first_private_use = 0xe000;
const last_private_use = 0xf8ff;

fn startsWithIcon(content: []const u8) bool {
    var codepoints = (std.unicode.Utf8View.init(content) catch return false).iterator();
    return isIcon(codepoints.nextCodepoint() orelse return false);
}

fn isIcon(codepoint: u21) bool {
    return codepoint >= first_private_use and codepoint <= last_private_use;
}
