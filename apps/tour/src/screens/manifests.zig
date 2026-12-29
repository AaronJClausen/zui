const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const Clock = @import("dashboard.zig").Clock;
const host_services = @import("../host_services.zig");
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;
const manifests_file = @This();

pub const containers_per_move = 1000;
pub const holds_per_vessel = 4;
pub const bays_per_hold = 3;
pub const ledger_capacity = 64;
const vessels_shown = 12;
const selection_capacity = 64;
const imported_capacity = 4;
const seconds_per_crane_move = 90;
const seconds_per_ramp_move = 60;
const import_seconds = 1.5;
const import_frame_seconds = 0.1;
pub const imported_lines_capacity = 256;
pub const import_file_capacity = 16 * 1024;
const import_lines_per_step = 32;
const imported_contents_capacity = 24;
const most_moves_per_vessel = 1200;
pub const sorted_rows_capacity = most_moves_per_vessel * containers_per_move;
const byte_order_mark = "\xEF\xBB\xBF";
const sidebar_least_width = 180;
const properties_width = 290;
/// A fixed row for the table's caption, so its text's height leaves the
/// table a whole share of the pane.
const caption_row_height = 20;
/// The narrowest window that shows the container's papers beside the
/// table rather than beneath it.
const papers_beside_least_window = 1280;
const papers_beneath_height = 220;

const ids = zui.ids(.{
    "manifests.toolbar",
    "manifests.import",
    "manifests.release",
    "manifests.hold",
    "manifests.weigh",
    "manifests.seal",
    "manifests.commands",
    "manifests.panes",
    "manifests.holds_scroll",
    "manifests.holds",
    "manifests.containers",
    "manifests.properties_scroll",
    "manifests.properties",
    "manifests.drop",
    "manifests.import_progress",
    "manifests.status",
    "manifests.status.selected",
    "manifests.status.teu",
    "manifests.status.discharged",
    "manifests.status.cranes",
    "manifests.status.finish",
    "manifests.palette",
    "manifests.toasts",
});

pub const toolbar_id = ids.@"manifests.toolbar";
pub const import_id = ids.@"manifests.import";
pub const release_id = ids.@"manifests.release";
pub const hold_id = ids.@"manifests.hold";
pub const weigh_id = ids.@"manifests.weigh";
pub const seal_id = ids.@"manifests.seal";
pub const commands_id = ids.@"manifests.commands";
pub const holds_id = ids.@"manifests.holds";
pub const table_id = ids.@"manifests.containers";
pub const properties_id = ids.@"manifests.properties";
pub const drop_id = ids.@"manifests.drop";
pub const status_id = ids.@"manifests.status";
pub const status_readout_ids = [_]zui.Id{ ids.@"manifests.status.selected", ids.@"manifests.status.teu", ids.@"manifests.status.discharged", ids.@"manifests.status.cranes", ids.@"manifests.status.finish" };
pub const toasts_id = ids.@"manifests.toasts";

pub const ImportTask = zui_async.Task(void, .{ .Progress = f32 });

pub const Inspection = enum(u8) {
    awaiting,
    held,
    damaged,
    cleared,

    pub fn holds(inspection: Inspection) bool {
        return inspection != .cleared;
    }
};

pub const LedgerEntry = struct {
    serial: u32 = 0,
    index: u32 = 0,
    kind: port.Kind = .container,
    inspection: Inspection = .awaiting,
    held_at: u32 = 0,

    pub fn container(entry: LedgerEntry) Container {
        return .{ .serial = entry.serial, .index = entry.index, .kind = entry.kind };
    }
};

/// Published through `CustomsLedgerSource` so a recorded frame carries it.
pub const CustomsLedger = struct {
    run: u32 = 0,
    count: u8 = 0,
    entries: [ledger_capacity]LedgerEntry = @splat(.{}),
    refused: u32 = 0,

    pub fn slice(ledger: *const CustomsLedger) []const LedgerEntry {
        return ledger.entries[0..ledger.count];
    }

    pub fn indexOf(ledger: *const CustomsLedger, container: Container) ?usize {
        for (ledger.slice(), 0..) |entry, index| {
            if (entry.serial == container.serial and entry.index == container.index) return index;
        }
        return null;
    }

    pub fn inspectionOf(ledger: *const CustomsLedger, container: Container) ?Inspection {
        const index = ledger.indexOf(container) orelse return null;
        return ledger.entries[index].inspection;
    }

    pub fn hold(ledger: *CustomsLedger, container: Container, at: u32) bool {
        const entry: LedgerEntry = .{ .serial = container.serial, .index = container.index, .kind = container.kind, .held_at = at };
        if (ledger.indexOf(container)) |index| {
            ledger.entries[index] = entry;
            return true;
        }
        if (ledger.count < ledger_capacity) {
            ledger.entries[ledger.count] = entry;
            ledger.count += 1;
            return true;
        }
        for (&ledger.entries) |*reused| {
            if (reused.inspection == .cleared) {
                reused.* = entry;
                return true;
            }
        }
        ledger.refused += 1;
        return false;
    }

    pub fn heldOf(ledger: *const CustomsLedger, serial: u32) u16 {
        var held: u16 = 0;
        for (ledger.slice()) |entry| held += @intFromBool(entry.serial == serial and entry.inspection.holds());
        return held;
    }
};

pub const CustomsLedgerSource = zui_async.Latest(CustomsLedger);

pub fn ledgerOf(view: ?CustomsLedger, run: u32) CustomsLedger {
    if (view) |ledger| if (ledger.run == run) return ledger;
    return .{ .run = run };
}

pub const Size = enum(u8) {
    twenty_gp,
    forty_gp,
    forty_hc,
    forty_five_hc,
    twenty_rf,
    forty_rf,

    pub fn code(size: Size) []const u8 {
        return switch (size) {
            .twenty_gp => "20GP",
            .forty_gp => "40GP",
            .forty_hc => "40HC",
            .forty_five_hc => "45HC",
            .twenty_rf => "20RF",
            .forty_rf => "40RF",
        };
    }

    pub fn teu(size: Size) u32 {
        return switch (size) {
            .twenty_gp, .twenty_rf => 1,
            else => 2,
        };
    }

    pub fn isReefer(size: Size) bool {
        return size == .twenty_rf or size == .forty_rf;
    }
};

/// Each ten lines of a manifest repeat these sizes, so a hold's TEU is
/// counted without walking it.
const dry_sizes = [10]Size{ .forty_hc, .forty_gp, .twenty_gp, .forty_hc, .forty_five_hc, .forty_gp, .twenty_gp, .forty_hc, .twenty_rf, .forty_gp };
const reefer_sizes = [10]Size{ .forty_rf, .forty_rf, .twenty_rf, .forty_rf, .forty_rf, .forty_hc, .forty_rf, .twenty_rf, .forty_rf, .forty_rf };

fn sizesFor(kind: port.Kind) *const [10]Size {
    return if (kind == .reefer) &reefer_sizes else &dry_sizes;
}

pub fn containerCount(vessel: *const port.Vessel) u32 {
    return vessel.moves * containers_per_move;
}

pub fn teuOf(kind: port.Kind, count: u32) u64 {
    const sizes = sizesFor(kind);
    var per_ten: u64 = 0;
    for (sizes) |size| per_ten += size.teu();
    var total = count / 10 * per_ten;
    for (sizes[0 .. count % 10]) |size| total += size.teu();
    return total;
}

const owner_codes = [_]*const [4]u8{ "MSKU", "TGHU", "CMAU", "HLXU", "OOLU", "SEGU", "TCNU", "BMOU", "CSQU", "TRHU" };
const owner_code_values = values: {
    var values: [owner_codes.len]u64 = undefined;
    for (&values, owner_codes) |*value, code| value.* = ownerValue(code);
    break :values values;
};
const dry_goods = [_][]const u8{ "Machinery", "Textiles", "Steel coils", "Furniture", "Tyres", "Paper rolls", "Electronics", "Ceramic tiles", "Timber", "Auto parts" };
const reefer_goods = [_][]const u8{ "Frozen fish", "Frozen prawns", "Frozen meat", "Vaccines", "Ice cream" };
const hazmat_classes = [_]u8{ 2, 3, 4, 5, 6, 8, 9 };
const hazmat_names = [_]Messages.Key{ .manifests_hazmat_1, .manifests_hazmat_2, .manifests_hazmat_3, .manifests_hazmat_4, .manifests_hazmat_5, .manifests_hazmat_6, .manifests_hazmat_7, .manifests_hazmat_8, .manifests_hazmat_9 };

