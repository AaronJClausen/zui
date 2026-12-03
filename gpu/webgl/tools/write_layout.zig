//! ```sh
//! write-webgl2-layout > webgl2_layout.mjs
//! ```
//! Writes the module the executor imports: every record's size and field
//! offsets, every status and enumeration it reads, and the WebGL names
//! and binding layout it binds by, all from the backend's own Zig.

const std = @import("std");
const zui_gpu = @import("zui_gpu");
const records = @import("records");

pub fn main(init: std.process.Init) !void {
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &buffer);
    try writeLayout(&stdout.interface);
    try stdout.interface.flush();
}

fn writeLayout(writer: *std.Io.Writer) !void {
    try writer.writeAll("// Written by zui_gpu_webgl's write-webgl2-layout from the backend's records.\nexport const layout = {\n");
    try writer.print("  none: {d},\n", .{records.none});
    try writer.print("  max_texture_bindings: {d},\n", .{zui_gpu.max_texture_bindings});
    try writer.print("  max_uniform_bindings: {d},\n", .{zui_gpu.max_uniform_bindings});
    try writer.print("  uniform_alignment: {d},\n", .{zui_gpu.uniform_alignment});
    try writer.print("  setup_texture_unit: {d},\n", .{records.setup_texture_unit});
    try writer.print("  read_format: \"{s}\",\n", .{records.read_format});
    inline for (.{ .{ "status", records.Status }, .{ "image_tables", records.ImageTable }, .{ "loads", records.Load }, .{ "failed_stages", records.FailedStage } }) |named| {
        try writer.print("  {s}: ", .{named[0]});
        try writeEnum(writer, named[1]);
        try writer.writeAll(",\n");
    }
    try writer.writeAll("  extensions: [");
    inline for (comptime std.enums.values(records.Extension), 0..) |extension, index| {
        if (index != 0) try writer.writeAll(", ");
        try writer.print("\"{t}\"", .{extension});
    }
    try writer.writeAll("],\n");

    try writer.writeAll("  texture_formats: [");
    for (std.enums.values(zui_gpu.TextureFormat), 0..) |format, index| {
        const names = records.texelNames(format);
        if (index != 0) try writer.writeAll(", ");
        try writer.print("{{ name: \"{t}\", internal_format: \"{s}\", format: \"{s}\", type: \"{s}\", array: \"{s}\" }}", .{ format, names.internal_format, names.format, names.type, names.array });
    }
    try writer.writeAll("],\n  read_types: [");
    for (std.enums.values(records.ReadType), 0..) |read_type, index| {
        const names = records.readNames(read_type);
        if (index != 0) try writer.writeAll(", ");
        try writer.print("{{ type: \"{s}\", array: \"{s}\" }}", .{ names.type, names.array });
    }
    try writer.writeAll("],\n  buffer_targets: [");
    for (std.enums.values(zui_gpu.BufferUse), 0..) |use, index| {
        if (index != 0) try writer.writeAll(", ");
        try writer.print("\"{s}\"", .{records.bufferTarget(use)});
    }
    try writer.writeAll("],\n  blends: [");
    for (std.enums.values(zui_gpu.Blend), 0..) |blend, index| {
        const factors = records.blendFactors(blend);
        if (index != 0) try writer.writeAll(", ");
        try writer.print("{{ source: \"{s}\", destination: \"{s}\" }}", .{ factors.source, factors.destination });
    }
    try writer.writeAll("],\n  power_preferences: [");
    for (std.enums.values(zui_gpu.PowerPreference), 0..) |power, index| {
        if (index != 0) try writer.writeAll(", ");
        try writer.print("\"{s}\"", .{records.powerPreference(power)});
    }
    try writer.writeAll("],\n  attribute_sets: [");
    for (std.enums.values(records.AttributeSet), 0..) |set, set_index| {
        if (set_index != 0) try writer.writeAll(", ");
        try writer.writeAll("[");
        for (records.attributesOf(set), 0..) |attribute, index| {
            const names = records.attributeNames(attribute.format);
            if (index != 0) try writer.writeAll(", ");
            try writer.print("{{ location: {d}, offset: {d}, size: {d}, type: \"{s}\", integer: {}, normalized: {} }}", .{ attribute.location, attribute.offset, names.size, names.type, names.integer, names.normalized });
        }
        try writer.writeAll("]");
    }
    try writer.writeAll("],\n");
    try writer.print("  texture_names: {f},\n", .{std.json.fmt(zui_gpu.pipelines.opengl_names.textures, .{})});
    try writer.print("  uniform_block_names: {f},\n", .{std.json.fmt(zui_gpu.pipelines.opengl_names.uniform_blocks, .{})});
    inline for (.{ .{ "start_report", records.StartReport }, .{ "pass_record", records.PassRecord }, .{ "draw_record", records.DrawRecord } }) |named| {
        try writer.print("  {s}: ", .{named[0]});
        try writeRecord(writer, named[1]);
        try writer.writeAll(",\n");
    }
    try writer.writeAll("};\n");
}

fn writeEnum(writer: *std.Io.Writer, comptime Enum: type) !void {
    try writer.writeAll("{ ");
    inline for (comptime std.enums.values(Enum), 0..) |value, index| {
        if (index != 0) try writer.writeAll(", ");
        try writer.print("{t}: {d}", .{ value, @intFromEnum(value) });
    }
    try writer.writeAll(" }");
}

/// `{ bytes, <field>: <where>, ... }`, each field's place a byte offset;
/// a struct's `{ at, <field>: <offset within it>, ... }`, and an array's
/// `{ at, stride, count }`, with its elements' fields when they are
/// structs.
fn writeRecord(writer: *std.Io.Writer, comptime Record: type) !void {
    try writer.print("{{ bytes: {d}", .{@sizeOf(Record)});
    try writeFields(writer, Record);
    try writer.writeAll(" }");
}

fn writeFields(writer: *std.Io.Writer, comptime Struct: type) !void {
    inline for (@typeInfo(Struct).@"struct".fields) |field| {
        try writer.print(", {s}: ", .{field.name});
        try writePlace(writer, field.type, @offsetOf(Struct, field.name));
    }
}

fn writePlace(writer: *std.Io.Writer, comptime Field: type, at: usize) !void {
    switch (@typeInfo(Field)) {
        .array => |array| {
            try writer.print("{{ at: {d}, stride: {d}, count: {d}", .{ at, @sizeOf(array.child), array.len });
            if (@typeInfo(array.child) == .@"struct") try writeFields(writer, array.child);
            try writer.writeAll(" }");
        },
        .@"struct" => {
            try writer.print("{{ at: {d}", .{at});
            try writeFields(writer, Field);
            try writer.writeAll(" }");
        },
        else => try writer.print("{d}", .{at}),
    }
}
