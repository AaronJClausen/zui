const std = @import("std");
const plain_data = @import("plain_data.zig");

/// What restoring a plain-data domain could not give back.
pub const RestoreReport = plain_data.RestoreReport;

/// Why a domain could not be taken.
pub const SnapshotError = error{
    /// The run's journal has no room left; the journal reports it and the
    /// run cannot be undone.
    NoRoom,
    /// `whole` was written after an item; the whole part comes first.
    WholeAfterItems,
};

/// Why a domain's `zuiRestore` refused what it was given.
pub const RestoreError = error{
    /// The bytes are not what the domain's `zuiSnapshot` writes.
    Corrupt,
};

/// The type of a domain's `pub const zui_journal`: `items` names the field
/// that holds its rows, an array of structs or a bounded list of them (a
/// struct of `buffer`, an array, and `len`, an unsigned integer), and
/// `key` the `u64` field that keys each row, so one row is taken back
/// without the rest.
///
/// ```zig
/// const VesselTable = struct {
///     rows: struct { buffer: [256]Vessel = undefined, len: u16 = 0 } = .{},
///     next_id: u64 = 1,
///
///     pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id };
/// };
/// ```
pub fn DomainOptions(comptime Domain: type) type {
    return struct {
        items: std.meta.FieldEnum(Domain),
        key: @EnumLiteral(),
    };
}

const header_bytes = 4;
const item_header_bytes = 8 + 1 + 4;

/// What a domain's `zuiSnapshot` writes through: the part of the domain
/// that is not an item, then each item by its key. A domain that writes
/// items can have one taken back without the rest.
///
/// ```zig
/// pub fn zuiSnapshot(schedule: *const Schedule, writer: *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void {
///     try writer.whole(std.mem.asBytes(&schedule.week));
///     for (schedule.slots.items) |slot| try writer.item(slot.id, std.mem.asBytes(&slot.berth));
/// }
///
/// pub fn zuiRestore(schedule: *Schedule, reader: *zui_assist.SnapshotReader) zui_assist.RestoreError!void {
///     if (reader.whole()) |bytes| schedule.week = std.mem.bytesToValue(u16, bytes);
///     for (reader.items()) |item| if (item.bytes) |bytes| {
///         schedule.setBerth(item.key, std.mem.bytesToValue(u8, bytes));
///     } else schedule.removeSlot(item.key);
/// }
/// ```
pub const SnapshotWriter = struct {
    /// Empty while counting: then only `end` moves.
    buffer: []u8,
    start: usize,
    end: usize,
    counting: bool,
    items_written: u32 = 0,
    item_start: usize = 0,

    /// A writer of one half of a domain into `buffer` from `start`.
    pub fn into(buffer: []u8, start: usize) SnapshotError!SnapshotWriter {
        var writer: SnapshotWriter = .{ .buffer = buffer, .start = start, .end = start, .counting = false };
        try writer.append(&.{ 0, 0, 0, 0 });
        return writer;
    }

    /// A writer that keeps nothing and counts what would be written.
    pub fn counter() SnapshotWriter {
        return .{ .buffer = &.{}, .start = 0, .end = header_bytes, .counting = true };
    }

    /// The bytes written, the whole part's length first.
    pub fn written(self: *const SnapshotWriter) usize {
        return self.end - self.start;
    }

    /// Appends `bytes` to the part of the domain that is not an item.
    /// Every `whole` comes before the first `item`.
    pub fn whole(self: *SnapshotWriter, bytes: []const u8) SnapshotError!void {
        if (self.items_written != 0) return error.WholeAfterItems;
        if (self.end - self.start - header_bytes + bytes.len > std.math.maxInt(u32)) return error.NoRoom;
        try self.append(bytes);
        self.patchLength(self.start, self.end - self.start - header_bytes);
    }

    /// Writes the item keyed `key`.
    pub fn item(self: *SnapshotWriter, key: u64, bytes: []const u8) SnapshotError!void {
        try self.beginItem(key);
        try self.append(bytes);
        try self.endItem();
    }

    fn beginItem(self: *SnapshotWriter, key: u64) SnapshotError!void {
        var header: [item_header_bytes]u8 = undefined;
        std.mem.writeInt(u64, header[0..8], key, .little);
        header[8] = 1;
        @memset(header[9..], 0);
        self.item_start = self.end;
        try self.append(&header);
        self.items_written += 1;
    }

    fn endItem(self: *SnapshotWriter) SnapshotError!void {
        const length = self.end - self.item_start - item_header_bytes;
        if (length > std.math.maxInt(u32)) return error.NoRoom;
        self.patchLength(self.item_start + 9, length);
    }

    fn append(self: *SnapshotWriter, bytes: []const u8) SnapshotError!void {
        if (self.counting) {
            self.end += bytes.len;
            return;
        }
        if (bytes.len > self.buffer.len - self.end) return error.NoRoom;
        @memcpy(self.buffer[self.end..][0..bytes.len], bytes);
        self.end += bytes.len;
    }

    fn patchLength(self: *SnapshotWriter, at: usize, length: usize) void {
        if (self.counting) return;
        std.mem.writeInt(u32, self.buffer[at..][0..4], @intCast(length), .little);
    }
};

