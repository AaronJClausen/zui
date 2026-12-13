const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");
const messages_module = @import("messages.zig");
const Messages = messages_module.Messages;

pub const path_capacity = 1024;
pub const copy_capacity = 1024;

pub const Reply = zui.ServiceReply(path_capacity);
pub const ReplySource = zui_async.Stream(Reply, .{ .capacity = 4 });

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

    pub fn of(service_request: zui.ServiceRequest) ?Request {
        inline for (comptime std.enums.values(Request)) |request| {
            if (service_request == request.serviceRequest()) return request;
        }
        return null;
    }
};

pub const Dialog = enum {
    save_report,
    open_manifest,

    pub fn request(dialog: Dialog) Request {
        return switch (dialog) {
            .save_report => .save_report,
            .open_manifest => .open_manifest,
        };
    }

    /// Its one filter is written to `filter`, which must outlive the dialog's options.
    pub fn options(dialog: Dialog, messages: *const Messages, filter: *zui.FileFilter) zui.FileDialog {
        const text = messages_module.plainText;
        return switch (dialog) {
            .save_report => save: {
                filter.* = .{ .name = text(messages, .dialog_save_report_filter), .extensions = &.{"txt"} };
                break :save .{ .kind = .save_file, .title = text(messages, .dialog_save_report_title), .file_name = "shift-report.txt", .filters = filter[0..1] };
            },
            .open_manifest => open: {
                filter.* = .{ .name = text(messages, .dialog_open_manifest_filter), .extensions = &.{"csv"} };
                break :open .{ .kind = .open_file, .title = text(messages, .dialog_open_manifest_title), .filters = filter[0..1] };
            },
        };
    }
};

pub const FileError = error{ FileNotFound, AccessDenied, TooLarge, PathTooLong, Failed };

pub const Files = struct {
    context: *anyopaque,
    readFn: *const fn (*anyopaque, []const u8, []u8) FileError![]u8,
    writeFn: *const fn (*anyopaque, []const u8, []const u8) FileError!void,

    /// `error.TooLarge` for a file that fills `buffer`.
    pub fn read(files: Files, path: []const u8, buffer: []u8) FileError![]u8 {
        return files.readFn(files.context, path, buffer);
    }

    pub fn write(files: Files, path: []const u8, bytes: []const u8) FileError!void {
        return files.writeFn(files.context, path, bytes);
    }
};

/// What a page asks of the host's clipboard and file dialogs while it declares;
/// the host answers after the frame.
///
/// ```zig
/// if (!shell.host_services.copy(.copy_imo, imo_text)) _ = page.toasts.push(.{ .message = "This host gives Berthline no clipboard." });
/// ```
pub const HostServices = struct {
    offers: Offers = .{},
    files: ?Files = null,
    copy_bytes: [copy_capacity]u8 = undefined,
    copy_len: usize = 0,
    pending_copy: ?Request = null,
    pending_dialog: ?Dialog = null,

    pub const Offers = struct {
        clipboard: bool = false,
        file_dialogs: bool = false,
    };

    pub const Copy = struct { request: Request, text: []const u8 };

    /// Replaces a copy not yet made. False, asking nothing, when the host has
    /// no clipboard or `text` is longer than `copy_capacity`.
    pub fn copy(services: *HostServices, request: Request, text: []const u8) bool {
        if (!services.offers.clipboard or text.len > copy_capacity) return false;
        @memcpy(services.copy_bytes[0..text.len], text);
        services.copy_len = text.len;
        services.pending_copy = request;
        return true;
    }

    /// False, asking nothing, when the host has no file dialogs or another
    /// dialog waits to be shown.
    pub fn showDialog(services: *HostServices, dialog: Dialog) bool {
        if (!services.offers.file_dialogs or services.pending_dialog != null) return false;
        services.pending_dialog = dialog;
        return true;
    }

    /// Its text is valid until the next `copy`.
    pub fn takeCopy(services: *HostServices) ?Copy {
        const request = services.pending_copy orelse return null;
        services.pending_copy = null;
        return .{ .request = request, .text = services.copy_bytes[0..services.copy_len] };
    }

    pub fn takeDialog(services: *HostServices) ?Dialog {
        const dialog = services.pending_dialog orelse return null;
        services.pending_dialog = null;
        return dialog;
    }
};
