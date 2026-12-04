const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const screen = @import("screen.zig");

const is_windows = builtin.os.tag == .windows;
const windows = std.os.windows;
const posix = std.posix;

/// The terminal in raw mode on the alternate screen, with mouse reporting
/// and bracketed paste. `leave` restores everything `enter` changed, and so
/// does a signal that ends the process (SIGTERM, SIGHUP, SIGINT, SIGQUIT),
/// the console closing on Windows and, in a program that declares
/// `pub const panic = zui_terminal.panic;`, a panic. One terminal is
/// entered at a time.
pub const Terminal = struct {
    io: std.Io,
    stdin: std.Io.File,
    stdout: std.Io.File,
    /// Left over from a UTF-16 surrogate pair split across console records.
    pending_high_surrogate: ?u16 = null,
    /// A console resize record, read by `readAvailable`, that `takeResize` has not reported.
    console_resized: if (is_windows) bool else void = if (is_windows) false else {},

    pub fn enter(io: std.Io) !Terminal {
        if (restoration.armed.load(.acquire)) return error.TerminalAlreadyEntered;
        var self: Terminal = .{ .io = io, .stdin = .stdin(), .stdout = .stdout() };
        if (is_windows) {
            try self.enterWindows();
        } else {
            try self.enterPosix();
        }
        errdefer self.leave();
        try self.stdout.writeStreamingAll(io, screen.enter_sequence);
        return self;
    }

    /// Serves `stdin` and `stdout` as a terminal without changing their
    /// modes or drawing the alternate screen, so a program can drive a host
    /// over pipes or a pseudo-terminal it owns. A resize signal and a wake
    /// reach it as they reach an entered terminal, and `leave` ends it. Not
    /// available on Windows, whose console has no such streams.
    pub fn attach(io: std.Io, stdin: std.Io.File, stdout: std.Io.File) !Terminal {
        if (is_windows) return error.Unsupported;
        var self: Terminal = .{ .io = io, .stdin = stdin, .stdout = stdout };
        try self.openWakePipe();
        handleSignals();
        return self;
    }

    pub fn leave(self: *Terminal) void {
        _ = self;
        if (is_windows) {
            _ = SetConsoleCtrlHandler(onConsoleControl, .FALSE);
            restoreTerminal();
        } else {
            restoreSignalActions();
            restoreTerminal();
            wake.close();
        }
    }

    /// Columns and rows of the visible window.
    pub fn size(self: *Terminal) [2]u16 {
        const fallback: [2]u16 = .{ 80, 24 };
        if (is_windows) {
            var info: CONSOLE_SCREEN_BUFFER_INFO = undefined;
            if (GetConsoleScreenBufferInfo(self.stdout.handle, &info) == .FALSE) return fallback;
            return .{ @intCast(info.srWindow.Right - info.srWindow.Left + 1), @intCast(info.srWindow.Bottom - info.srWindow.Top + 1) };
        }
        var window_size: posix.winsize = .{ .row = 0, .col = 0, .xpixel = 0, .ypixel = 0 };
        const result = self.io.operate(.{ .device_io_control = .{ .file = self.stdout, .code = posix.T.IOCGWINSZ, .arg = &window_size } }) catch return fallback;
        if (result.device_io_control < 0 or window_size.col == 0) return fallback;
        return .{ window_size.col, window_size.row };
    }

    /// What a `Renderer` draws into: the terminal at its current size,
    /// written through `output`, a writer on `stdout`.
    pub fn surface(self: *Terminal, output: *std.Io.Writer) zui.Surface {
        const columns, const rows = self.size();
        return .cells(.main, columns, rows, output);
    }

    /// The host's monotonic clock, for frame records.
    pub fn now(self: *const Terminal) zui.Instant {
        return .fromTimestamp(std.Io.Timestamp.now(self.io, .awake));
    }

    /// Ends a `wait` from any thread, so what a producer published gets
    /// drawn. Sticky: a wake while the loop is not waiting ends its next one.
    pub fn waker(self: *Terminal) zui.Waker {
        _ = self;
        return .{ .context = &wake, .wakeFn = Wake.wakeFrom };
    }

    /// Whether the terminal was resized since the last call.
    pub fn takeResize(self: *Terminal) bool {
        if (is_windows) {
            defer self.console_resized = false;
            return self.console_resized;
        }
        return wake.resized.swap(false, .acq_rel);
    }

    /// Sleeps as `next` says: not at all, until its instant, or until input,
    /// a resize or a wake. A terminal reports no display frames, so
    /// `.next_display_frame` returns at once, as for any host without a
    /// frame clock; the host turns it into the instant of its next tick.
    pub fn wait(self: *Terminal, next: zui.NextFrame) void {
        const timeout_milliseconds: ?u32 = switch (next) {
            .immediately, .next_display_frame => return,
            .at => |deadline| millisecondsUntil(self.now(), deadline),
            .on_event => null,
        };
        if (is_windows) {
            // A resize queues a console input record too, which ends the wait.
            _ = WaitForSingleObject(self.stdin.handle, timeout_milliseconds orelse infinite_wait);
            return;
        }
        var descriptors = [_]posix.pollfd{
            .{ .fd = self.stdin.handle, .events = posix.POLL.IN, .revents = 0 },
            .{ .fd = wake.read_end, .events = posix.POLL.IN, .revents = 0 },
        };
        const timeout: i32 = if (timeout_milliseconds) |milliseconds| std.math.lossyCast(i32, milliseconds) else -1;
        _ = posix.poll(&descriptors, timeout) catch return;
        if (descriptors[1].revents & posix.POLL.IN != 0) wake.drain();
    }

    /// The bytes available right now, without blocking.
    pub fn readAvailable(self: *Terminal, buffer: []u8) []const u8 {
        if (is_windows) return self.readConsoleRecords(buffer);
        var descriptors = [_]posix.pollfd{.{ .fd = self.stdin.handle, .events = posix.POLL.IN, .revents = 0 }};
        const ready = posix.poll(&descriptors, 0) catch return buffer[0..0];
        if (ready == 0) return buffer[0..0];
        const length = posix.read(self.stdin.handle, buffer) catch return buffer[0..0];
        return buffer[0..length];
    }

    fn enterWindows(self: *Terminal) !void {
        var input_mode: windows.DWORD = 0;
        var output_mode: windows.DWORD = 0;
        if (GetConsoleMode(self.stdin.handle, &input_mode) == .FALSE) return error.NotATerminal;
        if (GetConsoleMode(self.stdout.handle, &output_mode) == .FALSE) return error.NotATerminal;
        restoration.remember(self.stdin.handle, self.stdout.handle, .{ .input_mode = input_mode, .output_mode = output_mode, .output_code_page = GetConsoleOutputCP() });
        errdefer restoreTerminal();
        // ENABLE_EXTENDED_FLAGS without ENABLE_QUICK_EDIT_MODE stops a click
        // from starting a text selection instead of reaching the app.
        const raw_input = ENABLE_WINDOW_INPUT | ENABLE_EXTENDED_FLAGS | ENABLE_VIRTUAL_TERMINAL_INPUT;
        const vt_output = ENABLE_PROCESSED_OUTPUT | windows.ENABLE_VIRTUAL_TERMINAL_PROCESSING | DISABLE_NEWLINE_AUTO_RETURN;
        if (SetConsoleMode(self.stdin.handle, raw_input) == .FALSE) return error.VirtualTerminalInputUnsupported;
        if (SetConsoleMode(self.stdout.handle, vt_output) == .FALSE) return error.VirtualTerminalOutputUnsupported;
        _ = SetConsoleOutputCP(utf8_code_page);
        wake = .{ .console_input = self.stdin.handle };
        _ = SetConsoleCtrlHandler(onConsoleControl, .TRUE);
    }

    fn enterPosix(self: *Terminal) !void {
        const original = try posix.tcgetattr(self.stdin.handle);
        try self.openWakePipe();
        errdefer wake.close();

        var raw = original;
        raw.lflag.ECHO = false;
        raw.lflag.ICANON = false;
        raw.lflag.ISIG = false;
        raw.lflag.IEXTEN = false;
        raw.iflag.IXON = false;
        raw.iflag.ICRNL = false;
        raw.iflag.BRKINT = false;
        raw.iflag.ISTRIP = false;
        raw.cc[@intFromEnum(posix.V.MIN)] = 1;
        raw.cc[@intFromEnum(posix.V.TIME)] = 0;
        restoration.remember(self.stdin.handle, self.stdout.handle, .{ .termios = original });
        errdefer restoreTerminal();
        try posix.tcsetattr(self.stdin.handle, .FLUSH, raw);
        handleSignals();
    }

    fn openWakePipe(self: *Terminal) !void {
        _ = self;
        var pipe_ends: [2]posix.fd_t = undefined;
        if (posix.errno(posix.system.pipe(&pipe_ends)) != .SUCCESS) return error.PipeFailed;
        wake = .{ .read_end = pipe_ends[0], .write_end = pipe_ends[1] };
    }

    /// With ENABLE_VIRTUAL_TERMINAL_INPUT, keys and mouse reports arrive as
    /// the same VT sequences a POSIX terminal sends, carried one UTF-16 unit
    /// per key record. Records are only read once counted, so this never
    /// blocks.
    fn readConsoleRecords(self: *Terminal, buffer: []u8) []const u8 {
        var available: windows.DWORD = 0;
        if (GetNumberOfConsoleInputEvents(self.stdin.handle, &available) == .FALSE or available == 0) return buffer[0..0];
        var records: [128]INPUT_RECORD = undefined;
        var record_count: windows.DWORD = 0;
        const requested: windows.DWORD = @min(available, records.len);
        if (ReadConsoleInputW(self.stdin.handle, &records, requested, &record_count) == .FALSE) return buffer[0..0];

        var length: usize = 0;
        for (records[0..record_count]) |record| {
            if (record.EventType == WINDOW_BUFFER_SIZE_EVENT) self.console_resized = true;
            if (record.EventType != KEY_EVENT) continue;
            const key = record.Event.KeyEvent;
            if (key.bKeyDown == .FALSE or key.uChar == 0) continue;
            for (0..@max(key.wRepeatCount, 1)) |_| {
                if (buffer.len - length < 4) return buffer[0..length];
                length += self.encodeUtf16Unit(key.uChar, buffer[length..]);
            }
        }
        return buffer[0..length];
    }

    fn encodeUtf16Unit(self: *Terminal, unit: u16, destination: []u8) usize {
        if (std.unicode.utf16IsHighSurrogate(unit)) {
            self.pending_high_surrogate = unit;
            return 0;
        }
        const codepoint: u21 = if (std.unicode.utf16IsLowSurrogate(unit)) blk: {
            const high = self.pending_high_surrogate orelse return 0;
            self.pending_high_surrogate = null;
            break :blk std.unicode.utf16DecodeSurrogatePair(&.{ high, unit }) catch return 0;
        } else unit;
        return std.unicode.utf8Encode(codepoint, destination) catch 0;
    }
};