/// A domain's state as it was, one piece or more of it, which its
/// `zuiRestore` gives back.
pub const SnapshotReader = struct {
    whole_bytes: ?[]const u8,
    restore_items: []const Item,

    /// An item to give back: `bytes` as it was, or null when the item did
    /// not exist then, so it is removed.
    pub const Item = struct { key: u64, bytes: ?[]const u8 };

    /// The part that is not an item, or null when it is not asked for.
    pub fn whole(self: *const SnapshotReader) ?[]const u8 {
        return self.whole_bytes;
    }

    /// The items to give back.
    pub fn items(self: *const SnapshotReader) []const Item {
        return self.restore_items;
    }
};

/// One half of a domain in the journal, as `SnapshotWriter` wrote it.
pub const Half = struct {
    whole: []const u8,
    items: []const u8,

    /// Splits a half into its whole part and its items.
    pub fn parse(bytes: []const u8) RestoreError!Half {
        var reader: plain_data.ByteReader = .{ .bytes = bytes };
        const whole_length = try reader.int(u32);
        const whole_bytes = try reader.take(whole_length);
        return .{ .whole = whole_bytes, .items = bytes[reader.position..] };
    }

    /// Walks the half's items in the order they were written.
    pub fn itemIterator(self: Half) ItemIterator {
        return .{ .reader = .{ .bytes = self.items } };
    }

    /// Reads one item after another, refusing one cut short.
    pub const ItemIterator = struct {
        reader: plain_data.ByteReader,

        /// The next item, or null after the last.
        pub fn next(self: *ItemIterator) RestoreError!?SnapshotReader.Item {
            if (self.reader.isAtEnd()) return null;
            const key = try self.reader.int(u64);
            const present = try self.reader.int(u8);
            const bytes = try self.reader.take(try self.reader.int(u32));
            return .{ .key = key, .bytes = if (present != 0) bytes else null };
        }
    };
};

/// Whether a domain is taken by its own pair or as plain data.
pub fn hasOwnPair(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .@"struct", .@"union", .@"enum", .@"opaque" => @hasDecl(T, "zuiSnapshot") or @hasDecl(T, "zuiRestore"),
        else => false,
    };
}

/// Fails to compile, with the contract's message, unless `App.zuiJournal`
/// returns a struct of pointers to domains the journal can take.
pub fn checkJournal(comptime App: type) void {
    const Pointers = journalPointers(App);
    for (@typeInfo(Pointers).@"struct".fields) |field| {
        checkDomain(field.name, @typeInfo(field.type).pointer.child);
    }
}

/// The struct of pointers `App.zuiJournal` returns.
pub fn journalPointers(comptime App: type) type {
    const app_name = @typeName(App);
    const expected = "zui_assist: " ++ app_name ++ ".zuiJournal must be fn (*" ++ app_name ++ ") T, where each field of the struct T is a pointer to a domain, got ";
    if (!@hasDecl(App, "zuiJournal")) @compileError(expected ++ "no declaration");
    const Declared = @TypeOf(App.zuiJournal);
    const shaped = switch (@typeInfo(Declared)) {
        .@"fn" => |info| info.params.len == 1 and info.params[0].type == *App and info.return_type != null and isStructOfDomainPointers(info.return_type.?),
        else => false,
    };
    if (!shaped) @compileError(expected ++ @typeName(Declared));
    return @typeInfo(Declared).@"fn".return_type.?;
}

fn isStructOfDomainPointers(comptime T: type) bool {
    const info = switch (@typeInfo(T)) {
        .@"struct" => |info| info,
        else => return false,
    };
    if (info.fields.len == 0) return false;
    for (info.fields) |field| {
        const pointer = switch (@typeInfo(field.type)) {
            .pointer => |pointer| pointer,
            else => return false,
        };
        if (pointer.size != .one or pointer.is_const) return false;
    }
    return true;
}