/// Made from its vessel's serial and manifest line on demand, so a million cost
/// nothing.
pub const Container = struct {
    /// 0 for a box that came by road.
    serial: u32,
    index: u32,
    kind: port.Kind = .container,

    pub fn key(container: Container) u64 {
        return @as(u64, container.serial) << 32 | container.index;
    }

    fn bits(container: Container) u64 {
        var mixed = (container.key() +% 0x632B_E59B_D9B4_E019) *% 0x9E37_79B9_7F4A_7C15;
        mixed ^= mixed >> 31;
        mixed *%= 0xBF58_476D_1CE4_E5B9;
        mixed ^= mixed >> 29;
        return mixed;
    }

    pub fn owner(container: Container) []const u8 {
        return owner_codes[pick(container.bits(), owner_codes.len)];
    }

    pub fn serialNumber(container: Container) u32 {
        return @intCast((container.bits() >> 8) % 1_000_000);
    }

    /// Orders containers as their texts do, without writing them.
    pub fn textKey(container: Container) u64 {
        return textKeyOf(owner_code_values[pick(container.bits(), owner_codes.len)], container.serialNumber());
    }

    pub fn checkDigit(container: Container) u8 {
        return checkDigitOf(container.owner(), container.serialNumber());
    }

    /// "MSKU 418820 5".
    pub fn format(container: Container, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s} {d:0>6} {d}", .{ container.owner(), container.serialNumber(), container.checkDigit() });
    }

    pub fn size(container: Container) Size {
        return sizesFor(container.kind)[container.index % 10];
    }

    pub fn grossDecitonnes(container: Container) u32 {
        const spread: u32 = @intCast((container.bits() >> 20) % 160);
        return if (container.size().teu() == 1) 60 + spread else 90 + spread;
    }

    pub fn contents(container: Container) []const u8 {
        if (container.size().isReefer()) return reefer_goods[pick(container.bits() >> 32, reefer_goods.len)];
        return dry_goods[pick(container.bits() >> 32, dry_goods.len)];
    }

    pub fn reeferStack(container: Container) ?u8 {
        if (!container.size().isReefer()) return null;
        return @intCast(pick(container.bits() >> 52, port.reefer_stack_names.len));
    }

    pub fn hazmatClass(container: Container) u8 {
        if (container.size().isReefer() or (container.bits() >> 40) % 40 != 0) return 0;
        return hazmat_classes[pick(container.bits() >> 46, hazmat_classes.len)];
    }

    pub fn place(container: Container, total: u32) Place {
        const per_hold = @max(1, total / holds_per_vessel);
        const hold_index = @min(holds_per_vessel - 1, container.index / per_hold);
        const into_hold = container.index - hold_index * per_hold;
        const per_bay = @max(1, per_hold / bays_per_hold);
        return .{ .hold = @intCast(hold_index), .bay = @intCast(@min(bays_per_hold - 1, into_hold / per_bay)) };
    }
};

pub const ImportedLine = struct {
    owner: [4]u8,
    serial_number: u32,
    check_digit: u8,
    size: Size,
    gross_decitonnes: u32,
    contents_bytes: [imported_contents_capacity]u8,
    contents_len: u8,

    /// Null when the line names no container or its check digit is wrong.
    ///
    /// ```zig
    /// const line = ImportedLine.parse("MSKU 418820 5,40HC,24.5,Machinery").?;
    /// ```
    pub fn parse(text: []const u8) ?ImportedLine {
        var fields = std.mem.splitScalar(u8, text, ',');
        const id = trimmed(fields.next() orelse return null);
        const size_code = trimmed(fields.next() orelse return null);
        const weight = trimmed(fields.next() orelse return null);
        const contents_text = trimmed(fields.rest());
        if (contents_text.len == 0) return null;

        var compact: [11]u8 = undefined;
        var compact_len: usize = 0;
        for (id) |byte| {
            if (byte == ' ') continue;
            if (compact_len == compact.len) return null;
            compact[compact_len] = byte;
            compact_len += 1;
        }
        if (compact_len != compact.len) return null;
        for (compact[0..4]) |letter| if (!std.ascii.isUpper(letter)) return null;
        for (compact[4..]) |digit| if (!std.ascii.isDigit(digit)) return null;
        const serial_number = std.fmt.parseInt(u32, compact[4..10], 10) catch return null;
        const check_digit = compact[10] - '0';
        if (checkDigitOf(compact[0..4], serial_number) != check_digit) return null;

        var line: ImportedLine = .{
            .owner = compact[0..4].*,
            .serial_number = serial_number,
            .check_digit = check_digit,
            .size = sizeOfCode(size_code) orelse return null,
            .gross_decitonnes = decitonnesOf(weight) orelse return null,
            .contents_bytes = undefined,
            .contents_len = 0,
        };
        var kept = @min(contents_text.len, imported_contents_capacity);
        while (kept > 0 and kept < contents_text.len and contents_text[kept] & 0xC0 == 0x80) kept -= 1;
        @memcpy(line.contents_bytes[0..kept], contents_text[0..kept]);
        line.contents_len = @intCast(kept);
        return line;
    }

    pub fn contents(line: *const ImportedLine) []const u8 {
        return line.contents_bytes[0..line.contents_len];
    }

    pub fn textKey(line: *const ImportedLine) u64 {
        return textKeyOf(ownerValue(&line.owner), line.serial_number);
    }

    /// "MSKU 418820 5".
    pub fn format(line: ImportedLine, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s} {d:0>6} {d}", .{ &line.owner, line.serial_number, line.check_digit });
    }

    fn trimmed(field: []const u8) []const u8 {
        return std.mem.trim(u8, field, " \t\r");
    }

    fn sizeOfCode(code: []const u8) ?Size {
        for (std.enums.values(Size)) |size| {
            if (std.ascii.eqlIgnoreCase(code, size.code())) return size;
        }
        return null;
    }

    /// "24.5" -> 245
    fn decitonnesOf(weight: []const u8) ?u32 {
        const most_tonnes = 100;
        const point = std.mem.indexOfScalar(u8, weight, '.');
        const tonnes = std.fmt.parseInt(u32, weight[0 .. point orelse weight.len], 10) catch return null;
        if (tonnes > most_tonnes) return null;
        const tenths: u32 = if (point) |at| tenths: {
            const fraction = weight[at + 1 ..];
            if (fraction.len != 1 or !std.ascii.isDigit(fraction[0])) return null;
            break :tenths fraction[0] - '0';
        } else 0;
        return tonnes * 10 + tenths;
    }
};

pub const ImportedLines = struct {
    serial: u32 = 0,
    count: u32 = 0,
    lines: [imported_lines_capacity]ImportedLine = undefined,

    pub fn of(imported: *const ImportedLines, serial: u32) []const ImportedLine {
        return if (serial != 0 and imported.serial == serial) imported.lines[0..imported.count] else &.{};
    }
};

const ImportSource = union(enum) {
    generated,
    file: FileParse,
    unreadable: host_services.FileError,
};

const FileParse = struct {
    file_len: usize,
    offset: usize = 0,
    past_first_line: bool = false,
    refused: u32 = 0,
    left_out: u32 = 0,
};

pub const Place = struct { hold: u8, bay: u8 };

fn pick(bits: u64, choices: usize) usize {
    return @intCast(bits % choices);
}

const serial_number_bits = 20;
const text_key_bits = std.math.log2_int_ceil(u64, 26 * 26 * 26 * 26) + serial_number_bits;

fn ownerValue(owner: *const [4]u8) u64 {
    var value: u64 = 0;
    for (owner) |letter| value = value * 26 + (letter - 'A');
    return value;
}

/// Leaves out the check digit, which the rest of the text decides.
fn textKeyOf(owner_value: u64, serial_number: u32) u64 {
    return owner_value << serial_number_bits | serial_number;
}

/// The ISO 6346 check digit.
pub fn checkDigitOf(owner: []const u8, serial_number: u32) u8 {
    var sum: u32 = 0;
    var weight: u32 = 1;
    for (owner) |letter| {
        sum += letterValue(letter) * weight;
        weight *= 2;
    }
    var digits: [6]u8 = undefined;
    _ = std.fmt.bufPrint(&digits, "{d:0>6}", .{serial_number}) catch unreachable;
    for (digits) |digit| {
        sum += (digit - '0') * weight;
        weight *= 2;
    }
    return @intCast(sum % 11 % 10);
}

/// A letter's value in ISO 6346: from 10 for A, skipping 11, 22 and 33.
fn letterValue(letter: u8) u32 {
    var value: u32 = 10 + @as(u32, letter - 'A');
    if (value >= 11) value += 1;
    if (value >= 22) value += 1;
    if (value >= 33) value += 1;
    return value;
}

pub const Status = enum(u8) {
    on_board,
    released,
    discharged,
    awaiting_customs,
    held,
    damaged,
    cleared,

    pub fn word(status: Status, messages: *const Messages) []const u8 {
        return messages_module.plainText(messages, switch (status) {
            .on_board => .manifests_status_on_board,
            .released => .manifests_status_released,
            .discharged => .manifests_status_discharged,
            .awaiting_customs, .held => .manifests_status_on_hold,
            .damaged => .manifests_status_on_hold_damaged,
            .cleared => .manifests_status_cleared,
        });
    }
};

