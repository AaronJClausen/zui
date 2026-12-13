const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const Units = @import("../shared.zig").Units;
const host_services = @import("../host_services.zig");
const messages_module = @import("../messages.zig");
const Messages = messages_module.Messages;
const dashboard = @import("dashboard.zig");
const Container = @import("manifests.zig").Container;
const dues_statement = @import("dues_statement.zig");
const Clock = dashboard.Clock;
const vessels_file = @This();

/// The vessels of the regional AIS register outside the port's care.
pub const register_size = 12_400;
const register_capacity = register_size + port_feed.capacity.vessels;
/// A live vessel's key in the register: this bit and her serial.
const live_key_flag: u64 = 1 << 32;
const seconds_per_day = std.time.s_per_day;
const centimetres_per_second_per_knot = 51.4444;
/// A voyage is drawn as three days at her planned speed.
const nominal_voyage_seconds = 3 * seconds_per_day;
const search_width = 300;
const selection_capacity = 64;
const speed_history_length = 60;
const fuel_points = 12;
const fuel_chart_width = 360;
const papers_seconds = 0.6;
const pending_papers_capacity = 8;
const history_capacity = 256;
const history_shown = 64;
const log_lines_at_start = 300;
const late_label_width = 110;

const ids = zui.ids(.{
    "vessels.search",
    "vessels.table",
    "vessels.open",
    "vessels.count",
    "vessels.crumbs",
    "vessels.avatar",
    "vessels.copy_imo",
    "vessels.on_map",
    "vessels.tabs",
    "vessels.voyage.late",
    "vessels.voyage.speed",
    "vessels.voyage.speed_trend",
    "vessels.voyage.eta",
    "vessels.log",
    "vessels.fuel",
    "vessels.papers.crew",
    "vessels.papers.goods",
    "vessels.papers.plan",
    "vessels.papers.master_preview",
    "vessels.history",
    "vessels.toasts",
});

pub const search_id = ids.@"vessels.search";
/// The register's `table`.
pub const table_id = ids.@"vessels.table";
/// Opens the one vessel selected.
pub const open_id = ids.@"vessels.open";
pub const crumbs_id = ids.@"vessels.crumbs";
pub const copy_imo_id = ids.@"vessels.copy_imo";
/// Shows a vessel in the port's care on the Harbour map.
pub const on_map_id = ids.@"vessels.on_map";
pub const tabs_id = ids.@"vessels.tabs";
/// The Voyage tab's readout of the minutes she is behind her booking.
pub const late_id = ids.@"vessels.voyage.late";
pub const eta_id = ids.@"vessels.voyage.eta";
/// The Ship link tab's engine-room log.
pub const log_id = ids.@"vessels.log";
pub const fuel_id = ids.@"vessels.fuel";
/// The Papers tab's three panels.
pub const crew_id = ids.@"vessels.papers.crew";
pub const goods_id = ids.@"vessels.papers.goods";
pub const plan_id = ids.@"vessels.papers.plan";
/// The Papers tab's button that shows her port dues statement as her
/// master sees it, in six views, and back.
pub const master_preview_id = ids.@"vessels.papers.master_preview";
/// The six views of her port dues statement.
pub const dues = dues_statement;
pub const history_id = ids.@"vessels.history";
pub const toasts_id = ids.@"vessels.toasts";

/// A filter chip of the register.
pub fn filterId(filter: Filter) zui.Id {
    return .indexed("vessels.filter", @intFromEnum(filter));
}

/// What a vessel's papers load: her crew, the dangerous goods she
/// carries and her cargo plan.
pub const Papers = struct {
    crew: u8,
    /// UN hazard classes; 0 ends the list.
    dangerous_goods: [3]u8,
    moves: u32,
    reefer_units: u16,
    bays: u8,
};

/// Each vessel's papers by her register key, loaded as her Papers tab asks.
pub const PaperLoads = zui_async.KeyedLoads(u64, Papers, .{ .capacity = 16 });

pub const Filter = enum {
    in_port,
    inbound,
    anchored,
    hazmat,

    pub fn title(filter: Filter, messages: *const Messages) []const u8 {
        return switch (filter) {
            inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "vessels_filter_" ++ @tagName(named))),
        };
    }
};

/// Where a vessel stands, as the register says it.
pub const Status = enum(u8) {
    at_sea,
    announced,
    requested,
    inbound,
    queued,
    anchored,
    pilot_station,
    approach,
    berthing,
    working,
    departing,
    departed,

    pub fn title(status: Status, messages: *const Messages) []const u8 {
        return switch (status) {
            inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "vessels_status_" ++ @tagName(named))),
        };
    }

    pub fn of(vessel: *const port.Vessel) Status {
        return switch (vessel.motion) {
            .anchored, .waiting_for_water => .anchored,
            .waiting_for_pilot => .pilot_station,
            else => switch (vessel.phase) {
                .announced => .announced,
                .requested => .requested,
                .accepted => .inbound,
                .queued => .queued,
                .cleared => .approach,
                .berthing => .berthing,
                .working => .working,
                .departing => .departing,
                .departed => .departed,
            },
        };
    }

    fn matches(status: Status, filter: Filter) bool {
        return switch (filter) {
            .in_port => status == .berthing or status == .working or status == .departing,
            .inbound => switch (status) {
                .announced, .requested, .inbound, .queued, .approach => true,
                else => false,
            },
            .anchored => status == .anchored or status == .pilot_station,
            .hazmat => true,
        };
    }
};

