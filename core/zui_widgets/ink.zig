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
    const line = LineOf(@TypeOf(ui.*)).of(ui, text_style) orelse return ui.text(content, text_style);
    if (axes == .vertical) return padded(ui, content, text_style, line.paddingDown(content));
    const last = line.lastGlyph(ui, content, text_style) orelse return padded(ui, content, text_style, line.paddingDown(content));
    var settled = text_style;
    if (last.isHalfway()) settled.letter_spacing += line.spacingOffHalfway(content);
    padded(ui, content, settled, line.paddingAround(ui, content, last));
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
    const line = LineOf(@TypeOf(ui.*)).of(ui, text_style) orelse return .{};
    return line.paddingToCenter(line.capitals());
}

/// How wide `centeredText` draws a line that it centers on both axes.
pub fn centeredWidth(ui: anytype, content: []const u8, text_style: @TypeOf(ui.*).TextStyle) f32 {
    const width = ui.measureText(content, text_style)[0];
    const line = LineOf(@TypeOf(ui.*)).of(ui, text_style) orelse return width;
    const last = line.lastGlyph(ui, content, text_style) orelse return width;
    return width + (line.paddingAround(ui, content, last) orelse return width).total(.x);
}

fn baselinePadding(ui: anytype, text_style: @TypeOf(ui.*).TextStyle, lead: @TypeOf(ui.*).TextStyle) ?zui.Edges {
    const line = LineOf(@TypeOf(ui.*)).of(ui, text_style) orelse return null;
    const leading = LineOf(@TypeOf(ui.*)).of(ui, lead) orelse return null;
    const lead_padding = leading.stepsToCenter(leading.capitals());
    const above = lead_padding[0] + leading.baseline - line.baseline;
    const below = lead_padding[0] + leading.height + lead_padding[1] - above - line.height;
    const taller_than_the_lead = @max(-above, -below, 0);
    return .{ .top = (above + taller_than_the_lead) / line.steps_per_unit, .bottom = (below + taller_than_the_lead) / line.steps_per_unit };
}

fn padded(ui: anytype, content: []const u8, text_style: @TypeOf(ui.*).TextStyle, padding: ?zui.Edges) void {
    const around = padding orelse return ui.text(content, text_style);
    ui.open(.{ .layout = .{ .padding = around } });
    ui.text(content, text_style);
    ui.close();
}

const rounding_noise = 1.0 / 128.0;

/// As the layout rounds a length.
pub fn roundHalfUp(steps: f32) f32 {
    return @floor(steps + 0.5 + 1.0 / 512.0);
}

/// Whole steps before and after a line whose ink starts `off` steps further
/// from its box's start than it ends from its end. The box around it leaves
/// an odd step after the line, so the ink may lie up to a step late here.
fn stepsToCenterBy(off: f32) [2]f32 {
    return .{ @max(@ceil(-off - rounding_noise), 0), @max(@ceil(off - 1 - rounding_noise), 0) };
}

fn hasGlyphFonts(comptime Ui: type) bool {
    return @hasDecl(Ui.Text, "glyphFonts");
}

