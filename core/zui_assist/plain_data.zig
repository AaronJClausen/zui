const std = @import("std");

/// The most differences a `RestoreReport` names; past it they are counted.
pub const max_report_entries = 16;

const no_current = std.math.maxInt(u16);
const max_shape_depth = 64;

/// What a stored shape is: a number, an array, an optional, a struct,
/// enum or union of the schema's, or a domain's rows.
pub const ShapeTag = enum(u8) { void, bool, unsigned, signed, float, array, optional, composite, items, _ };
/// What a stored composite type of the schema is.
pub const CompositeKind = enum(u8) { @"struct", @"enum", @"union", _ };

/// Bytes that are not what a schema or its values say.
pub const ReadError = error{Corrupt};
/// Why a stored schema was not read: its bytes, or more entries than the
/// tables hold.
pub const SchemaError = ReadError || error{SchemaTooLarge};

/// Whether `T` is data the journal takes by itself: numbers, booleans,
/// exhaustive enums, arrays, and structs, optionals and tagged unions of
/// them, with no pointer anywhere.
pub fn isPlainData(comptime T: type) bool {
    return comptime isPlainDataType(T);
}

fn isPlainDataType(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .void, .bool => true,
        .int => |int| int.bits <= 128,
        .float => |float| float.bits == 16 or float.bits == 32 or float.bits == 64 or float.bits == 128,
        .@"enum" => |info| info.is_exhaustive and info.fields.len != 0 and @typeInfo(info.tag_type).int.bits <= 64,
        .array => |array| array.sentinel_ptr == null and isPlainData(array.child),
        .optional => |optional| isPlainData(optional.child),
        .@"struct" => |info| {
            for (info.fields) |field| {
                if (!field.is_comptime and !isPlainData(field.type)) return false;
            }
            return true;
        },
        .@"union" => |info| {
            if (info.tag_type == null or info.fields.len == 0) return false;
            if (!isPlainData(info.tag_type.?)) return false;
            for (info.fields) |field| {
                if (!isPlainData(field.type)) return false;
            }
            return true;
        },
        else => false,
    };
}

/// The field of a domain's keyed rows: `Row` is the struct of each, `key`
/// its `u64` field, and `bounded_list` says whether the field is a struct
/// of `buffer` and `len` rather than an array.
pub const ItemsField = struct {
    name: []const u8,
    Row: type,
    key: []const u8,
    bounded_list: bool,
};

fn compositeTypes(comptime Root: type) []const type {
    return comptime collected: {
        var list: []const type = &.{};
        collectComposites(&list, Root);
        break :collected list;
    };
}

fn collectComposites(comptime list: *[]const type, comptime T: type) void {
    switch (@typeInfo(T)) {
        .array => |array| collectComposites(list, array.child),
        .optional => |optional| collectComposites(list, optional.child),
        .@"struct" => |info| {
            if (containsType(list.*, T)) return;
            list.* = list.* ++ &[_]type{T};
            for (info.fields) |field| {
                if (!field.is_comptime) collectComposites(list, field.type);
            }
        },
        .@"enum" => if (!containsType(list.*, T)) {
            list.* = list.* ++ &[_]type{T};
        },
        .@"union" => |info| {
            if (containsType(list.*, T)) return;
            list.* = list.* ++ &[_]type{T};
            for (info.fields) |field| collectComposites(list, field.type);
        },
        else => {},
    }
}

fn containsType(comptime list: []const type, comptime T: type) bool {
    for (list) |listed| {
        if (listed == T) return true;
    }
    return false;
}

fn compositeIndex(comptime Root: type, comptime T: type) u16 {
    comptime {
        for (compositeTypes(Root), 0..) |Composite, index| {
            if (Composite == T) return index;
        }
        unreachable;
    }
}

fn littleEndian(comptime Int: type, comptime value: Int) [@sizeOf(Int)]u8 {
    var bytes: [@sizeOf(Int)]u8 = undefined;
    std.mem.writeInt(Int, &bytes, value, .little);
    return bytes;
}

fn stringBytes(comptime text: []const u8) []const u8 {
    return &littleEndian(u16, text.len) ++ text;
}

