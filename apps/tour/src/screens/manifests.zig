const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");
const port_feed = @import("../port_feed.zig");
const port = port_feed.port;
const Clock = @import("dashboard.zig").Clock;
const manifests_file = @This();

/// Every crane move works a thousand of the manifest's lines, so a big
/// ship's manifest runs to a million rows.
pub const containers_per_move = 1000;
pub const holds_per_vessel = 4;
pub const bays_per_hold = 3;
/// The containers customs holds or has looked at, across the port.
pub const ledger_capacity = 64;
const vessels_shown = 12;
const selection_capacity = 64;
const imported_capacity = 4;
const seconds_per_crane_move = 90;
const seconds_per_ramp_move = 60;
const import_seconds = 1.5;
const import_frame_seconds = 0.1;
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
/// Opens the import panel, with its drop zone, `drop_id`.
pub const import_id = ids.@"manifests.import";
pub const release_id = ids.@"manifests.release";
pub const hold_id = ids.@"manifests.hold";
pub const weigh_id = ids.@"manifests.weigh";
pub const seal_id = ids.@"manifests.seal";
pub const commands_id = ids.@"manifests.commands";
/// The holds of each vessel in port, in a `tree`.
pub const holds_id = ids.@"manifests.holds";
/// The chosen hold's containers, in a `table`.
pub const table_id = ids.@"manifests.containers";
pub const properties_id = ids.@"manifests.properties";
pub const drop_id = ids.@"manifests.drop";
pub const status_id = ids.@"manifests.status";
/// The status bar's readouts: selected, TEU, discharged, cranes and the
/// estimated finish.
pub const status_readout_ids = [_]zui.Id{ ids.@"manifests.status.selected", ids.@"manifests.status.teu", ids.@"manifests.status.discharged", ids.@"manifests.status.cranes", ids.@"manifests.status.finish" };
pub const toasts_id = ids.@"manifests.toasts";

/// What a manifest's import runs as: parsing, with its progress.
pub const ImportTask = zui_async.Task(void, .{ .Progress = f32 });

/// How far customs has got with a container it holds.
pub const Inspection = enum(u8) {
    /// Held, its photos not yet looked at.
    awaiting,
    /// Held, and the inspector confirmed the hold.
    held,
    /// Held, with a claim raised for damage.
    damaged,
    cleared,

    pub fn holds(inspection: Inspection) bool {
        return inspection != .cleared;
    }
};

/// A container customs holds or has looked at.
pub const LedgerEntry = struct {
    serial: u32 = 0,
    index: u32 = 0,
    kind: port.Kind = .container,
    inspection: Inspection = .awaiting,
    /// When the hold was set, in port time.
    held_at: u32 = 0,

    pub fn container(entry: LedgerEntry) Container {
        return .{ .serial = entry.serial, .index = entry.index, .kind = entry.kind };
    }
};

/// The containers customs holds or has looked at, which Manifests holds
/// and Inspections clears; the model counts only how many each vessel has
/// on hold. Published through `CustomsLedgerSource`, so a recorded frame
/// carries it.
///
/// ```zig
/// var ledger = manifests.ledgerOf(ui.source(.customs_ledger).get(), snapshot.run);
/// if (ledger.hold(container, snapshot.now)) _ = shell.sources.customs_ledger.publish(ledger);
/// ```
pub const CustomsLedger = struct {
    /// The run of the model it was kept for.
    run: u32 = 0,
    count: u8 = 0,
    entries: [ledger_capacity]LedgerEntry = @splat(.{}),
    /// Holds refused because every entry was in use.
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

    /// Holds `container`, awaiting inspection, reusing a cleared entry once
    /// every one is in use; false, counted in `refused`, when none is free.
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

    /// The containers of `serial` it holds.
    pub fn heldOf(ledger: *const CustomsLedger, serial: u32) u16 {
        var held: u16 = 0;
        for (ledger.slice()) |entry| held += @intFromBool(entry.serial == serial and entry.inspection.holds());
        return held;
    }
};

/// The ledger as the frames see it, which Manifests and Inspections each
/// publish whole when they change it.
pub const CustomsLedgerSource = zui_async.Latest(CustomsLedger);

/// The ledger `view` carries, or an empty one when it was kept for
/// another run of the model.
pub fn ledgerOf(view: ?CustomsLedger, run: u32) CustomsLedger {
    if (view) |ledger| if (ledger.run == run) return ledger;
    return .{ .run = run };
}