/// A line of one style as it is drawn, in device steps from the top left of
/// its line box.
fn LineOf(comptime Ui: type) type {
    return struct {
        const Self = @This();
        const Fonts = if (hasGlyphFonts(Ui)) @typeInfo(@TypeOf(Ui.Text.glyphFonts)).@"fn".return_type.? else void;

        fonts: Fonts,
        font: u16,
        steps_per_unit: f32,
        size: f32,
        steps_per_font_unit: f32,
        height: f32,
        baseline: f32,
        cap_height: f32,
        ascent: f32,

        const least_size_with_ink = 4;
        /// A glyph's box is in whole pixels, so it is asked for at a size that
        /// makes them small.
        const outline_size = 2048;

        fn of(ui: *Ui, text_style: Ui.TextStyle) ?Self {
            if (comptime !hasGlyphFonts(Ui)) return null;
            const steps = ui.pixelsPerUnit();
            const size = text_style.size * steps[1];
            if (steps[0] != steps[1] or !(size >= least_size_with_ink)) return null;
            const font: u16 = switch (@typeInfo(@TypeOf(text_style.font))) {
                .@"enum" => @intCast(@intFromEnum(text_style.font)),
                else => @intCast(text_style.font),
            };
            const fonts = ui.text_contract.glyphFonts();
            const metrics = fonts.fontMetrics(font) orelse return null;
            const steps_per_font_unit = metrics.scaleFor(size);
            const line_height = if (text_style.line_height > 0) text_style.line_height else metrics.lineHeight(text_style.size);
            const height = roundHalfUp(line_height * steps[1]);
            const ascent = metrics.ascent * steps_per_font_unit;
            return .{
                .fonts = fonts,
                .font = font,
                .steps_per_unit = steps[1],
                .size = size,
                .steps_per_font_unit = steps_per_font_unit,
                .height = height,
                .baseline = @round((height - size) / 2 + ascent),
                .cap_height = metrics.cap_height * steps_per_font_unit,
                .ascent = ascent,
            };
        }

        fn capitals(line: *const Self) [2]f32 {
            return .{ line.baseline - line.cap_height, line.baseline };
        }

        fn stepsToCenter(line: *const Self, ink: [2]f32) [2]f32 {
            return stepsToCenterBy(ink[0] - (line.height - ink[1]));
        }

        fn paddingToCenter(line: *const Self, ink: [2]f32) zui.Edges {
            const steps = line.stepsToCenter(ink);
            return .{ .top = steps[0] / line.steps_per_unit, .bottom = steps[1] / line.steps_per_unit };
        }

        /// For a line whose start stays where it is. A sign stands on its
        /// neighbors' baseline.
        fn paddingDown(line: *const Self, content: []const u8) ?zui.Edges {
            const first = firstCodepoint(content) orelse return null;
            if (!isIcon(first) or hasLetterOrDigit(content)) return line.paddingToCenter(line.capitals());
            return line.paddingToCenter((line.inkOf(first, 0) orelse return null).vertical);
        }

        fn paddingAround(line: *const Self, ui: *const Ui, content: []const u8, last: LastGlyph) ?zui.Edges {
            const has_letters = hasLetterOrDigit(content);
            const inked = line.endsOf(content, last);
            var padding = line.paddingToCenter(if (has_letters) line.capitals() else (inked orelse return null).vertical);
            const ends = inked orelse return padding;
            const further_after = ends.horizontal[0] - (roundHalfUp(last.line_width) - ends.horizontal[1]);
            const across = stepsToCenterBy(if (ui.mirrored()) -further_after else further_after);
            padding.left = across[0] / line.steps_per_unit;
            padding.right = across[1] / line.steps_per_unit;
            return padding;
        }

        /// In device steps.
        const LastGlyph = struct {
            codepoint: u21,
            is_first: bool,
            pen: f32,
            line_width: f32,

            /// Whether its pen lies between two steps, so that which of them
            /// it is drawn at would depend on where the line lies.
            fn isHalfway(last: LastGlyph) bool {
                return !last.is_first and @abs(last.pen - @floor(last.pen) - 0.5) < rounding_noise;
            }

            fn drawnPen(last: LastGlyph) f32 {
                return if (last.isHalfway()) @ceil(last.pen) else @round(last.pen);
            }
        };

        fn lastGlyph(line: *const Self, ui: *Ui, content: []const u8, text_style: Ui.TextStyle) ?LastGlyph {
            if (comptime !hasGlyphFonts(Ui)) return null;
            const codepoint, const start = lastCodepoint(content) orelse return null;
            const line_width = ui.measureText(content, text_style)[0] * line.steps_per_unit;
            return .{
                .codepoint = codepoint,
                .is_first = start == 0,
                .pen = if (start == 0) 0 else line_width - line.fonts.advance(line.font, codepoint) * line.steps_per_font_unit - text_style.letter_spacing * line.steps_per_unit,
                .line_width = line_width,
            };
        }

        /// The trace of spacing that puts the last glyph's pen past halfway.
        fn spacingOffHalfway(line: *const Self, content: []const u8) f32 {
            const glyphs_before: f32 = @floatFromInt((std.unicode.utf8CountCodepoints(content) catch return 0) - 1);
            return 4 * rounding_noise / (line.steps_per_unit * glyphs_before);
        }

        const GlyphInk = struct { horizontal: [2]f32, vertical: [2]f32 };

        /// The ink of the first and the last glyph of `content` together.
        fn endsOf(line: *const Self, content: []const u8, last_glyph: LastGlyph) ?GlyphInk {
            const last = line.inkOf(last_glyph.codepoint, last_glyph.drawnPen()) orelse return null;
            if (last_glyph.is_first) return last;
            const first = line.inkOf(firstCodepoint(content) orelse return null, 0) orelse return null;
            return .{
                .horizontal = .{ @min(first.horizontal[0], last.horizontal[0]), @max(first.horizontal[1], last.horizontal[1]) },
                .vertical = .{ @min(first.vertical[0], last.vertical[0]), @max(first.vertical[1], last.vertical[1]) },
            };
        }

        fn inkOf(line: *const Self, codepoint: u21, pen: f32) ?GlyphInk {
            if (comptime !hasGlyphFonts(Ui)) return null;
            if (isIcon(codepoint)) return line.squareOf(codepoint, pen);
            const box = line.fonts.glyphBox(line.font, line.fonts.glyphIndex(line.font, codepoint), outline_size);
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
        fn squareOf(line: *const Self, codepoint: u21, pen: f32) GlyphInk {
            const top = line.baseline - line.ascent;
            return .{
                .horizontal = .{ pen, pen + line.fonts.advance(line.font, codepoint) * line.steps_per_font_unit },
                .vertical = .{ top, top + line.size },
            };
        }
    };
}

fn firstCodepoint(content: []const u8) ?u21 {
    if (content.len == 0) return null;
    const length = std.unicode.utf8ByteSequenceLength(content[0]) catch return null;
    if (length > content.len) return null;
    return std.unicode.utf8Decode(content[0..length]) catch null;
}

/// With where in `content` it starts.
fn lastCodepoint(content: []const u8) ?struct { u21, usize } {
    if (content.len == 0) return null;
    var start = content.len - 1;
    while (start > 0 and content[start] & 0xc0 == 0x80) start -= 1;
    return .{ firstCodepoint(content[start..]) orelse return null, start };
}

fn hasLetterOrDigit(content: []const u8) bool {
    var start: usize = 0;
    while (start < content.len) {
        if (content[start] < 0x80) {
            if (std.ascii.isAlphanumeric(content[start])) return true;
            start += 1;
            continue;
        }
        const codepoint = firstCodepoint(content[start..]) orelse return false;
        if ((codepoint >= 0xc0 and codepoint < 0x2000) or (codepoint >= 0x3040 and codepoint < first_private_use)) return true;
        start += std.unicode.utf8CodepointSequenceLength(codepoint) catch unreachable;
    }
    return false;
}

/// Where icon fonts put their icons.
const first_private_use = 0xe000;
const last_private_use = 0xf8ff;

fn isIcon(codepoint: u21) bool {
    return codepoint >= first_private_use and codepoint <= last_private_use;
}