fn caseInteger(comptime value: comptime_int) u64 {
    return if (value < 0) @bitCast(@as(i64, value)) else value;
}

fn byteWidth(bits: u16) u16 {
    return (bits + 7) / 8;
}

fn StoredInt(comptime T: type) type {
    const info = @typeInfo(T).int;
    return std.meta.Int(info.signedness, @as(u16, byteWidth(info.bits)) * 8);
}

/// The schema of `Root`, written once at the head of a domain's whole
/// part: every struct, enum and union it reaches, then its own shape.
/// `items`, when the domain has keyed rows, marks that field as written
/// apart.
pub fn schema(comptime Root: type, comptime items: ?ItemsField) []const u8 {
    return comptime written: {
        @setEvalBranchQuota(100_000);
        const types = compositeTypes(Root);
        var bytes: []const u8 = &littleEndian(u16, types.len);
        for (types) |T| bytes = bytes ++ compositeEntry(Root, T, items);
        bytes = bytes ++ shapeBytes(Root, Root);
        const final = bytes[0..bytes.len].*;
        break :written &final;
    };
}

fn compositeEntry(comptime Root: type, comptime T: type, comptime items: ?ItemsField) []const u8 {
    switch (@typeInfo(T)) {
        .@"struct" => |info| {
            var count = 0;
            var fields: []const u8 = &.{};
            for (info.fields) |field| {
                if (field.is_comptime) continue;
                count += 1;
                const is_items = T == Root and items != null and std.mem.eql(u8, field.name, items.?.name);
                const shape = if (is_items) &[_]u8{@intFromEnum(ShapeTag.items)} ++ shapeBytes(Root, items.?.Row) else shapeBytes(Root, field.type);
                fields = fields ++ stringBytes(field.name) ++ shape;
            }
            return &[_]u8{@intFromEnum(CompositeKind.@"struct")} ++ &littleEndian(u16, count) ++ fields;
        },
        .@"enum" => |info| {
            const tag = @typeInfo(info.tag_type).int;
            var cases: []const u8 = &.{};
            for (info.fields) |field| cases = cases ++ stringBytes(field.name) ++ &littleEndian(u64, caseInteger(field.value));
            return &[_]u8{ @intFromEnum(CompositeKind.@"enum"), byteWidth(tag.bits), @intFromBool(tag.signedness == .signed) } ++ &littleEndian(u16, info.fields.len) ++ cases;
        },
        .@"union" => |info| {
            const Tag = info.tag_type.?;
            const tag = @typeInfo(@typeInfo(Tag).@"enum".tag_type).int;
            var cases: []const u8 = &.{};
            for (info.fields) |field| {
                const value = @intFromEnum(@field(Tag, field.name));
                cases = cases ++ stringBytes(field.name) ++ &littleEndian(u64, caseInteger(value)) ++ shapeBytes(Root, field.type);
            }
            return &[_]u8{ @intFromEnum(CompositeKind.@"union"), byteWidth(tag.bits), @intFromBool(tag.signedness == .signed) } ++ &littleEndian(u16, info.fields.len) ++ cases;
        },
        else => unreachable,
    }
}

fn shapeBytes(comptime Root: type, comptime T: type) []const u8 {
    return switch (@typeInfo(T)) {
        .void => &.{@intFromEnum(ShapeTag.void)},
        .bool => &.{@intFromEnum(ShapeTag.bool)},
        .int => |int| &[_]u8{@intFromEnum(if (int.signedness == .signed) ShapeTag.signed else ShapeTag.unsigned)} ++ &littleEndian(u16, int.bits),
        .float => |float| &[_]u8{@intFromEnum(ShapeTag.float)} ++ &littleEndian(u16, float.bits),
        .array => |array| &[_]u8{@intFromEnum(ShapeTag.array)} ++ &littleEndian(u32, array.len) ++ shapeBytes(Root, array.child),
        .optional => |optional| &[_]u8{@intFromEnum(ShapeTag.optional)} ++ shapeBytes(Root, optional.child),
        .@"struct", .@"enum", .@"union" => &[_]u8{@intFromEnum(ShapeTag.composite)} ++ &littleEndian(u16, compositeIndex(Root, T)),
        else => unreachable,
    };
}