const flags = [_][]const u8{ "Liberia", "Panama", "Marshall Islands", "Malta", "Bahamas", "Norway", "Denmark", "Singapore", "Portugal", "Cyprus" };
const operators = [_][]const u8{ "Saltmere Line", "Northway Shipping", "Tern and Co", "Ardent Bulk", "Kestrel Ore", "Brennock Ferries", "Halcyon Reefers", "Fulmar Containers" };
const masters = [_][]const u8{ "Capt. R. Okafor", "Capt. I. Lindqvist", "Capt. M. Duarte", "Capt. S. Haddad", "Capt. A. Novak", "Capt. J. Byrne", "Capt. K. Tanaka", "Capt. E. Moreau" };
const origins = [_][]const u8{ "Santos", "Rotterdam", "Lisbon", "Halifax", "Bilbao", "Reykjavik", "Gdansk", "Antwerp" };
const crew_names = [_][]const u8{ "M. Lind", "T. Okoro", "P. Silva", "D. Kowalski", "H. Berg", "L. Moreno", "F. Adeyemi", "C. Walsh", "N. Sato", "G. Petrov", "R. Quinn", "B. Haugen" };
const crew_ranks = [_]Messages.Key{ .vessels_rank_chief_officer, .vessels_rank_second_officer, .vessels_rank_chief_engineer, .vessels_rank_second_engineer, .vessels_rank_bosun, .vessels_rank_able_seaman };
const hazard_classes = [_]Messages.Key{ .vessels_hazard_1, .vessels_hazard_2, .vessels_hazard_3, .vessels_hazard_4, .vessels_hazard_5, .vessels_hazard_6, .vessels_hazard_7, .vessels_hazard_8, .vessels_hazard_9 };

const log_entries = [_][]const u8{
    "engine room: shaft at 92 rpm, steady",
    "bridge: course 271, speed 18.4 knots",
    "engine room: lube oil pressure 4.1 bar",
    "ballast: tank 3 trimmed by 40 tonnes",
    "engine room: exhaust 412 C on cylinder 5, high",
    "reefer deck: 312 containers at -18 C",
    "radio: weather routing updated",
    "engine room: purifier 2 failed to start, retrying",
    "bridge: radar contact 6 nm off the port bow",
    "engine room: purifier 2 running",
};

/// The engine room's log, line after line; a few are warnings and failures.
const EngineLog = struct {
    lines: usize,
    offset: usize,

    pub fn count(log: EngineLog) usize {
        return log.lines;
    }

    pub fn line(log: EngineLog, index: usize) []const u8 {
        return log_entries[(index + log.offset) % log_entries.len];
    }

    fn levelOf(_: usize, content: []const u8) ?std.log.Level {
        if (std.mem.indexOf(u8, content, "failed") != null) return .err;
        if (std.mem.endsWith(u8, content, "high")) return .warn;
        return .info;
    }
};

fn mix(value: u32) u32 {
    var hashed = value *% 0x9E3779B1;
    hashed ^= hashed >> 15;
    hashed *%= 0x85EBCA77;
    hashed ^= hashed >> 13;
    hashed *%= 0xC2B2AE3D;
    hashed ^= hashed >> 16;
    return hashed;
}

/// Six digits and the check digit the IMO's scheme gives them.
fn imoOf(six_digits: u32) u32 {
    var sum: u32 = 0;
    var rest = six_digits;
    var weight: u32 = 2;
    while (weight <= 7) : (weight += 1) {
        sum += rest % 10 * weight;
        rest /= 10;
    }
    return six_digits * 10 + sum % 10;
}

/// Whether an IMO number's last digit is the check digit of the six before it.
pub fn isImoNumber(imo: u32) bool {
    return imo >= 1_000_000 and imo < 10_000_000 and imoOf(imo / 10) == imo;
}

fn draftMetres(entry: Entry) f32 {
    return @as(f32, @floatFromInt(entry.draft_decimetres)) / 10;
}

fn kindWord(kind: port.Kind, messages: *const Messages) []const u8 {
    return switch (kind) {
        inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "vessels_kind_" ++ @tagName(named))),
    };
}

fn kindPhrase(kind: port.Kind, messages: *const Messages) []const u8 {
    return switch (kind) {
        inline else => |named| messages_module.plainText(messages, @field(Messages.Key, "vessels_kind_phrase_" ++ @tagName(named))),
    };
}

/// A vessel of the register: one in the port's care, from the model, or
/// one known from AIS alone, made from her place in the register.
pub const Entry = struct {
    key: u64,
    /// Her serial while she is in the port's care; 0 otherwise.
    serial: u32 = 0,
    name: port.VesselName,
    imo: u32,
    kind: port.Kind,
    length_metres: u16,
    draft_decimetres: u16,
    flag: u8,
    operator: u8,
    master: u8,
    origin: u8,
    hazmat: bool,
    status: Status = .at_sea,
    eta: u32 = 0,
    minutes_late: i32 = 0,
    units: Units = .{},
    /// The language the table's words are said in; null before the table asks.
    messages: ?*const Messages = null,

    pub fn isLive(entry: *const Entry) bool {
        return entry.serial != 0;
    }

    pub fn showsEta(entry: *const Entry) bool {
        return entry.isLive() and @intFromEnum(entry.status) < @intFromEnum(Status.berthing);
    }

    fn keyOf(entry: *const Entry) u64 {
        return entry.key;
    }

    fn nameText(entry: *const Entry, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{f}", .{entry.name}) catch "";
    }

    fn imoText(entry: *const Entry, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d}", .{entry.imo}) catch "";
    }

    fn kindText(entry: *const Entry, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return kindWord(entry.kind, entry.messages orelse return "");
    }

    fn lengthText(entry: *const Entry, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d}", .{entry.length_metres}) catch "";
    }

    fn draftText(entry: *const Entry, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d}.{d}", .{ entry.draft_decimetres / 10, entry.draft_decimetres % 10 }) catch "";
    }

    fn statusText(entry: *const Entry, _: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        return entry.status.title(entry.messages orelse return "");
    }

    fn etaText(entry: *const Entry, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        if (!entry.showsEta()) return "—";
        return std.fmt.bufPrint(buffer, "{f}", .{Clock.of(entry.eta % seconds_per_day, entry.units)}) catch "";
    }

    fn lateText(entry: *const Entry, buffer: *[zui_widgets_data.cell_text_capacity]u8) []const u8 {
        if (!entry.isLive()) return "—";
        return std.fmt.bufPrint(buffer, "{s}{d}m", .{ if (entry.minutes_late < 0) "-" else "+", @abs(entry.minutes_late) }) catch "";
    }
};

