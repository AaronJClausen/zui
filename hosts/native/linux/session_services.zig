const zui = @import("zui");

/// Watches up to `file_watch.Watches.root_capacity` directory trees until `deinit`.
pub fn FileWatch(comptime Host: type) type {
    return struct {
        pub fn watch(host: *Host, directory: []const u8, sink: zui.FileChangeSink) zui.FileWatchError!void {
            return host.desktopSession().file_watches.start(directory, sink, host.zuiWaker());
        }
    };
}

/// Reads up to `time_zones.TimeZones.read_capacity` zones at once from the
/// files of `/usr/share/zoneinfo`, or of `TZDIR`, off the polling thread.
/// `deinit` leaves an open read unanswered.
pub fn TimeZones(comptime Host: type) type {
    return struct {
        pub fn read(host: *Host, request: zui.ServiceRequest, name: []const u8, sink: zui.ServiceSink) zui.ServiceError!void {
            return host.desktopSession().time_zones.start(host.desktopSession().io, request, name, sink, host.zuiWaker());
        }
    };
}

/// Refuses paths, `file:` URLs and URLs over `services.Services.url_capacity` bytes.
pub fn OpenUrl(comptime Host: type) type {
    return struct {
        pub fn open(host: *Host, url: []const u8) zui.ServiceError!void {
            return host.desktopSession().services.openUrl(host.desktopSession().io, url);
        }
    };
}

/// Cuts the title to `services.Services.notification_title_capacity` bytes and
/// the body to `notification_body_capacity`. Returns `error.Busy` until the
/// daemon has taken the last one. `deinit` leaves a notification unanswered, and
/// closes it if the daemon has taken it.
pub fn Notifications(comptime Host: type) type {
    return struct {
        pub fn show(host: *Host, request: zui.ServiceRequest, notification: zui.Notification, sink: zui.ServiceSink) zui.ServiceError!void {
            return host.desktopSession().services.showNotification(host.desktopSession().io, request, notification, sink);
        }
    };
}

/// Shows one dialog at a time, and answers with up to
/// `services.Services.chosen_paths_capacity` bytes of paths. `deinit` closes an
/// open dialog and leaves it unanswered.
pub fn FileDialogs(comptime Host: type) type {
    return struct {
        pub fn show(host: *Host, window: zui.WindowId, request: zui.ServiceRequest, dialog: zui.FileDialog, sink: zui.ServiceSink) zui.ServiceError!void {
            if (!host.hasOpenWindow(window)) return error.Unavailable;
            return host.desktopSession().services.showFileDialog(host.desktopSession().io, request, window, dialog, sink);
        }
    };
}