/// Writes `value.*` in schema order, fixed-width and little-endian, through
/// `sink.append(bytes)`; `skipped_field` is left out, as a domain's rows
/// are.
pub fn writeValue(comptime T: type, value: *const T, sink: anytype, comptime skipped_field: ?[]const u8) !void {
    switch (@typeInfo(T)) {
        .void => {},
        .bool => try sink.append(&.{@intFromBool(value.*)}),
        .int => try writeInt(StoredInt(T), value.*, sink),
        .float => |float| try writeInt(std.meta.Int(.unsigned, float.bits), @bitCast(value.*), sink),
        .@"enum" => try writeInt(StoredInt(@typeInfo(T).@"enum".tag_type), @intFromEnum(value.*), sink),
        .array => for (value) |*element| try writeValue(@TypeOf(element.*), element, sink, null),
        .optional => if (value.*) |*present| {
            try sink.append(&.{1});
            try writeValue(@TypeOf(present.*), present, sink, null);
        } else try sink.append(&.{0}),
        .@"struct" => |info| inline for (info.fields) |field| {
            const skipped = comptime field.is_comptime or (skipped_field != null and std.mem.eql(u8, field.name, skipped_field.?));
            if (!skipped) try writeValue(field.type, &@field(value, field.name), sink, null);
        },
        .@"union" => |info| {
            const Tag = info.tag_type.?;
            try writeInt(StoredInt(@typeInfo(Tag).@"enum".tag_type), @intFromEnum(@as(Tag, value.*)), sink);
            switch (value.*) {
                inline else => |*payload| try writeValue(@TypeOf(payload.*), payload, sink, null),
            }
        },
        else => comptime unreachable,
    }
}

fn writeInt(comptime Int: type, value: Int, sink: anytype) !void {
    if (@sizeOf(Int) == 0) return;
    var bytes: [@sizeOf(Int)]u8 = undefined;
    std.mem.writeInt(Int, &bytes, value, .little);
    try sink.append(&bytes);
}

/// The value a field takes when the bytes bring a case or a row it did not
/// have: its default where it declares one, otherwise zero, `false`, the
/// first case, or null.
pub fn initialValue(comptime T: type) T {
    return comptime switch (@typeInfo(T)) {
        .void => {},
        .bool => false,
        .int, .float => 0,
        .@"enum" => |info| @enumFromInt(info.fields[0].value),
        .array => |array| @splat(initialValue(array.child)),
        .optional => null,
        .@"struct" => |info| initial: {
            var value: T = undefined;
            for (info.fields) |field| {
                if (field.is_comptime) continue;
                @field(value, field.name) = field.defaultValue() orelse initialValue(field.type);
            }
            break :initial value;
        },
        .@"union" => |info| @unionInit(T, info.fields[0].name, initialValue(info.fields[0].type)),
        else => unreachable,
    };
}

/// Reads fixed-width little-endian integers and byte runs, refusing a read
/// past the end as `error.Corrupt`.
pub const ByteReader = struct {
    bytes: []const u8,
    position: usize = 0,

    /// Takes the next `length` bytes.
    pub fn take(self: *ByteReader, length: usize) ReadError![]const u8 {
        if (length > self.bytes.len - self.position) return error.Corrupt;
        defer self.position += length;
        return self.bytes[self.position..][0..length];
    }

    /// Takes the bytes a stored `u64` length names.
    pub fn takeLength(self: *ByteReader, length: u64) ReadError![]const u8 {
        if (length > self.bytes.len - self.position) return error.Corrupt;
        return self.take(@intCast(length));
    }

    /// Reads a little-endian `Int`.
    pub fn int(self: *ByteReader, comptime Int: type) ReadError!Int {
        const bytes = try self.take(@sizeOf(Int));
        return std.mem.readInt(Int, bytes[0..@sizeOf(Int)], .little);
    }

    /// Reads a `u16` length and that many bytes.
    pub fn string(self: *ByteReader) ReadError![]const u8 {
        return self.take(try self.int(u16));
    }

    /// Whether every byte has been read.
    pub fn isAtEnd(self: *const ByteReader) bool {
        return self.position == self.bytes.len;
    }
};