pub fn statusOf(container: Container, vessel: *const port.Vessel, ledger: *const CustomsLedger) Status {
    if (ledger.inspectionOf(container)) |inspection| return switch (inspection) {
        .awaiting => .awaiting_customs,
        .held => .held,
        .damaged => .damaged,
        .cleared => .cleared,
    };
    const move = container.index / containers_per_move;
    if (move < vessel.discharged) return .discharged;
    if (move < vessel.released) return .released;
    return .on_board;
}

/// 12496 -> "12,496"
pub const Thousands = struct {
    value: u64,

    pub fn format(thousands: Thousands, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        if (thousands.value < 1000) return writer.print("{d}", .{thousands.value});
        try (Thousands{ .value = thousands.value / 1000 }).format(writer);
        try writer.print(",{d:0>3}", .{thousands.value % 1000});
    }
};

pub const Scope = struct {
    serial: u32,
    hold: ?u8 = null,
    bay: ?u8 = null,

    pub fn key(scope: Scope) u64 {
        const hold: u64 = if (scope.hold) |hold| hold + 1 else 0;
        const bay: u64 = if (scope.bay) |bay| bay + 1 else 0;
        return @as(u64, scope.serial) << 16 | hold << 8 | bay;
    }

    pub fn ofKey(scope_key: u64) Scope {
        const hold: u8 = @truncate(scope_key >> 8);
        const bay: u8 = @truncate(scope_key);
        return .{ .serial = @intCast(scope_key >> 16), .hold = if (hold == 0) null else hold - 1, .bay = if (bay == 0) null else bay - 1 };
    }

    pub fn lines(scope: Scope, total: u32) Lines {
        const hold = scope.hold orelse return .{ .first = 0, .count = total };
        const per_hold = total / holds_per_vessel;
        const hold_first = hold * per_hold;
        const hold_count = if (hold == holds_per_vessel - 1) total - hold_first else per_hold;
        const bay = scope.bay orelse return .{ .first = hold_first, .count = hold_count };
        const per_bay = hold_count / bays_per_hold;
        const bay_first = hold_first + bay * per_bay;
        return .{ .first = bay_first, .count = if (bay == bays_per_hold - 1) hold_first + hold_count - bay_first else per_bay };
    }
};

pub const Lines = struct { first: u32, count: u32 };

/// A manifest's lines in the order of their containers' texts, sorted away
/// from the frame in memory reserved at `init`.
///
/// ```zig
/// sort.wanted = request; // while a frame is declared
/// sort.landFinished();
/// if (sort.isWaiting()) ui.requestFrame();
/// sort.advance(&page.tasks, io, &page.imported_lines); // after it
/// ```
pub const TextSort = struct {
    memory: []u32 = &.{},
    landed: []u32 = &.{},
    landed_for: ?Request = null,
    /// A sort of anything else is dropped.
    wanted: ?Request = null,
    job: Job = undefined,
    phase: std.atomic.Value(Phase) = .init(.idle),
    abandoned: std.atomic.Value(bool) = .init(false),

    const Phase = enum(u8) { idle, on_a_task, on_frames, finished, stopped };

    pub const Request = struct {
        run: u32,
        serial: u32,
        lines: Lines,
        /// 0 for a vessel without imported lines.
        import_revision: u32 = 0,

        fn hasRowsOf(request: Request, other: Request) bool {
            return request.run == other.run and request.serial == other.serial and std.meta.eql(request.lines, other.lines);
        }
    };

    /// A radix sort from the key's last digit, so equal texts keep their
    /// loading order.
    const Job = struct {
        const digit_bits = 10;
        const digit_count = std.math.divCeil(comptime_int, text_key_bits, digit_bits) catch unreachable;
        const rows_per_step = 128 * 1024;

        request: Request,
        imported_keys: [imported_lines_capacity]u64,
        imported_count: usize,
        from: []u32,
        to: []u32,
        digit_starts: [digit_count][1 << digit_bits]u32,
        /// The first pass counts the digits, and each after it sorts by one.
        pass: usize,
        rows_done: u32,

        fn begin(job: *Job, request: Request, imported: []const ImportedLine) void {
            job.request = request;
            for (imported, job.imported_keys[0..imported.len]) |*line, *key| key.* = line.textKey();
            job.imported_count = imported.len;
            job.digit_starts = @splat(@splat(0));
            job.pass = 0;
            job.rows_done = 0;
        }

        /// Whether the rows are sorted, in `from`.
        fn step(job: *Job) bool {
            const count = job.request.lines.count;
            const end = @min(count, job.rows_done + rows_per_step);
            if (job.pass == 0) job.countDigits(job.rows_done, end) else job.sortByDigit(job.pass - 1, job.rows_done, end);
            job.rows_done = end;
            if (end < count) return false;
            if (job.pass == 0) job.turnCountsIntoStarts() else std.mem.swap([]u32, &job.from, &job.to);
            job.rows_done = 0;
            job.pass += 1;
            return job.pass > digit_count;
        }

        fn keyOf(job: *const Job, line: u32) u64 {
            if (line < job.imported_count) return job.imported_keys[line];
            return (Container{ .serial = job.request.serial, .index = line }).textKey();
        }

        fn digitOf(key: u64, digit: usize) usize {
            return @as(std.meta.Int(.unsigned, digit_bits), @truncate(key >> @intCast(digit * digit_bits)));
        }

        fn countDigits(job: *Job, start: u32, end: u32) void {
            for (job.from[start..end], start..) |*line, offset| {
                line.* = job.request.lines.first + @as(u32, @intCast(offset));
                const key = job.keyOf(line.*);
                for (&job.digit_starts, 0..) |*counts, digit| counts[digitOf(key, digit)] += 1;
            }
        }

        fn turnCountsIntoStarts(job: *Job) void {
            for (&job.digit_starts) |*counts| {
                var next: u32 = 0;
                for (counts) |*slot| {
                    const count = slot.*;
                    slot.* = next;
                    next += count;
                }
            }
        }

        fn sortByDigit(job: *Job, digit: usize, start: u32, end: u32) void {
            const starts = &job.digit_starts[digit];
            for (job.from[start..end]) |line| {
                const slot = &starts[digitOf(job.keyOf(line), digit)];
                job.to[slot.*] = line;
                slot.* += 1;
            }
        }
    };

    fn init(sort: *TextSort) void {
        sort.memory = std.heap.page_allocator.alloc(u32, 3 * sorted_rows_capacity) catch return;
        sort.landed = sort.memory[0..sorted_rows_capacity];
        sort.job.from = sort.memory[sorted_rows_capacity..][0..sorted_rows_capacity];
        sort.job.to = sort.memory[2 * sorted_rows_capacity ..];
    }

    /// Only once no task sorts.
    fn deinit(sort: *TextSort) void {
        std.heap.page_allocator.free(sort.memory);
        sort.* = .{};
    }

    /// False where the memory for the sort could not be reserved.
    fn canSort(sort: *const TextSort, count: u32) bool {
        return count <= sort.landed.len;
    }

    /// The last order landed for `request`'s rows, though an import may have
    /// changed their texts since.
    fn latestOrderOf(sort: *const TextSort, request: Request) ?[]const u32 {
        const landed_for = sort.landed_for orelse return null;
        return if (landed_for.hasRowsOf(request)) sort.landed[0..request.lines.count] else null;
    }

    pub fn isWaiting(sort: *const TextSort) bool {
        const wanted = sort.wanted orelse return false;
        return !std.meta.eql(sort.landed_for, wanted);
    }

    fn landFinished(sort: *TextSort) void {
        switch (sort.phase.load(.acquire)) {
            .idle, .on_a_task, .on_frames => return,
            .finished => if (sort.wantsItsJob()) {
                std.mem.swap([]u32, &sort.landed, &sort.job.from);
                sort.landed_for = sort.job.request;
            },
            .stopped => {},
        }
        sort.phase.store(.idle, .monotonic);
    }

    fn wantsItsJob(sort: *const TextSort) bool {
        return std.meta.eql(sort.wanted, sort.job.request);
    }

    /// Starts the sort `wanted`, a step a frame where `io` has no task for it.
    fn advance(sort: *TextSort, tasks: *std.Io.Group, io: std.Io, imported: *const ImportedLines) void {
        switch (sort.phase.load(.monotonic)) {
            .idle => if (sort.isWaiting()) {
                const wanted = sort.wanted.?;
                sort.job.begin(wanted, imported.of(wanted.serial));
                sort.abandoned.store(false, .monotonic);
                sort.phase.store(.on_a_task, .monotonic);
                tasks.concurrent(io, sortOnTask, .{ sort, io }) catch sort.phase.store(.on_frames, .monotonic);
            },
            .on_a_task => if (!sort.wantsItsJob()) sort.abandoned.store(true, .monotonic),
            .on_frames => if (!sort.wantsItsJob()) sort.phase.store(.stopped, .monotonic) else if (sort.job.step()) sort.phase.store(.finished, .monotonic),
            .finished, .stopped => {},
        }
    }

    fn sortOnTask(sort: *TextSort, io: std.Io) void {
        // An Io whose tasks take turns with the frames runs a task until it
        // waits, so each step ends in a wait.
        const turn: std.Io.Duration = .fromNanoseconds(1);
        while (!sort.job.step()) {
            const canceled = if (io.sleep(turn, .awake)) false else |_| true;
            if (canceled or sort.abandoned.load(.monotonic)) return sort.phase.store(.stopped, .release);
        }
        sort.phase.store(.finished, .release);
    }
};

