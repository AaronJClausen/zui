const std = @import("std");
const builtin = @import("builtin");
const Context = @import("context.zig").Context;
const elevation = @import("elevation.zig");
const restore_file = @import("restore_file.zig");
const setup = @import("setup.zig");

/// `zui-profile restore`: writes back what `setup` found, through the same
/// elevation, reads each value again, and removes the restore file once
/// every value is back.
pub fn run(context: *const Context, arguments: []const []const u8) !u8 {
    const out = context.out;
    defer out.flush() catch {};
    if (arguments.len != 0) {
        try out.writeAll("zui-profile: restore takes no arguments\n");
        return 2;
    }
    const saved = (try restore_file.load(context.io, context.arena, context.restore_path)) orelse {
        try out.writeAll("zui-profile: nothing to restore\n");
        return 0;
    };
    const date, const time = restore_file.dateAndTime(saved.set_up_at);
    try out.print("zui-profile restore puts back what setup found on {s} at {s}", .{ date, time });

    if (saved.files.len > 0) {
        try out.writeAll(", by running:\n");
        try context.elevation.writeCommands(context.arena, out, saved.files);
        context.elevation.writeFiles(context.io, context.arena, context.root, saved.files) catch |err| {
            try out.print("zui-profile: the restore failed: {t}; {s} is kept\n", .{ err, context.restore_path });
            return 1;
        };
        const differing = try setup.differingFiles(context, saved.files);
        if (differing.len > 0) {
            try setup.writeDiffering(out, differing);
            try out.print("zui-profile: not every value is back; {s} is kept\n", .{context.restore_path});
            return 1;
        }
    } else if (saved.power) |power| {
        try out.writeAll(", through an elevated copy of zui-profile, which Windows asks you to allow, running:\n");
        for (try power.commands(context.arena)) |argv| {
            try out.writeAll(" ");
            for (argv) |word| try out.print(" {s}", .{word});
            try out.writeByte('\n');
        }
        if (builtin.os.tag != .windows) {
            try out.print("zui-profile: {s} holds Windows' power settings; restore it on Windows\n", .{context.restore_path});
            return 1;
        }
        try out.flush();
        elevation.applyPowerElevated(context.io, context.arena, power) catch |err| {
            try out.print("zui-profile: the restore failed: {t}; {s} is kept\n", .{ err, context.restore_path });
            return 1;
        };
        if (!try setup.powerSettingsAre(context, power)) {
            try out.print("zui-profile: not every value is back; {s} is kept\n", .{context.restore_path});
            return 1;
        }
    } else {
        try out.writeAll(":\n");
    }
    try restore_file.remove(context.io, context.restore_path);
    try out.writeAll("zui-profile: restored\n");
    return 0;
}
