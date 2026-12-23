const std = @import("std");
const core_build = @import("zui_core");
const CoreOptions = core_build.CoreOptions;
const coreModule = core_build.coreModule;
const linkThroughLlvmOnLinux = core_build.linkThroughLlvmOnLinux;
const testCardModule = @import("zui_gpu").testCardModule;
const dynamic_loader = @import("src/dynamic_loader.zig");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const backend_module = b.addModule("zui_gpu_vulkan", backendModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "On Vulkan 1.3, run the backend through the GPU contract's conformance suite, make and run every pipeline of the drawing stage, and draw every scene of the test card, compared with its approved image; skipped where no Vulkan loader or physical device starts");
    const check_step = b.step("check", "Compile the tests without running them");

    const unit_tests_module = b.createModule(backendModuleOptions(b, target, optimize, core_options));
    unit_tests_module.addImport("zui_draw", drawModule(b, target, optimize, core_options));
    unit_tests_module.addImport("zui_gpu_test_support", gpuModule(b, target, optimize, core_options, "zui_gpu_test_support"));
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = unit_tests_module });
    linkThroughLlvmOnLinux(unit_tests);
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const card_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-vulkan-test-card", .root_module = testCardModule(b, target, optimize, core_options, "zui_gpu_vulkan", backend_module, "src/test_card_tests.zig") });
    linkThroughLlvmOnLinux(card_tests);
    test_step.dependOn(&b.addRunArtifact(card_tests).step);
    check_step.dependOn(&card_tests.step);

    const conformance_module = testCardModule(b, target, optimize, core_options, "zui_gpu_vulkan", backend_module, "src/conformance.zig");
    conformance_module.addImport("zui_gpu_test_windows", gpuModule(b, target, optimize, core_options, "zui_gpu_test_windows"));
    const conformance_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-vulkan-conformance", .root_module = conformance_module });
    linkThroughLlvmOnLinux(conformance_tests);
    const conformance_step = b.step("conformance", "On Vulkan 1.3, run the GPU contract's conformance suite on a window's swapchain, and draw every scene of the test card into the window, read back before each present and compared with its approved image (Win32 on Windows, where a window resized and one destroyed are checked too; elsewhere Wayland, or X11 with ZUI_HOST_BACKEND=x11; skipped without the display server or a Vulkan device)");
    const conformance_run = b.addRunArtifact(conformance_tests);
    // Its outcome is the display server's, which ZUI_HOST_BACKEND names and the cache does not see.
    conformance_run.has_side_effects = true;
    conformance_step.dependOn(&conformance_run.step);
    if (target.result.os.tag == .linux or target.result.os.tag == .windows) check_step.dependOn(&conformance_tests.step);
}

fn backendModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
        .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
    }) catch @panic("out of memory");
    return .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = imports,
        .link_libc = if (dynamic_loader.opensWithDlopen(target.result.os.tag)) true else null, // for dlopen
        .sanitize_thread = core_options.sanitize_thread,
    };
}

fn gpuModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_gpu", core_options.on(target, optimize)).module(name);
}

fn drawModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) *std.Build.Module {
    return b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw");
}
