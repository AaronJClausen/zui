const zui = @import("zui");

/// Watches up to `file_watch.Watches.root_capacity` directories, each with
/// its subdirectories, until `deinit`, publishing from the host's wait.
pub fn FileWatch(comptime Host: type) type {
    return struct {
        pub fn watch(host: *Host, directory: []const u8, sink: zui.FileChangeSink) zui.FileWatchError!void {
            return host.desktopSession().file_watches.start(directory, sink, host.zuiWaker());
        }
    };
}

/// Hands a URL to the XDG desktop portal's `OpenURI`, which opens it
/// with the handler for its scheme, refusing paths and `file:` URLs and
/// ones longer than `services.Services.url_capacity` bytes.
pub fn OpenUrl(comptime Host: type) type {
    return struct {
        pub fn open(host: *Host, url: []const u8) zui.ServiceError!void {
            return host.desktopSession().services.openUrl(host.desktopSession().io, url);
        }
    };
}

/// A notification from the desktop's notification daemon, through
/// `org.freedesktop.Notifications`: its title cut at a character to
/// `services.Services.notification_title_capacity` bytes and its body
/// to `notification_body_capacity`. It answers `.notification_activated`
/// when clicked, `.notification_dismissed` when it expires, is closed,
/// or the next one replaces it, and `.failed = .unavailable` when no
/// daemon answers; one still showing at `deinit` is closed and not
/// answered. Until the daemon has taken one, the next is
/// `error.Busy`.
pub fn Notifications(comptime Host: type) type {
    return struct {
        pub fn show(host: *Host, request: zui.ServiceRequest, notification: zui.Notification, sink: zui.ServiceSink) zui.ServiceError!void {
            return host.desktopSession().services.showNotification(host.desktopSession().io, request, notification, sink);
        }
    };
}

/// The XDG desktop portal's `FileChooser` dialogs, `OpenFile` and
/// `SaveFile`, one at a time. They answer `.files_chosen` with
/// file-system paths, up to `services.Services.chosen_paths_capacity`
/// bytes of them, `.canceled`, or `.failed = .unavailable` when no
/// portal answers, naming the window. One still open at `deinit` is
/// closed and not answered; a window that is not open is
/// `error.Unavailable`.
pub fn FileDialogs(comptime Host: type) type {
    return struct {
        pub fn show(host: *Host, window: zui.WindowId, request: zui.ServiceRequest, dialog: zui.FileDialog, sink: zui.ServiceSink) zui.ServiceError!void {
            if (!host.hasOpenWindow(window)) return error.Unavailable;
            return host.desktopSession().services.showFileDialog(host.desktopSession().io, request, window, dialog, sink);
        }
    };
}