pub const Column = enum { name, imo, kind, length, draft, status, eta, late };

const column_count = @typeInfo(Column).@"enum".fields.len;

fn columnsIn(messages: *const Messages) [column_count]zui_widgets_data.Column(Entry) {
    return .{
        .{ .title = messages_module.plainText(messages, .vessels_column_name), .text = Entry.nameText },
        .{ .title = "IMO", .text = Entry.imoText, .width = 96, .numeric = true },
        .{ .title = messages_module.plainText(messages, .vessels_column_kind), .text = Entry.kindText, .width = 104 },
        .{ .title = messages_module.plainText(messages, .vessels_column_length), .text = Entry.lengthText, .width = 64, .numeric = true },
        .{ .title = messages_module.plainText(messages, .vessels_column_draft), .text = Entry.draftText, .width = 72, .numeric = true },
        .{ .title = messages_module.plainText(messages, .vessels_column_status), .text = Entry.statusText, .width = 132 },
        .{ .title = messages_module.plainText(messages, .vessels_column_eta), .text = Entry.etaText, .width = 92, .numeric = true },
        .{ .title = "Δ", .text = Entry.lateText, .width = 72, .numeric = true },
    };
}

fn generated(index: u32) Entry {
    const hashed = mix(index + 1);
    const kind: port.Kind = @enumFromInt(hashed >> 12 & 3);
    const lengths: [2]u16 = switch (kind) {
        .container => .{ 180, 366 },
        .bulk => .{ 150, 300 },
        .reefer => .{ 120, 200 },
        .ro_ro => .{ 140, 240 },
    };
    const length: u16 = lengths[0] + @as(u16, @intCast((hashed >> 16) % (lengths[1] - lengths[0])));
    return .{
        .key = index,
        .name = .{ .first = @intCast(hashed % port.vessel_first_names.len), .second = @intCast((hashed >> 8) % port.vessel_second_names.len) },
        .imo = imoOf(900_000 + index * 7),
        .kind = kind,
        .length_metres = length,
        .draft_decimetres = 50 + length / 4 + @as(u16, @intCast((hashed >> 20) % 12)),
        .flag = @intCast((hashed >> 4) % flags.len),
        .operator = @intCast((hashed >> 24) % operators.len),
        .master = @intCast(mix(index ^ 0x5bd1) % masters.len),
        .origin = @intCast(mix(index ^ 0x1b87) % origins.len),
        .hazmat = hashed >> 27 & 7 == 0,
    };
}

fn live(vessel: *const port.Vessel, units: Units) Entry {
    const hashed = mix(vessel.serial *% 0x27d4 +% vessel.name.first);
    return .{
        .key = live_key_flag | vessel.serial,
        .serial = vessel.serial,
        .name = vessel.name,
        .imo = imoOf(990_000 + vessel.serial % 9_999),
        .kind = vessel.kind,
        .length_metres = vessel.length_metres,
        .draft_decimetres = vessel.draft_decimetres,
        .flag = @intCast(hashed % flags.len),
        .operator = @intCast((hashed >> 8) % operators.len),
        .master = @intCast((hashed >> 12) % masters.len),
        .origin = @intCast((hashed >> 16) % origins.len),
        .hazmat = vessel.kind == .container and hashed >> 20 & 3 == 0,
        .status = .of(vessel),
        .eta = vessel.estimated_eta,
        .minutes_late = vessel.minutesLate(),
        .units = units,
    };
}

/// The register's row `code`: a vessel outside the port's care below
/// `register_size`, one of the snapshot's vessels from there on.
fn entryOf(code: u16, snapshot: *const port_feed.Snapshot, units: Units) Entry {
    if (code < register_size) {
        var entry = generated(code);
        entry.units = units;
        return entry;
    }
    return live(&snapshot.vesselList()[code - register_size], units);
}

/// The vessel `key` names, while the register still has her.
pub fn entryForKey(key: u64, snapshot: *const port_feed.Snapshot, units: Units) ?Entry {
    if (key & live_key_flag == 0) {
        if (key >= register_size) return null;
        var entry = generated(@intCast(key));
        entry.units = units;
        return entry;
    }
    const vessel = snapshot.vesselBySerial(@truncate(key)) orelse return null;
    return live(vessel, units);
}

/// The key a vessel in the port's care has in the register.
pub fn liveKey(serial: u32) u64 {
    return live_key_flag | serial;
}

const name_ranks = ranks: {
    @setEvalBranchQuota(20_000);
    var first: [port.vessel_first_names.len]u8 = undefined;
    var second: [port.vessel_second_names.len]u8 = undefined;
    for (&first, port.vessel_first_names) |*rank, name| {
        var below: u8 = 0;
        for (port.vessel_first_names) |other| below += @intFromBool(std.mem.lessThan(u8, other, name));
        rank.* = below;
    }
    for (&second, port.vessel_second_names) |*rank, name| {
        var below: u8 = 0;
        for (port.vessel_second_names) |other| below += @intFromBool(std.mem.lessThan(u8, other, name));
        rank.* = below;
    }
    break :ranks .{ .first = first, .second = second };
};

fn orderKey(entry: Entry, column: Column) u64 {
    return switch (column) {
        .name => @as(u64, name_ranks.first[entry.name.first]) << 40 | @as(u64, name_ranks.second[entry.name.second]) << 32 | entry.imo,
        .imo => entry.imo,
        .kind => @intFromEnum(entry.kind),
        .length => entry.length_metres,
        .draft => entry.draft_decimetres,
        .status => @intFromEnum(entry.status),
        .eta => if (entry.showsEta()) entry.eta else std.math.maxInt(u32),
        .late => if (entry.isLive()) @as(u64, @intCast(@as(i64, entry.minutes_late) + (1 << 31))) else std.math.maxInt(u32),
    };
}