/// A struct, enum or union of a stored schema, and the current type it
/// resolved to.
pub const StoredType = struct {
    kind: CompositeKind,
    tag_bytes: u8 = 0,
    tag_signed: bool = false,
    first_member: u32,
    member_count: u16,
    current: u16 = no_current,
};

/// A field or case of a stored type, and the current one it resolved to.
pub const StoredMember = struct {
    name: []const u8,
    integer: u64 = 0,
    shape: u32 = 0,
    current: u16 = no_current,
};

/// The shape of a stored value.
pub const StoredShape = struct {
    tag: ShapeTag,
    bits: u16 = 0,
    length: u32 = 0,
    /// The shape of an array's element, an optional's child or a domain's
    /// row, or the index of a composite type.
    child: u32 = 0,
};

/// A stored schema read back and resolved against the current type: each
/// stored field and case mapped to the current one, or to none. Its
/// storage is the caller's, fixed at `init`.
pub const Tables = struct {
    types: []StoredType,
    members: []StoredMember,
    shapes: []StoredShape,
    type_count: u32 = 0,
    member_count: u32 = 0,
    shape_count: u32 = 0,
    root_shape: u32 = 0,

    /// Reads the schema at the head of `bytes` and returns where the
    /// values after it start.
    pub fn parse(self: *Tables, bytes: []const u8) SchemaError!usize {
        self.type_count = 0;
        self.member_count = 0;
        self.shape_count = 0;
        var reader: ByteReader = .{ .bytes = bytes };
        const type_count = try reader.int(u16);
        if (type_count > self.types.len) return error.SchemaTooLarge;
        for (0..type_count) |_| try self.parseComposite(&reader);
        self.root_shape = try self.parseShape(&reader, 0);
        for (self.shapes[0..self.shape_count]) |shape| {
            if (shape.tag == .composite and shape.child >= self.type_count) return error.Corrupt;
        }
        return reader.position;
    }

    fn parseComposite(self: *Tables, reader: *ByteReader) SchemaError!void {
        const kind: CompositeKind = @enumFromInt(try reader.int(u8));
        var stored: StoredType = .{ .kind = kind, .first_member = self.member_count, .member_count = 0 };
        switch (kind) {
            .@"struct" => {},
            .@"enum", .@"union" => {
                stored.tag_bytes = try reader.int(u8);
                stored.tag_signed = try reader.int(u8) != 0;
                if (stored.tag_bytes > 8) return error.Corrupt;
            },
            _ => return error.Corrupt,
        }
        stored.member_count = try reader.int(u16);
        if (stored.member_count > self.members.len - self.member_count) return error.SchemaTooLarge;
        self.types[self.type_count] = stored;
        self.type_count += 1;
        for (0..stored.member_count) |_| {
            var member: StoredMember = .{ .name = try reader.string() };
            if (kind != .@"struct") member.integer = try reader.int(u64);
            if (kind != .@"enum") member.shape = try self.parseShape(reader, 0);
            self.members[self.member_count] = member;
            self.member_count += 1;
        }
    }

    fn parseShape(self: *Tables, reader: *ByteReader, depth: u32) SchemaError!u32 {
        if (depth == max_shape_depth) return error.Corrupt;
        if (self.shape_count == self.shapes.len) return error.SchemaTooLarge;
        const index = self.shape_count;
        self.shape_count += 1;
        var shape: StoredShape = .{ .tag = @enumFromInt(try reader.int(u8)) };
        switch (shape.tag) {
            .void, .bool => {},
            .unsigned, .signed, .float => shape.bits = try reader.int(u16),
            .array => {
                shape.length = try reader.int(u32);
                shape.child = try self.parseShape(reader, depth + 1);
            },
            .optional, .items => shape.child = try self.parseShape(reader, depth + 1),
            .composite => shape.child = try reader.int(u16),
            _ => return error.Corrupt,
        }
        self.shapes[index] = shape;
        return index;
    }

    fn membersOf(self: *const Tables, stored: StoredType) []StoredMember {
        return self.members[stored.first_member..][0..stored.member_count];
    }

    /// The stored shape of the rows of a domain's items, or null when the
    /// stored domain had none or they no longer restore.
    pub fn rowShape(self: *const Tables) ?u32 {
        const member = self.itemsMember() orelse return null;
        return if (member.current == no_current) null else self.shapes[member.shape].child;
    }

    /// The stored shape of the rows of a domain's items, whether or not
    /// they still restore.
    pub fn storedRowShape(self: *const Tables) ?u32 {
        const member = self.itemsMember() orelse return null;
        return self.shapes[member.shape].child;
    }

    fn itemsMember(self: *const Tables) ?StoredMember {
        const root = self.shapes[self.root_shape];
        if (root.tag != .composite) return null;
        const stored = self.types[root.child];
        if (stored.kind != .@"struct") return null;
        for (self.membersOf(stored)) |member| {
            if (self.shapes[member.shape].tag == .items) return member;
        }
        return null;
    }
};

