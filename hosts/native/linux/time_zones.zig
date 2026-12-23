const std = @import("std");
const zui = @import("zui");

/// The system's database of time zones, a directory of TZif files.
pub const Database = struct {
    directory: []const u8 = default_directory,
    /// A link to the system's zone in the database, or a copy of its file.
    system_zone_path: []const u8 = "/etc/localtime",
    /// `TZ`, which wins over `system_zone_path` where it names a zone.
    zone_variable: ?[]const u8 = null,

    const default_directory = "/usr/share/zoneinfo";

    pub fn ofProcess() Database {
        const directory = variable("TZDIR") orelse "";
        return .{
            .directory = if (directory.len > 0) directory else default_directory,
            .zone_variable = variable("TZ"),
        };
    }

    fn variable(name: [*:0]const u8) ?[]const u8 {
        return if (std.c.getenv(name)) |value| std.mem.span(value) else null;
    }

    /// As the C library reads `TZ`: empty is UTC, and a leading `:` is passed over.
    fn zoneOfVariable(database: *const Database) ?[]const u8 {
        const value = database.zone_variable orelse return null;
        if (value.len == 0) return "UTC";
        const name = if (value[0] == ':') value[1..] else value;
        return if (zui.isTimeZoneName(name)) name else null;
    }
};

/// Reads zones from the database's files, each on a task of its own, and
/// publishes each on the thread that polls. Must not move while a read is open.
pub const TimeZones = struct {
    database: Database = .{},
    reads: [read_capacity]Read = @splat(.{}),

    /// Zones read at once; another is `Busy`.
    pub const read_capacity = 4;
    /// The largest file of the database's 2025b release is 3.8 KiB.
    pub const file_capacity = 8 * 1024;

    const Read = struct {
        task: ?std.Io.Future(void) = null,
        finished: std.atomic.Value(bool) = .init(false),
        request: zui.ServiceRequest = undefined,
        sink: zui.ServiceSink = undefined,
        asked_name: ZoneName = .{},
        zone: ?Zone = null,
        file: [file_capacity]u8 = undefined,

        const Zone = struct { name: ZoneName, coordinates: ?[2]f32, file_len: usize };

        fn run(self: *Read, io: std.Io, database: *const Database, waker: zui.Waker) void {
            self.zone = self.readZone(io, database) catch null;
            self.finished.store(true, .release);
            waker.wake();
        }

        fn readZone(self: *Read, io: std.Io, database: *const Database) !Zone {
            var directory = try std.Io.Dir.cwd().openDir(io, database.directory, .{});
            defer directory.close(io);
            const asked = self.asked_name.slice();
            const named = if (asked.len > 0) asked else database.zoneOfVariable();
            const name: ZoneName, const file = if (named) |zone_name|
                .{ .of(zone_name), try directory.readFile(io, zone_name, &self.file) }
            else
                .{ systemZoneName(io, database.system_zone_path), try std.Io.Dir.cwd().readFile(io, database.system_zone_path, &self.file) };
            const may_be_cut = file.len == self.file.len;
            if (may_be_cut or !std.mem.startsWith(u8, file, "TZif")) return error.NotATimeZone;
            return .{ .name = name, .coordinates = placeOf(io, directory, name.slice()), .file_len = file.len };
        }

        fn answer(self: *const Read) zui.ServiceAnswer {
            return .{ .request = self.request, .outcome = if (self.zone) |*zone| .{ .time_zone = .{
                .name = zone.name.slice(),
                .coordinates = zone.coordinates,
                .tzif = self.file[0..zone.file_len],
            } } else .{ .failed = .unavailable } };
        }
    };

    pub fn start(self: *TimeZones, io: std.Io, request: zui.ServiceRequest, name: []const u8, sink: zui.ServiceSink, waker: zui.Waker) zui.ServiceError!void {
        if (name.len > 0 and !zui.isTimeZoneName(name)) return error.InvalidTimeZone;
        const free = for (&self.reads) |*read| {
            if (read.task == null) break read;
        } else return error.Busy;
        free.request = request;
        free.sink = sink;
        free.asked_name = .of(name);
        free.zone = null;
        free.finished = .init(false);
        free.task = io.async(Read.run, .{ free, io, &self.database, waker });
    }

    pub fn publishPending(self: *TimeZones, io: std.Io, waker: zui.Waker) void {
        for (&self.reads) |*read| {
            const task = if (read.task) |*task| task else continue;
            if (!read.finished.load(.acquire)) continue;
            task.await(io);
            const answered = read.answer();
            waker.wakeIf(read.sink.publish(&answered));
            read.task = null;
        }
    }

    /// Leaves open reads unanswered.
    pub fn close(self: *TimeZones, io: std.Io) void {
        for (&self.reads) |*read| if (read.task) |*task| {
            task.cancel(io);
            read.task = null;
        };
    }
};

