const std = @import("std");
const zui = @import("zui");
const linux = std.os.linux;

/// inotify watches a directory without its subdirectories, so each one has
/// a watch of its own.
pub const Watches = struct {
    inotify_fd: i32 = -1,
    roots: [root_capacity]Root = undefined,
    root_count: usize = 0,
    directories: [directory_capacity]Directory = undefined,
    directory_count: usize = 0,
    events: [16 * 1024]u8 align(@alignOf(linux.inotify_event)) = undefined,

    pub const root_capacity = 4;
    /// Counts every root's subdirectories. One past it is not watched, and its
    /// root is told to rescan.
    pub const directory_capacity = 256;

    const longest_directory = 4096;
    const directory_events = linux.IN.CREATE | linux.IN.DELETE | linux.IN.MODIFY | linux.IN.MOVED_FROM | linux.IN.MOVED_TO |
        linux.IN.DELETE_SELF | linux.IN.MOVE_SELF | linux.IN.ONLYDIR | linux.IN.EXCL_UNLINK;

    const Root = struct {
        path: [longest_directory]u8,
        path_len: usize,
        sink: zui.FileChangeSink,
        waker: zui.Waker,

        fn publish(self: *const Root, change: zui.FileChange) void {
            self.waker.wakeIf(self.sink.publish(change));
        }
    };

    const Directory = struct {
        watch_descriptor: i32,
        root: usize,
        relative: zui.FileChange.Path,
    };

    /// Starts watching `directory` and its subdirectories. Returns once
    /// inotify is collecting changes, so a change made after it is
    /// reported.
    pub fn start(self: *Watches, directory: []const u8, sink: zui.FileChangeSink, waker: zui.Waker) zui.FileWatchError!void {
        if (self.root_count == root_capacity) return error.TooManyWatches;
        if (directory.len == 0 or directory.len >= longest_directory) return error.DirectoryUnavailable;
        if (self.inotify_fd < 0) {
            const opened = linux.inotify_init1(linux.IN.CLOEXEC | linux.IN.NONBLOCK);
            if (linux.errno(opened) != .SUCCESS) return error.DirectoryUnavailable;
            self.inotify_fd = @intCast(opened);
        }
        const root_index = self.root_count;
        const root = &self.roots[root_index];
        root.* = .{ .path = undefined, .path_len = directory.len, .sink = sink, .waker = waker };
        @memcpy(root.path[0..directory.len], directory);
        const first_directory = self.directory_count;
        if (self.addDirectory(root_index, "") != .watching) return error.DirectoryUnavailable;
        self.root_count += 1;
        self.watchSubdirectories(first_directory, .silently);
    }

    pub fn stopAll(self: *Watches) void {
        if (self.inotify_fd >= 0) _ = linux.close(self.inotify_fd);
        self.* = .{};
    }

    pub fn descriptor(self: *const Watches) i32 {
        return self.inotify_fd;
    }

    pub fn receive(self: *Watches) void {
        if (self.inotify_fd < 0) return;
        while (true) {
            const result = linux.read(self.inotify_fd, &self.events, self.events.len);
            switch (linux.errno(result)) {
                .SUCCESS => self.publishBatch(self.events[0..result]),
                .INTR => continue,
                else => return,
            }
        }
    }

    fn publishBatch(self: *Watches, batch: []align(@alignOf(linux.inotify_event)) const u8) void {
        var offset: usize = 0;
        while (offset + @sizeOf(linux.inotify_event) <= batch.len) {
            const event: *const linux.inotify_event = @ptrCast(@alignCast(batch[offset..].ptr));
            const name: []const u8 = event.getName() orelse "";
            offset += @sizeOf(linux.inotify_event) + event.len;
            self.handle(event.wd, event.mask, name);
        }
    }

    fn handle(self: *Watches, watch_descriptor: i32, mask: u32, name: []const u8) void {
        if (mask & linux.IN.Q_OVERFLOW != 0) {
            for (self.roots[0..self.root_count]) |*root| root.publish(.{ .kind = .rescan });
            return;
        }
        for (0..self.root_count) |root_index| {
            const directory_index = self.directoryUnderRoot(root_index, watch_descriptor) orelse continue;
            if (mask & linux.IN.IGNORED != 0) {
                self.forgetDirectory(directory_index);
            } else {
                self.handleInDirectory(self.directories[directory_index], mask, name);
            }
        }
    }

    fn handleInDirectory(self: *Watches, directory: Directory, mask: u32, name: []const u8) void {
        const root = &self.roots[directory.root];
        if (mask & (linux.IN.DELETE_SELF | linux.IN.MOVE_SELF) != 0) {
            if (directory.relative.len == 0) root.publish(.{ .kind = .rescan });
            return;
        }
        var path_buffer: [zui.FileChange.Path.capacity + 1]u8 = undefined;
        const path = joinedIfItCanBeNamed(&path_buffer, directory.relative.slice(), name) orelse return root.publish(.{ .kind = .rescan });
        const kind: zui.FileChange.Kind = if (mask & linux.IN.CREATE != 0)
            .added
        else if (mask & linux.IN.DELETE != 0)
            .removed
        else if (mask & linux.IN.MODIFY != 0)
            .modified
        else if (mask & linux.IN.MOVED_FROM != 0)
            .renamed_from
        else if (mask & linux.IN.MOVED_TO != 0)
            .renamed_to
        else
            return;
        root.publish(.of(kind, path));
        if (mask & linux.IN.ISDIR == 0) return;
        switch (kind) {
            .added, .renamed_to => {
                const first_directory = self.directory_count;
                if (self.watchSubdirectory(directory.root, path)) self.watchSubdirectories(first_directory, .reporting_each);
            },
            .renamed_from => self.forgetSubtree(directory.root, path),
            else => {},
        }
    }

    fn directoryUnderRoot(self: *const Watches, root_index: usize, watch_descriptor: i32) ?usize {
        for (self.directories[0..self.directory_count], 0..) |directory, index| {
            if (directory.root == root_index and directory.watch_descriptor == watch_descriptor) return index;
        }
        return null;
    }

    const Added = enum {
        watching,
        /// Not a directory, already gone or already watched: nothing is lost.
        nothing_to_watch,
        /// No room, or the system said no: changes in it will go unseen.
        refused,
    };

    /// Adds a watch for the directory at `relative` from root `root_index`.
    fn addDirectory(self: *Watches, root_index: usize, relative: []const u8) Added {
        if (self.directory_count == directory_capacity or relative.len > zui.FileChange.Path.capacity) return .refused;
        var path: [longest_directory + 1 + zui.FileChange.Path.capacity:0]u8 = undefined;
        const full = fullPath(&path, &self.roots[root_index], relative);
        const added = linux.inotify_add_watch(self.inotify_fd, full, directory_events);
        const failure = linux.errno(added);
        if (failure != .SUCCESS) return addedAfterFailure(failure);
        const watch_descriptor: i32 = @intCast(added);
        if (self.directoryUnderRoot(root_index, watch_descriptor) != null) return .nothing_to_watch;
        self.directories[self.directory_count] = .{ .watch_descriptor = watch_descriptor, .root = root_index, .relative = zui.FileChange.of(.added, relative).path };
        self.directory_count += 1;
        return .watching;
    }

    /// A directory that is not one, or is gone, was reported by the watch
    /// of its parent as the entry it was, so only a refusal that hides
    /// changes is reported: the system's limit of watches, a lack of
    /// memory, a directory that may not be read.
    fn addedAfterFailure(failure: linux.E) Added {
        return switch (failure) {
            .NOTDIR, .NOENT => .nothing_to_watch,
            else => .refused,
        };
    }

    /// Adds a watch as `addDirectory` does, and tells the root to rescan when
    /// the directory could not be watched.
    fn watchSubdirectory(self: *Watches, root_index: usize, relative: []const u8) bool {
        const added = self.addDirectory(root_index, relative);
        if (added == .refused) self.roots[root_index].publish(.{ .kind = .rescan });
        return added == .watching;
    }

    const Reporting = enum { silently, reporting_each };

    /// A directory created before its watch was added may already hold
    /// entries, which `.reporting_each` reports as added.
    fn watchSubdirectories(self: *Watches, first_directory: usize, reporting: Reporting) void {
        var next = first_directory;
        while (next < self.directory_count) : (next += 1) {
            const directory = self.directories[next];
            const root = &self.roots[directory.root];
            var path: [longest_directory + 1 + zui.FileChange.Path.capacity:0]u8 = undefined;
            const opened = linux.openat(linux.AT.FDCWD, fullPath(&path, root, directory.relative.slice()), .{ .DIRECTORY = true, .CLOEXEC = true }, 0);
            if (linux.errno(opened) != .SUCCESS) continue;
            const listing: i32 = @intCast(opened);
            defer _ = linux.close(listing);
            var entries: [4096]u8 align(@alignOf(linux.dirent64)) = undefined;
            while (true) {
                const read = linux.getdents64(listing, &entries, entries.len);
                if (linux.errno(read) != .SUCCESS or read == 0) break;
                var offset: usize = 0;
                while (offset < read) {
                    const entry: *const linux.dirent64 = @ptrCast(@alignCast(entries[offset..].ptr));
                    offset += entry.reclen;
                    const name = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&entry.name)), 0);
                    if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) continue;
                    var relative_buffer: [zui.FileChange.Path.capacity + 1]u8 = undefined;
                    const relative = joinedIfItCanBeNamed(&relative_buffer, directory.relative.slice(), name) orelse {
                        root.publish(.{ .kind = .rescan });
                        continue;
                    };
                    if (reporting == .reporting_each) root.publish(.of(.added, relative));
                    // Some file systems leave every entry's type unknown; inotify
                    // refuses those that are not directories.
                    if (entry.type == linux.DT.DIR or entry.type == linux.DT.UNKNOWN) _ = self.watchSubdirectory(directory.root, relative);
                }
            }
        }
    }

    fn forgetSubtree(self: *Watches, root_index: usize, relative: []const u8) void {
        var index: usize = 0;
        while (index < self.directory_count) {
            const directory = self.directories[index];
            const path = directory.relative.slice();
            const inside = std.mem.startsWith(u8, path, relative) and (path.len == relative.len or path[relative.len] == '/');
            if (directory.root != root_index or !inside) {
                index += 1;
                continue;
            }
            if (!self.anotherEntrySharesWatch(index)) _ = linux.inotify_rm_watch(self.inotify_fd, directory.watch_descriptor);
            self.forgetDirectory(index);
        }
    }

    /// inotify gives a directory watched under two roots one descriptor.
    fn anotherEntrySharesWatch(self: *const Watches, index: usize) bool {
        const watch_descriptor = self.directories[index].watch_descriptor;
        for (self.directories[0..self.directory_count], 0..) |directory, other| {
            if (other != index and directory.watch_descriptor == watch_descriptor) return true;
        }
        return false;
    }

    fn forgetDirectory(self: *Watches, index: usize) void {
        self.directory_count -= 1;
        self.directories[index] = self.directories[self.directory_count];
    }

    fn fullPath(buffer: [:0]u8, root: *const Root, relative: []const u8) [*:0]const u8 {
        var len = root.path_len;
        @memcpy(buffer[0..len], root.path[0..len]);
        if (relative.len > 0) {
            buffer[len] = '/';
            @memcpy(buffer[len + 1 ..][0..relative.len], relative);
            len += 1 + relative.len;
        }
        buffer[len] = 0;
        return buffer[0..len :0];
    }
};