/// A panic handler that puts the terminal back before the default one
/// prints the message and the trace, so they land on the main screen. Zig
/// takes the panic handler from the program's root source file, so the
/// program declares it there:
///
/// ```zig
/// pub const panic = zui_terminal.panic;
///
/// pub fn main(init: std.process.Init) !void {
///     try zui_app.run(App, init, .{});
/// }
/// ```
pub const panic = std.debug.FullPanic(restoreTerminalThenPanic);

fn restoreTerminalThenPanic(message: []const u8, first_trace_address: ?usize) noreturn {
    restoreTerminal();
    std.debug.defaultPanic(message, first_trace_address);
}

/// Puts back the modes `Terminal.enter` changed and leaves the alternate
/// screen, at most once an `enter`, wherever the process is ending. It
/// only writes and sets modes, which a signal handler may do.
pub fn restoreTerminal() void {
    if (!restoration.armed.swap(false, .acq_rel)) return;
    writeEveryByte(restoration.stdout, screen.leave_sequence);
    if (is_windows) {
        _ = SetConsoleMode(restoration.stdin, restoration.saved.input_mode);
        _ = SetConsoleMode(restoration.stdout, restoration.saved.output_mode);
        _ = SetConsoleOutputCP(restoration.saved.output_code_page);
    } else {
        _ = posix.system.tcsetattr(restoration.stdin, .FLUSH, &restoration.saved.termios);
    }
}

