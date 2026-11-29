const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");

/// The longest path a dialog's answer keeps, and so the longest a page reads
/// or writes.
pub const path_capacity = 1024;
/// The longest text a page copies at once: the shift report whole.
pub const copy_capacity = 1024;

/// A host's answer, its chosen path inline.
pub const Reply = zui.ServiceReply(path_capacity);
/// Where the host answers the tour's calls, and where `zui_tour.App` answers
/// for a call the host refused.
pub const ReplySource = zui_async.Stream(Reply, .{ .capacity = 4 });

/// What a page asks of the host, each its own `zui.ServiceRequest`, so a
/// reply names the page that asked.
pub const Request = enum {
    copy_imo,
    copy_summary,
    copy_report,
    save_report,
    open_manifest,

    pub fn serviceRequest(request: Request) zui.ServiceRequest {
        return switch (request) {
            inline else => |named| comptime .of("zui_tour." ++ @tagName(named)),
        };
    }

    /// The request `service_request` names; null for one the tour never makes.
    pub fn of(service_request: zui.ServiceRequest) ?Request {
        inline for (comptime std.enums.values(Request)) |request| {
            if (service_request == request.serviceRequest()) return request;
        }
        return null;
    }
};

/// A file dialog a page asks for.
pub const Dialog = enum {
    save_report,
    open_manifest,

    pub fn request(dialog: Dialog) Request {
        return switch (dialog) {
            .save_report => .save_report,
            .open_manifest => .open_manifest,
        };
    }

    pub fn options(dialog: Dialog) zui.FileDialog {
        return switch (dialog) {
            .save_report => .{ .kind = .save_file, .title = "Export the shift report", .file_name = "shift-report.txt", .filters = &.{.{ .name = "Text", .extensions = &.{"txt"} }} },
            .open_manifest => .{ .kind = .open_file, .title = "Import a manifest", .filters = &.{.{ .name = "Manifests", .extensions = &.{"csv"} }} },
        };
    }
};

/// Why a file could not be read or written.
pub const FileError = error{ FileNotFound, AccessDenied, TooLarge, PathTooLong, Failed };

/// Reads and writes the files a dialog chose, for a host whose paths name
/// files the tour's process opens.
pub const Files = struct {
    context: *anyopaque,
    readFn: *const fn (*anyopaque, []const u8, []u8) FileError![]u8,
    writeFn: *const fn (*anyopaque, []const u8, []const u8) FileError!void,

    /// The file at `path`, read into `buffer`; `error.TooLarge` for a file
    /// that fills it.
    pub fn read(files: Files, path: []const u8, buffer: []u8) FileError![]u8 {
        return files.readFn(files.context, path, buffer);
    }

    /// Writes `bytes` as the whole of the file at `path`.
    pub fn write(files: Files, path: []const u8, bytes: []const u8) FileError!void {
        return files.writeFn(files.context, path, bytes);
    }
};

/// What the tour's pages ask of the host's clipboard and file dialogs. A
/// page asks while it declares; `zui_tour.App` makes the call after the
/// frame, and the answer comes back through `Sources.host_replies` for the
/// tour to hand the page in a later frame. Without a host that offers the
/// service, as in a test of the tour alone, nothing is asked and the page
/// keeps its own fallback.
///
/// ```zig
/// if (!shell.host_services.copy(.copy_imo, imo_text)) _ = page.toasts.push(.{ .message = "This host gives Berthline no clipboard." });
/// ```
pub const HostServices = struct {
    offers: Offers = .{},
    /// Null where the host offers no file dialogs.
    files: ?Files = null,
    copy_bytes: [copy_capacity]u8 = undefined,
    copy_len: usize = 0,
    pending_copy: ?Request = null,
    pending_dialog: ?Dialog = null,

    /// The services `zui_app.ServicesOf(Host)` finds on the host.
    pub const Offers = struct {
        clipboard: bool = false,
        file_dialogs: bool = false,
    };

    /// Text asked to be copied, as `request`.
    pub const Copy = struct { request: Request, text: []const u8 };

    /// Asks the host to copy `text` after this frame, replacing a copy not
    /// yet made. False, asking nothing, when the host has no clipboard or
    /// `text` is longer than `copy_capacity`.
    pub fn copy(services: *HostServices, request: Request, text: []const u8) bool {
        if (!services.offers.clipboard or text.len > copy_capacity) return false;
        @memcpy(services.copy_bytes[0..text.len], text);
        services.copy_len = text.len;
        services.pending_copy = request;
        return true;
    }

    /// Asks the host to show `dialog` after this frame. False, asking
    /// nothing, when the host has no file dialogs or another dialog waits
    /// to be shown.
    pub fn showDialog(services: *HostServices, dialog: Dialog) bool {
        if (!services.offers.file_dialogs or services.pending_dialog != null) return false;
        services.pending_dialog = dialog;
        return true;
    }

    /// The copy asked for, once; its text is valid until the next `copy`.
    pub fn takeCopy(services: *HostServices) ?Copy {
        const request = services.pending_copy orelse return null;
        services.pending_copy = null;
        return .{ .request = request, .text = services.copy_bytes[0..services.copy_len] };
    }

    /// The dialog asked for, once.
    pub fn takeDialog(services: *HostServices) ?Dialog {
        const dialog = services.pending_dialog orelse return null;
        services.pending_dialog = null;
        return dialog;
    }
};
