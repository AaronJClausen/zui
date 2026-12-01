const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");

const testing = std.testing;
const Allocator = std.mem.Allocator;

pub const ConformanceOptions = struct {
    /// A pipeline the backend can make, in its own language. Without one,
    /// pipelines are checked only to be refused when they hold no code,
    /// and nothing is drawn.
    pipeline: ?contract.PipelineDescription = null,
    /// A surface the backend can make a swapchain for, which it is also
    /// started for, as `StartOptions.surface`, so a backend whose device
    /// must be made on the window's own display can present to it.
    /// Without one, swapchains are not checked.
    surface: ?zui.Surface = null,
};

const capacities: contract.Capacities = .{
    .textures = 8,
    .buffers = 4,
    .pipelines = 2,
    .swapchains = 1,
    .fences = 1,
    .passes = 4,
    .draws = 8,
    .staging_bytes = 1 << 16,
};

const empty_pipeline: contract.PipelineDescription = .{ .name = "no code", .shaders = .{}, .target_format = .rgba8_unorm };

/// Fails unless `Backend` keeps the GPU contract: it starts, for
/// `options.surface` where there is one, reports what it can do, updates
/// textures in part, clears and keeps targets, refuses what it cannot
/// hold with the contract's errors, makes pipelines and draws with them,
/// makes, resizes and presents a swapchain, allocates nothing after
/// `zuiStart`, and starts again after it stops. Pixels a draw computes
/// are checked against the CPU reference elsewhere.
///
/// ```zig
/// test "the Vulkan backend keeps the GPU contract" {
///     try zui_gpu.expectGpuConforms(VulkanBackend, std.testing.allocator, .{ .pipeline = conformance_pipeline, .surface = window.surface() });
/// }
/// ```
pub fn expectGpuConforms(comptime Backend: type, gpa: Allocator, options: ConformanceOptions) !void {
    comptime zui.checkGpu(Backend, contract);
    var counting: std.testing.FailingAllocator = .init(gpa, .{});
    var backend: Backend = .{};
    try backend.zuiStart(counting.allocator(), &.{ .capacities = capacities, .surface = options.surface });
    {
        errdefer backend.zuiStop();
        const allocations_at_start = counting.allocations;
        const capabilities = backend.zuiCapabilities();
        try expectCapabilities(Backend, capabilities);
        try expectTexturesUpdateInPart(&backend, capabilities);
        try expectRefusals(&backend, capabilities);
        try expectClearsAndKeeps(&backend, capabilities);
        try expectPipelinesAndDraws(&backend, options.pipeline);
        if (options.surface) |surface| try expectSwapchain(&backend, surface);
        try testing.expectEqual(allocations_at_start, counting.allocations);
    }
    backend.zuiStop();
    try testing.expectEqual(counting.allocations, counting.deallocations);

    try backend.zuiStart(counting.allocator(), &.{ .capacities = capacities, .surface = options.surface });
    defer backend.zuiStop();
    try backend.zuiCreateTexture(texture(0), .{ .size = .{ 4, 4 }, .format = .rgba8_unorm });
}

fn texture(index: u32) contract.Texture {
    return @enumFromInt(index);
}

fn buffer(index: u32) contract.Buffer {
    return @enumFromInt(index);
}

fn expectCapabilities(comptime Backend: type, capabilities: contract.Capabilities) !void {
    try testing.expectEqual(Backend.zui_api, capabilities.api);
    try testing.expect(capabilities.max_texture_side >= 2048);
    try testing.expect(capabilities.sampled_formats.contains(.rgba8_unorm));
    try testing.expect(capabilities.sampled_formats.contains(.rg8_unorm));
    try testing.expect(capabilities.render_target_formats.contains(.rgba8_unorm));
    try testing.expect(capabilities.output_formats.contains(.sdr));
    try testing.expect(capabilities.corner_shapes.contains(.round));
    const declared: contract.SharingKinds = if (@hasDecl(Backend, "zui_sharing")) Backend.zui_sharing else .initEmpty();
    try testing.expect(capabilities.sharing.eql(declared));
}