fn checkDomain(comptime name: []const u8, comptime T: type) void {
    if (hasOwnPair(T)) return checkOwnPair(T);
    const cannot_take = "which the journal cannot take; declare zuiSnapshot and zuiRestore, or keep plain data";
    switch (@typeInfo(T)) {
        .@"struct" => |info| for (info.fields) |field| {
            if (!field.is_comptime and !plain_data.isPlainData(field.type)) {
                @compileError("zui_assist: the domain " ++ name ++ " is " ++ @typeName(T) ++ ", whose field " ++ field.name ++ " is " ++ @typeName(field.type) ++ ", " ++ cannot_take);
            }
        },
        else => if (!plain_data.isPlainData(T)) {
            @compileError("zui_assist: the domain " ++ name ++ " is " ++ @typeName(T) ++ ", " ++ cannot_take);
        },
    }
    _ = itemsField(T);
}

fn checkOwnPair(comptime T: type) void {
    const type_name = @typeName(T);
    const snapshot_signature = "fn (*const " ++ type_name ++ ", *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void";
    const restore_signature = "fn (*" ++ type_name ++ ", *zui_assist.SnapshotReader) zui_assist.RestoreError!void";
    if (!@hasDecl(T, "zuiRestore")) @compileError("zui_assist: " ++ type_name ++ " declares zuiSnapshot but not zuiRestore, which must be " ++ restore_signature);
    if (!@hasDecl(T, "zuiSnapshot")) @compileError("zui_assist: " ++ type_name ++ " declares zuiRestore but not zuiSnapshot, which must be " ++ snapshot_signature);
    if (@TypeOf(T.zuiSnapshot) != fn (*const T, *SnapshotWriter) SnapshotError!void) {
        @compileError("zui_assist: " ++ type_name ++ ".zuiSnapshot must be " ++ snapshot_signature);
    }
    if (@TypeOf(T.zuiRestore) != fn (*T, *SnapshotReader) RestoreError!void) {
        @compileError("zui_assist: " ++ type_name ++ ".zuiRestore must be " ++ restore_signature);
    }
}

/// The keyed rows a plain-data domain declares, or null when it is one
/// item.
pub fn itemsField(comptime T: type) ?plain_data.ItemsField {
    if (@typeInfo(T) != .@"struct" or !@hasDecl(T, "zui_journal")) return null;
    const Declared = @TypeOf(T.zui_journal);
    if (Declared != DomainOptions(T)) {
        @compileError("zui_assist: " ++ @typeName(T) ++ ".zui_journal is " ++ @typeName(Declared) ++ "; declare it as `pub const zui_journal: zui_assist.DomainOptions(@This())`");
    }
    const items_name = @tagName(T.zui_journal.items);
    const key_name = @tagName(T.zui_journal.key);
    const Items = @FieldType(T, items_name);
    const bounded_list = isBoundedList(Items);
    const Row = if (bounded_list) @typeInfo(@FieldType(Items, "buffer")).array.child else switch (@typeInfo(Items)) {
        .array => |array| array.child,
        else => void,
    };
    const keyed = @typeInfo(Row) == .@"struct" and @hasField(Row, key_name) and @FieldType(Row, key_name) == u64;
    if (!keyed) {
        @compileError("zui_assist: " ++ @typeName(T) ++ ".zui_journal.items names " ++ items_name ++ ", which must be an array or a bounded list of structs with a u64 key field " ++ key_name);
    }
    return .{ .name = items_name, .Row = Row, .key = key_name, .bounded_list = bounded_list };
}

fn isBoundedList(comptime Items: type) bool {
    const info = switch (@typeInfo(Items)) {
        .@"struct" => |info| info,
        else => return false,
    };
    if (info.fields.len != 2 or !@hasField(Items, "buffer") or !@hasField(Items, "len")) return false;
    const length_is_unsigned = switch (@typeInfo(@FieldType(Items, "len"))) {
        .int => |int| int.signedness == .unsigned,
        else => false,
    };
    return length_is_unsigned and @typeInfo(@FieldType(Items, "buffer")) == .array;
}

fn rowsOf(comptime items: plain_data.ItemsField, domain: anytype) []items.Row {
    const field = &@field(domain, items.name);
    return if (items.bounded_list) field.buffer[0..field.len] else field[0..];
}

const WholeSink = struct {
    writer: *SnapshotWriter,

    pub fn append(self: WholeSink, bytes: []const u8) SnapshotError!void {
        return self.writer.whole(bytes);
    }
};

