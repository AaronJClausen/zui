const std = @import("std");
const core_build = @import("zui_core");
const CoreOptions = core_build.CoreOptions;
const checkedAsTested = core_build.checkedAsTested;
const typeChecked = core_build.typeChecked;
const coreModule = core_build.coreModule;

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would
    // rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const test_card_module = b.addModule("zui_test_card", testCardModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "snapshots" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Declare every scene headlessly on renderers that draw every command and none, in pixels and in cells, compare each scene's snapshot with snapshots/");
    const check_step = b.step("check", "Compile the tests, natively and for wasm32-freestanding, without running them");
    const approve_step = b.step("approve", "Write every scene's snapshot, in pixels and in cells, into snapshots/, as the tests now draw them");
    const truetype_dependency = b.dependency("zui_truetype", core_options.on(target, optimize));

    const tests = b.addTest(.{ .filters = test_filters, .root_module = testsModule(b, "src/tests.zig", target, optimize, core_options, test_card_module, truetype_dependency) });
    test_step.dependOn(&b.addRunArtifact(tests).step);
    check_step.dependOn(checkedAsTested(tests));

    const approve_snapshots = b.addExecutable(.{
        .name = "approve-snapshots",
        .root_module = testsModule(b, "src/approve_snapshots.zig", target, optimize, core_options, test_card_module, truetype_dependency),
    });
    const write_snapshots = b.addRunArtifact(approve_snapshots);
    write_snapshots.addArg(b.pathFromRoot("snapshots"));
    approve_step.dependOn(&write_snapshots.step);
    check_step.dependOn(typeChecked(approve_snapshots));

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_truetype_dependency = b.dependency("zui_truetype", core_options.on(browser_target, optimize));
    const browser_test_card_module = b.createModule(testCardModuleOptions(b, browser_target, optimize, core_options));
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-test-card-freestanding",
        .root_module = testsModule(b, "src/tests.zig", browser_target, optimize, core_options, browser_test_card_module, browser_truetype_dependency),
        .test_runner = .{ .path = b.path("src/freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    check_step.dependOn(&browser_tests.step);
}

fn testsModule(b: *std.Build, root_source_file: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, test_card_module: *std.Build.Module, truetype_dependency: *std.Build.Dependency) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path(root_source_file),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_test_card", .module = test_card_module },
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_app", .module = coreModule(b, target, optimize, core_options, "zui_app") },
            .{ .name = "zui_design", .module = coreModule(b, target, optimize, core_options, "zui_design") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "test_card_snapshots", .module = b.createModule(.{ .root_source_file = b.path("snapshots/approved.zig") }) },
            .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") },
            .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
        },
    });
}

fn testCardModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.alloc(std.Build.Module.Import, 7) catch @panic("out of memory");
    for (imports[0..5], [_][]const u8{ "zui", "zui_app", "zui_widgets", "zui_design", "zui_icons" }) |*import, name| {
        import.* = .{ .name = name, .module = coreModule(b, target, optimize, core_options, name) };
    }
    imports[5] = .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") };
    imports[6] = .{ .name = "zui_fonts", .module = b.dependency("zui_fonts", .{ .target = target, .optimize = optimize }).module("zui_fonts") };
    return .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .imports = imports };
}
