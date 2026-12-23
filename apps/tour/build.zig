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

    const tour_module = b.addModule("zui_tour", tourModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Declare every screen headlessly on renderers that draw every command and none, in pixels and in cells");
    const check_step = b.step("check", "Compile the tests natively, and the tour for wasm32-freestanding, without running them");
    const port_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(.{ .root_source_file = b.path("src/port/tests.zig"), .target = target, .optimize = optimize }) });
    test_step.dependOn(&b.addRunArtifact(port_tests).step);
    check_step.dependOn(checkedAsTested(port_tests));
    const freestanding_port = b.addExecutable(.{
        .name = "zui-tour-port-freestanding",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/port/freestanding_check.zig"),
            .target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding }),
            .optimize = optimize,
        }),
    });
    freestanding_port.entry = .disabled;
    freestanding_port.rdynamic = true;
    _ = freestanding_port.getEmittedBin();
    check_step.dependOn(&freestanding_port.step);

    const tests = addTourTests(b, target, optimize, core_options, tour_module, test_filters);
    test_step.dependOn(&b.addRunArtifact(tests).step);
    check_step.dependOn(checkedAsTested(tests));

    var profiled_options = core_options;
    profiled_options.profile = true;
    profiled_options.profile_commit = false;
    const profiled_tour_module = b.createModule(tourModuleOptions(b, target, optimize, profiled_options));
    check_step.dependOn(&addTourTests(b, target, optimize, profiled_options, profiled_tour_module, test_filters).step);

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_truetype_dependency = b.dependency("zui_truetype", core_options.on(browser_target, optimize));
    const freestanding_tour = b.addExecutable(.{
        .name = "zui-tour-freestanding",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/freestanding.zig"),
            .target = browser_target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui_tour", .module = b.createModule(tourModuleOptions(b, browser_target, optimize, core_options)) },
                .{ .name = "zui", .module = coreModule(b, browser_target, optimize, core_options, "zui") },
                .{ .name = "zui_truetype", .module = browser_truetype_dependency.module("zui_truetype") },
            },
        }),
    });
    freestanding_tour.entry = .disabled;
    freestanding_tour.rdynamic = true;
    _ = freestanding_tour.getEmittedBin();
    check_step.dependOn(&freestanding_tour.step);
}

fn addTourTests(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, tour_module: *std.Build.Module, test_filters: []const []const u8) *std.Build.Step.Compile {
    const truetype_dependency = b.dependency("zui_truetype", core_options.on(target, optimize));
    return b.addTest(.{ .filters = test_filters, .root_module = b.createModule(.{
        .root_source_file = b.path("src/tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_tour", .module = tour_module },
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_app", .module = coreModule(b, target, optimize, core_options, "zui_app") },
            .{ .name = "zui_design", .module = coreModule(b, target, optimize, core_options, "zui_design") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") },
            .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
        },
    }) });
}

fn tourModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.alloc(std.Build.Module.Import, 18) catch @panic("out of memory");
    for (imports[0..15], [_][]const u8{ "zui", "zui_app", "zui_widgets", "zui_widgets_data", "zui_widgets_views", "zui_reflect", "zui_async", "zui_debug", "zui_tracy", "zui_profile", "zui_motion", "zui_design", "zui_locale", "zui_appearance", "zui_icons" }) |*import, name| {
        import.* = .{ .name = name, .module = coreModule(b, target, optimize, core_options, name) };
    }
    imports[15] = .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") };
    imports[16] = .{ .name = "zui_fonts", .module = b.dependency("zui_fonts", .{ .target = target, .optimize = optimize }).module("zui_fonts") };
    imports[17] = .{ .name = "zui_themes", .module = b.dependency("zui_themes", core_options.on(target, optimize)).module("zui_themes") };
    return .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .imports = imports };
}