/// What `restoreTerminal` puts back, kept where a signal handler, a
/// console control handler or a panic, which have no `Terminal`, reach it.
const Restoration = struct {
    armed: std.atomic.Value(bool) = .init(false),
    stdin: std.Io.File.Handle = undefined,
    stdout: std.Io.File.Handle = undefined,
    saved: SavedState = undefined,

    fn remember(self: *Restoration, stdin: std.Io.File.Handle, stdout: std.Io.File.Handle, saved: SavedState) void {
        self.stdin = stdin;
        self.stdout = stdout;
        self.saved = saved;
        self.armed.store(true, .release);
    }
};

var restoration: Restoration = .{};

fn writeEveryByte(handle: std.Io.File.Handle, bytes: []const u8) void {
    var rest = bytes;
    while (rest.len > 0) {
        if (is_windows) {
            var written: windows.DWORD = 0;
            if (WriteFile(handle, rest.ptr, @intCast(rest.len), &written, null) == .FALSE or written == 0) return;
            rest = rest[written..];
        } else {
            const result = posix.system.write(handle, rest.ptr, rest.len);
            switch (posix.errno(result)) {
                .SUCCESS => rest = rest[@intCast(result)..],
                .INTR => {},
                else => return,
            }
        }
    }
}

/// The signals that end a process by default, each restoring the terminal
/// first, and SIGWINCH, a resize, which ends the wait.
const handled_signals = [_]posix.SIG{ .TERM, .HUP, .INT, .QUIT, .WINCH };

