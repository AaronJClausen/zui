const std = @import("std");
const zui = @import("zui");
const win32 = @import("win32.zig");
const watched_name = @import("../shared/watched_name.zig");

pub const Watches = struct {
    watches: [capacity]Watch = undefined,
    count: usize = 0,

    pub const capacity = 4;

    /// Starts watching `directory` and its subdirectories. Returns once the
    /// OS is collecting changes, so a change made after it is reported.
    pub fn start(self: *Watches, directory: []const u8, sink: zui.FileChangeSink, waker: zui.Waker) zui.FileWatchError!void {
        if (self.count == capacity) return error.TooManyWatches;
        const watch = &self.watches[self.count];
        try watch.open(directory, sink, waker);
        self.count += 1;
    }

    pub fn stopAll(self: *Watches) void {
        for (self.watches[0..self.count]) |*watch| watch.close();
        self.count = 0;
    }
};

const Watch = struct {
    directory: win32.HANDLE,
    stop_requested: win32.HANDLE,
    read_completed: win32.HANDLE,
    first_read_issued: win32.HANDLE,
    first_read_started: bool,
    thread: std.Thread,
    sink: zui.FileChangeSink,
    waker: zui.Waker,
    overlapped: win32.OVERLAPPED,
    /// At most 64 KB for a directory on another machine.
    notifications: [16 * 1024]u8 align(@alignOf(win32.FILE_NOTIFY_INFORMATION)),

    const notify_filter = win32.FILE_NOTIFY_CHANGE_FILE_NAME | win32.FILE_NOTIFY_CHANGE_DIR_NAME |
        win32.FILE_NOTIFY_CHANGE_SIZE | win32.FILE_NOTIFY_CHANGE_LAST_WRITE | win32.FILE_NOTIFY_CHANGE_CREATION;
    const longest_directory = 4096;
    const thread_start_timeout_ms = 5 * std.time.ms_per_s;

    fn open(self: *Watch, directory: []const u8, sink: zui.FileChangeSink, waker: zui.Waker) zui.FileWatchError!void {
        var directory_utf16: [longest_directory:0]u16 = undefined;
        const directory_units = std.unicode.calcWtf16LeLen(directory) catch return error.DirectoryUnavailable;
        if (directory_units > longest_directory) return error.DirectoryUnavailable;
        const units = std.unicode.wtf8ToWtf16Le(&directory_utf16, directory) catch return error.DirectoryUnavailable;
        directory_utf16[units] = 0;
        const handle = win32.CreateFileW(
            &directory_utf16,
            win32.FILE_LIST_DIRECTORY,
            win32.FILE_SHARE_READ | win32.FILE_SHARE_WRITE | win32.FILE_SHARE_DELETE,
            null,
            win32.OPEN_EXISTING,
            win32.FILE_FLAG_BACKUP_SEMANTICS | win32.FILE_FLAG_OVERLAPPED,
            null,
        );
        if (handle == win32.INVALID_HANDLE_VALUE) return error.DirectoryUnavailable;
        errdefer _ = win32.CloseHandle(handle);
        const stop_requested = manualResetEvent() orelse return error.DirectoryUnavailable;
        errdefer _ = win32.CloseHandle(stop_requested);
        const read_completed = manualResetEvent() orelse return error.DirectoryUnavailable;
        errdefer _ = win32.CloseHandle(read_completed);
        const first_read_issued = manualResetEvent() orelse return error.DirectoryUnavailable;
        errdefer _ = win32.CloseHandle(first_read_issued);

        self.* = .{
            .directory = handle,
            .stop_requested = stop_requested,
            .read_completed = read_completed,
            .first_read_issued = first_read_issued,
            .first_read_started = false,
            .thread = undefined,
            .sink = sink,
            .waker = waker,
            .overlapped = .{ .hEvent = read_completed },
            .notifications = undefined,
        };
        // Windows may cancel a read when the thread that issued it exits, so the
        // watch thread issues every read.
        self.thread = std.Thread.spawn(.{ .stack_size = 64 * 1024 }, run, .{self}) catch return error.DirectoryUnavailable;
        if (win32.WaitForSingleObject(first_read_issued, thread_start_timeout_ms) != win32.WAIT_OBJECT_0) {
            _ = win32.SetEvent(stop_requested);
            self.thread.join();
            return error.DirectoryUnavailable;
        }
        if (!self.first_read_started) {
            self.thread.join();
            return error.DirectoryUnavailable;
        }
    }

    fn close(self: *Watch) void {
        _ = win32.SetEvent(self.stop_requested);
        self.thread.join();
        for ([_]win32.HANDLE{ self.directory, self.stop_requested, self.read_completed, self.first_read_issued }) |handle| _ = win32.CloseHandle(handle);
    }

    fn run(self: *Watch) void {
        self.first_read_started = self.startRead();
        _ = win32.SetEvent(self.first_read_issued);
        if (!self.first_read_started) return;
        while (self.finishRead()) {
            if (!self.startRead()) return self.publish(.{ .kind = .rescan });
        }
    }

    fn startRead(self: *Watch) bool {
        _ = win32.ResetEvent(self.read_completed);
        return win32.ReadDirectoryChangesW(self.directory, &self.notifications, self.notifications.len, 1, notify_filter, null, &self.overlapped, null) != 0;
    }

    /// False once asked to stop.
    fn finishRead(self: *Watch) bool {
        const handles = [_]win32.HANDLE{ self.read_completed, self.stop_requested };
        if (win32.WaitForMultipleObjects(handles.len, &handles, 0, win32.INFINITE) != win32.WAIT_OBJECT_0) {
            _ = win32.CancelIoEx(self.directory, &self.overlapped);
            var ignored: win32.DWORD = 0;
            _ = win32.GetOverlappedResult(self.directory, &self.overlapped, &ignored, 1);
            return false;
        }
        var bytes: win32.DWORD = 0;
        if (win32.GetOverlappedResult(self.directory, &self.overlapped, &bytes, 0) == 0) {
            // The directory was deleted, or the OS's own buffer overflowed.
            self.publish(.{ .kind = .rescan });
            return true;
        }
        if (bytes == 0) {
            self.publish(.{ .kind = .rescan });
            return true;
        }
        self.publishBatch(self.notifications[0..bytes]);
        return true;
    }

    fn publishBatch(self: *Watch, batch: []align(@alignOf(win32.FILE_NOTIFY_INFORMATION)) const u8) void {
        var offset: usize = 0;
        while (offset + @sizeOf(win32.FILE_NOTIFY_INFORMATION) <= batch.len) {
            const entry: *const win32.FILE_NOTIFY_INFORMATION = @ptrCast(@alignCast(batch[offset..].ptr));
            const name_units: [*]const u16 = &entry.FileName;
            self.publish(changeOf(entry.Action, name_units[0 .. entry.FileNameLength / 2]));
            if (entry.NextEntryOffset == 0) break;
            offset += entry.NextEntryOffset;
        }
    }

    fn publish(self: *Watch, change: zui.FileChange) void {
        self.waker.wakeIf(self.sink.publish(change));
    }

    fn manualResetEvent() ?win32.HANDLE {
        return win32.CreateEventW(null, 1, 0, null);
    }
};