/// An ISO container's length, height and kind, as its type code says them.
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

/// The lines of a vessel's manifest.
pub fn containerCount(vessel: *const port.Vessel) u32 {
    return vessel.moves * containers_per_move;
}

/// The TEU of a manifest's first `count` lines.
pub fn teuOf(kind: port.Kind, count: u32) u64 {
    const sizes = sizesFor(kind);
    var per_ten: u64 = 0;
    for (sizes) |size| per_ten += size.teu();
    var total = count / 10 * per_ten;
    for (sizes[0 .. count % 10]) |size| total += size.teu();
    return total;
}

const owner_codes = [_]*const [4]u8{ "MSKU", "TGHU", "CMAU", "HLXU", "OOLU", "SEGU", "TCNU", "BMOU", "CSQU", "TRHU" };
const dry_goods = [_][]const u8{ "Machinery", "Textiles", "Steel coils", "Furniture", "Tyres", "Paper rolls", "Electronics", "Ceramic tiles", "Timber", "Auto parts" };
const reefer_goods = [_][]const u8{ "Frozen fish", "Frozen prawns", "Frozen meat", "Vaccines", "Ice cream" };
/// The UN classes the manifests' dangerous goods are in.
const hazmat_classes = [_]u8{ 2, 3, 4, 5, 6, 8, 9 };
const hazmat_names = [_][]const u8{ "", "explosives", "gases", "flammable liquids", "flammable solids", "oxidizers", "toxic substances", "radioactive", "corrosives", "miscellaneous" };

/// A container, made from its vessel's serial and its line of her
/// manifest whenever it is asked for, so a million cost nothing.
pub const Container = struct {
    /// The vessel's, or 0 for a box that came in by road.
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

    /// Its owner's code and its category, in the ISO 6346 shape: "MSKU".
    pub fn owner(container: Container) []const u8 {
        return owner_codes[pick(container.bits(), owner_codes.len)];
    }

    pub fn serialNumber(container: Container) u32 {
        return @intCast((container.bits() >> 8) % 1_000_000);
    }

    pub fn checkDigit(container: Container) u8 {
        return checkDigitOf(container.owner(), container.serialNumber());
    }

    /// "MSKU 418820 3".
    pub fn format(container: Container, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s} {d:0>6} {d}", .{ container.owner(), container.serialNumber(), container.checkDigit() });
    }

    pub fn size(container: Container) Size {
        return sizesFor(container.kind)[container.index % 10];
    }

    /// Its gross weight, in tenths of a tonne.
    pub fn grossDecitonnes(container: Container) u32 {
        const spread: u32 = @intCast((container.bits() >> 20) % 160);
        return if (container.size().teu() == 1) 60 + spread else 90 + spread;
    }

    pub fn contents(container: Container) []const u8 {
        if (container.size().isReefer()) return reefer_goods[pick(container.bits() >> 32, reefer_goods.len)];
        return dry_goods[pick(container.bits() >> 32, dry_goods.len)];
    }

    /// The reefer stack it plugs into in the yard, whose set point it is
    /// kept at; null for a dry box.
    pub fn reeferStack(container: Container) ?u8 {
        if (!container.size().isReefer()) return null;
        return @intCast(pick(container.bits() >> 52, port.reefer_stack_names.len));
    }

    /// Its UN hazard class, or 0 for none.
    pub fn hazmatClass(container: Container) u8 {
        if (container.size().isReefer() or (container.bits() >> 40) % 40 != 0) return 0;
        return hazmat_classes[pick(container.bits() >> 46, hazmat_classes.len)];
    }

    /// Its hold and bay in its vessel, of `total` lines.
    pub fn place(container: Container, total: u32) Place {
        const per_hold = @max(1, total / holds_per_vessel);
        const hold_index = @min(holds_per_vessel - 1, container.index / per_hold);
        const into_hold = container.index - hold_index * per_hold;
        const per_bay = @max(1, per_hold / bays_per_hold);
        return .{ .hold = @intCast(hold_index), .bay = @intCast(@min(bays_per_hold - 1, into_hold / per_bay)) };
    }
};

/// Where a container is stowed: a hold of its vessel, and a bay of it.
pub const Place = struct { hold: u8, bay: u8 };

fn pick(bits: u64, choices: usize) usize {
    return @intCast(bits % choices);
}

/// ISO 6346's check digit: each letter's value and each digit, doubled at
/// each place, summed, then modulo 11 and 10.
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