/// What a restore could not give back: fields the bytes have that the type
/// lacks, fields whose type changed, and cases the type no longer has.
/// Fields the bytes lack keep their current value.
pub const RestoreReport = struct {
    /// What a stored field or case is to the current type.
    pub const Difference = enum { field_dropped, field_type_changed, case_dropped };
    /// A difference, by the stored field's or case's name.
    pub const Entry = struct { difference: Difference, name: []const u8 };

    entries: [max_report_entries]Entry = undefined,
    listed: u8 = 0,
    /// Every difference, listed or not.
    differences: u32 = 0,
    /// Values whose stored case the type no longer has, left as they were.
    values_kept: u32 = 0,
    /// The domain's type is no longer the kind it was taken as, so nothing
    /// of it was restored.
    domain_type_changed: bool = false,

    /// The differences listed, at most `max_report_entries`.
    pub fn listedEntries(self: *const RestoreReport) []const Entry {
        return self.entries[0..self.listed];
    }

    fn note(self: *RestoreReport, difference: Difference, name: []const u8) void {
        self.differences += 1;
        if (self.listed == max_report_entries) return;
        self.entries[self.listed] = .{ .difference = difference, .name = name };
        self.listed += 1;
    }
};

/// Maps the parsed schema onto `Root` by name, noting each difference in
/// `report`, and returns whether `Root` is still the kind of value that
/// was taken.
pub fn resolve(comptime Root: type, comptime items: ?ItemsField, tables: *Tables, report: *RestoreReport) bool {
    const Resolver = ResolverOf(Root, items);
    if (Resolver.shapeMatches(Root, tables, tables.root_shape, report)) return true;
    report.domain_type_changed = true;
    return false;
}

/// Reads the values of `Root`, written after its schema in the whole part,
/// into `target`; the items field is left as it is.
pub fn readRoot(comptime Root: type, comptime items: ?ItemsField, tables: *const Tables, reader: *ByteReader, target: *Root, report: *RestoreReport) ReadError!void {
    try ResolverOf(Root, items).readValue(Root, tables, tables.root_shape, reader, target, report);
}

/// Reads one row of `items` at `row_shape` into `row`.
pub fn readRow(comptime Root: type, comptime items: ItemsField, tables: *const Tables, row_shape: u32, reader: *ByteReader, row: *items.Row, report: *RestoreReport) ReadError!void {
    try ResolverOf(Root, items).readValue(items.Row, tables, row_shape, reader, row, report);
}

