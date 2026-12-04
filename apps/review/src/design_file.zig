const std = @import("std");
const zui = @import("zui");
const zon = @import("zon.zig");

const Design = zui.design.Design;
const Cursor = zon.Cursor;
const Malformed = Cursor.Malformed;

/// What `readDesign` made of a design file: the design, or where the file
/// stopped being one.
pub const DesignRead = union(enum) {
    design: Design,
    problem: zon.Problem,
};

/// `base` with every field `source`, a design file in ZON, sets: any
/// field of `zui.design.Design` but its name, each struct and table given
/// in part, the rest of it kept from `base`. It allocates nothing.
///
/// ```zig
/// .{
///     .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.17, .hue = 30 } },
///     .shapes = .{ .chip = .smooth, .control = .soft },
///     .factors = .{ .corner_shape = .round, .corner_radius = .soft },
///     .spacing = .{ .steps = .{ .compact = .{ .space = .{ .s = 6 } } } },
///     .motion = .{ .press_scale = 0.95 },
/// }
/// ```
pub fn readDesign(base: Design, source: [:0]const u8) DesignRead {
    var cursor: Cursor = .init(source);
    var design = base;
    readValue(&cursor, Design, &design) catch return .{ .problem = cursor.problem.? };
    cursor.expect(.eof, "the end of the file") catch return .{ .problem = cursor.problem.? };
    return .{ .design = design };
}

fn isEnumArray(comptime T: type) bool {
    return @hasDecl(T, "Indexer") and @hasDecl(T, "Key") and @hasDecl(T, "Value") and @hasField(T, "values");
}

/// True when a design file can give a `T`: a number, a bool, an enum, or
/// a struct or table of them, optional or not.
fn settable(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .bool, .int, .float, .@"enum" => true,
        .optional => |optional| settable(optional.child),
        .@"struct" => |info| if (isEnumArray(T)) settable(T.Value) else for (info.fields) |field| {
            if (settable(field.type)) break true;
        } else false,
        else => false,
    };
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
            for (std.meta.fields(T)) |field| if (settable(field.type)) {
                names = names ++ .{field.name};
            };
        }
        return names;
    }
}

fn readValue(cursor: *Cursor, comptime T: type, target: *T) Malformed!void {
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
            var present: optional.child = target.* orelse std.mem.zeroes(optional.child);
            try readValue(cursor, optional.child, &present);
            target.* = present;
        },
        .@"struct" => try readFields(cursor, T, target),
        else => comptime unreachable,
    }
}

/// A struct's fields, or a table's entries by their key's name, each
/// given at most once and in any order.
fn readFields(cursor: *Cursor, comptime T: type, target: *T) Malformed!void {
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
                try readValue(cursor, T.Value, target.getPtr(key));
                break :matched true;
            }
            inline for (std.meta.fields(T)) |field| {
                if (comptime settable(field.type)) if (std.mem.eql(u8, name, field.name)) {
                    cursor.advance();
                    try cursor.expect(.equal, "`=` after a field's name");
                    try readValue(cursor, field.type, &@field(target, field.name));
                    break :matched true;
                };
            }
            break :matched false;
        };
        if (!matched) return cursor.fail(field_expected);
        if (!cursor.skipped(.comma) and cursor.token.tag != .r_brace) return cursor.fail("`,` or `}` after a field");
    }
}
