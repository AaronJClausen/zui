const std = @import("std");
const plain_data = @import("plain_data.zig");
const snapshot = @import("snapshot.zig");
const capacity = @import("capacity.zig");

const SnapshotReader = snapshot.SnapshotReader;
const SnapshotWriter = snapshot.SnapshotWriter;
const RestoreReport = plain_data.RestoreReport;
const Half = snapshot.Half;

/// The limits of the journal in memory, each fixed at `init`.
pub const JournalConfig = struct {
    /// One run's journal; the journal holds two, the run being made and
    /// the run read back. 64 KiB to 1 << 30.
    run_bytes: u32 = 4 << 20,
    /// Steps of one run; 1 to 65535.
    max_run_steps: u16 = 1024,
    /// Items of one domain in one half of a run; 1 to 1 << 24.
    max_run_items: u32 = 16 * 1024,
    /// Types, fields and cases, and shapes of one domain's stored schema,
    /// each; 16 to 65535.
    max_schema_entries: u16 = 1024,
    application_name: []const u8 = "",
    application_version: []const u8 = "",
};

/// The agent id of the person, whose runs are the takings back.
pub const person_agent_id: u32 = 0;

/// The longest name, title or step line a run keeps; a longer one is cut
/// at a character's boundary.
pub const max_text_bytes = 1024;

/// The most changed-since conflicts a taking back lists; past it they are
/// counted.
pub const max_conflicts_listed = 64;

/// How a run ended: its steps all done, halted by a step that failed,
/// stopped by the person, or cut short by a disconnect or the end of its
/// grant.
pub const Outcome = enum(u8) { done, halted, stopped, cut_short };

/// Who ran what.
pub const RunStart = struct {
    /// The paired agent's id, or `person_agent_id`.
    agent_id: u32,
    agent_name: []const u8,
    /// The plan's title, the action's label, or empty for a paired agent's
    /// acts in its grant.
    what: []const u8,
    /// The wall clock, in nanoseconds.
    started_ns: i64 = 0,
};

/// How an inverse is called: `inverse` with the same `parameters` as
/// `action`, which a model was given as JSON.
pub const Compensation = struct {
    action: []const u8,
    inverse: []const u8,
    parameters: []const u8,
};

/// How a step is undone.
pub const StepEffect = union(enum) {
    /// Undone by restoring the domains the run took.
    reversible,
    /// Undone by calling its inverse.
    compensable: Compensation,
    /// Listed as done and never undone.
    irreversible,
};

/// A step of a run, as the journal keeps it.
pub const Step = struct {
    line: []const u8,
    effect: StepEffect = .reversible,
    frame: u64 = 0,
    /// The person confirmed it on its own page.
    confirmed: bool = false,
};

/// A step of an opened run, with its place in the run.
pub const RecordedStep = struct {
    index: u32,
    step: Step,
};

/// Whether a step must ask the person before it runs: an irreversible one
/// asks on every run, whatever was answered before and whatever is
/// granted.
pub fn needsConfirmation(effect: StepEffect) bool {
    return effect == .irreversible;
}

/// What undoing calls a compensable step's inverse through.
pub const Compensator = struct {
    context: *anyopaque,
    compensateFn: *const fn (context: *anyopaque, compensation: Compensation) void,

    /// Calls `compensation.inverse` with its parameters.
    pub fn compensate(self: Compensator, compensation: Compensation) void {
        self.compensateFn(self.context, compensation);
    }
};

/// What did not fit, counted since `init`.
pub const JournalDiagnostics = struct {
    /// Runs whose before halves or compensable steps did not fit
    /// `run_bytes`, which cannot be undone.
    runs_not_undoable: u32 = 0,
    /// After halves left out: those runs are undone from their before
    /// halves, and what they changed is not known item by item.
    afters_left_out: u32 = 0,
    /// Steps past `max_run_steps` or `run_bytes`, left out of the run.
    steps_left_out: u32 = 0,
    /// Halves with more than `max_run_items` items, which were not compared
    /// item by item.
    items_past_capacity: u32 = 0,
    /// Stored schemas past `max_schema_entries`, whose domains were not
    /// restored.
    schemas_past_capacity: u32 = 0,
    /// Takings back the opened run had no room to record.
    takings_back_unrecorded: u32 = 0,
    /// Domains whose restore refused the bytes.
    restores_refused: u32 = 0,
};

/// Why `open` could not read a run back.
pub const OpenError = error{
    /// The bytes do not start with the journal's magic.
    NotAJournal,
    UnsupportedVersion,
    Corrupt,
    /// The run is longer than `run_bytes`.
    TooLarge,
};

/// Why `takeBack` changed nothing.
pub const TakeBackError = error{
    NoRunOpen,
    /// A run is being made; a taking back is a run of its own.
    RunInProgress,
    /// The run's before halves did not fit, so it was run as one that
    /// cannot be undone.
    NotUndoable,
    /// The run has compensable steps, whose inverses only the caller can
    /// call.
    NeedsCompensator,
};

const magic = "ZUIJRNL\n";
const format_version: u16 = 1;
const file_header_bytes = 16;
const section_header_bytes = 16;
const end_section_bytes = section_header_bytes;

const Tag = enum {
    run,
    step,
    domain_before,
    domain_after,
    back,
    end,

    fn bytes(tag: Tag) *const [4]u8 {
        return switch (tag) {
            .run => "RUN ",
            .step => "STEP",
            .domain_before => "DOMB",
            .domain_after => "DOMA",
            .back => "BACK",
            .end => "END ",
        };
    }

    fn of(bytes_read: []const u8) ?Tag {
        inline for (@typeInfo(Tag).@"enum".fields) |field| {
            const tag: Tag = @enumFromInt(field.value);
            if (std.mem.eql(u8, bytes_read, tag.bytes())) return tag;
        }
        return null;
    }
};