/// Null when the path is longer than `FileChange.Path.capacity` or is not UTF-8.
fn joinedIfItCanBeNamed(buffer: *[zui.FileChange.Path.capacity + 1]u8, directory: []const u8, name: []const u8) ?[]const u8 {
    if (!std.unicode.utf8ValidateSlice(name)) return null;
    const separator: usize = if (directory.len > 0) 1 else 0;
    const len = directory.len + separator + name.len;
    if (len > zui.FileChange.Path.capacity) return null;
    @memcpy(buffer[0..directory.len], directory);
    if (separator == 1) buffer[directory.len] = '/';
    @memcpy(buffer[directory.len + separator ..][0..name.len], name);
    return buffer[0..len];
}

test "a change inside a subdirectory names it with a forward slash, and one too long to name or not UTF-8 is null" {
    var buffer: [zui.FileChange.Path.capacity + 1]u8 = undefined;
    try std.testing.expectEqualStrings("themes/dark.zon", joinedIfItCanBeNamed(&buffer, "themes", "dark.zon").?);
    try std.testing.expectEqualStrings("theme.zon", joinedIfItCanBeNamed(&buffer, "", "theme.zon").?);
    try std.testing.expectEqualStrings("caf\u{E9}.zon", joinedIfItCanBeNamed(&buffer, "", "caf\u{E9}.zon").?);
    try std.testing.expectEqual(@as(?[]const u8, null), joinedIfItCanBeNamed(&buffer, "d" ** 200, "n" ** 60));
    try std.testing.expectEqual(@as(?[]const u8, null), joinedIfItCanBeNamed(&buffer, "themes", "caf\xe9.zon"));
}

