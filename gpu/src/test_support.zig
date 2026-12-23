const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");

const pipelines = zui_gpu.pipelines;

/// A material's pipeline drawing `zui.Color` instances into an `rgba8_unorm` target.
pub fn materialPipeline(material: zui_gpu.MaterialDescription) zui_gpu.PipelineDescription {
    return .{ .name = material.name, .shaders = material.shaders, .target_format = .rgba8_unorm, .instance_stride = pipelines.instanceStride(.color) };
}

/// A square-cornered, borderless rectangle filling `region`, as the drawing stage's `Primitive` writes it.
pub fn rectangle(comptime Primitive: type, region: zui_gpu.PixelRegion, color: zui.Color) Primitive {
    const left: f32 = @floatFromInt(region.x);
    const top: f32 = @floatFromInt(region.y);
    return .{ .rectangle = .{
        .header = .{ .kind = .rectangle, .clip = 0, .transform = 0 },
        .bounds = .{ left, top, left + @as(f32, @floatFromInt(region.width)), top + @as(f32, @floatFromInt(region.height)) },
        .radii = @splat(0),
        .edge = .{ .border_widths = @splat(0) },
        .first = color,
        .second = .transparent,
    } };
}

/// The buffer `writeInstances` makes; `Uniforms` holds buffer 0.
pub const instance_buffer: zui_gpu.Buffer = @enumFromInt(1);

/// Makes `instance_buffer` holding `primitives`, and returns the range a draw reads them from.
pub fn writeInstances(backend: anytype, comptime Primitive: type, primitives: []const Primitive) !zui_gpu.BufferRange {
    const bytes = std.mem.sliceAsBytes(primitives);
    try backend.zuiCreateBuffer(instance_buffer, .{ .size = @intCast(bytes.len), .use = .instances });
    try backend.zuiWriteBuffer(instance_buffer, 0, bytes);
    return .{ .buffer = instance_buffer, .size = @intCast(bytes.len) };
}

/// The clips' table, entry 0 the whole target, and an empty transforms table.
pub const Tables = struct {
    clips: zui_gpu.Texture,
    transforms: zui_gpu.Texture,

    /// Makes both tables as the textures `first_texture` and the one after it.
    pub fn init(backend: anytype, size: [2]u32, first_texture: u32) !Tables {
        const tables: Tables = .{ .clips = @enumFromInt(first_texture), .transforms = @enumFromInt(first_texture + 1) };
        try backend.zuiCreateTexture(tables.clips, .{ .size = .{ 1, 1 }, .format = .rgba32_float });
        const whole: [4]f32 = .{ 0, 0, @floatFromInt(size[0]), @floatFromInt(size[1]) };
        try backend.zuiWriteTexture(tables.clips, .whole(.{ 1, 1 }), std.mem.asBytes(&whole));
        try backend.zuiCreateTexture(tables.transforms, .{ .size = .{ 3, 1 }, .format = .rgba32_float });
        return tables;
    }

    /// Binds both tables to `draw`'s slots for them.
    pub fn bind(tables: Tables, draw: *zui_gpu.Draw) void {
        draw.textures[pipelines.texture_slots.clips] = tables.clips;
        draw.textures[pipelines.texture_slots.transforms] = tables.transforms;
    }
};

/// `DrawUniforms` at range 0 and a pass's own at range 1, in buffer 0.
pub const Uniforms = struct {
    const buffer: zui_gpu.Buffer = @enumFromInt(0);
    const pass_offset = zui_gpu.uniform_alignment;

    pass_size: u32 = 0,

    /// Makes the buffer, with room for the largest pass uniforms, and writes `DrawUniforms` for a target of `size`.
    pub fn init(backend: anytype, size: [2]u32) !Uniforms {
        try backend.zuiCreateBuffer(buffer, .{ .size = pass_offset + @sizeOf(pipelines.BlurUniforms), .use = .uniforms });
        const draw_uniforms: pipelines.DrawUniforms = .{ .target_size = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) } };
        try backend.zuiWriteBuffer(buffer, 0, std.mem.asBytes(&draw_uniforms));
        return .{};
    }

    /// Writes a pass's own uniforms, `value`, at the pass's range.
    pub fn write(uniforms: *Uniforms, backend: anytype, comptime range: u32, value: anytype) !void {
        comptime std.debug.assert(range == pipelines.uniform_ranges.pass);
        try backend.zuiWriteBuffer(buffer, pass_offset, std.mem.asBytes(&value));
        uniforms.pass_size = @sizeOf(@TypeOf(value));
    }

    /// Binds the draw's range, and the pass's once written, to `draw`.
    pub fn bind(uniforms: Uniforms, draw: *zui_gpu.Draw) void {
        draw.uniforms[pipelines.uniform_ranges.draw] = .{ .buffer = buffer, .size = @sizeOf(pipelines.DrawUniforms) };
        if (uniforms.pass_size != 0) draw.uniforms[pipelines.uniform_ranges.pass] = .{ .buffer = buffer, .offset = pass_offset, .size = uniforms.pass_size };
    }
};

/// Fails, printing the count and the backend's message, where `backend`'s validation layer reported an error.
pub fn expectNoValidationErrors(backend: anytype) !void {
    const errors = backend.validationErrorCount();
    if (errors == 0) return;
    var log_buffer: [4096]u8 = undefined;
    const reported = if (@hasDecl(@TypeOf(backend.*), "copyValidationLog")) backend.copyValidationLog(&log_buffer) else backend.failureMessage();
    std.debug.print("{t}'s validation layer reported {d} errors: {s}\n", .{ @TypeOf(backend.*).zui_api, errors, reported });
    return error.TestUnexpectedResult;
}
