const std = @import("std");
const zui = @import("zui");
const zon = @import("zon.zig");

const Design = zui.design.Design;
const Pin = zui.design.Pin;
const Cursor = zon.Cursor;
const Malformed = Cursor.Malformed;

/// What `readDesign` made of a design file: the design, or where the file
/// stopped being one.
pub const DesignRead = union(enum) {
    design: Design,
    problem: zon.Problem,
};

/// Where a design file's pins are kept, with their roles' names and
/// reasons, so the design read from it outlives the file's bytes.
pub const DesignPins = struct {
    pub const capacity = 64;
    pub const text_capacity = 4096;

    pins: [capacity]Pin = undefined,
    /// The roles' names and the reasons, one after another.
    text: [text_capacity]u8 = undefined,
    text_used: usize = 0,
};

/// `base` with every field `source`, a design file in ZON, sets: any
/// field of `zui.design.Design` but its name, each struct and table given
/// in part, the rest of it kept from `base`. Its pins, given whole, replace
/// the base's and are kept in `pins`, with their names and reasons, which
/// the design read points into until `pins` is read into again. A color is `.rgb(0x2a2f3a)`, `.rgba(…)`
/// or its fields. It allocates nothing.
///
/// ```zig
/// .{
///     .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.17, .hue = 30 } },
///     .shapes = .{ .chip = .smooth, .control = .soft },
///     .factors = .{ .corner_shape = .round, .corner_radius = .soft },
///     .spacing = .{ .steps = .{ .compact = .{ .space = .{ .s = 6 } } } },
///     .motion = .{ .press_scale = 0.95 },
///     .pins = .{
///         .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a2f3a) } },
///         .{ .role = "accent", .light = .{ .unchecked = .{ .color = .rgb(0xff00ff), .reason = "the brand's logo" } } },
///     },
/// }
/// ```
pub fn readDesign(base: Design, pins: *DesignPins, source: [:0]const u8) DesignRead {
    var cursor: Cursor = .init(source);
    var design = base;
    pins.text_used = 0;
    var reader: Reader = .{ .cursor = &cursor, .pins = pins };
    reader.readValue(Design, &design) catch return .{ .problem = cursor.problem.? };
    cursor.expect(.eof, "the end of the file") catch return .{ .problem = cursor.problem.? };
    return .{ .design = design };
}

fn isEnumArray(comptime T: type) bool {
    return @hasDecl(T, "Indexer") and @hasDecl(T, "Key") and @hasDecl(T, "Value") and @hasField(T, "values");
}

/// True when a design file can give a `T`: a number, a bool, an enum, a
/// string, a pinned color or the pins, or a struct or table of them,
/// optional or not.
fn settable(comptime T: type) bool {
    if (T == []const u8 or T == []const Pin) return true;
    return switch (@typeInfo(T)) {
        .bool, .int, .float, .@"enum" => true,
        .optional => |optional| settable(optional.child),
        .@"union" => T == zui.design.PinnedColor,
        .@"struct" => |info| if (isEnumArray(T)) settable(T.Value) else for (info.fields) |field| {
            if (settableField(T, field)) break true;
        } else false,
        else => false,
    };
}

/// A design's name is the declaration's, never a design file's.
fn settableField(comptime T: type, comptime field: std.builtin.Type.StructField) bool {
    if (T == Design and std.mem.eql(u8, field.name, "name")) return false;
    return settable(field.type);
}

/// `.a`, `.b` or `.c`, of each name in `names`.
fn listed(comptime names: []const []const u8) []const u8 {
    comptime {
        var text: []const u8 = "";
        for (names, 0..) |name, index| {
            const separator = if (index == 0) "" else if (index + 1 == names.len) " or " else ", ";
            text = text ++ separator ++ "`." ++ name ++ "`";
        }
        return text;
    }
}

fn settableFieldNames(comptime T: type) []const []const u8 {
    comptime {
        var names: []const []const u8 = &.{};
        if (isEnumArray(T)) {
            for (std.meta.fieldNames(T.Key)) |name| names = names ++ .{name};
        } else {
            for (std.meta.fields(T)) |field| if (settableField(T, field)) {
                names = names ++ .{field.name};
            };
        }
        return names;
    }
}