test "a refused watch hides changes unless the entry is no directory or is gone" {
    for ([_]linux.E{ .NOSPC, .NOMEM, .ACCES, .BADF, .INVAL, .NAMETOOLONG }) |failure| {
        try std.testing.expectEqual(Watches.Added.refused, Watches.addedAfterFailure(failure));
    }
    for ([_]linux.E{ .NOTDIR, .NOENT }) |failure| {
        try std.testing.expectEqual(Watches.Added.nothing_to_watch, Watches.addedAfterFailure(failure));
    }
}

const RecordedChanges = struct {
    changes: [32]zui.FileChange = undefined,
    count: usize = 0,

    pub fn publish(self: *RecordedChanges, change: zui.FileChange) error{Full}!zui.Wake {
        if (self.count == self.changes.len) return error.Full;
        self.changes[self.count] = change;
        self.count += 1;
        return .already_pending;
    }

    fn expectOnce(self: *const RecordedChanges, kind: zui.FileChange.Kind, path: []const u8) !void {
        var times: usize = 0;
        for (self.changes[0..self.count]) |*change| {
            if (change.kind == kind and std.mem.eql(u8, change.pathBytes(), path)) times += 1;
        }
        errdefer std.debug.print("expected one .{t} of \"{s}\", found {d}\n", .{ kind, path, times });
        try std.testing.expectEqual(@as(usize, 1), times);
    }
};

