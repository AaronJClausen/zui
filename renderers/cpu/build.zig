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

    const renderer_module = b.addModule("zui_cpu_renderer", rendererModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Draw frames offscreen through the renderer, its images among them, with an allocator that fails after init; write and read back windows' pixel layouts and an X server's setup; and on Windows present through GDI into a bitmap read back");
    const check_step = b.step("check", "Compile the tests without running them");

    const unit_tests_module = b.createModule(rendererModuleOptions(b, target, optimize, core_options));
    unit_tests_module.addImport("zui_testing", coreModule(b, target, optimize, core_options, "zui_testing"));
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = unit_tests_module });
    linkThroughLlvmOnLinux(unit_tests);
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const conformance_tests = b.addTest(.{ .filters = test_filters, .name = "zui-cpu-renderer-conformance", .root_module = conformanceModule(b, target, optimize, core_options, renderer_module) });
    linkThroughLlvmOnLinux(conformance_tests);
    const conformance_step = b.step("conformance", "Present every scene of the test card into a window never shown, through GDI on Windows, wl_shm on Wayland, or MIT-SHM and PutImage on X11 with ZUI_HOST_BACKEND=x11, each read back identical to its approved image; draw every scene offscreen at every scale, compared with the CPU reference; run zui's renderer suite through the window against the CPU reference; resize, add and destroy windows, with an allocator that fails after init; skipped without a display server");
    const conformance_run = b.addRunArtifact(conformance_tests);
    // Its outcome is the display server's, which ZUI_HOST_BACKEND names and the cache does not see.
    conformance_run.has_side_effects = true;
    conformance_step.dependOn(&conformance_run.step);
    check_step.dependOn(&conformance_tests.step);
}

/// The Wayland and X11 client libraries are opened at run time, through
/// libc's loader.
fn linksLibcOn(target: std.Build.ResolvedTarget) ?bool {
    return if (target.result.os.tag == .linux) true else null;
}

fn rendererModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
        .{ .name = "zui_draw", .module = b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw") },
        .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
        .{ .name = "zui_glyphs", .module = glyphsModule(b, target, optimize) },
    }) catch @panic("out of memory");
    return .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = linksLibcOn(target),
        .imports = imports,
    };
}

fn glyphsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    return b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs");
}

fn conformanceModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, renderer_module: *std.Build.Module) *std.Build.Module {
    const test_card_dependency = b.dependency("zui_test_card", core_options.on(target, optimize));
    const test_card_module = test_card_dependency.module("zui_test_card");
    const draw_dependency = b.dependency("zui_draw", core_options.on(target, optimize));
    return b.createModule(.{
        .root_source_file = b.path("src/conformance.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = linksLibcOn(target),
        .imports = &.{
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "zui_glyphs", .module = glyphsModule(b, target, optimize) },
            .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
            .{ .name = "zui_draw", .module = draw_dependency.module("zui_draw") },
            .{ .name = "zui_card_check", .module = draw_dependency.module("zui_card_check") },
            .{ .name = "zui_cpu_renderer", .module = renderer_module },
            .{ .name = "zui_test_card", .module = test_card_module },
            .{ .name = "test_card_headless", .module = draw_dependency.module("test_card_headless") },
            .{ .name = "test_card_approved_images", .module = draw_dependency.module("test_card_approved_images") },
        },
    });
}