const ZoneName = struct {
    bytes: [zui.longest_time_zone_name]u8 = undefined,
    len: usize = 0,

    fn of(name: []const u8) ZoneName {
        var kept: ZoneName = .{ .len = name.len };
        @memcpy(kept.bytes[0..name.len], name);
        return kept;
    }

    fn slice(name: *const ZoneName) []const u8 {
        return name.bytes[0..name.len];
    }
};

/// Empty where the system keeps a copy of its zone's file, which has no name.
fn systemZoneName(io: std.Io, path: []const u8) ZoneName {
    var target_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const target_len = std.Io.Dir.cwd().readLink(io, path, &target_buffer) catch return .{};
    const target = target_buffer[0..target_len];
    const database_directory = "zoneinfo/";
    const start = std.mem.lastIndexOf(u8, target, database_directory) orelse return .{};
    const name = target[start + database_directory.len ..];
    return if (zui.isTimeZoneName(name)) .of(name) else .{};
}

/// `zone1970.tab` has one row for the zones alike since 1970, and `zone.tab`
/// one for each country's.
fn placeOf(io: std.Io, directory: std.Io.Dir, name: []const u8) ?[2]f32 {
    if (name.len == 0) return null;
    for ([_][]const u8{ "zone1970.tab", "zone.tab" }) |table| {
        if (placeInTable(io, directory, table, name) catch null) |place| return place;
    }
    return null;
}

fn placeInTable(io: std.Io, directory: std.Io.Dir, table: []const u8, name: []const u8) !?[2]f32 {
    var file = try directory.openFile(io, table, .{});
    defer file.close(io);
    var buffer: [4096]u8 = undefined;
    var reader = file.reader(io, &buffer);
    while (try reader.interface.takeDelimiter('\n')) |line| {
        if (std.mem.startsWith(u8, line, "#")) continue;
        var columns = std.mem.splitScalar(u8, line, '\t');
        _ = columns.next();
        const coordinates = columns.next() orelse continue;
        if (std.mem.eql(u8, columns.next() orelse continue, name)) return parseCoordinates(coordinates);
    }
    return null;
}

/// ISO 6709 without fractions: "+4852+00220" or "+404251-0740023".
fn parseCoordinates(text: []const u8) ?[2]f32 {
    if (text.len == 0) return null;
    const longitude_start = std.mem.indexOfAnyPos(u8, text, 1, "+-") orelse return null;
    return .{
        parseAngle(text[0..longitude_start], 2) orelse return null,
        parseAngle(text[longitude_start..], 3) orelse return null,
    };
}

fn parseAngle(text: []const u8, degree_digits: usize) ?f32 {
    const digits = text[1..];
    if (digits.len != degree_digits + 2 and digits.len != degree_digits + 4) return null;
    for (digits) |digit| if (!std.ascii.isDigit(digit)) return null;
    const degrees = std.fmt.parseInt(u16, digits[0..degree_digits], 10) catch return null;
    const minutes = std.fmt.parseInt(u16, digits[degree_digits..][0..2], 10) catch return null;
    const seconds = if (digits.len == degree_digits + 4) std.fmt.parseInt(u16, digits[degree_digits + 2 ..], 10) catch return null else 0;
    const angle = @as(f32, @floatFromInt(degrees)) + (@as(f32, @floatFromInt(minutes)) + @as(f32, @floatFromInt(seconds)) / 60) / 60;
    return switch (text[0]) {
        '+' => angle,
        '-' => -angle,
        else => null,
    };
}