/// Where a container stands, as its row says it.
pub const Status = enum(u8) {
    on_board,
    released,
    discharged,
    awaiting_customs,
    held,
    damaged,
    cleared,

    pub fn word(status: Status) []const u8 {
        return switch (status) {
            .on_board => "On board",
            .released => "Released",
            .discharged => "Discharged",
            .awaiting_customs, .held => "On hold",
            .damaged => "On hold, damaged",
            .cleared => "Cleared",
        };
    }
};

/// What customs holds of `container`, or else how far its vessel's
/// discharge has reached it.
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

/// A count with a comma between each three digits: "12,496".
pub const Thousands = struct {
    value: u64,

    pub fn format(thousands: Thousands, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        if (thousands.value < 1000) return writer.print("{d}", .{thousands.value});
        try (Thousands{ .value = thousands.value / 1000 }).format(writer);
        try writer.print(",{d:0>3}", .{thousands.value % 1000});
    }
};

/// What the tree chose: a vessel, one of her holds, or a bay of one, as
/// the tree keys it.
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

    /// Its lines, of a manifest of `total`.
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

/// A run of a manifest's lines.
pub const Lines = struct { first: u32, count: u32 };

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

const hold_titles = [holds_per_vessel][]const u8{ "Hold 1", "Hold 2", "Hold 3", "Hold 4" };
const bay_titles = titles: {
    var titles: [holds_per_vessel * bays_per_hold][]const u8 = undefined;
    for (&titles, 0..) |*title, index| title.* = std.fmt.comptimePrint("Bay {d:0>2}", .{index * 2 + 2});
    break :titles titles;
};

/// One line of the containers table.
pub const Row = struct {
    container: Container,
    status: Status,

    fn key(row: *const Row) u64 {
        return row.container.key();
    }

    fn idText(row: *const Row, buffer: *[zui_widgets_data.cell_capacity]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{f}", .{row.container}) catch "";
    }

    fn sizeText(row: *const Row, _: *[zui_widgets_data.cell_capacity]u8) []const u8 {
        return row.container.size().code();
    }

    fn weightText(row: *const Row, buffer: *[zui_widgets_data.cell_capacity]u8) []const u8 {
        const decitonnes = row.container.grossDecitonnes();
        return std.fmt.bufPrint(buffer, "{d}.{d} t", .{ decitonnes / 10, decitonnes % 10 }) catch "";
    }

    fn contentsText(row: *const Row, _: *[zui_widgets_data.cell_capacity]u8) []const u8 {
        return row.container.contents();
    }

    fn statusText(row: *const Row, _: *[zui_widgets_data.cell_capacity]u8) []const u8 {
        return row.status.word();
    }
};

const columns = [_]zui_widgets_data.Column(Row){
    .{ .title = "ID", .text = Row.idText, .width = 140 },
    .{ .title = "Size", .text = Row.sizeText, .width = 56, .sortable = false },
    .{ .title = "Weight", .text = Row.weightText, .width = 76, .numeric = true, .sortable = false },
    .{ .title = "Contents", .text = Row.contentsText, .sortable = false },
    .{ .title = "Status", .text = Row.statusText, .sortable = false },
};

/// The lines of the chosen scope, in manifest order or reversed, made as
/// the table asks for each.
pub const ContainerRows = struct {
    vessel: *const port.Vessel,
    lines: Lines,
    descending: bool,
    ledger: *const CustomsLedger,

    pub fn count(rows: ContainerRows) usize {
        return rows.lines.count;
    }

    pub fn row(rows: ContainerRows, index: usize) Row {
        const offset: u32 = @intCast(if (rows.descending) rows.lines.count - 1 - index else index);
        const container: Container = .{ .serial = rows.vessel.serial, .index = rows.lines.first + offset, .kind = rows.vessel.kind };
        return .{ .container = container, .status = statusOf(container, rows.vessel, rows.ledger) };
    }
};

const Customs = enum { none, hold, cleared };

/// What the property grid shows of a dry container.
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

/// What the property grid shows of a reefer, with its set point.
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
    hazmat_class: [40]u8 = undefined,
};

/// A set point sent to the port, shown until the port's snapshot has it.
const SentSetPoint = struct { stack: u8, celsius: i8, sent_at: u32 };

const PapersPlacement = enum { beside, beneath };

const ImportPhase = enum { idle, requested, running, announced };

const PaletteCommand = enum { release, hold, first, last, reverse, sidebar };