fn ResolverOf(comptime Root: type, comptime items: ?ItemsField) type {
    return struct {
        fn isItemsField(comptime T: type, comptime name: []const u8) bool {
            return T == Root and items != null and std.mem.eql(u8, name, items.?.name);
        }

        fn shapeMatches(comptime T: type, tables: *Tables, shape_index: u32, report: *RestoreReport) bool {
            const shape = tables.shapes[shape_index];
            return switch (@typeInfo(T)) {
                .void => shape.tag == .void,
                .bool => shape.tag == .bool,
                .int => |int| shape.tag == (if (int.signedness == .signed) ShapeTag.signed else ShapeTag.unsigned) and shape.bits == int.bits,
                .float => |float| shape.tag == .float and shape.bits == float.bits,
                .array => |array| shape.tag == .array and shape.length == array.len and shapeMatches(array.child, tables, shape.child, report),
                .optional => |optional| shape.tag == .optional and shapeMatches(optional.child, tables, shape.child, report),
                .@"struct", .@"enum", .@"union" => shape.tag == .composite and resolveComposite(T, tables, shape.child, report),
                else => comptime unreachable,
            };
        }

        fn resolveComposite(comptime T: type, tables: *Tables, type_index: u32, report: *RestoreReport) bool {
            const current = comptime compositeIndex(Root, T);
            const stored = &tables.types[type_index];
            if (stored.current == current) return true;
            if (stored.current != no_current) return false;
            const expected_kind: CompositeKind = switch (@typeInfo(T)) {
                .@"struct" => .@"struct",
                .@"enum" => .@"enum",
                .@"union" => .@"union",
                else => comptime unreachable,
            };
            if (stored.kind != expected_kind) return false;
            stored.current = current;
            for (tables.membersOf(stored.*)) |*member| {
                switch (@typeInfo(T)) {
                    .@"struct" => |info| {
                        var found = false;
                        inline for (info.fields, 0..) |field, field_index| {
                            if (!field.is_comptime and std.mem.eql(u8, member.name, field.name)) {
                                found = true;
                                const matches = if (comptime isItemsField(T, field.name))
                                    tables.shapes[member.shape].tag == .items and shapeMatches(items.?.Row, tables, tables.shapes[member.shape].child, report)
                                else
                                    shapeMatches(field.type, tables, member.shape, report);
                                if (matches) member.current = field_index else report.note(.field_type_changed, member.name);
                            }
                        }
                        if (!found) report.note(.field_dropped, member.name);
                    },
                    .@"enum" => |info| {
                        inline for (info.fields, 0..) |field, case_index| {
                            if (std.mem.eql(u8, member.name, field.name)) member.current = case_index;
                        }
                        if (member.current == no_current) report.note(.case_dropped, member.name);
                    },
                    .@"union" => |info| {
                        inline for (info.fields, 0..) |field, case_index| {
                            if (std.mem.eql(u8, member.name, field.name) and shapeMatches(field.type, tables, member.shape, report)) member.current = case_index;
                        }
                        if (member.current == no_current) report.note(.case_dropped, member.name);
                    },
                    else => comptime unreachable,
                }
            }
            return true;
        }

        fn readValue(comptime T: type, tables: *const Tables, shape_index: u32, reader: *ByteReader, target: *T, report: *RestoreReport) ReadError!void {
            const shape = tables.shapes[shape_index];
            switch (@typeInfo(T)) {
                .void => {},
                .bool => target.* = (try reader.int(u8)) != 0,
                .int => target.* = @truncate(try reader.int(StoredInt(T))),
                .float => |float| target.* = @bitCast(try reader.int(std.meta.Int(.unsigned, float.bits))),
                .array => for (target) |*element| try readValue(@TypeOf(element.*), tables, shape.child, reader, element, report),
                .optional => |optional| {
                    if (try reader.int(u8) == 0) {
                        target.* = null;
                        return;
                    }
                    if (target.* == null) target.* = initialValue(optional.child);
                    try readValue(optional.child, tables, shape.child, reader, &target.*.?, report);
                },
                .@"struct" => |info| {
                    const stored = tables.types[shape.child];
                    for (tables.membersOf(stored)) |member| {
                        if (comptime info.fields.len == 0) {
                            try skip(tables, member.shape, reader, 0);
                            continue;
                        }
                        if (member.current == no_current) {
                            try skip(tables, member.shape, reader, 0);
                            continue;
                        }
                        switch (member.current) {
                            inline 0...info.fields.len - 1 => |field_index| {
                                const field = info.fields[field_index];
                                if (comptime field.is_comptime or isItemsField(T, field.name)) {} else {
                                    try readValue(field.type, tables, member.shape, reader, &@field(target, field.name), report);
                                }
                            },
                            else => unreachable,
                        }
                    }
                },
                .@"enum" => |info| {
                    const member = try storedCase(tables, shape.child, reader) orelse {
                        report.values_kept += 1;
                        return;
                    };
                    switch (member.current) {
                        inline 0...info.fields.len - 1 => |case_index| target.* = @enumFromInt(info.fields[case_index].value),
                        else => unreachable,
                    }
                },
                .@"union" => |info| {
                    const member = try storedCase(tables, shape.child, reader) orelse {
                        report.values_kept += 1;
                        return;
                    };
                    switch (member.current) {
                        inline 0...info.fields.len - 1 => |case_index| {
                            const field = info.fields[case_index];
                            const Tag = info.tag_type.?;
                            if (@as(Tag, target.*) != @field(Tag, field.name)) {
                                target.* = @unionInit(T, field.name, initialValue(field.type));
                            }
                            try readValue(field.type, tables, member.shape, reader, &@field(target, field.name), report);
                        },
                        else => unreachable,
                    }
                },
                else => comptime unreachable,
            }
        }
    };
}

