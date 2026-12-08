const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_host = @import("zui_host");
const zui_wire = @import("zui_wire");
const Frames = @import("support").Frames;
const Served = @import("served.zig").Served;
const Viewer = @import("viewer.zig").Viewer;
const ui_types = @import("ui.zig");

const Mode = union(enum) {
    /// Starts the served application as a child process and views it.
    both,
    serve: u16,
    connect: u16,
};

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const frames: Frames = try .from(arguments);
    switch (try parseMode(arguments)) {
        .serve => |port| try serve(init, port),
        .connect => |port| try view(init, port, frames),
        .both => {
            var child = try std.process.spawn(init.io, .{ .argv = &.{ arguments[0], "--serve", "0" }, .stdout = .pipe });
            defer child.kill(init.io);
            var line_buffer: [64]u8 = undefined;
            var child_output = child.stdout.?.reader(init.io, &line_buffer);
            const line = try child_output.interface.takeDelimiterExclusive('\n');
            try view(init, try std.fmt.parseInt(u16, std.mem.trim(u8, line, " \r"), 10), frames);
            const ended = try child.wait(init.io);
            if (ended != .exited or ended.exited != 0) return error.ServedApplicationFailed;
        },
    }
}

/// Listens on the loopback interface, prints the port it got, and runs the
/// application for the first connection until that connection ends.
fn serve(init: std.process.Init, port: u16) !void {
    var address: std.Io.net.IpAddress = .{ .ip4 = .loopback(port) };
    var server = try address.listen(init.io, .{});
    defer server.deinit(init.io);
    var stdout_buffer: [64]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    try stdout.interface.print("{d}\n", .{server.socket.address.getPort()});
    try stdout.interface.flush();

    const session = try init.gpa.create(zui_app.Session(Served));
    defer init.gpa.destroy(session);
    try session.start(.{ .gpa = init.gpa, .io = init.io, .process = init }, .{ .title = "zui remote, served" });
    defer session.stop();
    try session.host.attach(init.gpa, try server.accept(init.io));
    while (try session.frame()) {}
}

fn view(init: std.process.Init, port: u16, frames: Frames) !void {
    const gpa = init.gpa;
    const host = try gpa.create(zui_host.Host);
    defer gpa.destroy(host);
    host.setFieldsToDefaults();
    try host.init(init.io, .{ .title = "zui remote, drawn here and running elsewhere", .size = .{ 480, 360 } });
    defer host.deinit();
    var text: ui_types.Text = .{};
    var renderer: ui_types.Renderer = .{};
    try renderer.init(.{ .gpa = gpa, .io = init.io, .surface = host.zuiSurface(.main) }, &text);
    defer renderer.deinit();

    const viewer = try gpa.create(Viewer);
    defer gpa.destroy(viewer);
    try viewer.start(gpa, init.io, &text, .{ .ip4 = .loopback(port) }, host.zuiWaker());
    defer viewer.stop();
    var counting = frames;
    while (try viewer.turn(host, &renderer)) {
        if (counting.counted(host.zuiWaker()) == .stop) host.close();
    }
}

fn parseMode(arguments: []const [:0]const u8) !Mode {
    var mode: Mode = .both;
    var index: usize = 1;
    while (index < arguments.len) : (index += 1) {
        if (std.mem.eql(u8, arguments[index], "--frames")) {
            index += 1;
        } else if (std.mem.eql(u8, arguments[index], "--serve") and index + 1 < arguments.len) {
            index += 1;
            mode = .{ .serve = try std.fmt.parseInt(u16, arguments[index], 10) };
        } else if (std.mem.eql(u8, arguments[index], "--connect") and index + 1 < arguments.len) {
            index += 1;
            mode = .{ .connect = try std.fmt.parseInt(u16, arguments[index], 10) };
        } else {
            std.debug.print("expected --serve <port>, --connect <port> or --frames <n>\n", .{});
            return error.UnknownArgument;
        }
    }
    return mode;
}