const Reader = struct {
    cursor: *Cursor,
    pins: *DesignPins,

    fn readValue(reader: Reader, comptime T: type, target: *T) Malformed!void {
        const cursor = reader.cursor;
        if (T == []const u8) return reader.readString(target);
        if (T == []const Pin) return reader.readPins(target);
        if (T == zui.Color) if (try reader.readColorCall(target)) return;
        switch (@typeInfo(T)) {
            .bool => {
                const expected = "`true` or `false`";
                if (cursor.token.tag != .identifier) return cursor.fail(expected);
                const word = std.meta.stringToEnum(enum { true, false }, cursor.text()) orelse return cursor.fail(expected);
                target.* = word == .true;
                cursor.advance();
            },
            .int => {
                const expected = "an integer that fits " ++ @typeName(T);
                const number = try cursor.number(expected);
                const magnitude = std.fmt.parseInt(i128, number.digits, 0) catch return cursor.fail(expected);
                target.* = std.math.cast(T, if (number.negative) -magnitude else magnitude) orelse return cursor.fail(expected);
                cursor.advance();
            },
            .float => {
                const expected = "a number";
                const number = try cursor.number(expected);
                const magnitude = std.fmt.parseFloat(T, number.digits) catch return cursor.fail(expected);
                target.* = if (number.negative) -magnitude else magnitude;
                cursor.advance();
            },
            .@"enum" => {
                const expected = comptime listed(std.meta.fieldNames(T));
                try cursor.expect(.period, expected);
                if (cursor.token.tag != .identifier) return cursor.fail(expected);
                target.* = std.meta.stringToEnum(T, cursor.text()) orelse return cursor.fail(expected);
                cursor.advance();
            },
            .optional => |optional| {
                if (cursor.token.tag == .identifier and std.mem.eql(u8, cursor.text(), "null")) {
                    target.* = null;
                    cursor.advance();
                    return;
                }
                var present: optional.child = target.* orelse if (@typeInfo(optional.child) == .@"union") undefined else std.mem.zeroes(optional.child);
                try reader.readValue(optional.child, &present);
                target.* = present;
            },
            .@"union" => try reader.readUnion(T, target),
            .@"struct" => try reader.readFields(T, target),
            else => comptime unreachable,
        }
    }

    /// A struct's fields, or a table's entries by their key's name, each
    /// given at most once and in any order.
    fn readFields(reader: Reader, comptime T: type, target: *T) Malformed!void {
        const cursor = reader.cursor;
        const names = comptime settableFieldNames(T);
        const opening = "`.{` opening " ++ comptime listed(names);
        const field_expected = "one of " ++ comptime listed(names);
        try cursor.expect(.period, opening);
        try cursor.expect(.l_brace, opening);
        while (!cursor.skipped(.r_brace)) {
            try cursor.expect(.period, field_expected);
            if (cursor.token.tag != .identifier) return cursor.fail(field_expected);
            const name = cursor.text();
            const matched = matched: {
                if (comptime isEnumArray(T)) {
                    const key = std.meta.stringToEnum(T.Key, name) orelse break :matched false;
                    cursor.advance();
                    try cursor.expect(.equal, "`=` after an entry's name");
                    try reader.readValue(T.Value, target.getPtr(key));
                    break :matched true;
                }
                inline for (std.meta.fields(T)) |field| {
                    if (comptime settableField(T, field)) if (std.mem.eql(u8, name, field.name)) {
                        cursor.advance();
                        try cursor.expect(.equal, "`=` after a field's name");
                        try reader.readValue(field.type, &@field(target, field.name));
                        break :matched true;
                    };
                }
                break :matched false;
            };
            if (!matched) return cursor.fail(field_expected);
            if (!cursor.skipped(.comma) and cursor.token.tag != .r_brace) return cursor.fail("`,` or `}` after a field");
        }
    }

    /// `.{ .tag = value }`, one of the union's fields.
    fn readUnion(reader: Reader, comptime T: type, target: *T) Malformed!void {
        const cursor = reader.cursor;
        const tags = comptime listed(std.meta.fieldNames(T));
        const opening = "`.{` opening one of " ++ tags;
        try cursor.expect(.period, opening);
        try cursor.expect(.l_brace, opening);
        try cursor.expect(.period, "one of " ++ tags);
        if (cursor.token.tag != .identifier) return cursor.fail("one of " ++ tags);
        const name = cursor.text();
        inline for (std.meta.fields(T)) |field| {
            if (std.mem.eql(u8, name, field.name)) {
                cursor.advance();
                try cursor.expect(.equal, "`=` after a field's name");
                var value: field.type = std.mem.zeroes(field.type);
                try reader.readValue(field.type, &value);
                target.* = @unionInit(T, field.name, value);
                _ = cursor.skipped(.comma);
                return cursor.expect(.r_brace, "`}` after the one field of " ++ tags);
            }
        }
        return cursor.fail("one of " ++ tags);
    }

    /// `.rgb(0x2a2f3a)` or `.rgba(0x2a2f3aff)`; false, reading nothing, for
    /// a color given by its fields.
    fn readColorCall(reader: Reader, target: *zui.Color) Malformed!bool {
        const cursor = reader.cursor;
        if (cursor.token.tag != .period) return false;
        const after_period = cursor.tokenizer.index;
        const next = cursor.tokenizer.next();
        cursor.tokenizer.index = after_period;
        if (next.tag != .identifier) return false;
        const function = std.meta.stringToEnum(enum { rgb, rgba }, cursor.source[next.loc.start..next.loc.end]) orelse return false;
        cursor.advance();
        cursor.advance();
        try cursor.expect(.l_paren, "`(` after `.rgb` or `.rgba`");
        const expected = switch (function) {
            .rgb => "a color as 0xRRGGBB",
            .rgba => "a color as 0xRRGGBBAA",
        };
        const number = try cursor.number(expected);
        if (number.negative) return cursor.fail(expected);
        target.* = switch (function) {
            .rgb => .rgb(std.fmt.parseInt(u24, number.digits, 0) catch return cursor.fail(expected)),
            .rgba => .rgba(std.fmt.parseInt(u32, number.digits, 0) catch return cursor.fail(expected)),
        };
        cursor.advance();
        try cursor.expect(.r_paren, "`)` after the color");
        return true;
    }

    /// A string literal, kept in the pins' room.
    fn readString(reader: Reader, target: *[]const u8) Malformed!void {
        const cursor = reader.cursor;
        const expected = "a string";
        if (cursor.token.tag != .string_literal) return cursor.fail(expected);
        const room = reader.pins;
        var writer: std.Io.Writer = .fixed(room.text[room.text_used..]);
        const parsed = std.zig.string_literal.parseWrite(&writer, cursor.text()) catch
            return cursor.fail("shorter names and reasons: a design file's pins keep " ++ std.fmt.comptimePrint("{d}", .{DesignPins.text_capacity}) ++ " bytes of them");
        if (parsed != .success) return cursor.fail(expected);
        target.* = room.text[room.text_used..][0..writer.end];
        room.text_used += writer.end;
        cursor.advance();
    }

    /// `.{ .{ .role = "…", … }, … }`, every pin of the design.
    fn readPins(reader: Reader, target: *[]const Pin) Malformed!void {
        const cursor = reader.cursor;
        const opening = "`.{` opening the pins";
        try cursor.expect(.period, opening);
        try cursor.expect(.l_brace, opening);
        const room = reader.pins;
        var count: usize = 0;
        while (!cursor.skipped(.r_brace)) {
            if (count == DesignPins.capacity) return cursor.fail(std.fmt.comptimePrint("`}}`: a design file gives at most {d} pins", .{DesignPins.capacity}));
            room.pins[count] = .{ .role = "" };
            try reader.readFields(Pin, &room.pins[count]);
            count += 1;
            if (!cursor.skipped(.comma) and cursor.token.tag != .r_brace) return cursor.fail("`,` or `}` after a pin");
        }
        target.* = room.pins[0..count];
    }
};