const run_end_offset = 16;
const run_outcome_offset = 24;
const run_undoable_offset = 25;

const Appender = struct {
    buffer: []u8,
    len: usize,

    fn bytes(self: *Appender, data: []const u8) error{NoRoom}!void {
        if (data.len > self.buffer.len - self.len) return error.NoRoom;
        @memcpy(self.buffer[self.len..][0..data.len], data);
        self.len += data.len;
    }

    fn int(self: *Appender, comptime Int: type, value: Int) error{NoRoom}!void {
        var encoded: [@sizeOf(Int)]u8 = undefined;
        std.mem.writeInt(Int, &encoded, value, .little);
        try self.bytes(&encoded);
    }

    fn string(self: *Appender, text: []const u8, limit: usize) error{NoRoom}!void {
        const kept = cutAtCharacter(text, limit);
        try self.int(u16, @intCast(kept.len));
        try self.bytes(kept);
    }

    fn beginSection(self: *Appender, tag: Tag) error{NoRoom}!usize {
        const start = self.len;
        try self.bytes(tag.bytes());
        try self.int(u32, 0);
        try self.int(u64, 0);
        return start;
    }

    fn endSection(self: *Appender, start: usize) error{NoRoom}!void {
        const payload_length = self.len - start - section_header_bytes;
        std.mem.writeInt(u64, self.buffer[start + 8 ..][0..8], payload_length, .little);
        const padding = std.mem.alignForward(usize, self.len, 8) - self.len;
        if (padding > self.buffer.len - self.len) return error.NoRoom;
        @memset(self.buffer[self.len..][0..padding], 0);
        self.len += padding;
    }
};

fn cutAtCharacter(text: []const u8, limit: usize) []const u8 {
    if (text.len <= limit) return text;
    var end = limit;
    while (end > 0 and text[end] & 0xc0 == 0x80) end -= 1;
    return text[0..end];
}

const IndexEntry = struct { key: u64, bytes: []const u8 };

fn keyBefore(_: void, a: IndexEntry, b: IndexEntry) bool {
    return a.key < b.key;
}

const IndexError = error{ Corrupt, TooManyItems };

fn buildIndex(half: Half, out: []IndexEntry) IndexError![]IndexEntry {
    var iterator = half.itemIterator();
    var count: usize = 0;
    while (try iterator.next()) |item| {
        const bytes = item.bytes orelse continue;
        if (count == out.len) return error.TooManyItems;
        out[count] = .{ .key = item.key, .bytes = bytes };
        count += 1;
    }
    const index = out[0..count];
    std.sort.pdq(IndexEntry, index, {}, keyBefore);
    var at: usize = 1;
    while (at < index.len) : (at += 1) {
        if (index[at].key == index[at - 1].key) return error.Corrupt;
    }
    return index;
}

fn findItem(index: []const IndexEntry, key: u64) ?[]const u8 {
    var low: usize = 0;
    var high = index.len;
    while (low < high) {
        const middle = low + (high - low) / 2;
        if (index[middle].key < key) low = middle + 1 else high = middle;
    }
    return if (low < index.len and index[low].key == key) index[low].bytes else null;
}

fn sameItem(a: ?[]const u8, b: ?[]const u8) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?, b.?);
}

/// Walks the keys of two sorted indexes together, each key once.
const KeyMerge = struct {
    left: []const IndexEntry,
    right: []const IndexEntry,
    left_at: usize = 0,
    right_at: usize = 0,

    fn next(self: *KeyMerge) ?u64 {
        const left_key = if (self.left_at < self.left.len) self.left[self.left_at].key else null;
        const right_key = if (self.right_at < self.right.len) self.right[self.right_at].key else null;
        const key = if (left_key == null) right_key orelse return null else if (right_key == null) left_key.? else @min(left_key.?, right_key.?);
        if (left_key == key) self.left_at += 1;
        if (right_key == key) self.right_at += 1;
        return key;
    }
};

/// One piece of a domain the run changed: the part that is not an item
/// when `key` is null, or the item keyed `key`. Bytes are as the domain's
/// snapshot wrote them, and valid until the journal is next used.
pub const Change = struct {
    /// Whether the run added the piece, removed it, or changed it.
    pub const Kind = enum { added, removed, changed };

    key: ?u64,
    kind: Kind,
    before: ?[]const u8,
    after: ?[]const u8,
};

/// The difference between a domain's before and after halves, item by
/// item, the whole part first.
pub const ChangeIterator = struct {
    before_whole: []const u8,
    after_whole: []const u8,
    whole_done: bool = false,
    before: []const IndexEntry,
    after: []const IndexEntry,
    merge: KeyMerge,

    /// The next piece the run changed, or null after the last.
    pub fn next(self: *ChangeIterator) ?Change {
        if (!self.whole_done) {
            self.whole_done = true;
            if (!std.mem.eql(u8, self.before_whole, self.after_whole)) {
                return .{ .key = null, .kind = .changed, .before = self.before_whole, .after = self.after_whole };
            }
        }
        while (self.merge.next()) |key| {
            const before = findItem(self.before, key);
            const after = findItem(self.after, key);
            if (sameItem(before, after)) continue;
            const kind: Change.Kind = if (before == null) .added else if (after == null) .removed else .changed;
            return .{ .key = key, .kind = kind, .before = before, .after = after };
        }
        return null;
    }
};