fn expectTexturesUpdateInPart(backend: anytype, capabilities: contract.Capabilities) !void {
    const uses: contract.TextureUses = if (capabilities.read_back) .initMany(&.{ .sampled, .read_back }) else .initOne(.sampled);
    const size: [2]u32 = .{ 8, 8 };
    try backend.zuiCreateTexture(texture(0), .{ .size = size, .format = .rgba8_unorm, .uses = uses });
    defer backend.zuiDestroyTexture(texture(0));
    var expected: [8 * 8 * 4]u8 = undefined;
    for (&expected, 0..) |*byte, index| byte.* = @intCast(index % 251);
    try backend.zuiWriteTexture(texture(0), .whole(size), &expected);
    const region: contract.PixelRegion = .{ .x = 2, .y = 3, .width = 3, .height = 2 };
    const patch: [3 * 2 * 4]u8 = @splat(0xaa);
    try backend.zuiWriteTexture(texture(0), region, &patch);
    for (region.y..region.y + region.height) |row| @memset(expected[(row * size[0] + region.x) * 4 ..][0 .. region.width * 4], 0xaa);
    if (!capabilities.read_back) return;
    var read: [expected.len]u8 = undefined;
    try backend.zuiReadTexture(texture(0), .whole(size), &read);
    try testing.expectEqualSlices(u8, &expected, &read);
    var read_patch: [patch.len]u8 = undefined;
    try backend.zuiReadTexture(texture(0), region, &read_patch);
    try testing.expectEqualSlices(u8, &patch, &read_patch);

    try backend.zuiCreateTexture(texture(1), .{ .size = .{ 4, 2 }, .format = .rg8_unorm, .uses = uses });
    defer backend.zuiDestroyTexture(texture(1));
    const coverage: [4 * 2 * 2]u8 = .{ 0, 255, 0, 128, 0, 64, 0, 0, 0, 1, 0, 2, 0, 3, 0, 4 };
    try backend.zuiWriteTexture(texture(1), .whole(.{ 4, 2 }), &coverage);
    var read_coverage: [coverage.len]u8 = undefined;
    try backend.zuiReadTexture(texture(1), .whole(.{ 4, 2 }), &read_coverage);
    try testing.expectEqualSlices(u8, &coverage, &read_coverage);
}

fn expectRefusals(backend: anytype, capabilities: contract.Capabilities) !void {
    const oversize: contract.TextureDescription = .{ .size = .{ capabilities.max_texture_side + 1, 1 }, .format = .rgba8_unorm };
    try testing.expectError(error.Unsupported, backend.zuiCreateTexture(texture(0), oversize));
    try backend.zuiCreateTexture(texture(0), oversize.withSize(.{ capabilities.max_texture_side, 1 }));
    backend.zuiDestroyTexture(texture(0));

    const size: [2]u32 = .{ 256, 128 };
    try backend.zuiCreateTexture(texture(0), .{ .size = size, .format = .rgba8_unorm });
    defer backend.zuiDestroyTexture(texture(0));
    var past_staging: [256 * 128 * 4]u8 = undefined;
    @memset(&past_staging, 0);
    try testing.expectError(error.StagingFull, backend.zuiWriteTexture(texture(0), .whole(size), &past_staging));
    try backend.zuiExecute(&.{});
    try backend.zuiWriteTexture(texture(0), .whole(.{ 256, 64 }), past_staging[0 .. 256 * 64 * 4]);
    try backend.zuiExecute(&.{});
}

fn expectClearsAndKeeps(backend: anytype, capabilities: contract.Capabilities) !void {
    try expectClear(backend, capabilities, .rgba8_unorm, .{ 0.2, 0.4, 0.6, 1 }, &.{ 51, 102, 153, 255 });
    if (!capabilities.render_target_formats.contains(.rgba16_float)) return;
    var past_white: [8]u8 = undefined;
    for ([_]f16{ 1.5, 0.5, 0.25, 1 }, 0..) |channel, index| std.mem.writeInt(u16, past_white[index * 2 ..][0..2], @bitCast(channel), .little);
    try expectClear(backend, capabilities, .rgba16_float, .{ 1.5, 0.5, 0.25, 1 }, &past_white);
}