const SortContext = struct {
    snapshot: *const port_feed.Snapshot,
    column: Column,
    descending: bool,

    fn lessThan(context: SortContext, left: u16, right: u16) bool {
        const left_entry = entryOf(left, context.snapshot, .{});
        const right_entry = entryOf(right, context.snapshot, .{});
        const left_key = orderKey(left_entry, context.column);
        const right_key = orderKey(right_entry, context.column);
        if (left_key != right_key) return (left_key < right_key) != context.descending;
        if (left_entry.key == right_entry.key) return false;
        return (left_entry.key < right_entry.key) != context.descending;
    }
};

/// The register as the table shows it: the rows the search and the
/// filters keep, in the sort's order.
const RegisterRows = struct {
    order: []const u16,
    snapshot: *const port_feed.Snapshot,
    units: Units,
    messages: *const Messages,

    pub fn count(rows: RegisterRows) usize {
        return rows.order.len;
    }

    pub fn row(rows: RegisterRows, index: usize) Entry {
        var entry = entryOf(rows.order[index], rows.snapshot, rows.units);
        entry.messages = rows.messages;
        return entry;
    }
};

const Tab = enum { voyage, ship_link, papers, history };

/// What the register's order was made for.
const Inputs = struct {
    run: u32 = 0,
    live_signature: u64 = 0,
    minute: u32 = 0,
    sort: zui_widgets_data.Sort = .{},
    filters: std.EnumArray(Filter, bool) = .initFill(false),
    query_bytes: [48]u8 = undefined,
    query_len: usize = 0,

    fn query(inputs: *const Inputs) []const u8 {
        return inputs.query_bytes[0..inputs.query_len];
    }
};

fn liveSignature(snapshot: *const port_feed.Snapshot) u64 {
    var signature: u64 = snapshot.vessel_count;
    for (snapshot.vesselList()) |vessel| signature = signature *% 0x100000001B3 ^ vessel.serial;
    return signature;
}

fn containsIgnoringCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    for (0..haystack.len - needle.len + 1) |start| {
        if (std.ascii.eqlIgnoreCase(haystack[start..][0..needle.len], needle)) return true;
    }
    return false;
}

fn matchesQuery(entry: *const Entry, query: []const u8) bool {
    if (query.len == 0) return true;
    var name_bytes: [40]u8 = undefined;
    const name = std.fmt.bufPrint(&name_bytes, "{f}", .{entry.name}) catch "";
    if (containsIgnoringCase(name, query)) return true;
    if (containsIgnoringCase(operators[entry.operator], query)) return true;
    var imo_bytes: [12]u8 = undefined;
    const imo = std.fmt.bufPrint(&imo_bytes, "{d}", .{entry.imo}) catch "";
    return std.mem.startsWith(u8, imo, query);
}

fn papersOf(key: u64, snapshot: *const port_feed.Snapshot) Papers {
    const hashed = mix(@truncate(key ^ key >> 17));
    var papers: Papers = .{ .crew = @intCast(14 + hashed % 12), .dangerous_goods = @splat(0), .moves = 200 + (hashed >> 8 & 1023), .reefer_units = 0, .bays = @intCast(8 + (hashed >> 4) % 14) };
    if (entryForKey(key, snapshot, .{})) |entry| {
        if (entry.hazmat) {
            papers.dangerous_goods[0] = @intCast(1 + (hashed >> 12) % 9);
            papers.dangerous_goods[1] = @intCast(1 + (hashed >> 16) % 9);
        }
    }
    if (key & live_key_flag != 0) if (snapshot.vesselBySerial(@truncate(key))) |vessel| {
        papers.moves = vessel.moves;
        papers.reefer_units = vessel.reefer_units;
    };
    return papers;
}

const SpeedHistory = struct {
    knots: [speed_history_length]f32 = undefined,
    count: usize = 0,
    sampled_minute: ?u32 = null,

    fn push(history: *SpeedHistory, value: f32) void {
        if (history.count == speed_history_length) {
            std.mem.copyForwards(f32, history.knots[0 .. speed_history_length - 1], history.knots[1..]);
            history.count -= 1;
        }
        history.knots[history.count] = value;
        history.count += 1;
    }

    fn slice(history: *const SpeedHistory) []const f32 {
        return history.knots[0..history.count];
    }
};

const PendingPapers = struct { load: PaperLoads.Load, due: zui.Instant };