/// The journal of an application's runs: it takes each domain a run may
/// change before the run's first step that changes it, and again after the
/// run's last, keeps the run's steps, and undoes the run whole, or takes
/// back one domain or one item of one, in this session or another. Its
/// memory is fixed at `init`.
///
/// ```zig
/// const HarbourJournal = zui_assist.Journal(App, .{ .application_name = "Harbour" });
/// var journal: HarbourJournal = try .init(gpa);
/// defer journal.deinit(gpa);
///
/// _ = try journal.beginRun(.{ .agent_id = 3, .agent_name = "Claude Code", .what = "Archive the vessels that left in October" });
/// journal.touch(app, .vessels);
/// app.archiveDeparted(.{ .before = october });
/// journal.recordStep(.{ .line = "run archive_departed {\"before\":\"2026-11-01\"}" });
/// const run = journal.endRun(app, .done, now_ns);
///
/// // Later, perhaps in another session, from what was stored:
/// try journal.open(run);
/// _ = try journal.takeBack(app, .{ .item = .{ .domain = .vessels, .key = harbour_light } }, .{});
/// ```
pub fn Journal(comptime App: type, comptime config: JournalConfig) type {
    snapshot.checkJournal(App);
    capacity.checkCapacity("run_bytes", config.run_bytes, 64 * 1024, 1 << 30);
    capacity.checkCapacity("max_run_steps", config.max_run_steps, 1, std.math.maxInt(u16));
    capacity.checkCapacity("max_run_items", config.max_run_items, 1, 1 << 24);
    capacity.checkCapacity("max_schema_entries", config.max_schema_entries, 16, std.math.maxInt(u16));

    return struct {
        const Self = @This();

        /// The struct of pointers `App.zuiJournal` returns.
        pub const Pointers = snapshot.journalPointers(App);
        /// A domain, named as `zuiJournal`'s field names it.
        pub const Domain = std.meta.FieldEnum(Pointers);
        const domain_count = @typeInfo(Pointers).@"struct".fields.len;

        /// What to take back: the run whole, one domain, or one item of one.
        pub const Selection = union(enum) {
            run,
            domain: Domain,
            item: struct { domain: Domain, key: u64 },
        };

        /// How `takeBack` treats what changed since the run, how it calls
        /// inverses, and the wall clock it journals.
        pub const TakeBackOptions = struct {
            /// Takes back what changed since the run too, which the person
            /// confirmed having seen all three values of.
            confirm_changed_since: bool = false,
            compensator: ?Compensator = null,
            started_ns: i64 = 0,
            ended_ns: i64 = 0,
        };

        /// An item, or a domain's whole part when `key` is null, changed
        /// since the run, which was not taken back: as before the run, as
        /// the run left it (null when the run's after halves were left out
        /// or the item did not exist), and as it is now.
        pub const Conflict = struct {
            domain: Domain,
            key: ?u64,
            before: ?[]const u8,
            after: ?[]const u8,
            now: ?[]const u8,
        };

        /// What a taking back did, and what it left.
        pub const TakeBackReport = struct {
            /// The person's run that journaled the taking back, which can be
            /// undone in turn.
            person_run: u64,
            /// That run's bytes, valid until the next `beginRun`.
            person_run_bytes: []const u8 = &.{},
            wholes_restored: u32 = 0,
            items_restored: u32 = 0,
            /// Pieces changed since the run and not taken back, listed by
            /// `conflicts`.
            changed_since: u32 = 0,
            compensated_steps: u32 = 0,
            /// Steps listed as done, which nothing undoes.
            irreversible_steps: u32 = 0,
            /// Domains whose restore refused their bytes, or whose bytes were
            /// past a capacity.
            domains_refused: u32 = 0,
            /// Domains not taken back because the person's run had no room
            /// to take them first.
            domains_left_out: u32 = 0,
            rows_without_room: u32 = 0,
            restore: std.EnumArray(Domain, RestoreReport) = .initFill(.{}),
        };

        /// Who ran the opened run, what, and when.
        pub const RunSummary = struct {
            number: u64,
            outcome: Outcome,
            agent_id: u32,
            agent_name: []const u8,
            what: []const u8,
            started_ns: i64,
            ended_ns: i64,
            undoable: bool,
            /// Its after halves were kept, so what it changed is known
            /// item by item.
            afters_known: bool,
            step_count: u32,
        };

        const Making = struct {
            active: bool = false,
            undoable: bool = true,
            steps: u32 = 0,
            taken: [domain_count]bool = @splat(false),
            befores: [domain_count]?[]const u8 = @splat(null),
        };

        const Opened = struct {
            summary: RunSummary,
            ended: bool = false,
            befores: [domain_count]?[]const u8 = @splat(null),
            afters: [domain_count]?[]const u8 = @splat(null),
            whole_taken_back: [domain_count]bool = @splat(false),
            compensations_undone: bool = false,
            taken_back_count: u32 = 0,
        };

        const TakenBack = struct { domain: Domain, key: u64 };

        making_buffer: []u8,
        making_len: usize = 0,
        reading_buffer: []u8,
        reading_len: usize = 0,
        before_index: []IndexEntry,
        after_index: []IndexEntry,
        now_index: []IndexEntry,
        restore_items: []SnapshotReader.Item,
        taken_back: []TakenBack,
        step_offsets: []u32,
        schema_types: []plain_data.StoredType,
        schema_members: []plain_data.StoredMember,
        schema_shapes: []plain_data.StoredShape,
        conflict_list: [max_conflicts_listed]Conflict = undefined,
        conflict_count: u32 = 0,
        making: Making = .{},
        opened: ?Opened = null,
        diagnostics: JournalDiagnostics = .{},
        /// The number the next run takes; storage sets it past the runs it
        /// keeps.
        next_run_number: u64 = 1,

        /// Reserves every store of the journal from `gpa`; nothing is allocated
        /// after.
        pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Self {
            const making_buffer = try gpa.alloc(u8, config.run_bytes);
            errdefer gpa.free(making_buffer);
            const reading_buffer = try gpa.alloc(u8, config.run_bytes);
            errdefer gpa.free(reading_buffer);
            const before_index = try gpa.alloc(IndexEntry, config.max_run_items);
            errdefer gpa.free(before_index);
            const after_index = try gpa.alloc(IndexEntry, config.max_run_items);
            errdefer gpa.free(after_index);
            const now_index = try gpa.alloc(IndexEntry, config.max_run_items);
            errdefer gpa.free(now_index);
            const restore_items = try gpa.alloc(SnapshotReader.Item, config.max_run_items);
            errdefer gpa.free(restore_items);
            const taken_back = try gpa.alloc(TakenBack, config.max_run_items);
            errdefer gpa.free(taken_back);
            const step_offsets = try gpa.alloc(u32, config.max_run_steps);
            errdefer gpa.free(step_offsets);
            const schema_types = try gpa.alloc(plain_data.StoredType, config.max_schema_entries);
            errdefer gpa.free(schema_types);
            const schema_members = try gpa.alloc(plain_data.StoredMember, config.max_schema_entries);
            errdefer gpa.free(schema_members);
            const schema_shapes = try gpa.alloc(plain_data.StoredShape, config.max_schema_entries);
            return .{
                .making_buffer = making_buffer,
                .reading_buffer = reading_buffer,
                .before_index = before_index,
                .after_index = after_index,
                .now_index = now_index,
                .restore_items = restore_items,
                .taken_back = taken_back,
                .step_offsets = step_offsets,
                .schema_types = schema_types,
                .schema_members = schema_members,
                .schema_shapes = schema_shapes,
            };
        }

        /// Frees what `init` reserved.
        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            gpa.free(self.making_buffer);
            gpa.free(self.reading_buffer);
            gpa.free(self.before_index);
            gpa.free(self.after_index);
            gpa.free(self.now_index);
            gpa.free(self.restore_items);
            gpa.free(self.taken_back);
            gpa.free(self.step_offsets);
            gpa.free(self.schema_types);
            gpa.free(self.schema_members);
            gpa.free(self.schema_shapes);
            self.* = undefined;
        }

        fn domainPointers(app: *App) Pointers {
            return App.zuiJournal(app);
        }

        fn DomainType(comptime domain: Domain) type {
            return @typeInfo(@FieldType(Pointers, @tagName(domain))).pointer.child;
        }

        fn domainNamed(name: []const u8) ?Domain {
            inline for (@typeInfo(Domain).@"enum".fields) |field| {
                if (std.mem.eql(u8, name, field.name)) return @enumFromInt(field.value);
            }
            return null;
        }

        /// Starts a run, and returns its number.
        pub fn beginRun(self: *Self, start: RunStart) error{RunInProgress}!u64 {
            if (self.making.active) return error.RunInProgress;
            const number = self.next_run_number;
            self.next_run_number += 1;
            self.making = .{ .active = true };
            var appender: Appender = .{ .buffer = self.making_buffer[0 .. self.making_buffer.len - end_section_bytes], .len = 0 };
            // run_bytes is at least 64 KiB and every text of RUN is cut to max_text_bytes, so the header and RUN always fit.
            writeRunHeader(&appender, number, start) catch unreachable;
            self.making_len = appender.len;
            return number;
        }

        fn writeRunHeader(appender: *Appender, number: u64, start: RunStart) error{NoRoom}!void {
            try appender.bytes(magic);
            try appender.int(u16, format_version);
            try appender.bytes(&[_]u8{0} ** 6);
            const section = try appender.beginSection(.run);
            try appender.int(u64, number);
            try appender.int(i64, start.started_ns);
            try appender.int(i64, 0);
            try appender.int(u8, @intFromEnum(Outcome.cut_short));
            try appender.int(u8, 1);
            try appender.int(u32, start.agent_id);
            try appender.string(start.agent_name, max_text_bytes);
            try appender.string(config.application_name, max_text_bytes);
            try appender.string(config.application_version, max_text_bytes);
            try appender.string(start.what, max_text_bytes);
            try appender.endSection(section);
        }

        fn sectionAppender(self: *Self) Appender {
            return .{ .buffer = self.making_buffer[0 .. self.making_buffer.len - end_section_bytes], .len = self.making_len };
        }

        /// Takes `domain` before the first step of the running run that may
        /// change it; again in the same run, it does nothing. A domain
        /// whose state does not fit leaves the run one that cannot be
        /// undone, which `JournalDiagnostics` counts.
        pub fn touch(self: *Self, app: *App, domain: Domain) void {
            const index = @intFromEnum(domain);
            if (!self.making.active or self.making.taken[index]) return;
            self.making.taken[index] = true;
            if (!self.making.undoable) return;
            self.making.befores[index] = self.writeHalf(app, domain, .domain_before) catch {
                self.makeNotUndoable();
                return;
            };
        }

        fn makeNotUndoable(self: *Self) void {
            if (!self.making.undoable) return;
            self.making.undoable = false;
            self.diagnostics.runs_not_undoable += 1;
        }

        /// The bytes taking `domain` now would need, which a runner
        /// compares with `run_bytes` before a run starts.
        pub fn measure(self: *const Self, app: *App, domain: Domain) usize {
            _ = self;
            var writer: SnapshotWriter = .counter();
            switch (domain) {
                inline else => |known| snapshot.take(DomainType(known), @field(domainPointers(app), @tagName(known)), &writer) catch {},
            }
            return section_header_bytes + 2 + @tagName(domain).len + 1 + 8 + writer.written() + 7;
        }

        fn writeHalf(self: *Self, app: *App, domain: Domain, tag: Tag) error{NoRoom}![]const u8 {
            var appender = self.sectionAppender();
            const section = try appender.beginSection(tag);
            try appender.string(@tagName(domain), max_text_bytes);
            if (tag == .domain_before) try appender.int(u8, @intFromBool(self.isKeyed(domain)));
            const length_at = appender.len;
            try appender.int(u64, 0);
            var writer = SnapshotWriter.into(appender.buffer, appender.len) catch return error.NoRoom;
            switch (domain) {
                inline else => |known| snapshot.take(DomainType(known), @field(domainPointers(app), @tagName(known)), &writer) catch return error.NoRoom,
            }
            std.mem.writeInt(u64, appender.buffer[length_at..][0..8], writer.written(), .little);
            appender.len = writer.end;
            try appender.endSection(section);
            self.making_len = appender.len;
            return self.making_buffer[length_at + 8 ..][0..writer.written()];
        }

        fn isKeyed(_: *const Self, domain: Domain) bool {
            return switch (domain) {
                inline else => |known| comptime snapshot.hasOwnPair(DomainType(known)) or snapshot.itemsField(DomainType(known)) != null,
            };
        }

        /// Records a step of the running run, in order.
        pub fn recordStep(self: *Self, step: Step) void {
            if (!self.making.active) return;
            if (self.making.steps == config.max_run_steps) return self.leaveStepOut(step);
            var appender = self.sectionAppender();
            writeStep(&appender, self.making.steps, step) catch return self.leaveStepOut(step);
            self.making_len = appender.len;
            self.making.steps += 1;
        }

        fn leaveStepOut(self: *Self, step: Step) void {
            self.diagnostics.steps_left_out += 1;
            if (step.effect == .compensable) self.makeNotUndoable();
        }

        fn writeStep(appender: *Appender, index: u32, step: Step) error{NoRoom}!void {
            const section = try appender.beginSection(.step);
            try appender.int(u32, index);
            try appender.int(u64, step.frame);
            try appender.int(u8, @intFromEnum(step.effect));
            try appender.int(u8, @intFromBool(step.confirmed));
            try appender.string(step.line, max_text_bytes);
            if (step.effect == .compensable) {
                const compensation = step.effect.compensable;
                try appender.string(compensation.action, max_text_bytes);
                try appender.string(compensation.inverse, max_text_bytes);
                try appender.string(compensation.parameters, std.math.maxInt(u16));
            }
            try appender.endSection(section);
        }

        /// Ends the running run: takes every domain it took before again,
        /// and returns the run's bytes, which storage keeps and `open`
        /// reads back, valid until the next `beginRun`.
        pub fn endRun(self: *Self, app: *App, outcome: Outcome, ended_ns: i64) []const u8 {
            if (!self.making.active) return &.{};
            if (self.making.undoable) {
                for (self.making.taken, 0..) |taken, index| {
                    if (!taken) continue;
                    _ = self.writeHalf(app, @enumFromInt(index), .domain_after) catch {
                        self.diagnostics.afters_left_out += 1;
                    };
                }
            }
            var appender: Appender = .{ .buffer = self.making_buffer, .len = self.making_len };
            // beginRun and every section after it leave end_section_bytes free for END.
            const end = appender.beginSection(.end) catch unreachable;
            appender.endSection(end) catch unreachable;
            self.making_len = appender.len;
            const run = self.making_buffer[file_header_bytes + section_header_bytes ..];
            std.mem.writeInt(i64, run[run_end_offset..][0..8], ended_ns, .little);
            run[run_outcome_offset] = @intFromEnum(outcome);
            run[run_undoable_offset] = @intFromBool(self.making.undoable);
            self.making.active = false;
            return self.making_buffer[0..self.making_len];
        }

        /// Whether the running run can still be undone.
        pub fn runIsUndoable(self: *const Self) bool {
            return self.making.active and self.making.undoable;
        }

        /// Reads a run back, from this session or one before it, for
        /// `changes`, `steps` and `takeBack`.
        pub fn open(self: *Self, bytes: []const u8) OpenError!void {
            self.opened = null;
            if (bytes.len > self.reading_buffer.len) return error.TooLarge;
            @memcpy(self.reading_buffer[0..bytes.len], bytes);
            self.reading_len = bytes.len;
            self.opened = try self.parseOpened();
        }

        fn parseOpened(self: *Self) OpenError!Opened {
            const bytes = self.reading_buffer[0..self.reading_len];
            if (bytes.len < file_header_bytes or !std.mem.eql(u8, bytes[0..magic.len], magic)) return error.NotAJournal;
            if (std.mem.readInt(u16, bytes[8..10], .little) != format_version) return error.UnsupportedVersion;
            var opened: Opened = .{ .summary = undefined };
            var saw_run = false;
            var position: usize = file_header_bytes;
            while (position < bytes.len) {
                if (bytes.len - position < section_header_bytes) return error.Corrupt;
                const tag_bytes = bytes[position..][0..4];
                const length = std.mem.readInt(u64, bytes[position + 8 ..][0..8], .little);
                const payload_start = position + section_header_bytes;
                if (length > bytes.len - payload_start) return error.Corrupt;
                const payload = bytes[payload_start..][0..@intCast(length)];
                const next = std.mem.alignForward(usize, payload_start + payload.len, 8);
                if (next > bytes.len) return error.Corrupt;
                if (Tag.of(tag_bytes)) |tag| switch (tag) {
                    .run => {
                        if (saw_run) return error.Corrupt;
                        opened.summary = try parseRun(payload);
                        saw_run = true;
                    },
                    .step => {
                        _ = try parseStep(payload);
                        if (opened.summary.step_count < self.step_offsets.len and saw_run) {
                            self.step_offsets[opened.summary.step_count] = @intCast(payload_start);
                            opened.summary.step_count += 1;
                        }
                    },
                    .domain_before, .domain_after => {
                        var reader: plain_data.ByteReader = .{ .bytes = payload };
                        const domain = domainNamed(try reader.string());
                        if (tag == .domain_before) _ = try reader.int(u8);
                        const half = try reader.takeLength(try reader.int(u64));
                        _ = try Half.parse(half);
                        if (domain) |known| {
                            const halves = if (tag == .domain_before) &opened.befores else &opened.afters;
                            if (halves[@intFromEnum(known)] != null) return error.Corrupt;
                            halves[@intFromEnum(known)] = half;
                        }
                    },
                    .back => try self.applyBack(&opened, payload),
                    .end => opened.ended = true,
                };
                position = next;
            }
            if (!saw_run) return error.Corrupt;
            if (!opened.ended) opened.afters = @splat(null);
            opened.summary.afters_known = opened.ended;
            for (opened.befores, opened.afters) |before, after| {
                if (before != null and after == null) opened.summary.afters_known = false;
            }
            return opened;
        }

        fn parseRun(payload: []const u8) OpenError!RunSummary {
            var reader: plain_data.ByteReader = .{ .bytes = payload };
            var summary: RunSummary = undefined;
            summary.number = try reader.int(u64);
            summary.started_ns = try reader.int(i64);
            summary.ended_ns = try reader.int(i64);
            const outcome = try reader.int(u8);
            if (outcome > @intFromEnum(Outcome.cut_short)) return error.Corrupt;
            summary.outcome = @enumFromInt(outcome);
            summary.undoable = try reader.int(u8) != 0;
            summary.agent_id = try reader.int(u32);
            summary.agent_name = try reader.string();
            _ = try reader.string();
            _ = try reader.string();
            summary.what = try reader.string();
            summary.afters_known = false;
            summary.step_count = 0;
            return summary;
        }

        fn parseStep(payload: []const u8) OpenError!RecordedStep {
            var reader: plain_data.ByteReader = .{ .bytes = payload };
            const index = try reader.int(u32);
            var step: Step = .{ .frame = try reader.int(u64), .line = undefined };
            const effect = try reader.int(u8);
            step.confirmed = try reader.int(u8) != 0;
            step.line = try reader.string();
            step.effect = switch (effect) {
                0 => .reversible,
                1 => .{ .compensable = .{ .action = try reader.string(), .inverse = try reader.string(), .parameters = try reader.string() } },
                2 => .irreversible,
                else => return error.Corrupt,
            };
            return .{ .index = index, .step = step };
        }

        fn applyBack(self: *Self, opened: *Opened, payload: []const u8) OpenError!void {
            var reader: plain_data.ByteReader = .{ .bytes = payload };
            _ = try reader.int(i64);
            const name = try reader.string();
            const count = try reader.int(u32);
            if (name.len == 0) {
                opened.compensations_undone = true;
                return;
            }
            const domain = domainNamed(name) orelse return;
            if (count == 0) opened.whole_taken_back[@intFromEnum(domain)] = true;
            for (0..count) |_| {
                const key = try reader.int(u64);
                if (opened.taken_back_count == self.taken_back.len) continue;
                self.taken_back[opened.taken_back_count] = .{ .domain = domain, .key = key };
                opened.taken_back_count += 1;
            }
        }

        /// The opened run, with what the taking back since added, for
        /// storage to keep in place of what it opened.
        pub fn openedBytes(self: *const Self) []const u8 {
            return self.reading_buffer[0..self.reading_len];
        }

        /// The run `open` read back, or null before one is.
        pub fn openedRun(self: *const Self) ?RunSummary {
            const opened = self.opened orelse return null;
            return opened.summary;
        }

        /// The opened run's steps, in the order they ran.
        pub fn steps(self: *const Self) StepIterator {
            const count = if (self.opened) |opened| opened.summary.step_count else 0;
            return .{ .journal = self, .count = count };
        }

        /// Walks the opened run's steps.
        pub const StepIterator = struct {
            journal: *const Self,
            count: u32,
            at: u32 = 0,

            /// The next step, or null after the last.
            pub fn next(self: *StepIterator) ?RecordedStep {
                if (self.at == self.count) return null;
                defer self.at += 1;
                return self.journal.stepAt(self.at);
            }
        };

        fn stepAt(self: *const Self, index: u32) RecordedStep {
            const payload_start = self.step_offsets[index];
            const length = std.mem.readInt(u64, self.reading_buffer[payload_start - 8 ..][0..8], .little);
            // open validated every STEP it kept.
            return parseStep(self.reading_buffer[payload_start..][0..@intCast(length)]) catch unreachable;
        }

        /// Why `changes` could not compare a domain's halves: no run is
        /// open, a half is not what its snapshot writes, or a half holds more
        /// than `max_run_items` items.
        pub const ChangesError = error{ NoRunOpen, Corrupt, TooManyItems };

        /// What the opened run changed in `domain`, item by item; null when
        /// its after halves were left out, so that is not known.
        pub fn changes(self: *Self, domain: Domain) ChangesError!?ChangeIterator {
            const opened = self.opened orelse return error.NoRunOpen;
            const before_bytes = opened.befores[@intFromEnum(domain)] orelse return .{
                .before_whole = &.{},
                .after_whole = &.{},
                .before = &.{},
                .after = &.{},
                .merge = .{ .left = &.{}, .right = &.{} },
            };
            const after_bytes = opened.afters[@intFromEnum(domain)] orelse return null;
            const before = try Half.parse(before_bytes);
            const after = try Half.parse(after_bytes);
            const before_index = try self.indexOf(before, self.before_index);
            const after_index = try self.indexOf(after, self.after_index);
            return .{
                .before_whole = before.whole,
                .after_whole = after.whole,
                .before = before_index,
                .after = after_index,
                .merge = .{ .left = before_index, .right = after_index },
            };
        }

        fn indexOf(self: *Self, half: Half, out: []IndexEntry) IndexError![]IndexEntry {
            return buildIndex(half, out) catch |err| {
                if (err == error.TooManyItems) self.diagnostics.items_past_capacity += 1;
                return err;
            };
        }

        /// The pieces the last `takeBack` found changed since the run and
        /// did not take back, each with all three values.
        pub fn conflicts(self: *const Self) []const Conflict {
            return self.conflict_list[0..@min(self.conflict_count, max_conflicts_listed)];
        }

        /// Undoes the opened run whole, or takes back one domain or one item
        /// of one. An item still as the run left it gets its value from
        /// before the run; one changed since is listed by `conflicts` and
        /// taken back only with `confirm_changed_since`. Undoing the run
        /// whole first calls its compensable steps' inverses, newest first.
        /// What it does is journaled as a run of the person's, whose bytes
        /// the report holds, so it can be undone in turn.
        pub fn takeBack(self: *Self, app: *App, selection: Selection, options: TakeBackOptions) TakeBackError!TakeBackReport {
            const opened: *Opened = if (self.opened) |*known| known else return error.NoRunOpen;
            if (self.making.active) return error.RunInProgress;
            if (!opened.summary.undoable) return error.NotUndoable;
            const undoes_steps = selection == .run and !opened.compensations_undone;
            if (undoes_steps and options.compensator == null) {
                var all_steps = self.steps();
                while (all_steps.next()) |recorded| {
                    if (recorded.step.effect == .compensable) return error.NeedsCompensator;
                }
            }

            var what_buffer: [64]u8 = undefined;
            const what = std.fmt.bufPrint(&what_buffer, "Take back run {d}", .{opened.summary.number}) catch unreachable;
            var report: TakeBackReport = .{ .person_run = self.beginRun(.{
                .agent_id = person_agent_id,
                .agent_name = "",
                .what = what,
                .started_ns = options.started_ns,
            }) catch unreachable };
            self.conflict_count = 0;

            for (0..domain_count) |index| {
                if (opened.befores[index] != null and isSelected(selection, @enumFromInt(index))) self.touch(app, @enumFromInt(index));
            }

            if (selection == .run) {
                var all_steps = self.steps();
                while (all_steps.next()) |recorded| {
                    if (recorded.step.effect == .irreversible) report.irreversible_steps += 1;
                }
            }
            if (undoes_steps) {
                var index = opened.summary.step_count;
                while (index > 0) {
                    index -= 1;
                    const recorded = self.stepAt(index);
                    const compensation = switch (recorded.step.effect) {
                        .compensable => |compensation| compensation,
                        .reversible, .irreversible => continue,
                    };
                    options.compensator.?.compensate(compensation);
                    self.recordStep(.{
                        .line = recorded.step.line,
                        .effect = .{ .compensable = .{ .action = compensation.inverse, .inverse = compensation.action, .parameters = compensation.parameters } },
                        .confirmed = true,
                    });
                    report.compensated_steps += 1;
                }
                self.recordCompensationsUndone(opened, options.started_ns);
            }

            switch (selection) {
                .run => for (0..domain_count) |index| self.takeBackDomain(app, opened, @enumFromInt(index), null, options, &report),
                .domain => |domain| self.takeBackDomain(app, opened, domain, null, options, &report),
                .item => |item| self.takeBackDomain(app, opened, item.domain, item.key, options, &report),
            }
            report.person_run_bytes = self.endRun(app, .done, options.ended_ns);
            return report;
        }

        fn isSelected(selection: Selection, domain: Domain) bool {
            return switch (selection) {
                .run => true,
                .domain => |selected| selected == domain,
                .item => |item| item.domain == domain,
            };
        }

        fn isTakenBack(self: *const Self, opened: *const Opened, domain: Domain, key: u64) bool {
            for (self.taken_back[0..opened.taken_back_count]) |taken| {
                if (taken.domain == domain and taken.key == key) return true;
            }
            return false;
        }

        fn noteConflict(self: *Self, conflict: Conflict, report: *TakeBackReport) void {
            report.changed_since += 1;
            if (self.conflict_count < max_conflicts_listed) self.conflict_list[self.conflict_count] = conflict;
            self.conflict_count += 1;
        }

        fn takeBackDomain(self: *Self, app: *App, opened: *Opened, domain: Domain, only_key: ?u64, options: TakeBackOptions, report: *TakeBackReport) void {
            const index = @intFromEnum(domain);
            const before_bytes = opened.befores[index] orelse return;
            if (opened.whole_taken_back[index]) return;
            const now_bytes = self.making.befores[index] orelse {
                report.domains_left_out += 1;
                return;
            };
            const before = Half.parse(before_bytes) catch return self.refuse(report);
            const now = Half.parse(now_bytes) catch return self.refuse(report);
            const after: ?Half = if (opened.afters[index]) |bytes| Half.parse(bytes) catch return self.refuse(report) else null;
            const before_index = self.indexOf(before, self.before_index) catch return self.refuse(report);
            const now_index = self.indexOf(now, self.now_index) catch return self.refuse(report);
            const after_index: ?[]IndexEntry = if (after) |known| self.indexOf(known, self.after_index) catch return self.refuse(report) else null;

            const confirm = options.confirm_changed_since;
            const conflicts_before = report.changed_since;
            var whole: ?[]const u8 = null;
            var restoring: usize = 0;
            if (only_key) |key| {
                self.decideItem(opened, domain, key, before_index, after_index, now_index, confirm, &restoring, report);
            } else {
                const changed_by_run = if (after) |known| !std.mem.eql(u8, before.whole, known.whole) else true;
                if (changed_by_run and !std.mem.eql(u8, now.whole, before.whole)) {
                    const as_run_left_it = if (after) |known| std.mem.eql(u8, now.whole, known.whole) else false;
                    if (as_run_left_it or confirm) {
                        whole = before.whole;
                    } else self.noteConflict(.{ .domain = domain, .key = null, .before = before.whole, .after = if (after) |known| known.whole else null, .now = now.whole }, report);
                }
                var merge: KeyMerge = .{ .left = before_index, .right = after_index orelse now_index };
                while (merge.next()) |key| self.decideItem(opened, domain, key, before_index, after_index, now_index, confirm, &restoring, report);
            }
            if (whole == null and restoring == 0) return;

            var reader: SnapshotReader = .{ .whole_bytes = whole, .restore_items = self.restore_items[0..restoring] };
            var tables: plain_data.Tables = .{ .types = self.schema_types, .members = self.schema_members, .shapes = self.schema_shapes };
            const plain: snapshot.PlainRestore = .{
                .tables = &tables,
                .schema_source = before.whole,
                .report = report.restore.getPtr(domain),
                .rows_without_room = &report.rows_without_room,
            };
            const restored = switch (domain) {
                inline else => |known| snapshot.restore(DomainType(known), @field(domainPointers(app), @tagName(known)), &reader, plain),
            };
            restored catch |err| {
                if (err == error.SchemaTooLarge) self.diagnostics.schemas_past_capacity += 1;
                return self.refuse(report);
            };
            if (whole != null) report.wholes_restored += 1;
            report.items_restored += @intCast(restoring);
            const whole_domain = only_key == null and report.changed_since == conflicts_before;
            self.recordBackOfItems(opened, options.started_ns, domain, if (whole_domain) &.{} else self.restore_items[0..restoring]);
            if (whole_domain) opened.whole_taken_back[index] = true;
        }

        fn refuse(self: *Self, report: *TakeBackReport) void {
            report.domains_refused += 1;
            self.diagnostics.restores_refused += 1;
        }

        fn decideItem(
            self: *Self,
            opened: *const Opened,
            domain: Domain,
            key: u64,
            before_index: []const IndexEntry,
            after_index: ?[]const IndexEntry,
            now_index: []const IndexEntry,
            confirm: bool,
            restoring: *usize,
            report: *TakeBackReport,
        ) void {
            if (self.isTakenBack(opened, domain, key)) return;
            const before = findItem(before_index, key);
            const now = findItem(now_index, key);
            const after: ?[]const u8 = if (after_index) |known| findItem(known, key) else null;
            if (after_index != null and sameItem(before, after)) return;
            if (sameItem(now, before)) return;
            const as_run_left_it = after_index != null and sameItem(now, after);
            if (!as_run_left_it and !confirm) {
                return self.noteConflict(.{ .domain = domain, .key = key, .before = before, .after = after, .now = now }, report);
            }
            if (restoring.* == self.restore_items.len) {
                self.diagnostics.items_past_capacity += 1;
                return;
            }
            self.restore_items[restoring.*] = .{ .key = key, .bytes = before };
            restoring.* += 1;
        }

        fn recordBackOfItems(self: *Self, opened: *Opened, wall_clock_ns: i64, domain: Domain, items: []const SnapshotReader.Item) void {
            var appender: Appender = .{ .buffer = self.reading_buffer, .len = self.reading_len };
            writeBack(&appender, wall_clock_ns, @tagName(domain), items) catch {
                self.diagnostics.takings_back_unrecorded += 1;
                return;
            };
            self.reading_len = appender.len;
            for (items) |item| {
                if (opened.taken_back_count == self.taken_back.len) break;
                self.taken_back[opened.taken_back_count] = .{ .domain = domain, .key = item.key };
                opened.taken_back_count += 1;
            }
        }

        fn recordCompensationsUndone(self: *Self, opened: *Opened, wall_clock_ns: i64) void {
            var appender: Appender = .{ .buffer = self.reading_buffer, .len = self.reading_len };
            writeBack(&appender, wall_clock_ns, "", &.{}) catch {
                self.diagnostics.takings_back_unrecorded += 1;
                return;
            };
            self.reading_len = appender.len;
            opened.compensations_undone = true;
        }

        fn writeBack(appender: *Appender, wall_clock_ns: i64, name: []const u8, items: []const SnapshotReader.Item) error{NoRoom}!void {
            const section = try appender.beginSection(.back);
            try appender.int(i64, wall_clock_ns);
            try appender.string(name, max_text_bytes);
            try appender.int(u32, @intCast(items.len));
            for (items) |item| try appender.int(u64, item.key);
            try appender.endSection(section);
        }
    };
}