fn expectClear(backend: anytype, capabilities: contract.Capabilities, format: contract.TextureFormat, color: [4]f32, expected_texel: []const u8) !void {
    const size: [2]u32 = .{ 4, 4 };
    const uses: contract.TextureUses = if (capabilities.read_back) .initMany(&.{ .render_target, .read_back }) else .initOne(.render_target);
    try backend.zuiCreateTexture(texture(2), .{ .size = size, .format = format, .uses = uses });
    defer backend.zuiDestroyTexture(texture(2));
    try backend.zuiExecute(&.{.{ .target = .{ .texture = texture(2) }, .load = .{ .clear = color } }});
    try backend.zuiExecute(&.{.{ .target = .{ .texture = texture(2) } }});
    if (!capabilities.read_back) return;
    var read: [4 * 4 * 16]u8 = undefined;
    const texels = read[0 .. 4 * 4 * format.bytesPerTexel()];
    try backend.zuiReadTexture(texture(2), .whole(size), texels);
    var offset: usize = 0;
    while (offset < texels.len) : (offset += expected_texel.len) try testing.expectEqualSlices(u8, expected_texel, texels[offset..][0..expected_texel.len]);
}

fn expectPipelinesAndDraws(backend: anytype, maybe_pipeline: ?contract.PipelineDescription) !void {
    try testing.expectError(error.ShaderMissing, backend.zuiCreatePipeline(@enumFromInt(0), &empty_pipeline));
    const description = maybe_pipeline orelse return;
    const pipeline: contract.Pipeline = @enumFromInt(1);
    try backend.zuiCreatePipeline(pipeline, &description);

    const stride = @max(description.instance_stride, 1);
    try backend.zuiCreateBuffer(buffer(0), .{ .size = 2 * stride, .use = .instances });
    defer backend.zuiDestroyBuffer(buffer(0));
    try backend.zuiCreateBuffer(buffer(1), .{ .size = contract.uniform_alignment * 2, .use = .uniforms });
    defer backend.zuiDestroyBuffer(buffer(1));
    const zeros: [contract.uniform_alignment]u8 = @splat(0);
    try backend.zuiWriteBuffer(buffer(1), contract.uniform_alignment, &zeros);

    const size: [2]u32 = .{ 8, 8 };
    try backend.zuiCreateTexture(texture(3), .{ .size = size, .format = description.target_format, .uses = .initOne(.render_target) });
    defer backend.zuiDestroyTexture(texture(3));
    try backend.zuiCreateTexture(texture(4), .{ .size = .{ 2, 2 }, .format = .rgba8_unorm });
    defer backend.zuiDestroyTexture(texture(4));
    var draw: contract.Draw = .{
        .pipeline = pipeline,
        .instance_count = 2,
        .instances = .{ .buffer = buffer(0), .size = 2 * stride },
        .scissor = .{ .x = 2, .y = 2, .width = 4, .height = 4 },
    };
    draw.uniforms[0] = .{ .buffer = buffer(1), .offset = contract.uniform_alignment, .size = contract.uniform_alignment };
    draw.textures[0] = texture(4);
    try backend.zuiExecute(&.{
        .{ .target = .{ .texture = texture(3) }, .load = .{ .clear = .{ 0, 0, 0, 1 } }, .draws = &.{draw} },
        .{ .target = .{ .texture = texture(3) }, .draws = &.{ draw, draw } },
    });
}

fn expectSwapchain(backend: anytype, surface: zui.Surface) !void {
    const swapchain: contract.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface, .{ 16, 16 }));
    defer backend.zuiDestroySwapchain(swapchain);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try backend.zuiPresent(swapchain);
    try backend.zuiResizeSwapchain(swapchain, .{ 32, 8 });
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 1, 1, 1, 1 } } }});
    try backend.zuiPresent(swapchain);
}