/// Reads a stored enum or union tag and finds its case; null when the
/// type no longer has it, in which case a union's payload is skipped.
fn storedCase(tables: *const Tables, type_index: u32, reader: *ByteReader) ReadError!?StoredMember {
    const stored = tables.types[type_index];
    const integer = try readTag(reader, stored.tag_bytes, stored.tag_signed);
    const cases = tables.membersOf(stored);
    const member = found: {
        if (integer < cases.len and cases[@intCast(integer)].integer == integer) break :found cases[@intCast(integer)];
        for (cases) |case| {
            if (case.integer == integer) break :found case;
        }
        return error.Corrupt;
    };
    if (member.current != no_current) return member;
    if (stored.kind == .@"union") try skip(tables, member.shape, reader, 0);
    return null;
}

fn readTag(reader: *ByteReader, tag_bytes: u8, signed: bool) ReadError!u64 {
    const bytes = try reader.take(tag_bytes);
    var widened: [8]u8 = @splat(if (signed and tag_bytes != 0 and bytes[tag_bytes - 1] & 0x80 != 0) 0xff else 0);
    @memcpy(widened[0..tag_bytes], bytes);
    return std.mem.readInt(u64, &widened, .little);
}

/// Checks that `bytes` hold exactly one value of the stored shape, so that
/// reading them changes nothing unless it can read them whole.
pub fn validate(tables: *const Tables, shape_index: u32, bytes: []const u8) ReadError!void {
    var reader: ByteReader = .{ .bytes = bytes };
    try skip(tables, shape_index, &reader, 0);
    if (!reader.isAtEnd()) return error.Corrupt;
}

fn skip(tables: *const Tables, shape_index: u32, reader: *ByteReader, depth: u32) ReadError!void {
    if (depth == max_shape_depth) return error.Corrupt;
    const shape = tables.shapes[shape_index];
    switch (shape.tag) {
        .void, .items => {},
        .bool => _ = try reader.take(1),
        .unsigned, .signed, .float => _ = try reader.take(byteWidth(shape.bits)),
        .array => for (0..shape.length) |element| {
            const before = reader.position;
            try skip(tables, shape.child, reader, depth + 1);
            if (element == 0 and reader.position == before) break;
        },
        .optional => if (try reader.int(u8) != 0) try skip(tables, shape.child, reader, depth + 1),
        .composite => {
            const stored = tables.types[shape.child];
            switch (stored.kind) {
                .@"struct" => for (tables.membersOf(stored)) |member| try skip(tables, member.shape, reader, depth + 1),
                .@"enum", .@"union" => {
                    const integer = try readTag(reader, stored.tag_bytes, stored.tag_signed);
                    for (tables.membersOf(stored)) |member| {
                        if (member.integer != integer) continue;
                        if (stored.kind == .@"union") try skip(tables, member.shape, reader, depth + 1);
                        return;
                    }
                    return error.Corrupt;
                },
                _ => return error.Corrupt,
            }
        },
        _ => return error.Corrupt,
    }
}
