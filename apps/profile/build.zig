const std = @import("std");
const core_build = @import("zui_core");
const CoreOptions = core_build.CoreOptions;
const checkedAsTested = core_build.checkedAsTested;
const coreModule = core_build.coreModule;

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would
    // rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const viewer_module = b.addModule("zui_profile_viewer", viewerModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tests" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Load a real trace and its report headlessly, declare every screen with its diagnostics ok and nothing allocated after init");
    const check_step = b.step("check", "Compile the tests natively, and the viewer for wasm32-freestanding, without running them");

    const tests = b.addTest(.{ .filters = test_filters, .root_module = testsModule(b, target, optimize, core_options, viewer_module) });
    test_step.dependOn(&b.addRunArtifact(tests).step);
    check_step.dependOn(checkedAsTested(tests));

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_viewer_module = b.createModule(viewerModuleOptions(b, browser_target, optimize, core_options));
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-profile-viewer-freestanding",
        .root_module = testsModule(b, browser_target, optimize, core_options, browser_viewer_module),
        .test_runner = .{ .path = b.path("src/freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    check_step.dependOn(&browser_tests.step);
}

fn testsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, viewer_module: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("src/tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_profile_viewer", .module = viewer_module },
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_app", .module = coreModule(b, target, optimize, core_options, "zui_app") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "zui_truetype", .module = b.dependency("zui_truetype", core_options.on(target, optimize)).module("zui_truetype") },
            .{ .name = "fixture", .module = b.createModule(.{ .root_source_file = b.path("tests/fixture.zig") }) },
        },
    });
}

fn viewerModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const core_names = [_][]const u8{ "zui", "zui_app", "zui_widgets", "zui_widgets_data", "zui_widgets_views", "zui_design", "zui_profile" };
    const imports = b.allocator.alloc(std.Build.Module.Import, core_names.len + 2) catch @panic("out of memory");
    for (imports[0..core_names.len], core_names) |*import, name| {
        import.* = .{ .name = name, .module = coreModule(b, target, optimize, core_options, name) };
    }
    imports[core_names.len] = .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") };
    imports[core_names.len + 1] = .{ .name = "zui_fonts", .module = b.dependency("zui_fonts", .{ .target = target, .optimize = optimize }).module("zui_fonts") };
    return .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .imports = imports };
}