const TemporaryWatches = struct {
    watches: Watches = .{},
    temporary: std.testing.TmpDir,

    fn init() TemporaryWatches {
        return .{ .temporary = std.testing.tmpDir(.{}) };
    }

    fn deinit(self: *TemporaryWatches) void {
        self.watches.stopAll();
        self.temporary.cleanup();
    }

    fn start(self: *TemporaryWatches, subdirectory: []const u8, changes: *RecordedChanges) !void {
        var path_buffer: [256]u8 = undefined;
        const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/{s}", .{ &self.temporary.sub_path, subdirectory });
        try self.watches.start(path, .of(changes), .{ .context = self, .wakeFn = ignoreWake });
    }

    fn ignoreWake(_: *anyopaque) void {}
};

test "two watches on one directory are each told of a change once, in it and in a subdirectory made, renamed and removed" {
    const io = std.testing.io;
    var watched: TemporaryWatches = .init();
    defer watched.deinit();
    const directory = watched.temporary.dir;
    var recorded: [2]RecordedChanges = @splat(.{});
    for (&recorded) |*changes| try watched.start("", changes);

    try directory.writeFile(io, .{ .sub_path = "theme.zon", .data = "" });
    try directory.createDir(io, "made", .default_dir);
    watched.watches.receive();
    try directory.writeFile(io, .{ .sub_path = "made/dark.zon", .data = "" });
    watched.watches.receive();
    try directory.rename("made", directory, "renamed", io);
    watched.watches.receive();
    try directory.writeFile(io, .{ .sub_path = "renamed/light.zon", .data = "" });
    watched.watches.receive();
    try std.testing.expectEqual(@as(usize, 4), watched.watches.directory_count);
    try directory.deleteTree(io, "renamed");
    watched.watches.receive();

    for (&recorded) |*changes| {
        try changes.expectOnce(.added, "theme.zon");
        try changes.expectOnce(.added, "made");
        try changes.expectOnce(.added, "made/dark.zon");
        try changes.expectOnce(.renamed_from, "made");
        try changes.expectOnce(.renamed_to, "renamed");
        try changes.expectOnce(.added, "renamed/light.zon");
        try changes.expectOnce(.removed, "renamed/light.zon");
        try changes.expectOnce(.removed, "renamed");
    }
    try std.testing.expectEqual(@as(usize, 2), watched.watches.directory_count);
}