pub fn changeOf(action: win32.DWORD, name: []const u16) zui.FileChange {
    const kind: zui.FileChange.Kind = switch (action) {
        win32.FILE_ACTION_ADDED => .added,
        win32.FILE_ACTION_REMOVED => .removed,
        win32.FILE_ACTION_MODIFIED => .modified,
        win32.FILE_ACTION_RENAMED_OLD_NAME => .renamed_from,
        win32.FILE_ACTION_RENAMED_NEW_NAME => .renamed_to,
        else => return .{ .kind = .rescan },
    };
    const longest_utf8_bytes_per_unit = 3;
    if (name.len > zui.FileChange.Path.capacity) return .{ .kind = .rescan };
    var utf8_name: [zui.FileChange.Path.capacity * longest_utf8_bytes_per_unit]u8 = undefined;
    const utf8_length = std.unicode.utf16LeToUtf8(&utf8_name, name) catch return .{ .kind = .rescan };
    std.mem.replaceScalar(u8, utf8_name[0..utf8_length], '\\', '/');
    var path_buffer: watched_name.PathBuffer = undefined;
    const path = watched_name.joinedPathIfNameable(&path_buffer, "", utf8_name[0..utf8_length]) orelse return .{ .kind = .rescan };
    return .of(kind, path);
}

test "a change names its path with forward slashes, and asks for a rescan when the path does not fit or is not UTF-8" {
    const W = std.unicode.utf8ToUtf16LeStringLiteral;
    const nested = changeOf(win32.FILE_ACTION_RENAMED_NEW_NAME, W("themes\\dark.zon"));
    try std.testing.expectEqual(zui.FileChange.Kind.renamed_to, nested.kind);
    try std.testing.expectEqualStrings("themes/dark.zon", nested.pathBytes());
    try std.testing.expectEqual(zui.FileChange.Kind.rescan, changeOf(win32.FILE_ACTION_ADDED, W("p" ** 256)).kind);
    try std.testing.expectEqual(zui.FileChange.Kind.rescan, changeOf(99, W("a")).kind);
    const lone_surrogate = [_]u16{ 'a', 0xD800, 'b' };
    try std.testing.expectEqual(zui.FileChange.Kind.rescan, changeOf(win32.FILE_ACTION_ADDED, &lone_surrogate).kind);
}