const HoldNode = struct {
    title: []const u8,
    key: u64,
    children: []const HoldNode = &.{},

    fn label(node: *const HoldNode) []const u8 {
        return node.title;
    }

    fn inside(node: *const HoldNode) []const HoldNode {
        return node.children;
    }

    fn keyOf(node: *const HoldNode) u64 {
        return node.key;
    }
};

const bay_count = holds_per_vessel * bays_per_hold;
const hold_title_capacity = Messages.capacity(.manifests_hold_title);
const bay_title_capacity = Messages.capacity(.manifests_bay_title);
const vessel_title_capacity = Messages.capacity(.manifests_vessel_inbound);
const hazmat_class_capacity = Messages.capacity(.manifests_hazmat_class);

pub const CellText = [zui_widgets_data.cell_text_capacity]u8;

pub const Row = struct {
    container: Container,
    status: Status,
    imported: ?*const ImportedLine = null,
    messages: *const Messages,

    fn key(row: *const Row) u64 {
        return row.container.key();
    }

    fn orderText(row: *const Row, buffer: *CellText) []const u8 {
        return std.fmt.bufPrint(buffer, "{f}", .{Thousands{ .value = row.container.index + 1 }}) catch "";
    }

    pub fn idText(row: *const Row, buffer: *CellText) []const u8 {
        if (row.imported) |line| return std.fmt.bufPrint(buffer, "{f}", .{line.*}) catch "";
        return std.fmt.bufPrint(buffer, "{f}", .{row.container}) catch "";
    }

    fn sizeText(row: *const Row, _: *CellText) []const u8 {
        if (row.imported) |line| return line.size.code();
        return row.container.size().code();
    }

    fn weightText(row: *const Row, buffer: *CellText) []const u8 {
        const decitonnes = if (row.imported) |line| line.gross_decitonnes else row.container.grossDecitonnes();
        return std.fmt.bufPrint(buffer, "{d}.{d} t", .{ decitonnes / 10, decitonnes % 10 }) catch "";
    }

    fn contentsText(row: *const Row, _: *CellText) []const u8 {
        if (row.imported) |line| return line.contents();
        return row.container.contents();
    }

    fn statusText(row: *const Row, _: *CellText) []const u8 {
        return row.status.word(row.messages);
    }
};

pub const Column = enum { order, id, size, weight, contents, status };

const column_count = @typeInfo(Column).@"enum".fields.len;

fn sortBy(column: Column) zui_widgets_data.Sort {
    return .{ .column = @intFromEnum(column) };
}

fn sortsBy(sort: zui_widgets_data.Sort, column: Column) bool {
    return sort.column == @intFromEnum(column);
}

fn columnsIn(messages: *const Messages, id_sortable: bool) [column_count]zui_widgets_data.Column(Row) {
    return .{
        .{ .title = messages_module.plainText(messages, .manifests_column_order), .text = Row.orderText, .width = 84, .numeric = true },
        .{ .title = messages_module.plainText(messages, .manifests_column_id), .text = Row.idText, .width = 140, .sortable = id_sortable },
        .{ .title = messages_module.plainText(messages, .manifests_column_size), .text = Row.sizeText, .width = 56, .sortable = false },
        .{ .title = messages_module.plainText(messages, .manifests_column_weight), .text = Row.weightText, .width = 76, .numeric = true, .sortable = false },
        .{ .title = messages_module.plainText(messages, .manifests_column_contents), .text = Row.contentsText, .sortable = false },
        .{ .title = messages_module.plainText(messages, .manifests_column_status), .text = Row.statusText, .sortable = false },
    };
}

pub const ContainerRows = struct {
    vessel: *const port.Vessel,
    lines: Lines,
    /// Null for the loading order.
    order: ?[]const u32 = null,
    descending: bool,
    ledger: *const CustomsLedger,
    messages: *const Messages,
    imported: []const ImportedLine = &.{},

    pub fn count(rows: ContainerRows) usize {
        return rows.lines.count;
    }

    pub fn row(rows: ContainerRows, index: usize) Row {
        const offset: u32 = @intCast(if (rows.descending) rows.lines.count - 1 - index else index);
        const line = if (rows.order) |order| order[offset] else rows.lines.first + offset;
        const container: Container = .{ .serial = rows.vessel.serial, .index = line, .kind = rows.vessel.kind };
        const imported = if (container.index < rows.imported.len) &rows.imported[container.index] else null;
        return .{ .container = container, .status = statusOf(container, rows.vessel, rows.ledger), .imported = imported, .messages = rows.messages };
    }
};

const Customs = enum { none, hold, cleared };

const Papers = struct {
    id: []const u8 = "",
    size: []const u8 = "",
    gross_weight: []const u8 = "",
    contents: []const u8 = "",
    hazmat_class: []const u8 = "",
    customs: Customs = .none,
    sealed: bool = false,

    pub const zui_inspector = .{ .fields = .{
        .id = .{ .label = "ID" },
        .gross_weight = .{ .label = "Gross weight" },
        .hazmat_class = .{ .label = "Hazmat class" },
    } };
};

const ReeferPapers = struct {
    id: []const u8 = "",
    size: []const u8 = "",
    gross_weight: []const u8 = "",
    contents: []const u8 = "",
    set_point: i8 = -18,
    customs: Customs = .none,
    sealed: bool = false,

    pub const zui_inspector = .{ .fields = .{
        .id = .{ .label = "ID" },
        .gross_weight = .{ .label = "Gross weight" },
        .set_point = .{ .label = "Set point, °C", .min = @divExact(port.reefer_set_point_lowest_decidegrees, 10), .max = @divExact(port.reefer_set_point_highest_decidegrees, 10) },
    } };
};

const PaperTexts = struct {
    id: [24]u8 = undefined,
    gross_weight: [16]u8 = undefined,
    hazmat_class: [hazmat_class_capacity]u8 = undefined,
};

const SentSetPoint = struct { stack: u8, celsius: i8, sent_at: u32 };

const PapersPlacement = enum { beside, beneath };

const ImportPhase = enum { idle, requested, running, announced };

const PaletteCommand = enum { release, hold, first, last, reverse, sidebar };

fn paletteCommandsIn(messages: *const Messages) [@typeInfo(PaletteCommand).@"enum".fields.len]zui_widgets_data.Command {
    const text = messages_module.plainText;
    return .{
        .{ .label = text(messages, .manifests_command_release), .group = text(messages, .manifests_group_manifest) },
        .{ .label = text(messages, .manifests_command_hold), .group = text(messages, .manifests_group_manifest) },
        .{ .label = text(messages, .manifests_command_first), .shortcut = "Home", .group = text(messages, .manifests_group_go) },
        .{ .label = text(messages, .manifests_command_last), .shortcut = "End", .group = text(messages, .manifests_group_go) },
        .{ .label = text(messages, .manifests_command_reverse), .group = text(messages, .manifests_group_view) },
        .{ .label = text(messages, .manifests_command_sidebar), .group = text(messages, .manifests_group_view) },
    };
}

pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const data_of = kit.zui_widgets_data.of;
    return struct {
        pub const Manifests = struct {
            pub const parts = manifests_file;

            run: u32 = 0,
            sidebar_width: f32 = 230,
            sidebar_shown: bool = true,
            expanded_storage: [vessels_shown * (1 + holds_per_vessel)]u64 = undefined,
            expanded: zui_widgets_data.KeySet = undefined,
            chosen_storage: [1]u64 = undefined,
            chosen: zui_widgets_data.KeySet = undefined,
            selected_storage: [selection_capacity]u64 = undefined,
            selected: zui_widgets_data.KeySet = undefined,
            sealed_storage: [selection_capacity]u64 = undefined,
            sealed: zui_widgets_data.KeySet = undefined,
            sort: zui_widgets_data.Sort = sortBy(.order),
            /// `sort`, or the rows' earlier order until `text_sort` has the new one.
            shown_sort: zui_widgets_data.Sort = sortBy(.order),
            text_sort: TextSort = .{},
            tasks: std.Io.Group = .init,
            column_widths: [column_count]f32 = @splat(0),
            vessel_nodes: [vessels_shown]HoldNode = undefined,
            hold_nodes: [vessels_shown][holds_per_vessel]HoldNode = undefined,
            bay_nodes: [vessels_shown][holds_per_vessel][bays_per_hold]HoldNode = undefined,
            vessel_titles: [vessels_shown][vessel_title_capacity]u8 = undefined,
            hold_title_bytes: [holds_per_vessel][hold_title_capacity]u8 = undefined,
            hold_titles: [holds_per_vessel][]const u8 = undefined,
            bay_title_bytes: [bay_count][bay_title_capacity]u8 = undefined,
            bay_titles: [bay_count][]const u8 = undefined,
            vessel_node_count: usize = 0,
            papers: Papers = .{},
            reefer_papers: ReeferPapers = .{},
            paper_texts: PaperTexts = .{},
            sent_set_point: ?SentSetPoint = null,
            import_open: bool = false,
            import_phase: ImportPhase = .idle,
            import_run: ?ImportTask.Run = null,
            import_started_at: zui.Instant = .zero,
            import_name_bytes: [64]u8 = undefined,
            import_name_len: usize = 0,
            import_path_bytes: [host_services.path_capacity]u8 = undefined,
            /// 0 for a path longer than `import_path_bytes`.
            import_path_len: usize = 0,
            import_source: ImportSource = .generated,
            import_file_bytes: [import_file_capacity]u8 = undefined,
            imported_lines: ImportedLines = .{},
            import_revision: u32 = 0,
            imported: [imported_capacity]u32 = undefined,
            imported_count: usize = 0,
            palette_open: bool = false,
            query_bytes: [48]u8 = undefined,
            query: zui_widgets.EditableText = undefined,
            toast_storage: [4]zui_widgets.ToastEntry = undefined,
            toasts: zui_widgets.ToastQueue = undefined,
            ledger: CustomsLedger = .{},
            ledger_changed: bool = false,

            pub fn init(page: *Manifests) void {
                page.expanded = .init(&page.expanded_storage);
                page.chosen = .init(&page.chosen_storage);
                page.selected = .init(&page.selected_storage);
                page.sealed = .init(&page.sealed_storage);
                page.query = .init(&page.query_bytes, "");
                page.toasts = .init(&page.toast_storage);
                page.text_sort.init();
            }

            pub fn deinit(page: *Manifests, io: std.Io) void {
                page.tasks.cancel(io);
                page.text_sort.deinit();
            }

            pub fn declare(page: *Manifests, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                page.ledger = ledgerOf(ui.source(.customs_ledger).get(), snapshot.run);
                page.ledger_changed = false;
                page.buildTree(snapshot, shell.messages);
                const chosen = page.chosenScope(snapshot);
                const vessel = if (chosen) |scope| snapshot.vesselBySerial(scope.serial) else null;
                const data = data_of(shell.widgets);
                const papers_placement: PapersPlacement = if (ui.viewport()[0] >= papers_beside_least_window) .beside else .beneath;

                page.toolbar(ui, shell, data, chosen, vessel);
                {
                    ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                    defer ui.close();
                    if (page.sidebar_shown) {
                        const panes = data.splitPane(ui, ids.@"manifests.panes", &page.sidebar_width, .{ .least_pane_size = sidebar_least_width, .label = shell.message(.manifests_holds_width, .{}) });
                        page.holdsTree(ui, shell, data);
                        panes.second(ui);
                        page.containers(ui, shell, data, chosen, vessel, papers_placement);
                        panes.end(ui);
                    } else page.containers(ui, shell, data, chosen, vessel, papers_placement);
                    if (papers_placement == .beside) page.properties(ui, shell, data, vessel, .beside);
                }
                page.statusBar(ui, shell, data, vessel);
                if (data.commandPalette(ui, ids.@"manifests.palette", &page.palette_open, &paletteCommandsIn(shell.messages), .{ .query = &page.query })) |index| page.runCommand(ui, shell, @enumFromInt(index), chosen, vessel);
                _ = shell.widgets.toasts(ui, toasts_id, &page.toasts);
                if (page.ledger_changed) {
                    _ = shell.sources.customs_ledger.publish(page.ledger);
                    ui.requestFrame();
                }
            }

            pub fn afterFrame(page: *Manifests, ui: *const Ui, shell: *const Shell) void {
                page.text_sort.advance(&page.tasks, shell.io, &page.imported_lines);
                const task = &shell.sources.manifest_import;
                switch (page.import_phase) {
                    .requested => if (task.begin(shell.waker)) |run| {
                        page.import_run = run;
                        page.import_started_at = ui.now();
                        page.import_phase = .running;
                        page.readImport(shell);
                    } else |_| {},
                    .running => if (page.import_run) |run| switch (page.import_source) {
                        .generated => {
                            const elapsed: f32 = @floatCast(ui.now().secondsSince(page.import_started_at));
                            if (elapsed >= import_seconds) {
                                page.import_run = null;
                                run.finish({});
                                page.finishImport(shell);
                            } else run.progress(elapsed / import_seconds);
                        },
                        .file => |*parse| {
                            page.parseSome(parse);
                            if (parse.offset == parse.file_len) {
                                page.import_run = null;
                                run.finish({});
                                page.finishImport(shell);
                            } else run.progress(@as(f32, @floatFromInt(parse.offset)) / @as(f32, @floatFromInt(parse.file_len)));
                        },
                        .unreadable => |err| {
                            page.import_run = null;
                            run.finish({});
                            page.import_phase = .announced;
                            _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.manifests_unreadable, .{ .name = page.import_name_bytes[0..page.import_name_len], .reason = @errorName(err) }) });
                        },
                    },
                    .announced => if (task.clear() != null) {
                        page.import_phase = .idle;
                    },
                    .idle => {},
                }
            }

            pub fn choose(page: *Manifests, scope: Scope) void {
                page.chosen.only(scope.key());
                page.selected.clear();
            }

            pub fn chosenScope(page: *Manifests, snapshot: *const port_feed.Snapshot) ?Scope {
                if (page.chosen.len == 1) {
                    const scope: Scope = .ofKey(page.chosen.keys()[0]);
                    if (page.listed(snapshot, scope.serial)) return scope;
                }
                if (page.vessel_node_count == 0) return null;
                const first: Scope = .ofKey(page.vessel_nodes[0].key);
                page.chosen.only(first.key());
                return first;
            }

            fn restart(page: *Manifests, run: u32) void {
                page.run = run;
                page.chosen.clear();
                page.selected.clear();
                page.sealed.clear();
                page.expanded.clear();
                page.sent_set_point = null;
                page.imported_count = 0;
                page.forgetImportedLines();
            }

            fn forgetImportedLines(page: *Manifests) void {
                page.imported_lines.serial = 0;
                page.imported_lines.count = 0;
                page.import_revision += 1;
            }

            fn listed(page: *const Manifests, snapshot: *const port_feed.Snapshot, serial: u32) bool {
                const vessel = snapshot.vesselBySerial(serial) orelse return false;
                return inPort(vessel) or std.mem.indexOfScalar(u32, page.imported[0..page.imported_count], serial) != null;
            }

            fn inPort(vessel: *const port.Vessel) bool {
                return switch (vessel.phase) {
                    .berthing, .working, .departing => true,
                    else => false,
                };
            }

            fn buildTree(page: *Manifests, snapshot: *const port_feed.Snapshot, messages: *Messages) void {
                for (&page.hold_titles, &page.hold_title_bytes, 1..) |*title, *title_bytes, number| {
                    title.* = messages.textInto(.manifests_hold_title, .{ .number = @as(u32, @intCast(number)) }, title_bytes);
                }
                for (&page.bay_titles, &page.bay_title_bytes, 0..) |*title, *title_bytes, index| {
                    var number_bytes: [4]u8 = undefined;
                    const number = std.fmt.bufPrint(&number_bytes, "{d:0>2}", .{index * 2 + 2}) catch "";
                    title.* = messages.textInto(.manifests_bay_title, .{ .number = number }, title_bytes);
                }
                page.vessel_node_count = 0;
                for (snapshot.vesselList()) |*vessel| {
                    if (page.vessel_node_count == vessels_shown) break;
                    if (!page.listed(snapshot, vessel.serial)) continue;
                    const slot = page.vessel_node_count;
                    for (&page.hold_nodes[slot], &page.bay_nodes[slot], 0..) |*hold_node, *bays, hold| {
                        for (bays, 0..) |*bay_node, bay| bay_node.* = .{ .title = page.bay_titles[hold * bays_per_hold + bay], .key = (Scope{ .serial = vessel.serial, .hold = @intCast(hold), .bay = @intCast(bay) }).key() };
                        hold_node.* = .{ .title = page.hold_titles[hold], .key = (Scope{ .serial = vessel.serial, .hold = @intCast(hold) }).key(), .children = bays };
                    }
                    var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                    const name = messages_module.textOf(vessel.name, &name_bytes);
                    const title = if (inPort(vessel)) std.fmt.bufPrint(&page.vessel_titles[slot], "{s}", .{name}) catch "" else messages.textInto(.manifests_vessel_inbound, .{ .vessel = name }, &page.vessel_titles[slot]);
                    page.vessel_nodes[slot] = .{ .title = title, .key = (Scope{ .serial = vessel.serial }).key(), .children = &page.hold_nodes[slot] };
                    if (page.expanded.len == 0 and slot == 0) _ = page.expanded.insert(page.vessel_nodes[slot].key);
                    page.vessel_node_count += 1;
                }
            }

            fn toolbar(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype, chosen: ?Scope, vessel: ?*const port.Vessel) void {
                var bar = data.toolbar(ui, toolbar_id, .{ .label = shell.message(.manifests_toolbar, .{}) });
                if (bar.item(ui, import_id, shell.message(.manifests_import, .{}), .{})) page.import_open = !page.import_open;
                bar.separator(ui);
                if (bar.item(ui, release_id, shell.message(.manifests_release, .{}), .{ .disabled = page.movesToRelease(chosen, vessel) == 0 })) page.release(shell, chosen, vessel);
                if (bar.item(ui, hold_id, shell.message(.manifests_customs_hold, .{}), .{ .disabled = page.selected.len == 0 })) page.holdSelected(shell, vessel);
                bar.separator(ui);
                if (bar.item(ui, weigh_id, shell.message(.manifests_weigh, .{}), .{ .disabled = page.selected.len == 0 })) page.weigh(shell);
                if (bar.item(ui, seal_id, shell.message(.manifests_seal, .{}), .{ .disabled = page.selected.len == 0 })) page.seal(shell);
                bar.separator(ui);
                if (bar.item(ui, commands_id, shell.message(.manifests_commands, .{}), .{})) page.palette_open = true;
                bar.end(ui);
            }

            fn holdsTree(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype) void {
                const area = shell.widgets.scrollArea(ui, ids.@"manifests.holds_scroll", .{ .label = shell.message(.manifests_holds, .{}) });
                defer area.end(ui);
                if (page.vessel_node_count == 0) {
                    shell.widgets.labelWith(ui, shell.message(.manifests_no_vessel, .{}), .{ .role = .caption, .tone = .muted });
                    return;
                }
                const shown = data.tree(ui, holds_id, HoldNode, page.vessel_nodes[0..page.vessel_node_count], .{
                    .expanded = &page.expanded,
                    .selection = &page.chosen,
                    .label = HoldNode.label,
                    .children = HoldNode.inside,
                    .key = HoldNode.keyOf,
                    .accessible_label = shell.message(.manifests_holds, .{}),
                });
                if (shown.selection_changed) page.selected.clear();
            }

            fn followSort(page: *Manifests, request: TextSort.Request) void {
                const by_id = sortsBy(page.sort, .id) and page.text_sort.canSort(request.lines.count);
                page.text_sort.wanted = if (by_id) request else null;
                page.text_sort.landFinished();
                if (!page.text_sort.isWaiting()) {
                    page.shown_sort = page.sort;
                } else if (sortsBy(page.shown_sort, .id) and page.text_sort.latestOrderOf(request) == null) {
                    page.shown_sort = sortBy(.order);
                }
            }

            pub fn containerRows(page: *Manifests, messages: *const Messages, scope: Scope, vessel: *const port.Vessel) ContainerRows {
                const lines = scope.lines(containerCount(vessel));
                const imported = page.imported_lines.of(vessel.serial);
                const request: TextSort.Request = .{ .run = page.run, .serial = vessel.serial, .lines = lines, .import_revision = if (imported.len == 0) 0 else page.import_revision };
                page.followSort(request);
                const order = if (sortsBy(page.shown_sort, .id)) page.text_sort.latestOrderOf(request) else null;
                return .{ .vessel = vessel, .lines = lines, .order = order, .descending = page.shown_sort.descending, .ledger = &page.ledger, .messages = messages, .imported = imported };
            }

            fn containers(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype, chosen: ?Scope, vessel: ?*const port.Vessel, papers_placement: PapersPlacement) void {
                const gap_after_divider = if (page.sidebar_shown) shell.tokens.space(.m) else 0;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .{ .left = gap_after_divider }, .child_gap = 8 } });
                defer ui.close();
                const scope = chosen orelse {
                    shell.label(ui, .body, shell.message(.manifests_containers_empty, .{}));
                    return;
                };
                const shown_vessel = vessel orelse return;
                const rows = page.containerRows(shell.messages, scope, shown_vessel);
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fitBetween(caption_row_height, std.math.inf(f32)) }, .child_alignment = .{ .y = .center } } });
                var vessel_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                shell.label(ui, .caption, shell.message(.manifests_containers_caption, .{ .vessel = messages_module.textOf(shown_vessel.name, &vessel_bytes), .rows = rows.lines.count }));
                ui.close();
                const columns = columnsIn(shell.messages, page.text_sort.canSort(rows.lines.count));
                const shown = data.table(ui, table_id, Row, rows, .{
                    .columns = &columns,
                    .sort = &page.sort,
                    .selection = &page.selected,
                    .widths = &page.column_widths,
                    .key = Row.key,
                    .label = shell.message(.manifests_containers, .{}),
                    .height = .grow,
                });
                if (shown.sorted or page.text_sort.isWaiting()) ui.requestFrame();
                if (papers_placement == .beneath) page.properties(ui, shell, data, vessel, .beneath);
            }

            fn selectedContainer(page: *const Manifests, vessel: ?*const port.Vessel) ?Container {
                const shown_vessel = vessel orelse return null;
                if (page.selected.len == 0) return null;
                const key = page.selected.keys()[0];
                if (key >> 32 != shown_vessel.serial) return null;
                return .{ .serial = shown_vessel.serial, .index = @truncate(key), .kind = shown_vessel.kind };
            }

            fn properties(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype, vessel: ?*const port.Vessel, placement: PapersPlacement) void {
                const area = shell.widgets.scrollArea(ui, ids.@"manifests.properties_scroll", .{
                    .width = if (placement == .beside) .fixed(properties_width) else .grow,
                    .height = if (placement == .beside) .grow else .fixed(papers_beneath_height),
                    .padding = .{ .right = shell.scrollStripRoom(ui) },
                    .child_gap = 10,
                    .label = shell.message(.manifests_container, .{}),
                });
                defer area.end(ui);
                if (page.import_open) return page.importPanel(ui, shell, data);
                shell.widgets.labelWith(ui, shell.message(.manifests_container, .{}), .{ .role = .title });
                const container = page.selectedContainer(vessel) orelse {
                    shell.widgets.labelWith(ui, shell.message(.manifests_select_a_container, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
                    return;
                };
                const status = statusOf(container, vessel.?, &page.ledger);
                const customs: Customs = switch (status) {
                    .awaiting_customs, .held, .damaged => .hold,
                    .cleared => .cleared,
                    else => .none,
                };
                const texts = &page.paper_texts;
                const imported = page.importedLineOf(container);
                const id = (if (imported) |line| std.fmt.bufPrint(&texts.id, "{f}", .{line.*}) else std.fmt.bufPrint(&texts.id, "{f}", .{container})) catch "";
                const decitonnes = if (imported) |line| line.gross_decitonnes else container.grossDecitonnes();
                const weight = std.fmt.bufPrint(&texts.gross_weight, "{d}.{d} t", .{ decitonnes / 10, decitonnes % 10 }) catch "";
                const size_code = if (imported) |line| line.size.code() else container.size().code();
                const contents = if (imported) |line| line.contents() else container.contents();
                const sealed = page.sealed.contains(container.key());
                if (container.reeferStack()) |stack| {
                    const set_point = page.shownSetPoint(shell.port.snapshot, stack);
                    page.reefer_papers = .{ .id = id, .size = size_code, .gross_weight = weight, .contents = contents, .set_point = set_point, .customs = customs, .sealed = sealed };
                    if (data.propertyGrid(ui, properties_id, &page.reefer_papers)) {
                        if (page.reefer_papers.set_point != set_point) page.sendSetPoint(shell, stack, page.reefer_papers.set_point);
                        page.changeCustoms(shell, container, customs, page.reefer_papers.customs);
                        page.keepSealed(container.key(), page.reefer_papers.sealed);
                    }
                    shell.widgets.labelWith(ui, shell.message(.manifests_reefer_caption, .{ .stack = port.reefer_stack_names[stack] }), .{ .role = .caption, .tone = .muted, .wrap = .words });
                } else {
                    const class = container.hazmatClass();
                    const hazmat = if (class == 0) "—" else shell.messages.textInto(.manifests_hazmat_class, .{ .class = class, .name = messages_module.plainText(shell.messages, hazmat_names[class - 1]) }, &texts.hazmat_class);
                    page.papers = .{ .id = id, .size = size_code, .gross_weight = weight, .contents = contents, .hazmat_class = hazmat, .customs = customs, .sealed = sealed };
                    if (data.propertyGrid(ui, properties_id, &page.papers)) {
                        page.changeCustoms(shell, container, customs, page.papers.customs);
                        page.keepSealed(container.key(), page.papers.sealed);
                    }
                }
                const place = container.place(containerCount(vessel.?));
                shell.label(ui, .caption, shell.message(.manifests_place, .{ .hold = page.hold_titles[place.hold], .bay = page.bay_titles[place.hold * bays_per_hold + place.bay], .status = status.word(shell.messages) }));
            }

            fn importPanel(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype) void {
                const widgets = shell.widgets;
                widgets.labelWith(ui, shell.message(.manifests_import_title, .{}), .{ .role = .title });
                widgets.labelWith(ui, shell.message(.manifests_import_description, .{}), .{ .role = .caption, .tone = .muted, .wrap = .words });
                if (data.dropZone(ui, drop_id, void, .{ .accept = &.{".csv"}, .message = shell.message(.manifests_drop_message, .{}), .browse_link = shell.message(.manifests_drop_browse, .{}) })) |drop| switch (drop) {
                    .files => |files| {
                        var paths = files.paths();
                        if (paths.next()) |path| page.startImport(path);
                    },
                    .browse => if (!shell.host_services.showDialog(.open_manifest)) {
                        _ = page.toasts.push(.{ .message = shell.message(.manifests_no_file_dialog, .{}) });
                    },
                    .payload => {},
                };
                switch (page.import_phase) {
                    .requested => {
                        widgets.progressBar(ui, ids.@"manifests.import_progress", 0, .{ .label = shell.message(.manifests_parsing_label, .{}) });
                        ui.requestFrameAt(ui.now().addSeconds(import_frame_seconds));
                    },
                    .running => {
                        const fraction: f32 = switch (ui.source(.manifest_import).status()) {
                            .running => |progress| progress,
                            .ready => 1,
                            else => 0,
                        };
                        widgets.progressBar(ui, ids.@"manifests.import_progress", fraction, .{ .label = shell.message(.manifests_parsing_label, .{}) });
                        shell.label(ui, .caption, shell.message(.manifests_parsing, .{ .name = page.import_name_bytes[0..page.import_name_len] }));
                        ui.requestFrameAt(ui.now().addSeconds(import_frame_seconds));
                    },
                    .idle, .announced => {},
                }
            }

            fn fileName(path: []const u8) []const u8 {
                const slash = std.mem.lastIndexOfAny(u8, path, "/\\") orelse return path;
                return path[slash + 1 ..];
            }

            pub fn startImport(page: *Manifests, path: []const u8) void {
                if (page.import_phase != .idle) return;
                const name = fileName(path);
                page.import_name_len = @min(name.len, page.import_name_bytes.len);
                @memcpy(page.import_name_bytes[0..page.import_name_len], name[0..page.import_name_len]);
                page.import_path_len = if (path.len <= page.import_path_bytes.len) path.len else 0;
                @memcpy(page.import_path_bytes[0..page.import_path_len], path[0..page.import_path_len]);
                page.import_phase = .requested;
            }

            pub fn receiveHostReply(page: *Manifests, messages: *Messages, reply: *const host_services.Reply) void {
                switch (reply.kind) {
                    .files_chosen => {
                        var paths = reply.paths();
                        if (paths.next()) |path| page.startImport(path);
                    },
                    .failed => _ = page.toasts.push(.{ .tone = .danger, .message = messages.text(.manifests_dialog_failed, .{}) }),
                    else => {},
                }
            }

            fn readImport(page: *Manifests, shell: *const Shell) void {
                page.import_source = .generated;
                const files = shell.host_services.files orelse return;
                if (page.import_path_len == 0) {
                    page.import_source = .{ .unreadable = error.PathTooLong };
                    return;
                }
                const read = files.read(page.import_path_bytes[0..page.import_path_len], &page.import_file_bytes) catch |err| {
                    page.import_source = .{ .unreadable = err };
                    return;
                };
                page.forgetImportedLines();
                const offset: usize = if (std.mem.startsWith(u8, read, byte_order_mark)) byte_order_mark.len else 0;
                page.import_source = .{ .file = .{ .file_len = read.len, .offset = offset } };
            }

            fn parseSome(page: *Manifests, parse: *FileParse) void {
                const file = page.import_file_bytes[0..parse.file_len];
                const imported = &page.imported_lines;
                var parsed: usize = 0;
                while (parsed < import_lines_per_step and parse.offset < file.len) : (parsed += 1) {
                    const end = std.mem.indexOfScalarPos(u8, file, parse.offset, '\n') orelse file.len;
                    const text = file[parse.offset..end];
                    parse.offset = @min(file.len, end + 1);
                    const first_line = !parse.past_first_line;
                    parse.past_first_line = true;
                    if (std.mem.trim(u8, text, " \t\r").len == 0) continue;
                    const line = ImportedLine.parse(text) orelse {
                        if (!first_line) parse.refused += 1;
                        continue;
                    };
                    if (imported.count == imported_lines_capacity) {
                        parse.left_out += 1;
                        continue;
                    }
                    imported.lines[imported.count] = line;
                    imported.count += 1;
                }
            }

            fn importedLineOf(page: *const Manifests, container: Container) ?*const ImportedLine {
                const lines = page.imported_lines.of(container.serial);
                return if (container.index < lines.len) &lines[container.index] else null;
            }

            fn manifestTeu(page: *const Manifests, vessel: *const port.Vessel) u64 {
                const lines = page.imported_lines.of(vessel.serial);
                var teu = teuOf(vessel.kind, containerCount(vessel)) - teuOf(vessel.kind, @intCast(lines.len));
                for (lines) |line| teu += line.size.teu();
                return teu;
            }

            fn finishImport(page: *Manifests, shell: *const Shell) void {
                page.import_phase = .announced;
                const snapshot = shell.port.snapshot;
                const name = page.import_name_bytes[0..page.import_name_len];
                if (page.import_source == .file and page.imported_lines.count == 0) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.manifests_no_container_line, .{ .name = name }) });
                    return;
                }
                var next: ?*const port.Vessel = null;
                for (snapshot.vesselList()) |*candidate| {
                    if (inPort(candidate) or candidate.phase == .departed or page.listed(snapshot, candidate.serial)) continue;
                    if (next == null or candidate.estimated_eta < next.?.estimated_eta) next = candidate;
                }
                const vessel = next orelse {
                    _ = page.toasts.push(.{ .message = shell.message(.manifests_no_vessel_without_manifest, .{ .name = name }) });
                    return;
                };
                if (page.imported_count == imported_capacity) {
                    std.mem.copyForwards(u32, page.imported[0 .. imported_capacity - 1], page.imported[1..]);
                    page.imported_count -= 1;
                }
                page.imported[page.imported_count] = vessel.serial;
                page.imported_count += 1;
                page.choose(.{ .serial = vessel.serial });
                page.import_open = false;
                var vessel_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                const vessel_name = messages_module.textOf(vessel.name, &vessel_bytes);
                const parse = switch (page.import_source) {
                    .file => |parse| parse,
                    else => {
                        _ = page.toasts.push(.{ .tone = .success, .message = shell.message(.manifests_parsed_generated, .{ .name = name, .count = containerCount(vessel), .vessel = vessel_name }) });
                        return;
                    },
                };
                page.imported_lines.serial = vessel.serial;
                page.import_revision += 1;
                const count = page.imported_lines.count;
                const message = if (parse.refused == 0 and parse.left_out == 0)
                    shell.message(.manifests_read, .{ .name = name, .count = count, .vessel = vessel_name })
                else if (parse.left_out == 0)
                    shell.message(.manifests_read_refused, .{ .name = name, .count = count, .vessel = vessel_name, .refused = parse.refused })
                else if (parse.refused == 0)
                    shell.message(.manifests_read_left_out, .{ .name = name, .count = count, .vessel = vessel_name, .left_out = parse.left_out, .kept = imported_lines_capacity })
                else
                    shell.message(.manifests_read_refused_and_left_out, .{ .name = name, .count = count, .vessel = vessel_name, .refused = parse.refused, .left_out = parse.left_out, .kept = imported_lines_capacity });
                _ = page.toasts.push(.{ .tone = if (parse.refused == 0 and parse.left_out == 0) .success else .neutral, .message = message });
            }

            fn statusBar(page: *const Manifests, ui: *Ui, shell: *const Shell, data: anytype, vessel: ?*const port.Vessel) void {
                const widgets = shell.widgets;
                data.statusBar(ui, status_id, .{ .label = shell.message(.manifests_status_bar, .{}) });
                defer ui.close();
                widgets.readout(ui, status_readout_ids[0], .{ .widest = "88", .label = shell.message(.manifests_selected_label, .{}) }, "{d}", .{page.selected.len});
                data.statusText(ui, shell.message(.manifests_selected, .{}));
                const shown = vessel orelse {
                    data.statusText(ui, shell.message(.manifests_no_vessel_alongside, .{}));
                    return;
                };
                const snapshot = shell.port.snapshot;
                widgets.readout(ui, status_readout_ids[1], .{ .widest = "8,888,888", .label = shell.message(.manifests_teu_label, .{}) }, "{f}", .{Thousands{ .value = page.manifestTeu(shown) }});
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                data.statusText(ui, shell.message(.manifests_teu_on, .{ .vessel = messages_module.textOf(shown.name, &name_bytes) }));
                widgets.readout(ui, status_readout_ids[2], .{ .widest = "100", .unit = "%", .label = shell.message(.manifests_discharged_label, .{}) }, "{d}", .{shown.discharged * 100 / @max(1, shown.moves)});
                data.statusText(ui, "·");
                const cranes = cranesAt(snapshot, shown);
                widgets.readout(ui, status_readout_ids[3], .{ .widest = "8", .label = shell.message(.manifests_cranes_label, .{}) }, "{d}", .{cranes});
                data.statusText(ui, if (cranes == 1) shell.message(.manifests_crane_est_finish, .{}) else shell.message(.manifests_cranes_est_finish, .{}));
                const left = shown.moves -| shown.discharged;
                const finish = snapshot.now + if (cranes == 0) left * seconds_per_ramp_move else left * seconds_per_crane_move / cranes;
                const clock = Clock.of(finish % std.time.s_per_day, shell.units);
                const widest = if (shell.units.hours == .twelve) "88:88 PM" else if (shell.units.clock == .utc) "88:88 UTC" else "88:88";
                widgets.readout(ui, status_readout_ids[4], .{ .widest = widest, .label = shell.message(.manifests_estimated_finish, .{}) }, "{d:0>2}:{d:0>2}{s}", .{ clock.hour, clock.minute, clock.suffix });
            }

            fn cranesAt(snapshot: *const port_feed.Snapshot, vessel: *const port.Vessel) u32 {
                const berth = vessel.berth orelse return 0;
                if (!inPort(vessel)) return 0;
                var cranes: u32 = 0;
                for (snapshot.crane_berths) |crane_berth| cranes += @intFromBool(crane_berth == berth);
                return cranes;
            }

            pub fn movesToRelease(page: *const Manifests, chosen: ?Scope, vessel: ?*const port.Vessel) u32 {
                const scope = chosen orelse return 0;
                const shown = vessel orelse return 0;
                var end: u32 = 0;
                if (page.selected.len != 0) {
                    for (page.selected.keys()) |key| {
                        if (key >> 32 == shown.serial) end = @max(end, @as(u32, @truncate(key)) + 1);
                    }
                } else {
                    const lines = scope.lines(containerCount(shown));
                    end = lines.first + lines.count;
                }
                const through = std.math.divCeil(u32, end, containers_per_move) catch unreachable;
                return @min(through, shown.moves) -| shown.released;
            }

            fn release(page: *Manifests, shell: *const Shell, chosen: ?Scope, vessel: ?*const port.Vessel) void {
                const shown = vessel orelse return;
                const moves = page.movesToRelease(chosen, vessel);
                if (moves == 0) return;
                if (!shell.port.submit(.{ .release_for_discharge = .{ .vessel = shown.serial, .moves = moves } })) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.manifests_port_busy_release, .{}) });
                    return;
                }
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                _ = page.toasts.push(.{ .tone = .success, .message = shell.message(.manifests_released, .{ .moves = moves, .vessel = messages_module.textOf(shown.name, &name_bytes) }) });
            }

            fn holdSelected(page: *Manifests, shell: *const Shell, vessel: ?*const port.Vessel) void {
                const shown = vessel orelse return;
                var held = page.ledger;
                var added: u16 = 0;
                for (page.selected.keys()) |key| {
                    if (key >> 32 != shown.serial) continue;
                    const container: Container = .{ .serial = shown.serial, .index = @truncate(key), .kind = shown.kind };
                    if (held.inspectionOf(container)) |inspection| if (inspection.holds()) continue;
                    if (!held.hold(container, shell.port.snapshot.now)) break;
                    added += 1;
                }
                if (added == 0) {
                    _ = page.toasts.push(.{ .message = if (held.refused != page.ledger.refused) shell.message(.manifests_holds_full, .{}) else shell.message(.manifests_already_held, .{}) });
                    return;
                }
                if (!shell.port.submit(.{ .customs_hold = .{ .vessel = shown.serial, .containers = added } })) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.manifests_port_busy_hold, .{}) });
                    return;
                }
                page.ledger = held;
                page.ledger_changed = true;
                var name_bytes: [messages_module.vessel_name_bytes]u8 = undefined;
                _ = page.toasts.push(.{ .message = shell.message(.manifests_held_for_customs, .{ .count = added, .vessel = messages_module.textOf(shown.name, &name_bytes) }) });
            }

            fn changeCustoms(page: *Manifests, shell: *const Shell, container: Container, before: Customs, after: Customs) void {
                const was_held = before == .hold;
                const holds = after == .hold;
                if (was_held == holds) return;
                if (holds) {
                    var held = page.ledger;
                    if (!held.hold(container, shell.port.snapshot.now)) {
                        _ = page.toasts.push(.{ .message = shell.message(.manifests_holds_full, .{}) });
                        return;
                    }
                    if (!shell.port.submit(.{ .customs_hold = .{ .vessel = container.serial, .containers = 1 } })) return;
                    page.ledger = held;
                } else {
                    const index = page.ledger.indexOf(container) orelse return;
                    if (!shell.port.submit(.{ .clear_customs_hold = .{ .vessel = container.serial, .containers = 1 } })) return;
                    page.ledger.entries[index].inspection = .cleared;
                }
                page.ledger_changed = true;
            }

            fn weigh(page: *Manifests, shell: *const Shell) void {
                _ = page.toasts.push(.{ .message = shell.message(.manifests_weighed, .{ .count = @as(u32, @intCast(page.selected.len)) }) });
            }

            fn seal(page: *Manifests, shell: *const Shell) void {
                var sealed: usize = 0;
                for (page.selected.keys()) |key| {
                    if (!page.sealed.contains(key) and page.sealed.insert(key)) sealed += 1;
                }
                _ = page.toasts.push(.{ .message = shell.message(.manifests_sealed, .{ .sealed = @as(u32, @intCast(sealed)), .total = @as(u32, @intCast(page.sealed.len)) }) });
            }

            fn keepSealed(page: *Manifests, key: u64, sealed: bool) void {
                if (sealed) _ = page.sealed.insert(key) else page.sealed.remove(key);
            }

            pub fn shownSetPoint(page: *Manifests, snapshot: *const port_feed.Snapshot, stack: u8) i8 {
                const modelled: i8 = @intCast(@divTrunc(snapshot.reefers[stack].set_point_decidegrees, 10));
                const sent = page.sent_set_point orelse return modelled;
                if (sent.stack != stack) return modelled;
                const settled = sent.celsius == modelled or snapshot.now >= sent.sent_at + 2 * port.tick_seconds;
                if (settled) {
                    page.sent_set_point = null;
                    return modelled;
                }
                return sent.celsius;
            }

            fn sendSetPoint(page: *Manifests, shell: *const Shell, stack: u8, celsius: i8) void {
                if (!shell.port.submit(.{ .set_reefer_set_point = .{ .stack = stack, .set_point_decidegrees = @as(i16, celsius) * 10 } })) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = shell.message(.manifests_port_busy_set_point, .{}) });
                    return;
                }
                page.sent_set_point = .{ .stack = stack, .celsius = celsius, .sent_at = shell.port.snapshot.now };
            }

            fn runCommand(page: *Manifests, ui: *Ui, shell: *const Shell, command: PaletteCommand, chosen: ?Scope, vessel: ?*const port.Vessel) void {
                const body = table_id.child("body");
                switch (command) {
                    .release => page.release(shell, chosen, vessel),
                    .hold => page.holdSelected(shell, vessel),
                    .first => ui.setScrollOffset(body, .{ 0, 0 }),
                    .last => ui.setScrollOffset(body, .{ 0, std.math.floatMax(f32) }),
                    .reverse => page.sort.descending = !page.sort.descending,
                    .sidebar => page.sidebar_shown = !page.sidebar_shown,
                }
            }
        };
    };
}
