const std = @import("std");
const core_build = @import("zui_core");
const CoreOptions = core_build.CoreOptions;
const checkedAsTested = core_build.checkedAsTested;
const typeChecked = core_build.typeChecked;
const coreModule = core_build.coreModule;
const testCardModule = @import("zui_gpu").testCardModule;

pub fn build(b: *std.Build) void {
    // Same seed every local build, so a cached test run is reused.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = core_build.targetLinkingNoSystemLibrary(b);
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const backend_module = b.addModule("zui_gpu_direct3d", backendModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "On Direct3D 12, run the backend through the GPU contract's conformance suite, make and run every pipeline of the drawing stage, and draw every scene of the test card, compared with its approved image; skipped where no adapter, WARP among them, starts");
    const check_step = b.step("check", "Compile the tests without running them");

    const unit_tests_module = b.createModule(backendModuleOptions(b, target, optimize, core_options));
    unit_tests_module.addImport("zui_draw", drawModule(b, target, optimize, core_options));
    unit_tests_module.addImport("zui_gpu_test_support", gpuModule(b, target, optimize, core_options, "zui_gpu_test_support"));
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = unit_tests_module });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(checkedAsTested(unit_tests));

    const card_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-direct3d-test-card", .root_module = testCardModule(b, target, optimize, core_options, "zui_gpu_direct3d", backend_module, "src/test_card_tests.zig") });
    test_step.dependOn(&b.addRunArtifact(card_tests).step);
    check_step.dependOn(checkedAsTested(card_tests));

    const conformance_module = testCardModule(b, target, optimize, core_options, "zui_gpu_direct3d", backend_module, "src/conformance.zig");
    conformance_module.addImport("zui_gpu_test_windows", gpuModule(b, target, optimize, core_options, "zui_gpu_test_windows"));
    conformance_module.addImport("zui_gpu_test_support", gpuModule(b, target, optimize, core_options, "zui_gpu_test_support"));
    const conformance_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-direct3d-conformance", .root_module = conformance_module });
    const conformance_step = b.step("conformance", "On Direct3D 12, run the GPU contract's conformance suite on a Win32 window's swapchain, draw every scene of the test card into the window, read back before each present and compared with its approved image, and check a transparent and an scRGB swapchain, a window resized behind its swapchain's back and one destroyed; skipped on any system but Windows and where no adapter starts");
    const conformance_run = b.addRunArtifact(conformance_tests);
    // Its outcome is the adapter's, which ZUI_DIRECT3D12_ADAPTER names and the cache does not see.
    conformance_run.has_side_effects = true;
    conformance_step.dependOn(&conformance_run.step);
    check_step.dependOn(typeChecked(conformance_tests));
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
    };
}

fn gpuModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_gpu", core_options.on(target, optimize)).module(name);
}

fn drawModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) *std.Build.Module {
    return b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw");
}