test "a watch inside another watched directory is told of a change once, from its own directory, and to rescan when it is moved" {
    const io = std.testing.io;
    var watched: TemporaryWatches = .init();
    defer watched.deinit();
    const directory = watched.temporary.dir;
    try directory.createDir(io, "themes", .default_dir);
    var outer: RecordedChanges = .{};
    var inner: RecordedChanges = .{};
    try watched.start("", &outer);
    try watched.start("themes", &inner);

    try directory.writeFile(io, .{ .sub_path = "themes/dark.zon", .data = "" });
    watched.watches.receive();
    try outer.expectOnce(.added, "themes/dark.zon");
    try inner.expectOnce(.added, "dark.zon");

    try directory.rename("themes", directory, "moved", io);
    watched.watches.receive();
    try outer.expectOnce(.renamed_to, "moved");
    try inner.expectOnce(.rescan, "");
}

test "a subdirectory a watch listed before its creation was read is reported from once" {
    const io = std.testing.io;
    var watched: TemporaryWatches = .init();
    defer watched.deinit();
    const directory = watched.temporary.dir;
    var recorded: [2]RecordedChanges = @splat(.{});
    try watched.start("", &recorded[0]);
    try directory.createDir(io, "made", .default_dir);
    try watched.start("", &recorded[1]);
    watched.watches.receive();
    try directory.writeFile(io, .{ .sub_path = "made/dark.zon", .data = "" });
    watched.watches.receive();
    for (&recorded) |*changes| try changes.expectOnce(.added, "made/dark.zon");
    try std.testing.expectEqual(@as(usize, 4), watched.watches.directory_count);
}

test "a subdirectory the system refuses to watch makes its root rescan, but an entry that is no directory or is gone does not" {
    const io = std.testing.io;
    var watched: TemporaryWatches = .init();
    defer watched.deinit();
    const directory = watched.temporary.dir;
    try directory.writeFile(io, .{ .sub_path = "plain.zon", .data = "" });
    try directory.createDir(io, "late", .default_dir);
    var changes: RecordedChanges = .{};
    try watched.start("", &changes);
    const watches = &watched.watches;

    try std.testing.expect(!watches.watchSubdirectory(0, "plain.zon"));
    try std.testing.expect(!watches.watchSubdirectory(0, "gone"));
    try std.testing.expectEqual(@as(usize, 0), changes.count);

    const working_descriptor = watches.inotify_fd;
    watches.inotify_fd = -1;
    const watched_while_refused = watches.watchSubdirectory(0, "late");
    watches.inotify_fd = working_descriptor;
    try std.testing.expect(!watched_while_refused);
    try std.testing.expectEqual(@as(usize, 1), changes.count);
    try changes.expectOnce(.rescan, "");
}

test "a name that is not UTF-8 is reported as a rescan, and never as the name" {
    const io = std.testing.io;
    var watched: TemporaryWatches = .init();
    defer watched.deinit();
    const directory = watched.temporary.dir;
    var changes: RecordedChanges = .{};
    try watched.start("", &changes);

    try directory.writeFile(io, .{ .sub_path = "caf\xe9.zon", .data = "" });
    try directory.createDir(io, "d\xffir", .default_dir);
    watched.watches.receive();
    try std.testing.expect(changes.count > 0);
    for (changes.changes[0..changes.count]) |change| try std.testing.expectEqual(zui.FileChange.Kind.rescan, change.kind);
    try std.testing.expectEqual(@as(usize, 1), watched.watches.directory_count);
}