/// For each of `handled_signals`, whether `enter` handles it and the
/// action it replaced. A signal the application handles or ignores is left
/// alone.
const SignalActions = struct {
    handled: [handled_signals.len]bool = @splat(false),
    replaced: [handled_signals.len]posix.Sigaction = undefined,
};

var signal_actions: if (is_windows) void else SignalActions = if (is_windows) {} else .{};

fn handleSignals() void {
    for (handled_signals, &signal_actions.handled, &signal_actions.replaced) |signal, *handled, *replaced| {
        posix.sigaction(signal, null, replaced);
        handled.* = replaced.handler.handler == posix.SIG.DFL;
        if (!handled.*) continue;
        const action: posix.Sigaction = if (signal == .WINCH)
            .{ .handler = .{ .handler = onResize }, .mask = posix.sigemptyset(), .flags = posix.SA.RESTART }
        else
            .{ .handler = .{ .handler = onEndingSignal }, .mask = posix.sigemptyset(), .flags = posix.SA.RESETHAND };
        posix.sigaction(signal, &action, null);
    }
}

fn restoreSignalActions() void {
    for (handled_signals, &signal_actions.handled, &signal_actions.replaced) |signal, *handled, *replaced| {
        if (handled.*) posix.sigaction(signal, replaced, null);
        handled.* = false;
    }
}

/// SA_RESETHAND has made the default action current again, and the signal
/// stays blocked until this returns, so the raised one then ends the process
/// as it would have.
fn onEndingSignal(signal: posix.SIG) callconv(.c) void {
    restoreTerminal();
    posix.raise(signal) catch {};
}

fn onResize(_: posix.SIG) callconv(.c) void {
    wake.resized.store(true, .release);
    wake.wake();
}

/// Returning false hands the event to the next handler, the system's, which
/// ends the process.
fn onConsoleControl(_: windows.DWORD) callconv(.winapi) windows.BOOL {
    restoreTerminal();
    return .FALSE;
}

fn millisecondsUntil(now: zui.Instant, deadline: zui.Instant) u32 {
    const nanoseconds = deadline.nanoseconds -| now.nanoseconds;
    return std.math.lossyCast(u32, nanoseconds / std.time.ns_per_ms + @intFromBool(nanoseconds % std.time.ns_per_ms != 0));
}

/// What ends a wait besides input. A signal handler can reach it, so it
/// lives outside the `Terminal`, which `enter` returns by value.
const Wake = if (is_windows) struct {
    console_input: windows.HANDLE = undefined,

    fn wakeFrom(context: *anyopaque) void {
        const self: *const @This() = @ptrCast(@alignCast(context));
        // Any record signals the console handle; a focus record is ignored
        // by `readAvailable`.
        const record: INPUT_RECORD = .{ .EventType = FOCUS_EVENT, .Event = .{ .padding = @splat(0) } };
        var written: windows.DWORD = 0;
        _ = WriteConsoleInputW(self.console_input, &.{record}, 1, &written);
    }
} else struct {
    read_end: posix.fd_t = -1,
    write_end: posix.fd_t = -1,
    /// Set from the first wake until a wait drains the pipe, so the pipe
    /// holds at most one byte and a write never blocks, not even in a
    /// signal handler.
    pending: std.atomic.Value(bool) = .init(false),
    /// Set by a resize signal until `takeResize` reports it.
    resized: std.atomic.Value(bool) = .init(false),

    fn wakeFrom(context: *anyopaque) void {
        const self: *@This() = @ptrCast(@alignCast(context));
        self.wake();
    }

    fn wake(self: *@This()) void {
        if (self.pending.swap(true, .acq_rel)) return;
        _ = posix.system.write(self.write_end, "w", 1);
    }

    /// Clearing `pending` after the read loses no wake: one that comes
    /// between them ends this wait, and the frame after it sees what it
    /// published.
    fn drain(self: *@This()) void {
        var drained: [8]u8 = undefined;
        _ = posix.read(self.read_end, &drained) catch {};
        self.pending.store(false, .release);
    }

    fn close(self: *@This()) void {
        _ = posix.system.close(self.read_end);
        _ = posix.system.close(self.write_end);
        self.* = .{};
    }
};