const testing = std.testing;

const RecordedZones = struct {
    replies: [TimeZones.read_capacity]zui.ServiceReply(4096) = undefined,
    count: usize = 0,

    pub fn publish(self: *RecordedZones, reply: zui.ServiceReply(4096)) zui.Wake {
        self.replies[self.count] = reply;
        self.count += 1;
        return .needed;
    }

    fn replyTo(self: *const RecordedZones, request: zui.ServiceRequest) !*const zui.ServiceReply(4096) {
        for (self.replies[0..self.count]) |*reply| if (reply.request == request) return reply;
        return error.NotAnswered;
    }
};

const TemporaryDatabase = struct {
    temporary: std.testing.TmpDir,
    directory_buffer: [128]u8 = undefined,
    link_buffer: [128]u8 = undefined,
    zones: TimeZones = .{},
    recorded: RecordedZones = .{},
    wakes: std.atomic.Value(u32) = .init(0),

    const table = "# country\tcoordinates\tzone\n" ++
        "FR,MC\t+4852+00220\tEurope/Paris\n" ++
        "US\t+404251-0740023\tAmerica/New_York\tEastern (most areas)\n";

    fn init(self: *TemporaryDatabase) !void {
        const io = testing.io;
        self.* = .{ .temporary = std.testing.tmpDir(.{}) };
        const directory = self.temporary.dir;
        try directory.createDir(io, "zoneinfo", .default_dir);
        try directory.createDir(io, "zoneinfo/Europe", .default_dir);
        try directory.createDir(io, "zoneinfo/America", .default_dir);
        try directory.writeFile(io, .{ .sub_path = "zoneinfo/Europe/Paris", .data = "TZif paris" });
        try directory.writeFile(io, .{ .sub_path = "zoneinfo/America/New_York", .data = "TZif new york" });
        try directory.writeFile(io, .{ .sub_path = "zoneinfo/UTC", .data = "TZif utc" });
        try directory.writeFile(io, .{ .sub_path = "zoneinfo/leapseconds", .data = "# not a zone" });
        try directory.writeFile(io, .{ .sub_path = "zoneinfo/zone1970.tab", .data = table });
        try directory.writeFile(io, .{ .sub_path = "zoneinfo/TooLong", .data = "TZif" ++ "." ** TimeZones.file_capacity });
        try directory.writeFile(io, .{ .sub_path = "secret", .data = "TZif secret" });
        try directory.symLink(io, "zoneinfo/Europe/Paris", "localtime", .{});
        self.zones.database = .{
            .directory = try std.fmt.bufPrint(&self.directory_buffer, ".zig-cache/tmp/{s}/zoneinfo", .{&self.temporary.sub_path}),
            .system_zone_path = try std.fmt.bufPrint(&self.link_buffer, ".zig-cache/tmp/{s}/localtime", .{&self.temporary.sub_path}),
        };
    }

    fn deinit(self: *TemporaryDatabase) void {
        self.zones.close(testing.io);
        self.temporary.cleanup();
    }

    fn waker(self: *TemporaryDatabase) zui.Waker {
        return .{ .context = self, .wakeFn = countWake };
    }

    fn countWake(context: *anyopaque) void {
        const self: *TemporaryDatabase = @ptrCast(@alignCast(context));
        _ = self.wakes.fetchAdd(1, .release);
    }

    fn read(self: *TemporaryDatabase, request: zui.ServiceRequest, name: []const u8) zui.ServiceError!void {
        return self.zones.start(testing.io, request, name, .of(&self.recorded), self.waker());
    }

    fn awaitAnswers(self: *TemporaryDatabase, count: usize) !void {
        const longest_polls = 2000;
        for (0..longest_polls) |_| {
            self.zones.publishPending(testing.io, self.waker());
            if (self.recorded.count == count) return;
            try testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        return error.NotAnswered;
    }

    fn answerTo(self: *TemporaryDatabase, name: []const u8) !*const zui.ServiceReply(4096) {
        self.recorded.count = 0;
        try self.read(.of("zone"), name);
        try self.awaitAnswers(1);
        return self.recorded.replyTo(.of("zone"));
    }
};

test "a named zone is answered with its file and its place, each to its own request, and waking for it" {
    var database: TemporaryDatabase = undefined;
    try database.init();
    defer database.deinit();
    try database.read(.of("here"), "Europe/Paris");
    try database.read(.of("there"), "America/New_York");
    try database.awaitAnswers(2);
    try testing.expect(database.wakes.load(.acquire) >= 2);
    const here = (try database.recorded.replyTo(.of("here"))).timeZone().?;
    try testing.expectEqualStrings("Europe/Paris", here.name);
    try testing.expectEqualStrings("TZif paris", here.tzif);
    try testing.expectApproxEqAbs(48.0 + 52.0 / 60.0, here.coordinates.?[0], 0.001);
    try testing.expectApproxEqAbs(2.0 + 20.0 / 60.0, here.coordinates.?[1], 0.001);
    const there = (try database.recorded.replyTo(.of("there"))).timeZone().?;
    try testing.expectEqualStrings("TZif new york", there.tzif);
    try testing.expectApproxEqAbs(-(74.0 + 23.0 / 3600.0), there.coordinates.?[1], 0.001);
}

test "the system's zone is the one its link names, or TZ's where it names one, or a copied file without a name" {
    var database: TemporaryDatabase = undefined;
    try database.init();
    defer database.deinit();
    try testing.expectEqualStrings("Europe/Paris", (try database.answerTo("")).timeZone().?.name);
    for ([_][2][]const u8{ .{ ":America/New_York", "America/New_York" }, .{ "", "UTC" }, .{ "EST5EDT,M3.2.0,M11.1.0", "Europe/Paris" } }) |variable_and_zone| {
        database.zones.database.zone_variable = variable_and_zone[0];
        try testing.expectEqualStrings(variable_and_zone[1], (try database.answerTo("")).timeZone().?.name);
    }
    database.zones.database.zone_variable = null;
    try database.temporary.dir.deleteFile(testing.io, "localtime");
    try testing.expectEqual(.failed, (try database.answerTo("")).kind);
    try database.temporary.dir.writeFile(testing.io, .{ .sub_path = "localtime", .data = "TZif copied" });
    const copied = (try database.answerTo("")).timeZone().?;
    try testing.expectEqualStrings("", copied.name);
    try testing.expectEqualStrings("TZif copied", copied.tzif);
    try testing.expectEqual(null, copied.coordinates);
}

test "a name that leaves the database's directory is refused, and one that names no zone in it is answered as failed" {
    var database: TemporaryDatabase = undefined;
    try database.init();
    defer database.deinit();
    for ([_][]const u8{ "../secret", "/etc/localtime", "Europe/../../secret", "./UTC" }) |name| try testing.expectError(error.InvalidTimeZone, database.read(.of("zone"), name));
    for ([_][]const u8{ "Europe/Atlantis", "Europe", "leapseconds", "TooLong" }) |name| {
        const reply = try database.answerTo(name);
        try testing.expectEqual(.failed, reply.kind);
        try testing.expectEqual(zui.ServiceFailure.unavailable, reply.failure);
    }
}

test "more zones than are read at once are refused until one is answered" {
    var database: TemporaryDatabase = undefined;
    try database.init();
    defer database.deinit();
    for (0..TimeZones.read_capacity) |_| try database.read(.of("zone"), "UTC");
    try testing.expectError(error.Busy, database.read(.of("zone"), "UTC"));
    try database.awaitAnswers(TimeZones.read_capacity);
    _ = try database.answerTo("UTC");
}

test "coordinates are read in minutes or in seconds, and malformed ones are none" {
    try testing.expectApproxEqAbs(-33.0 - 52.0 / 60.0, parseCoordinates("-3352+15113").?[0], 0.001);
    for ([_][]const u8{ "", "+", "+48", "+4852", "4852+00220", "+4852+0220", "+48x2+00220" }) |text| try testing.expectEqual(null, parseCoordinates(text));
}