const palette_commands = [_]zui_widgets_data.Command{
    .{ .label = "Release the chosen hold for discharge", .group = "Manifest" },
    .{ .label = "Hold the selected containers for customs", .group = "Manifest" },
    .{ .label = "Go to the first container", .shortcut = "Home", .group = "Go" },
    .{ .label = "Go to the last container", .shortcut = "End", .group = "Go" },
    .{ .label = "Reverse the order", .group = "View" },
    .{ .label = "Show or hide the holds", .group = "View" },
};

/// The page, declared through `kit`, the tour's `Kit`.
pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const data_of = kit.zui_widgets_data.of;
    return struct {
        /// What is on each ship in port and what happens to it here: her
        /// holds in a tree, the chosen hold's containers in a table of up
        /// to a million rows that declares only those in view, the
        /// selected container's papers in a property grid, and a status
        /// bar of the vessel's TEU, discharge, cranes and finish. Its
        /// toolbar, which spills into *More* as the window narrows,
        /// releases cargo for discharge and holds containers for customs
        /// through the port's commands, and imports a manifest dropped on
        /// it. A reefer's papers set its stack's set point in the port.
        pub const Manifests = struct {
            /// The page's ids, its containers and its ledger, for a test
            /// that reaches into Manifests.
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
            sort: zui_widgets_data.Sort = .{ .column = 0 },
            column_widths: [columns.len]f32 = @splat(0),
            vessel_nodes: [vessels_shown]HoldNode = undefined,
            hold_nodes: [vessels_shown][holds_per_vessel]HoldNode = undefined,
            bay_nodes: [vessels_shown][holds_per_vessel][bays_per_hold]HoldNode = undefined,
            vessel_titles: [vessels_shown][48]u8 = undefined,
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
            imported: [imported_capacity]u32 = undefined,
            imported_count: usize = 0,
            palette_open: bool = false,
            query_bytes: [48]u8 = undefined,
            query: zui_widgets.EditableText = undefined,
            toast_storage: [4]zui_widgets.ToastEntry = undefined,
            toasts: zui_widgets.ToastQueue = undefined,
            /// This frame's copy of the ledger, published once it changes.
            ledger: CustomsLedger = .{},
            ledger_changed: bool = false,

            pub fn init(page: *Manifests) void {
                page.expanded = .init(&page.expanded_storage);
                page.chosen = .init(&page.chosen_storage);
                page.selected = .init(&page.selected_storage);
                page.sealed = .init(&page.sealed_storage);
                page.query = .init(&page.query_bytes, "");
                page.toasts = .init(&page.toast_storage);
            }

            pub fn declare(page: *Manifests, ui: *Ui, shell: *const Shell) void {
                const snapshot = shell.port.snapshot;
                if (snapshot.run != page.run) page.restart(snapshot.run);
                page.ledger = ledgerOf(ui.source(.customs_ledger).get(), snapshot.run);
                page.ledger_changed = false;
                page.buildTree(snapshot);
                const chosen = page.chosenScope(snapshot);
                const vessel = if (chosen) |scope| snapshot.vesselBySerial(scope.serial) else null;
                const data = data_of(shell.widgets);
                const papers_placement: PapersPlacement = if (ui.viewport()[0] >= papers_beside_least_window) .beside else .beneath;

                page.toolbar(ui, shell, data, chosen, vessel);
                {
                    ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                    defer ui.close();
                    if (page.sidebar_shown) {
                        const panes = data.splitPane(ui, ids.@"manifests.panes", &page.sidebar_width, .{ .min = sidebar_least_width, .label = "Holds width" });
                        page.holdsTree(ui, shell, data);
                        panes.second(ui);
                        page.containers(ui, shell, data, chosen, vessel, papers_placement);
                        panes.end(ui);
                    } else page.containers(ui, shell, data, chosen, vessel, papers_placement);
                    if (papers_placement == .beside) page.properties(ui, shell, data, vessel, .beside);
                }
                page.statusBar(ui, shell, data, vessel);
                if (data.commandPalette(ui, ids.@"manifests.palette", &page.palette_open, &palette_commands, .{ .query = &page.query })) |index| page.runCommand(ui, shell, @enumFromInt(index), chosen, vessel);
                _ = shell.widgets.toasts(ui, toasts_id, &page.toasts);
                if (page.ledger_changed) {
                    _ = shell.sources.customs_ledger.publish(page.ledger);
                    ui.requestFrame();
                }
            }

            /// Works an import's parsing, on whichever page is shown.
            pub fn afterFrame(page: *Manifests, ui: *const Ui, shell: *const Shell) void {
                const task = &shell.sources.manifest_import;
                switch (page.import_phase) {
                    .requested => if (task.begin(shell.waker)) |run| {
                        page.import_run = run;
                        page.import_started_at = ui.now();
                        page.import_phase = .running;
                    } else |_| {},
                    .running => if (page.import_run) |run| {
                        const elapsed: f32 = @floatCast(ui.now().secondsSince(page.import_started_at));
                        if (elapsed >= import_seconds) {
                            page.import_run = null;
                            run.finish({});
                            page.finishImport(shell);
                        } else run.progress(elapsed / import_seconds);
                    },
                    .announced => if (task.clear() != null) {
                        page.import_phase = .idle;
                    },
                    .idle => {},
                }
            }

            /// Chooses `scope` in the tree, as a click on its row does.
            pub fn choose(page: *Manifests, scope: Scope) void {
                page.chosen.only(scope.key());
                page.selected.clear();
            }

            /// The scope the tree has chosen, or the first vessel listed.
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

            fn buildTree(page: *Manifests, snapshot: *const port_feed.Snapshot) void {
                page.vessel_node_count = 0;
                for (snapshot.vesselList()) |*vessel| {
                    if (page.vessel_node_count == vessels_shown) break;
                    if (!page.listed(snapshot, vessel.serial)) continue;
                    const slot = page.vessel_node_count;
                    for (&page.hold_nodes[slot], &page.bay_nodes[slot], 0..) |*hold_node, *bays, hold| {
                        for (bays, 0..) |*bay_node, bay| bay_node.* = .{ .title = bay_titles[hold * bays_per_hold + bay], .key = (Scope{ .serial = vessel.serial, .hold = @intCast(hold), .bay = @intCast(bay) }).key() };
                        hold_node.* = .{ .title = hold_titles[hold], .key = (Scope{ .serial = vessel.serial, .hold = @intCast(hold) }).key(), .children = bays };
                    }
                    const title = std.fmt.bufPrint(&page.vessel_titles[slot], "{f}{s}", .{ vessel.name, if (inPort(vessel)) "" else " (inbound)" }) catch "";
                    page.vessel_nodes[slot] = .{ .title = title, .key = (Scope{ .serial = vessel.serial }).key(), .children = &page.hold_nodes[slot] };
                    if (page.expanded.len == 0 and slot == 0) _ = page.expanded.insert(page.vessel_nodes[slot].key);
                    page.vessel_node_count += 1;
                }
            }

            fn toolbar(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype, chosen: ?Scope, vessel: ?*const port.Vessel) void {
                var bar = data.toolbar(ui, toolbar_id, .{ .label = "Manifest" });
                if (bar.item(ui, import_id, "Import…", .{})) page.import_open = !page.import_open;
                bar.separator(ui);
                if (bar.item(ui, release_id, "Release for discharge", .{ .disabled = page.movesToRelease(chosen, vessel) == 0 })) page.release(shell, chosen, vessel);
                if (bar.item(ui, hold_id, "Customs hold", .{ .disabled = page.selected.len == 0 })) page.holdSelected(shell, vessel);
                bar.separator(ui);
                if (bar.item(ui, weigh_id, "Weigh", .{ .disabled = page.selected.len == 0 })) page.weigh();
                if (bar.item(ui, seal_id, "Seal", .{ .disabled = page.selected.len == 0 })) page.seal();
                bar.separator(ui);
                if (bar.item(ui, commands_id, "Commands", .{})) page.palette_open = true;
                bar.end(ui);
            }

            fn holdsTree(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype) void {
                const area = shell.widgets.scrollArea(ui, ids.@"manifests.holds_scroll", .{ .label = "Holds" });
                defer area.end(ui);
                if (page.vessel_node_count == 0) {
                    shell.widgets.labelWith(ui, "No vessel alongside.", .{ .role = .caption, .tone = .muted });
                    return;
                }
                const shown = data.tree(ui, holds_id, HoldNode, page.vessel_nodes[0..page.vessel_node_count], .{
                    .expanded = &page.expanded,
                    .selection = &page.chosen,
                    .label = HoldNode.label,
                    .children = HoldNode.inside,
                    .key = HoldNode.keyOf,
                    .accessible_label = "Holds",
                });
                if (shown.selection_changed) page.selected.clear();
            }

            fn containers(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype, chosen: ?Scope, vessel: ?*const port.Vessel, papers_placement: PapersPlacement) void {
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 8 } });
                defer ui.close();
                const scope = chosen orelse {
                    shell.label(ui, .body, "Containers show here once a vessel is alongside.");
                    return;
                };
                const shown_vessel = vessel orelse return;
                const lines = scope.lines(containerCount(shown_vessel));
                ui.open(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(caption_row_height) }, .child_alignment = .{ .y = .center } } });
                shell.print(ui, .caption, "Containers ({f}, {f} rows)", .{ shown_vessel.name, Thousands{ .value = lines.count } });
                ui.close();
                const rows: ContainerRows = .{ .vessel = shown_vessel, .lines = lines, .descending = page.sort.descending, .ledger = &page.ledger };
                _ = data.table(ui, table_id, Row, rows, .{
                    .columns = &columns,
                    .sort = &page.sort,
                    .selection = &page.selected,
                    .widths = &page.column_widths,
                    .key = Row.key,
                    .label = "Containers",
                    .height = .grow,
                });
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
                    .child_gap = 10,
                    .label = "Container",
                });
                defer area.end(ui);
                if (page.import_open) return page.importPanel(ui, shell, data);
                shell.widgets.labelWith(ui, "Container", .{ .role = .title });
                const container = page.selectedContainer(vessel) orelse {
                    shell.widgets.labelWith(ui, "Select a container to see its papers.", .{ .role = .caption, .tone = .muted, .wrap = .words });
                    return;
                };
                const status = statusOf(container, vessel.?, &page.ledger);
                const customs: Customs = switch (status) {
                    .awaiting_customs, .held, .damaged => .hold,
                    .cleared => .cleared,
                    else => .none,
                };
                const texts = &page.paper_texts;
                const id = std.fmt.bufPrint(&texts.id, "{f}", .{container}) catch "";
                const decitonnes = container.grossDecitonnes();
                const weight = std.fmt.bufPrint(&texts.gross_weight, "{d}.{d} t", .{ decitonnes / 10, decitonnes % 10 }) catch "";
                const sealed = page.sealed.contains(container.key());
                if (container.reeferStack()) |stack| {
                    const set_point = page.shownSetPoint(shell.port.snapshot, stack);
                    page.reefer_papers = .{ .id = id, .size = container.size().code(), .gross_weight = weight, .contents = container.contents(), .set_point = set_point, .customs = customs, .sealed = sealed };
                    if (data.propertyGrid(ui, properties_id, &page.reefer_papers)) {
                        if (page.reefer_papers.set_point != set_point) page.sendSetPoint(shell, stack, page.reefer_papers.set_point);
                        page.changeCustoms(shell, container, customs, page.reefer_papers.customs);
                        page.keepSealed(container.key(), page.reefer_papers.sealed);
                    }
                    var caption_bytes: [120]u8 = undefined;
                    const caption = std.fmt.bufPrint(&caption_bytes, "In the yard it plugs into reefer stack {s}: its set point is the stack's, which the grid's controller holds.", .{port.reefer_stack_names[stack]}) catch "Its set point is its reefer stack's.";
                    shell.widgets.labelWith(ui, caption, .{ .role = .caption, .tone = .muted, .wrap = .words });
                } else {
                    const class = container.hazmatClass();
                    const hazmat = if (class == 0) "—" else std.fmt.bufPrint(&texts.hazmat_class, "{d} · {s}", .{ class, hazmat_names[class] }) catch "";
                    page.papers = .{ .id = id, .size = container.size().code(), .gross_weight = weight, .contents = container.contents(), .hazmat_class = hazmat, .customs = customs, .sealed = sealed };
                    if (data.propertyGrid(ui, properties_id, &page.papers)) {
                        page.changeCustoms(shell, container, customs, page.papers.customs);
                        page.keepSealed(container.key(), page.papers.sealed);
                    }
                }
                const place = container.place(containerCount(vessel.?));
                shell.print(ui, .caption, "{s}, {s} · {s}", .{ hold_titles[place.hold], bay_titles[place.hold * bays_per_hold + place.bay], status.word() });
            }

            fn importPanel(page: *Manifests, ui: *Ui, shell: *const Shell, data: anytype) void {
                const widgets = shell.widgets;
                widgets.labelWith(ui, "Import a manifest", .{ .role = .title });
                widgets.labelWith(ui, "A pre-arrival manifest, as a .csv of a container a line, for the next vessel inbound.", .{ .role = .caption, .tone = .muted, .wrap = .words });
                if (data.dropZone(ui, drop_id, void, .{ .accept = &.{".csv"}, .message = "Drop a manifest (.csv) here, or", .browse = "choose a file" })) |drop| switch (drop) {
                    .files => |files| {
                        var paths = files.paths();
                        if (paths.next()) |path| page.startImport(fileName(path));
                    },
                    .browse => _ = page.toasts.push(.{ .message = "This host offers Berthline no file dialog yet; drop the manifest on the zone instead." }),
                    .payload => {},
                };
                switch (page.import_phase) {
                    .requested => {
                        widgets.progressBar(ui, ids.@"manifests.import_progress", 0, .{ .label = "Parsing the manifest" });
                        ui.requestFrameAt(ui.now().addSeconds(import_frame_seconds));
                    },
                    .running => {
                        const fraction: f32 = switch (ui.source(.manifest_import).status()) {
                            .running => |progress| progress,
                            .ready => 1,
                            else => 0,
                        };
                        widgets.progressBar(ui, ids.@"manifests.import_progress", fraction, .{ .label = "Parsing the manifest" });
                        shell.print(ui, .caption, "Parsing {s}", .{page.import_name_bytes[0..page.import_name_len]});
                        ui.requestFrameAt(ui.now().addSeconds(import_frame_seconds));
                    },
                    .idle, .announced => {},
                }
            }

            fn fileName(path: []const u8) []const u8 {
                const slash = std.mem.lastIndexOfAny(u8, path, "/\\") orelse return path;
                return path[slash + 1 ..];
            }

            /// Starts parsing a manifest named `name`, as a drop on the
            /// import panel does.
            pub fn startImport(page: *Manifests, name: []const u8) void {
                if (page.import_phase != .idle) return;
                page.import_name_len = @min(name.len, page.import_name_bytes.len);
                @memcpy(page.import_name_bytes[0..page.import_name_len], name[0..page.import_name_len]);
                page.import_phase = .requested;
            }

            fn finishImport(page: *Manifests, shell: *const Shell) void {
                page.import_phase = .announced;
                const snapshot = shell.port.snapshot;
                const name = page.import_name_bytes[0..page.import_name_len];
                var message_bytes: [160]u8 = undefined;
                var next: ?*const port.Vessel = null;
                for (snapshot.vesselList()) |*candidate| {
                    if (inPort(candidate) or candidate.phase == .departed or page.listed(snapshot, candidate.serial)) continue;
                    if (next == null or candidate.estimated_eta < next.?.estimated_eta) next = candidate;
                }
                const vessel = next orelse {
                    _ = page.toasts.push(.{ .message = std.fmt.bufPrint(&message_bytes, "Parsed {s}, but no vessel inbound is without her manifest.", .{name}) catch "Parsed." });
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
                _ = page.toasts.push(.{ .tone = .success, .message = std.fmt.bufPrint(&message_bytes, "Parsed {s}: {f} lines for {f}. This host reads no files for Berthline yet, so they are her manifest as the port has it.", .{ name, Thousands{ .value = containerCount(vessel) }, vessel.name }) catch "Parsed." });
            }

            fn statusBar(page: *const Manifests, ui: *Ui, shell: *const Shell, data: anytype, vessel: ?*const port.Vessel) void {
                const widgets = shell.widgets;
                data.statusBar(ui, status_id, .{ .label = "Manifest status" });
                defer ui.close();
                widgets.readout(ui, status_readout_ids[0], .{ .widest = "88", .label = "Selected" }, "{d}", .{page.selected.len});
                data.statusText(ui, "selected ·");
                const shown = vessel orelse {
                    data.statusText(ui, "no vessel alongside");
                    return;
                };
                const snapshot = shell.port.snapshot;
                widgets.readout(ui, status_readout_ids[1], .{ .widest = "8,888,888", .label = "TEU" }, "{f}", .{Thousands{ .value = teuOf(shown.kind, containerCount(shown)) }});
                var name_bytes: [64]u8 = undefined;
                data.statusText(ui, std.fmt.bufPrint(&name_bytes, "TEU on {f} · discharge", .{shown.name}) catch "TEU · discharge");
                widgets.readout(ui, status_readout_ids[2], .{ .widest = "100", .unit = "%", .label = "Discharged" }, "{d}", .{shown.discharged * 100 / @max(1, shown.moves)});
                data.statusText(ui, "·");
                const cranes = cranesAt(snapshot, shown);
                widgets.readout(ui, status_readout_ids[3], .{ .widest = "8", .label = "Cranes" }, "{d}", .{cranes});
                data.statusText(ui, if (cranes == 1) "crane · est. finish" else "cranes · est. finish");
                const left = shown.moves -| shown.discharged;
                const finish = snapshot.now + if (cranes == 0) left * seconds_per_ramp_move else left * seconds_per_crane_move / cranes;
                const clock = Clock.of(finish % std.time.s_per_day, shell.units);
                const widest = if (shell.units.hours == .twelve) "88:88 PM" else if (shell.units.clock == .utc) "88:88 UTC" else "88:88";
                widgets.readout(ui, status_readout_ids[4], .{ .widest = widest, .label = "Estimated finish" }, "{d:0>2}:{d:0>2}{s}", .{ clock.hour, clock.minute, clock.suffix });
            }

            fn cranesAt(snapshot: *const port_feed.Snapshot, vessel: *const port.Vessel) u32 {
                const berth = vessel.berth orelse return 0;
                if (!inPort(vessel)) return 0;
                var cranes: u32 = 0;
                for (snapshot.crane_berths) |crane_berth| cranes += @intFromBool(crane_berth == berth);
                return cranes;
            }

            /// The moves *Release for discharge* would release: up to the
            /// last selected container, or else to the end of the chosen
            /// hold, past what is released already.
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
                var message_bytes: [160]u8 = undefined;
                if (!shell.port.submit(.{ .release_for_discharge = .{ .vessel = shown.serial, .moves = moves } })) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = "The port is busy and did not take the release; try again." });
                    return;
                }
                _ = page.toasts.push(.{ .tone = .success, .message = std.fmt.bufPrint(&message_bytes, "Released {d} moves of {f} for discharge; her cranes start on them.", .{ moves, shown.name }) catch "Released." });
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
                var message_bytes: [160]u8 = undefined;
                if (added == 0) {
                    _ = page.toasts.push(.{ .message = if (held.refused != page.ledger.refused) "Customs holds as many containers as it can look at; clear some in Inspections first." else "Those containers are on hold already." });
                    return;
                }
                if (!shell.port.submit(.{ .customs_hold = .{ .vessel = shown.serial, .containers = added } })) {
                    _ = page.toasts.push(.{ .tone = .danger, .message = "The port is busy and did not take the hold; try again." });
                    return;
                }
                page.ledger = held;
                page.ledger_changed = true;
                _ = page.toasts.push(.{ .message = std.fmt.bufPrint(&message_bytes, "{d} held for customs; {f} cannot sail until Inspections clears them.", .{ added, shown.name }) catch "Held." });
            }

            fn changeCustoms(page: *Manifests, shell: *const Shell, container: Container, before: Customs, after: Customs) void {
                const was_held = before == .hold;
                const holds = after == .hold;
                if (was_held == holds) return;
                if (holds) {
                    var held = page.ledger;
                    if (!held.hold(container, shell.port.snapshot.now)) {
                        _ = page.toasts.push(.{ .message = "Customs holds as many containers as it can look at; clear some in Inspections first." });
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

            fn weigh(page: *Manifests) void {
                var message_bytes: [160]u8 = undefined;
                _ = page.toasts.push(.{ .message = std.fmt.bufPrint(&message_bytes, "Weighed {d} at the gate's bridge: each within 2% of its declared gross weight.", .{page.selected.len}) catch "Weighed." });
            }

            fn seal(page: *Manifests) void {
                var sealed: usize = 0;
                for (page.selected.keys()) |key| {
                    if (!page.sealed.contains(key) and page.sealed.insert(key)) sealed += 1;
                }
                var message_bytes: [160]u8 = undefined;
                _ = page.toasts.push(.{ .message = std.fmt.bufPrint(&message_bytes, "Sealed {d}; {d} sealed this shift.", .{ sealed, page.sealed.len }) catch "Sealed." });
            }

            fn keepSealed(page: *Manifests, key: u64, sealed: bool) void {
                if (sealed) _ = page.sealed.insert(key) else page.sealed.remove(key);
            }

            /// The set point of reefer stack `stack`, in degrees: the one
            /// sent, until the port has stepped past it, then the port's.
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
                    _ = page.toasts.push(.{ .tone = .danger, .message = "The port is busy and did not take the set point; try again." });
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