var wake: Wake = .{};

const SavedState = if (is_windows) struct {
    input_mode: windows.DWORD,
    output_mode: windows.DWORD,
    output_code_page: windows.UINT,
} else struct {
    termios: posix.termios,
};

const utf8_code_page = 65001;
const infinite_wait: windows.DWORD = 0xFFFFFFFF;
const ENABLE_PROCESSED_OUTPUT = 0x0001;
const DISABLE_NEWLINE_AUTO_RETURN = 0x0008;
const ENABLE_WINDOW_INPUT = 0x0008;
const ENABLE_EXTENDED_FLAGS = 0x0080;
const ENABLE_VIRTUAL_TERMINAL_INPUT = 0x0200;
const KEY_EVENT = 0x0001;
const WINDOW_BUFFER_SIZE_EVENT = 0x0004;
const FOCUS_EVENT = 0x0010;

const KEY_EVENT_RECORD = extern struct {
    bKeyDown: windows.BOOL,
    wRepeatCount: windows.WORD,
    wVirtualKeyCode: windows.WORD,
    wVirtualScanCode: windows.WORD,
    uChar: u16,
    dwControlKeyState: windows.DWORD,
};

const INPUT_RECORD = extern struct {
    EventType: windows.WORD,
    Event: extern union {
        KeyEvent: KEY_EVENT_RECORD,
        padding: [16]u8,
    },
};

const SMALL_RECT = extern struct { Left: i16, Top: i16, Right: i16, Bottom: i16 };
const CONSOLE_SCREEN_BUFFER_INFO = extern struct {
    dwSize: windows.COORD,
    dwCursorPosition: windows.COORD,
    wAttributes: windows.WORD,
    srWindow: SMALL_RECT,
    dwMaximumWindowSize: windows.COORD,
};

extern "kernel32" fn GetConsoleMode(console: windows.HANDLE, mode: *windows.DWORD) callconv(.winapi) windows.BOOL;
extern "kernel32" fn SetConsoleMode(console: windows.HANDLE, mode: windows.DWORD) callconv(.winapi) windows.BOOL;
extern "kernel32" fn GetConsoleOutputCP() callconv(.winapi) windows.UINT;
extern "kernel32" fn SetConsoleOutputCP(code_page: windows.UINT) callconv(.winapi) windows.BOOL;
extern "kernel32" fn GetConsoleScreenBufferInfo(console: windows.HANDLE, info: *CONSOLE_SCREEN_BUFFER_INFO) callconv(.winapi) windows.BOOL;
extern "kernel32" fn WaitForSingleObject(handle: windows.HANDLE, milliseconds: windows.DWORD) callconv(.winapi) windows.DWORD;
extern "kernel32" fn GetNumberOfConsoleInputEvents(console: windows.HANDLE, count: *windows.DWORD) callconv(.winapi) windows.BOOL;
extern "kernel32" fn ReadConsoleInputW(console: windows.HANDLE, records: [*]INPUT_RECORD, length: windows.DWORD, read: *windows.DWORD) callconv(.winapi) windows.BOOL;
extern "kernel32" fn SetConsoleCtrlHandler(handler: ?*const fn (windows.DWORD) callconv(.winapi) windows.BOOL, add: windows.BOOL) callconv(.winapi) windows.BOOL;
extern "kernel32" fn WriteFile(file: windows.HANDLE, buffer: [*]const u8, length: windows.DWORD, written: ?*windows.DWORD, overlapped: ?*anyopaque) callconv(.winapi) windows.BOOL;
extern "kernel32" fn WriteConsoleInputW(console: windows.HANDLE, records: [*]const INPUT_RECORD, length: windows.DWORD, written: *windows.DWORD) callconv(.winapi) windows.BOOL;

test "a deadline rounds up to whole milliseconds" {
    const now: zui.Instant = .fromNanoseconds(1_000_000);
    try std.testing.expectEqual(@as(u32, 0), millisecondsUntil(now, .fromNanoseconds(10)));
    try std.testing.expectEqual(@as(u32, 2), millisecondsUntil(now, now.addNanoseconds(1_500_000)));
}

test "console records match the Windows layout" {
    try std.testing.expectEqual(16, @sizeOf(KEY_EVENT_RECORD));
    try std.testing.expectEqual(20, @sizeOf(INPUT_RECORD));
}