const ItemSink = struct {
    writer: *SnapshotWriter,

    pub fn append(self: ItemSink, bytes: []const u8) SnapshotError!void {
        return self.writer.append(bytes);
    }
};

/// Writes `domain.*` through `writer`: by its own `zuiSnapshot`, or as plain
/// data, its schema and the values of its whole part, then each row.
pub fn take(comptime T: type, domain: *const T, writer: *SnapshotWriter) SnapshotError!void {
    if (comptime hasOwnPair(T)) return T.zuiSnapshot(domain, writer);
    const items = comptime itemsField(T);
    const sink: WholeSink = .{ .writer = writer };
    try sink.append(plain_data.schema(T, items));
    try plain_data.writeValue(T, domain, sink, if (items) |field| field.name else null);
    if (items) |field| {
        for (rowsOf(field, @constCast(domain))) |*row| {
            try writer.beginItem(@field(row, field.key));
            try plain_data.writeValue(field.Row, row, ItemSink{ .writer = writer }, null);
            try writer.endItem();
        }
    }
}

/// Where restoring a plain-data domain keeps the schema it resolves, and
/// what it reports.
pub const PlainRestore = struct {
    tables: *plain_data.Tables,
    /// The whole part of the half the restored pieces come from, whose
    /// schema they are read by.
    schema_source: []const u8,
    report: *RestoreReport,
    /// Rows that could not be added or removed, the list being full or an
    /// array.
    rows_without_room: *u32,
};

/// Why a domain was not restored: its bytes, or a stored schema past
/// `max_schema_entries`.
pub const RestoreDomainError = RestoreError || error{SchemaTooLarge};

/// Gives `domain.*` back what `reader` holds: by its own `zuiRestore`, or as
/// plain data, by field name, through `plain`.
pub fn restore(comptime T: type, domain: *T, reader: *SnapshotReader, plain: PlainRestore) RestoreDomainError!void {
    if (comptime hasOwnPair(T)) return T.zuiRestore(domain, reader);
    const items = comptime itemsField(T);
    const values_start = try plain.tables.parse(plain.schema_source);
    if (reader.whole()) |whole_bytes| {
        if (whole_bytes.len < values_start) return error.Corrupt;
        try plain_data.validate(plain.tables, plain.tables.root_shape, whole_bytes[values_start..]);
    }
    if (reader.items().len != 0) {
        const stored_row_shape = plain.tables.storedRowShape() orelse return error.Corrupt;
        for (reader.items()) |item| {
            if (item.bytes) |bytes| try plain_data.validate(plain.tables, stored_row_shape, bytes);
        }
    }
    if (!plain_data.resolve(T, items, plain.tables, plain.report)) return;
    if (reader.whole()) |whole_bytes| {
        var values: plain_data.ByteReader = .{ .bytes = whole_bytes, .position = values_start };
        try plain_data.readRoot(T, items, plain.tables, &values, domain, plain.report);
    }
    const field = items orelse return;
    const row_shape = plain.tables.rowShape() orelse {
        if (reader.items().len != 0) plain.report.domain_type_changed = true;
        return;
    };
    for (reader.items()) |item| {
        const rows = rowsOf(field, domain);
        const existing = for (rows, 0..) |*row, index| {
            if (@field(row, field.key) == item.key) break index;
        } else null;
        const bytes = item.bytes orelse {
            if (existing) |index| {
                if (comptime field.bounded_list) {
                    const list = &@field(domain, field.name);
                    std.mem.copyForwards(field.Row, list.buffer[index .. list.len - 1], list.buffer[index + 1 .. list.len]);
                    list.len -= 1;
                } else plain.rows_without_room.* += 1;
            }
            continue;
        };
        const row: *field.Row = if (existing) |index| &rows[index] else added: {
            if (comptime !field.bounded_list) {
                plain.rows_without_room.* += 1;
                continue;
            } else {
                const list = &@field(domain, field.name);
                if (list.len == list.buffer.len) {
                    plain.rows_without_room.* += 1;
                    continue;
                }
                list.buffer[list.len] = plain_data.initialValue(field.Row);
                list.len += 1;
                break :added &list.buffer[list.len - 1];
            }
        };
        var row_reader: plain_data.ByteReader = .{ .bytes = bytes };
        try plain_data.readRow(T, field, plain.tables, row_shape, &row_reader, row, plain.report);
        @field(row, field.key) = item.key;
    }
}
