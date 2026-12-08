const std = @import("std");
const zui = @import("zui");

/// A text-input session as the page's hidden text field reads it, in JSON.
/// Its offsets are the session's: UTF-8 bytes of the field's text.
pub const PageTextInput = struct {
    /// Decimal, since a JavaScript number holds only 53 bits.
    field: []const u8,
    revision: u32,
    /// x, y, width and height, in CSS pixels from the canvas's top-left.
    caret: [4]f32,
    text: []const u8,
    text_start: u32,
    selection: [2]u32,
    concealed: bool,
    attributes: FieldAttributes,

    const escaped_control_character_bytes = 6;
    const bytes_besides_text_most = 1024;
    pub const json_bytes_most = escaped_control_character_bytes * zui.TextInputSession.surrounding_capacity + bytes_besides_text_most;

    pub fn writeJson(buffer: *[json_bytes_most]u8, session: zui.TextInputSession, css_pixels_per_unit: f32) []const u8 {
        var field_digits: [20]u8 = undefined;
        const sends_text = !session.hints.concealed and session.surrounding.len <= zui.TextInputSession.surrounding_capacity and std.unicode.utf8ValidateSlice(session.surrounding);
        const page_text_input: PageTextInput = .{
            .field = std.fmt.bufPrint(&field_digits, "{d}", .{session.field}) catch unreachable,
            .revision = session.revision,
            .caret = .{
                session.caret.x * css_pixels_per_unit,
                session.caret.y * css_pixels_per_unit,
                session.caret.width * css_pixels_per_unit,
                session.caret.height * css_pixels_per_unit,
            },
            .text = if (sends_text) session.surrounding else "",
            .text_start = session.surrounding_start,
            .selection = session.selection,
            .concealed = session.hints.concealed,
            .attributes = .of(session.purpose, session.hints, session.enter),
        };
        var writer: std.Io.Writer = .fixed(buffer);
        std.json.Stringify.value(page_text_input, .{}, &writer) catch unreachable;
        return writer.buffered();
    }
};

/// The hidden field's HTML attributes, by name; an empty one is removed.
pub const FieldAttributes = struct {
    inputmode: []const u8,
    enterkeyhint: []const u8,
    autocapitalize: []const u8,
    autocorrect: []const u8,
    spellcheck: []const u8,
    autocomplete: []const u8,

    pub fn of(purpose: zui.TextPurpose, hints: zui.TextHints, enter: zui.EnterKey) FieldAttributes {
        const holds_prose = !hints.concealed and switch (purpose) {
            .text, .multiline, .search => true,
            else => false,
        };
        return .{
            .inputmode = switch (purpose) {
                .text, .multiline, .name, .password, .date, .time, .address => "text",
                .email => "email",
                .url => "url",
                .phone => "tel",
                .number, .pin, .one_time_code => "numeric",
                .decimal => "decimal",
                .search => "search",
            },
            .enterkeyhint = switch (enter) {
                .default => "",
                .newline => "enter",
                .done, .go, .next, .previous, .search, .send => @tagName(enter),
            },
            .autocapitalize = if (hints.concealed) "none" else switch (purpose) {
                .text, .multiline, .search, .address => @tagName(hints.capitalize),
                .name => if (hints.capitalize == .sentences) "words" else @tagName(hints.capitalize),
                .email, .url, .phone, .number, .decimal, .pin, .password, .date, .time, .one_time_code => "none",
            },
            .autocorrect = if (holds_prose and hints.autocorrect) "on" else "off",
            .spellcheck = if (holds_prose and hints.spellcheck) "true" else "false",
            .autocomplete = if (purpose == .one_time_code) "one-time-code" else "off",
        };
    }
};

const testing = std.testing;

test "a field's purpose, hints and Enter key choose its attributes" {
    try testing.expectEqualDeep(FieldAttributes{ .inputmode = "text", .enterkeyhint = "", .autocapitalize = "sentences", .autocorrect = "on", .spellcheck = "true", .autocomplete = "off" }, FieldAttributes.of(.text, .{}, .default));
    try testing.expectEqualDeep(FieldAttributes{ .inputmode = "email", .enterkeyhint = "next", .autocapitalize = "none", .autocorrect = "off", .spellcheck = "false", .autocomplete = "off" }, FieldAttributes.of(.email, .{}, .next));
    try testing.expectEqualDeep(FieldAttributes{ .inputmode = "text", .enterkeyhint = "enter", .autocapitalize = "characters", .autocorrect = "off", .spellcheck = "false", .autocomplete = "off" }, FieldAttributes.of(.multiline, .{ .autocorrect = false, .spellcheck = false, .capitalize = .characters }, .newline));
    try testing.expectEqualDeep(FieldAttributes{ .inputmode = "text", .enterkeyhint = "go", .autocapitalize = "none", .autocorrect = "off", .spellcheck = "false", .autocomplete = "off" }, FieldAttributes.of(.text, .{ .concealed = true }, .go));
    try testing.expectEqualStrings("words", FieldAttributes.of(.name, .{}, .default).autocapitalize);
    try testing.expectEqualStrings("one-time-code", FieldAttributes.of(.one_time_code, .{}, .default).autocomplete);
}

test "the longest session fits, however its text is escaped, and a concealed one holds no text" {
    var buffer: [PageTextInput.json_bytes_most]u8 = undefined;
    const widest: f32 = std.math.floatMax(f32);
    const longest: zui.TextInputSession = .{
        .field = std.math.maxInt(u64),
        .caret = .{ .x = -widest, .y = -widest, .width = widest, .height = widest },
        .surrounding = "\x01" ** zui.TextInputSession.surrounding_capacity,
        .surrounding_start = std.math.maxInt(u32),
        .selection = @splat(std.math.maxInt(u32)),
        .revision = std.math.maxInt(u32),
        .purpose = .one_time_code,
        .enter = .previous,
    };
    const parsed = try std.json.parseFromSlice(PageTextInput, testing.allocator, PageTextInput.writeJson(&buffer, longest, 1), .{});
    defer parsed.deinit();
    try testing.expectEqualStrings(longest.surrounding, parsed.value.text);
    try testing.expectEqual(longest.field, try std.fmt.parseInt(u64, parsed.value.field, 10));

    var concealed = longest;
    concealed.hints.concealed = true;
    const parsed_concealed = try std.json.parseFromSlice(PageTextInput, testing.allocator, PageTextInput.writeJson(&buffer, concealed, 1), .{});
    defer parsed_concealed.deinit();
    try testing.expectEqualStrings("", parsed_concealed.value.text);
    try testing.expect(parsed_concealed.value.concealed);
}
