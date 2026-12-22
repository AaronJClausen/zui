const std = @import("std");
const core_build = @import("zui_core");
const CoreOptions = core_build.CoreOptions;
const coreModule = core_build.coreModule;
const linkThroughLlvmOnLinux = core_build.linkThroughLlvmOnLinux;

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const renderer_module = b.addModule("zui_gpu_renderer", rendererModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "bench" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Test the renderer on recording backends, start Direct3D 12 after a backend that fails, start OpenGL with Vulkan switched off by ZUI_GPU_BACKENDS on Linux, Vulkan with Direct3D 12 switched off on Windows, and the CPU renderer with every backend switched off, and draw every scene of the test card through the renderer with an allocator that fails after init, compared with its approved image, and through the CPU renderer where a recording backend made to fail is the only one, identical to it; Direct3D 12's tests skipped where no adapter, WARP among them, starts");
    const check_step = b.step("check", "Compile the tests without running them");

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(rendererModuleOptions(b, target, optimize, core_options)) });
    linkThroughLlvmOnLinux(unit_tests);
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const card_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-renderer-test-card", .root_module = testCardModule(b, target, optimize, core_options, renderer_module, "src/test_card_tests.zig") });
    linkThroughLlvmOnLinux(card_tests);
    test_step.dependOn(&b.addRunArtifact(card_tests).step);
    check_step.dependOn(&card_tests.step);

    const conformance_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-renderer-conformance", .root_module = testCardModule(b, target, optimize, core_options, renderer_module, "src/conformance.zig") });
    linkThroughLlvmOnLinux(conformance_tests);
    const conformance_step = b.step("conformance", "On each backend this target tries (Direct3D 12 and Vulkan on Windows; Vulkan, OpenGL and OpenGL ES on Linux), run zui's renderer suite through the renderer into offscreen surfaces, with backdrop blurs and materials, and compared with the CPU reference at every scale of the suite, offscreen in either format and presented to a window never shown in each format the backend presents (Win32; Wayland, or X11 with ZUI_HOST_BACKEND=x11); attach, resize and detach windows, with an allocator that fails after init; lose a Win32 window on Direct3D 12 and Vulkan; with ZUI_GPU_BACKENDS=none, present every scene of the test card into a window through the CPU renderer, identical to its approved image; skipped where no backend or no display server is reachable");
    const run_conformance = b.addRunArtifact(conformance_tests);
    // What it checks depends on the display server and driver the environment names, which the cache does not see.
    run_conformance.has_side_effects = true;
    conformance_step.dependOn(&run_conformance.step);
    check_step.dependOn(&conformance_tests.step);

    const blur_bench = b.addExecutable(.{ .name = "zui-gpu-renderer-blur-bench", .root_module = blurBenchModule(b, target, core_options) });
    linkThroughLlvmOnLinux(blur_bench);
    const run_blur_bench = b.addRunArtifact(blur_bench);
    run_blur_bench.has_side_effects = true;
    if (b.args) |arguments| run_blur_bench.addArgs(arguments);
    b.step("bench-blur", "Time one backdrop blur over 2560x1440 pixels at each radius, on each backend this machine starts, in ReleaseFast: -- [--repeats <count>]").dependOn(&run_blur_bench.step);
    check_step.dependOn(&blur_bench.step);
}

fn blurBenchModule(b: *std.Build, target: std.Build.ResolvedTarget, core_options: CoreOptions) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("bench/backdrop_blur.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{
            .{ .name = "zui", .module = coreModule(b, target, .ReleaseFast, core_options, "zui") },
            .{ .name = "zui_app", .module = coreModule(b, target, .ReleaseFast, core_options, "zui_app") },
            .{ .name = "zui_truetype", .module = b.dependency("zui_truetype", core_options.on(target, .ReleaseFast)).module("zui_truetype") },
            .{ .name = "zui_gpu_renderer", .module = b.createModule(rendererModuleOptions(b, target, .ReleaseFast, core_options)) },
        },
    });
}

fn rendererModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
        .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
        .{ .name = "zui_draw", .module = b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw") },
        .{ .name = "zui_glyphs", .module = glyphsModule(b, target, optimize) },
        .{ .name = "zui_gpu_direct3d", .module = b.dependency("zui_gpu_direct3d", core_options.on(target, optimize)).module("zui_gpu_direct3d") },
        .{ .name = "zui_gpu_gl", .module = b.dependency("zui_gpu_gl", core_options.on(target, optimize)).module("zui_gpu_gl") },
        .{ .name = "zui_gpu_vulkan", .module = b.dependency("zui_gpu_vulkan", core_options.on(target, optimize)).module("zui_gpu_vulkan") },
        .{ .name = "zui_cpu_renderer", .module = b.dependency("zui_cpu_renderer", core_options.on(target, optimize)).module("zui_cpu_renderer") },
    }) catch @panic("out of memory");
    return .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = imports,
    };
}

fn glyphsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    return b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs");
}

fn testCardModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, renderer_module: *std.Build.Module, root_path: []const u8) *std.Build.Module {
    const test_card_dependency = b.dependency("zui_test_card", core_options.on(target, optimize));
    const test_card_module = test_card_dependency.module("zui_test_card");
    const zui_truetype = b.dependency("zui_truetype", core_options.on(target, optimize)).module("zui_truetype");
    const draw_dependency = b.dependency("zui_draw", core_options.on(target, optimize));
    return b.createModule(.{
        .root_source_file = b.path(root_path),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_app", .module = coreModule(b, target, optimize, core_options, "zui_app") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
            .{ .name = "zui_draw", .module = b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw") },
            .{ .name = "zui_gpu_direct3d", .module = b.dependency("zui_gpu_direct3d", core_options.on(target, optimize)).module("zui_gpu_direct3d") },
            .{ .name = "zui_gpu_gl", .module = b.dependency("zui_gpu_gl", core_options.on(target, optimize)).module("zui_gpu_gl") },
            .{ .name = "zui_gpu_vulkan", .module = b.dependency("zui_gpu_vulkan", core_options.on(target, optimize)).module("zui_gpu_vulkan") },
            .{ .name = "zui_truetype", .module = zui_truetype },
            .{ .name = "zui_glyphs", .module = glyphsModule(b, target, optimize) },
            .{ .name = "zui_gpu_renderer", .module = renderer_module },
            .{ .name = "zui_test_card", .module = test_card_module },
            .{ .name = "test_card_headless", .module = draw_dependency.module("test_card_headless") },
            .{ .name = "test_card_approved_images", .module = draw_dependency.module("test_card_approved_images") },
        },
    });
}
