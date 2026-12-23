const std = @import("std");
const core_build = @import("zui_core");
const CoreOptions = core_build.CoreOptions;
const checkedAsTested = core_build.checkedAsTested;

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const core = b.dependency("zui_core", core_options.on(target, optimize));

    const themes_module = b.addModule("zui_themes", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zui", .module = core.module("zui") }},
    });

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = themes_module });
    const design_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(.{
        .root_source_file = b.path("src/tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = core.module("zui") },
            .{ .name = "zui_design", .module = core.module("zui_design") },
            .{ .name = "zui_color", .module = core.module("zui_color") },
            .{ .name = "zui_themes", .module = themes_module },
        },
    }) });

    const test_step = b.step("test", "Run the unit tests and resolve every design");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    test_step.dependOn(&b.addRunArtifact(design_tests).step);
    const check_step = b.step("check", "Compile the unit tests without running them");
    check_step.dependOn(checkedAsTested(unit_tests));
    check_step.dependOn(checkedAsTested(design_tests));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);
}