const compass_points = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const views_of = kit.zui_widgets_views.of;
    return struct {
        /// The register of every vessel the regional AIS knows, made row
        /// by row as the table asks, to search, filter and sort; and a
        /// vessel's own page, of her voyage, her ship's link, her papers
        /// and her history at Saltmere.
        pub const Vessels = struct {
            /// The page's ids and its register, for a test that reaches
            /// into Vessels.
            pub const parts = vessels_file;

            run: u32 = 0,
            order: [register_capacity]u16 = undefined,
            order_len: usize = 0,
            /// What `order` was made for; null before it is made.
            ordered_for: ?Inputs = null,
            sort: zui_widgets_data.Sort = .{},
            filters: std.EnumArray(Filter, bool) = .initFill(false),
            query_bytes: [48]u8 = undefined,
            query: zui_widgets.EditableText = undefined,
            selection_storage: [selection_capacity]u64 = undefined,
            selection: zui_widgets_data.KeySet = undefined,
            column_widths: [column_count]f32 = @splat(0),
            /// The vessel whose page is open; null shows the register.
            open_key: ?u64 = null,
            tab: Tab = .voyage,
            /// The Papers tab shows her port dues statement as her master
            /// sees it, instead of her papers.
            master_preview: bool = false,
            dues: dues_statement.Using(kit).DuesStatement = .{},
            following: bool = true,
            speed: SpeedHistory = .{},
            pending_papers: [pending_papers_capacity]PendingPapers = undefined,
            pending_count: usize = 0,
            events: [history_capacity]port.Event = undefined,
            events_newest: usize = 0,
            events_count: usize = 0,
            events_taken: bool = false,
            toast_storage: [4]zui_widgets.ToastEntry = undefined,
            toasts: zui_widgets.ToastQueue = undefined,

            pub fn init(page: *Vessels) void {
                page.query = .init(&page.query_bytes, "");
                page.selection = .init(&page.selection_storage);
                page.toasts = .init(&page.toast_storage);
            }

            /// Opens the page of `serial`, a vessel in the port's care, at
            /// her Voyage.
            pub fn openLive(page: *Vessels, serial: u32) void {
                page.openKey(liveKey(serial));
            }

            fn openKey(page: *Vessels, key: u64) void {
                page.open_key = key;
                page.tab = .voyage;
                page.master_preview = false;
                page.dues.settled = false;
                page.following = true;
                page.speed = .{};
            }

            /// The rows the register shows, in its order, as the table
            /// last asked for them.
            pub fn shownRows(page: *const Vessels, snapshot: *const port_feed.Snapshot, units: Units, messages: *const Messages) RegisterRows {
                return .{ .order = page.order[0..page.order_len], .snapshot = snapshot, .units = units, .messages = messages };
            }

            /// `tour` is the tour, whose Harbour map shows a vessel.
            pub fn declare(page: *Vessels, ui: *Ui, shell: *const Shell, tour: anytype) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                page.takeEvents(shell);
                page.events_taken = true;
                if (page.open_key) |key| {
                    if (entryForKey(key, snapshot, shell.units)) |entry| {
                        page.vesselPage(ui, shell, tour, entry);
                    } else page.departedPage(ui, shell);
                } else page.register(ui, shell);
                _ = shell.widgets.toasts(ui, toasts_id, &page.toasts);
            }

            /// Keeps the vessels' events while another page is shown, and
            /// loads the papers asked for.
            pub fn afterFrame(page: *Vessels, ui: *const Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                if (!page.events_taken) page.takeEvents(shell);
                page.events_taken = false;
                const loads = &shell.sources.vessel_papers;
                var to_start = loads.toStart(shell.waker);
                while (to_start.next()) |load| {
                    if (page.pending_count == pending_papers_capacity) {
                        load.finish(papersOf(load.key, snapshot));
                        continue;
                    }
                    page.pending_papers[page.pending_count] = .{ .load = load, .due = ui.now().addSeconds(papers_seconds) };
                    page.pending_count += 1;
                }
                var index: usize = 0;
                while (index < page.pending_count) {
                    const pending = page.pending_papers[index];
                    if (ui.now().isBefore(pending.due)) {
                        index += 1;
                        continue;
                    }
                    pending.load.finish(papersOf(pending.load.key, snapshot));
                    page.pending_papers[index] = page.pending_papers[page.pending_count - 1];
                    page.pending_count -= 1;
                }
            }

            fn restart(page: *Vessels, run: u32) void {
                page.run = run;
                page.events_count = 0;
                page.ordered_for = null;
                page.selection.clear();
                if (page.open_key) |key| if (key & live_key_flag != 0) {
                    page.open_key = null;
                };
            }

            fn takeEvents(page: *Vessels, shell: *const Shell) void {
                for (shell.port.events) |event| {
                    if (event.vessel == 0) continue;
                    page.events_newest = (page.events_newest + 1) % history_capacity;
                    page.events[page.events_newest] = event;
                    page.events_count = @min(page.events_count + 1, history_capacity);
                }
            }

            fn inputsOf(page: *const Vessels, snapshot: *const port_feed.Snapshot) Inputs {
                var inputs: Inputs = .{ .run = snapshot.run, .live_signature = liveSignature(snapshot), .sort = page.sort, .filters = page.filters };
                const query = page.query.slice();
                inputs.query_len = @min(query.len, inputs.query_bytes.len);
                @memcpy(inputs.query_bytes[0..inputs.query_len], query[0..inputs.query_len]);
                const by_status = page.filters.get(.in_port) or page.filters.get(.inbound) or page.filters.get(.anchored);
                const sorted_by_time = if (page.sort.column) |column| column >= @intFromEnum(Column.status) else false;
                if (by_status or sorted_by_time) inputs.minute = snapshot.now / 60;
                return inputs;
            }

            fn sameInputs(left: *const Inputs, right: *const Inputs) bool {
                return left.run == right.run and left.live_signature == right.live_signature and left.minute == right.minute and
                    std.meta.eql(left.sort, right.sort) and std.meta.eql(left.filters, right.filters) and std.mem.eql(u8, left.query(), right.query());
            }

            fn keeps(page: *const Vessels, entry: *const Entry, query: []const u8) bool {
                if (page.filters.get(.hazmat) and !entry.hazmat) return false;
                var by_status = false;
                var status_kept = false;
                for ([_]Filter{ .in_port, .inbound, .anchored }) |filter| {
                    if (!page.filters.get(filter)) continue;
                    by_status = true;
                    if (entry.isLive() and entry.status.matches(filter)) status_kept = true;
                }
                if (by_status and !status_kept) return false;
                return matchesQuery(entry, query);
            }

            /// Makes the register's order again when what it was made for
            /// changed: the search, a filter, the sort, the vessels in the
            /// port's care, or, while they decide it, their phases.
            fn arrange(page: *Vessels, snapshot: *const port_feed.Snapshot) void {
                const inputs = page.inputsOf(snapshot);
                if (page.ordered_for) |made_for| if (sameInputs(&made_for, &inputs)) return;
                page.ordered_for = inputs;
                const query = inputs.query();
                var count: usize = 0;
                for (0..snapshot.vessel_count) |index| {
                    const code: u16 = @intCast(register_size + index);
                    const entry = entryOf(code, snapshot, .{});
                    if (!page.keeps(&entry, query)) continue;
                    page.order[count] = code;
                    count += 1;
                }
                for (0..register_size) |index| {
                    const code: u16 = @intCast(index);
                    if (page.filters.get(.in_port) or page.filters.get(.inbound) or page.filters.get(.anchored)) break;
                    const entry = entryOf(code, snapshot, .{});
                    if (!page.keeps(&entry, query)) continue;
                    page.order[count] = code;
                    count += 1;
                }
                page.order_len = count;
                if (page.sort.column) |column| {
                    std.sort.pdq(u16, page.order[0..count], SortContext{ .snapshot = snapshot, .column = @enumFromInt(column), .descending = page.sort.descending }, SortContext.lessThan);
                }
            }

            fn register(page: *Vessels, ui: *Ui, shell: *const Shell) void {
                const widgets = shell.widgets;
                const snapshot = shell.port.snapshot;
                const data = kit.zui_widgets_data.of(widgets);
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    _ = widgets.searchField(ui, search_id, &page.query, .{ .placeholder = shell.message(.vessels_search_placeholder, .{}), .width = .fixed(search_width) });
                    for (std.enums.values(Filter)) |filter| {
                        _ = widgets.chip(ui, filterId(filter), filter.title(shell.messages), .{ .selected = page.filters.getPtr(filter) });
                    }
                    shell.spacer(ui);
                    page.arrange(snapshot);
                    shell.label(ui, .caption, shell.message(.vessels_register_count, .{ .shown = @as(u32, @intCast(page.order_len)), .total = @as(u32, register_size) + snapshot.vessel_count }));
                    if (widgets.button(ui, open_id, shell.message(.vessels_open, .{}), .{ .variant = .secondary, .size = .small, .disabled = page.selection.len != 1 })) {
                        page.openKey(page.selection.keys()[0]);
                    }
                }
                const columns = columnsIn(shell.messages);
                const shown = data.table(ui, table_id, Entry, page.shownRows(snapshot, shell.units, shell.messages), .{
                    .columns = &columns,
                    .sort = &page.sort,
                    .selection = &page.selection,
                    .widths = &page.column_widths,
                    .key = Entry.keyOf,
                    .label = shell.message(.vessels_title, .{}),
                });
                if (shown.activated) |index| if (index < page.order_len) page.openKey(entryOf(page.order[index], snapshot, .{}).key);
            }

            /// Copies `imo` through the host's clipboard, or says the host has none.
            fn copyImo(page: *Vessels, shell: *const Shell, imo: u32) void {
                var imo_bytes: [16]u8 = undefined;
                const imo_text = std.fmt.bufPrint(&imo_bytes, "{d}", .{imo}) catch unreachable;
                const message = if (shell.host_services.copy(.copy_imo, imo_text))
                    shell.message(.vessels_copied_imo, .{ .imo = imo_text })
                else
                    shell.message(.vessels_no_clipboard, .{ .imo = imo_text });
                _ = page.toasts.push(.{ .message = message });
            }

            /// The host's answer to *Copy IMO*: only a refusal needs saying.
            pub fn receiveHostReply(page: *Vessels, messages: *Messages, reply: *const host_services.Reply) void {
                if (reply.kind == .failed) _ = page.toasts.push(.{ .tone = .danger, .message = messages.text(.vessels_clipboard_refused, .{}) });
            }

            fn departedPage(page: *Vessels, ui: *Ui, shell: *const Shell) void {
                if (shell.widgets.breadcrumbs(ui, crumbs_id, &.{ shell.message(.vessels_title, .{}), shell.message(.vessels_a_vessel, .{}) }, .{ .label = shell.message(.vessels_location, .{}) })) |depth| if (depth == 0) {
                    page.open_key = null;
                };
                shell.label(ui, .body, shell.message(.vessels_departed, .{}));
            }

            fn vesselPage(page: *Vessels, ui: *Ui, shell: *const Shell, tour: anytype, entry: Entry) void {
                const widgets = shell.widgets;
                var name_bytes: [32]u8 = undefined;
                const name = std.fmt.bufPrint(&name_bytes, "{f}", .{entry.name}) catch "";
                if (widgets.breadcrumbs(ui, crumbs_id, &.{ shell.message(.vessels_title, .{}), name }, .{ .label = shell.message(.vessels_location, .{}) })) |depth| if (depth == 0) {
                    page.open_key = null;
                };
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 10, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    widgets.avatar(ui, ids.@"vessels.avatar", .{ .name = operators[entry.operator] });
                    shell.label(ui, .heading, name);
                    shell.label(ui, .body, shell.message(.vessels_particulars, .{ .kind = kindPhrase(entry.kind, shell.messages), .flag = flags[entry.flag], .operator = operators[entry.operator], .master = masters[entry.master] }));
                    shell.spacer(ui);
                    if (entry.isLive() and widgets.button(ui, on_map_id, shell.message(.vessels_show_on_map, .{}), .{ .variant = .secondary, .size = .small })) {
                        tour.screens.harbour_map.showVessel(entry.serial);
                        shell.requestScreen(.harbour_map);
                    }
                    if (widgets.button(ui, copy_imo_id, shell.message(.vessels_copy_imo, .{}), .{ .variant = .secondary, .size = .small })) page.copyImo(shell, entry.imo);
                }
                _ = widgets.tabs(ui, tabs_id, &page.tab, .{ .label = shell.message(.vessels_vessel, .{}), .labels = shell.tagLabels(Tab, "vessels_tab_", "") });
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 10 } });
                defer ui.close();
                switch (page.tab) {
                    .voyage => page.voyage(ui, shell, entry),
                    .ship_link => page.shipLink(ui, shell, entry),
                    .papers => page.papers(ui, shell, entry),
                    .history => page.history(ui, shell, entry),
                }
            }

            fn voyage(page: *Vessels, ui: *Ui, shell: *const Shell, entry: Entry) void {
                const widgets = shell.widgets;
                const snapshot = shell.port.snapshot;
                const vessel = if (entry.isLive()) snapshot.vesselBySerial(entry.serial) else null;
                const shown = vessel orelse {
                    shell.label(ui, .body, shell.message(.vessels_outside_care, .{}));
                    var imo_bytes: [16]u8 = undefined;
                    shell.label(ui, .body, shell.message(.vessels_ais_particulars, .{ .imo = std.fmt.bufPrint(&imo_bytes, "{d}", .{entry.imo}) catch "", .length = entry.length_metres, .draft = draftMetres(entry), .origin = origins[entry.origin] }));
                    return;
                };
                const minute = snapshot.now / 60;
                if (page.speed.sampled_minute != minute) {
                    page.speed.sampled_minute = minute;
                    page.speed.push(@as(f32, @floatFromInt(shown.speed_centimetres_per_second)) / centimetres_per_second_per_knot);
                }
                const nominal: f32 = @as(f32, @floatFromInt(shown.planned_speed_centimetres_per_second)) * nominal_voyage_seconds / 10;
                const progress: f32 = if (@intFromEnum(shown.phase) >= @intFromEnum(port.Phase.berthing)) 1 else if (shown.motion == .at_sea and nominal > 0) 1 - std.math.clamp(@as(f32, @floatFromInt(shown.distance_to_pilot_station_decimetres)) / nominal, 0, 1) else 0.97;
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 10, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    shell.label(ui, .body, origins[entry.origin]);
                    shell.meter(ui, progress, shell.colors.get(.accent), 6);
                    shell.label(ui, .body, "Saltmere");
                    const late = shown.minutesLate();
                    widgets.readout(ui, late_id, .{ .widest = "-9999", .unit = "min", .overflow = "9999+", .label = shell.message(.vessels_minutes_behind, .{}) }, "{d}", .{late});
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(late_label_width) } } });
                    shell.label(ui, .body, if (late > 0) shell.message(.vessels_behind, .{}) else if (late < 0) shell.message(.vessels_ahead, .{}) else shell.message(.vessels_on_schedule, .{}));
                    ui.close();
                }
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 10, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    shell.label(ui, .caption, shell.message(.vessels_speed, .{}));
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(220) } } });
                    views_of(widgets).sparkline(ui, ids.@"vessels.voyage.speed_trend", if (page.speed.count < 2) &.{} else page.speed.slice(), .{ .label = shell.message(.vessels_speed_trend, .{}), .height = 28 });
                    ui.close();
                    widgets.readout(ui, ids.@"vessels.voyage.speed", .{ .widest = "88.8", .unit = "kn", .overflow = "99+", .label = shell.message(.vessels_speed, .{}) }, "{d:.1}", .{@as(f32, @floatFromInt(shown.speed_centimetres_per_second)) / centimetres_per_second_per_knot});
                    const weather = snapshot.weather;
                    shell.label(ui, .caption, shell.message(.vessels_weather, .{ .direction = compass_points[(@as(u32, weather.direction_degrees) + 22) / 45 % compass_points.len], .wind = weather.wind_deciknots / 10, .waves = @as(f32, @floatFromInt(weather.waves_centimetres)) / 100 }));
                    shell.label(ui, .caption, shell.message(.vessels_new_eta, .{}));
                    const widest = if (shell.units.hours == .twelve) "88:88 PM" else if (shell.units.clock == .utc) "88:88 UTC" else "88:88";
                    widgets.readout(ui, eta_id, .{ .widest = widest, .label = shell.message(.vessels_new_eta_label, .{}) }, "{f}", .{Clock.of(shown.estimated_eta % seconds_per_day, shell.units)});
                }
                var booked_bytes: [16]u8 = undefined;
                shell.label(ui, .caption, shell.message(.vessels_booked, .{ .booked = messages_module.textOf(Clock.of(shown.booked_eta % seconds_per_day, shell.units), &booked_bytes), .status = entry.status.title(shell.messages), .length = entry.length_metres, .draft = draftMetres(entry), .moves = shown.moves }));
            }

            fn shipLink(page: *Vessels, ui: *Ui, shell: *const Shell, entry: Entry) void {
                const widgets = shell.widgets;
                const snapshot = shell.port.snapshot;
                const views = views_of(widgets);
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 16 } });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 8 } });
                    defer ui.close();
                    widgets.labelWith(ui, shell.message(.vessels_engine_log, .{}), .{ .role = .title });
                    const minutes = (snapshot.now -| snapshot.scenario().starts_at) / 60;
                    const log: EngineLog = .{ .lines = log_lines_at_start + minutes, .offset = @intCast(entry.key % log_entries.len) };
                    views.codeView(ui, log_id, log, .{ .follow_tail = &page.following, .level = EngineLog.levelOf, .label = shell.message(.vessels_engine_log, .{}) });
                    shell.label(ui, .caption, if (page.following) shell.message(.vessels_log_following, .{ .lines = @as(u32, @intCast(log.lines)) }) else shell.message(.vessels_log_scrolled_back, .{ .lines = @as(u32, @intCast(log.lines)) }));
                }
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(fuel_chart_width) }, .child_gap = 8 } });
                defer ui.close();
                widgets.labelWith(ui, shell.message(.vessels_fuel_title, .{}), .{ .role = .title });
                var burn: [fuel_points]f32 = undefined;
                const base: f32 = @as(f32, @floatFromInt(entry.length_metres)) / 60;
                for (&burn, 0..) |*tonnes, hour| tonnes.* = base + @as(f32, @floatFromInt(mix(@as(u32, @truncate(entry.key)) +% @as(u32, @intCast(hour))) % 80)) / 100;
                const series = [_]kit.zui_widgets_views.Series{.{ .name = shell.message(.vessels_fuel_series, .{}), .values = &burn }};
                _ = views.chart(ui, fuel_id, &series, .{ .kind = .line, .x_labels = &fuel_labels, .label = shell.message(.vessels_fuel_label, .{}), .legend = false, .height = .fixed(200) });
            }

            fn papers(page: *Vessels, ui: *Ui, shell: *const Shell, entry: Entry) void {
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    shell.label(ui, .caption, if (page.master_preview) shell.message(.vessels_papers_of_master, .{}) else shell.message(.vessels_papers_of_vessel, .{}));
                    shell.spacer(ui);
                    if (shell.widgets.button(ui, master_preview_id, if (page.master_preview) shell.message(.vessels_back_to_papers, .{}) else shell.message(.vessels_preview_as_master, .{}), .{ .variant = .secondary, .size = .small })) page.master_preview = !page.master_preview;
                }
                if (page.master_preview) {
                    var name_bytes: [32]u8 = undefined;
                    const vessel = if (entry.isLive()) shell.port.snapshot.vesselBySerial(entry.serial) else null;
                    return page.dues.declare(ui, shell, .{
                        .name = shell.message(.vessel_with_prefix, .{ .vessel = messages_module.textOf(entry.name, &name_bytes) }),
                        .length_metres = entry.length_metres,
                        .tugs = if (vessel) |in_care| in_care.tugs_requested else shell.port.snapshot.rules.minimumTugs(entry.length_metres, 0),
                        .reefer_units = if (vessel) |in_care| in_care.reefer_units else 0,
                    });
                }
                const status = ui.source(.vessel_papers).get(entry.key);
                if (page.pending_count != 0) {
                    var soonest = page.pending_papers[0].due;
                    for (page.pending_papers[1..page.pending_count]) |pending| {
                        if (pending.due.isBefore(soonest)) soonest = pending.due;
                    }
                    ui.requestFrameAt(soonest);
                }
                ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                const ready: ?Papers = switch (status) {
                    .ready => |loaded| loaded,
                    else => null,
                };
                {
                    panel(ui, shell, crew_id, shell.message(.vessels_crew_list, .{}));
                    defer ui.close();
                    if (ready) |loaded| {
                        shell.label(ui, .body, shell.message(.vessels_crew_aboard, .{ .crew = loaded.crew, .master = masters[entry.master] }));
                        for (0..4) |index| {
                            const hashed = mix(@as(u32, @truncate(entry.key)) +% @as(u32, @intCast(index)));
                            shell.label(ui, .caption, shell.message(.vessels_crew_member, .{ .rank = messages_module.plainText(shell.messages, crew_ranks[index % crew_ranks.len]), .name = crew_names[hashed % crew_names.len] }));
                        }
                        shell.label(ui, .caption, shell.message(.vessels_crew_more, .{ .count = loaded.crew - 5 }));
                    } else shell.widgets.skeleton(ui, crew_id.child("loading"), .{ .shape = .{ .lines = 5 }, .label = shell.message(.vessels_loading_crew, .{}) });
                }
                {
                    panel(ui, shell, goods_id, shell.message(.vessels_dangerous_goods, .{}));
                    defer ui.close();
                    if (ready) |loaded| {
                        if (loaded.dangerous_goods[0] == 0) shell.label(ui, .body, shell.message(.vessels_none_declared, .{}));
                        for (loaded.dangerous_goods) |class| {
                            if (class == 0) break;
                            shell.label(ui, .body, shell.message(.vessels_hazard_class, .{ .class = messages_module.plainText(shell.messages, hazard_classes[class - 1]) }));
                        }
                    } else shell.widgets.skeleton(ui, goods_id.child("loading"), .{ .shape = .{ .lines = 2 }, .label = shell.message(.vessels_loading_goods, .{}) });
                }
                panel(ui, shell, plan_id, shell.message(.vessels_cargo_plan, .{}));
                defer ui.close();
                if (ready) |loaded| {
                    shell.label(ui, .body, shell.message(.vessels_moves_over_bays, .{ .moves = loaded.moves, .bays = loaded.bays }));
                    if (loaded.reefer_units != 0) shell.label(ui, .caption, shell.message(.vessels_reefer_units_to_plug_in, .{ .count = loaded.reefer_units }));
                } else shell.widgets.skeleton(ui, plan_id.child("loading"), .{ .shape = .{ .lines = 3 }, .label = shell.message(.vessels_loading_plan, .{}) });
            }

            fn panel(ui: *Ui, shell: *const Shell, id: zui.Id, title: []const u8) void {
                ui.open(.{
                    .id = id,
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow_equal }, .padding = .all(14), .child_gap = 8 },
                    .decoration = .{ .background = shell.colors.get(.surface), .border = .{ .color = shell.colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = kit.panel_corner_shape },
                });
                shell.label(ui, .heading, title);
            }

            fn history(page: *const Vessels, ui: *Ui, shell: *const Shell, entry: Entry) void {
                ui.open(.{ .id = history_id, .semantics = .{ .role = .group, .label = shell.message(.vessels_history_label, .{}) }, .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 4 }, .scroll = .{} });
                defer ui.close();
                if (!entry.isLive()) {
                    shell.label(ui, .body, shell.message(.vessels_no_call, .{}));
                    return;
                }
                var shown: usize = 0;
                for (0..page.events_count) |age| {
                    if (shown == history_shown) break;
                    const event = page.events[(page.events_newest + history_capacity - age) % history_capacity];
                    if (event.vessel != entry.serial) continue;
                    var said_bytes: [384]u8 = undefined;
                    var container_bytes: [32]u8 = undefined;
                    var time_bytes: [16]u8 = undefined;
                    const said = if (event.kind == .damage_claim_raised)
                        shell.message(.vessels_damage_claim, .{ .container = messages_module.textOf(Container{ .serial = entry.serial, .index = @intCast(@max(0, event.value)), .kind = entry.kind }, &container_bytes) })
                    else
                        dashboard.describe(shell.messages, &said_bytes, event.kind, event.value, shell.units) orelse continue;
                    shell.label(ui, .body, shell.message(.vessels_history_line, .{ .time = messages_module.textOf(Clock.of(event.at % seconds_per_day, shell.units), &time_bytes), .said = said }));
                    shown += 1;
                }
                if (shown == 0) shell.labelColored(ui, .body, shell.colors.get(.on_surface_muted), shell.message(.vessels_nothing_reported, .{}));
            }
        };
    };
}

const fuel_labels = labels: {
    var labels: [fuel_points][]const u8 = undefined;
    for (&labels, 0..) |*label, hour| label.* = if (hour % 3 == 0) std.fmt.comptimePrint("-{d}h", .{fuel_points - hour}) else "";
    break :labels labels;
};
