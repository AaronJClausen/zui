const std = @import("std");
const core_build = @import("zui_core");
const CoreOptions = core_build.CoreOptions;
const checkedAsTested = core_build.checkedAsTested;
const typeChecked = core_build.typeChecked;

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);
    const core = b.dependency("zui_core", core_options.on(target, optimize));
    const zui_profile = core.module("zui_profile");
    const statistics = core.module("zui_bench_statistics");

    const tool_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_profile", .module = zui_profile },
            .{ .name = "zui_bench_statistics", .module = statistics },
        },
    });
    const tool = b.addExecutable(.{ .name = "zui-profile", .root_module = tool_module });
    b.installArtifact(tool);

    const run_tool = b.addRunArtifact(tool);
    if (b.args) |arguments| run_tool.addArgs(arguments);
    b.step("run", "Run zui-profile with the arguments after --, such as `zig build run -- report zui-profile.trace`").dependOn(&run_tool.step);

    const injected = b.addExecutable(.{ .name = "zui-profile-injected", .root_module = b.createModule(.{
        .root_source_file = b.path("tests/injected.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = core.module("zui") },
            .{ .name = "zui_profile", .module = zui_profile },
            .{ .name = "zui_testing", .module = core.module("zui_testing") },
        },
    }) });
    const fixture_options = b.addOptions();
    fixture_options.addOptionPath("injected_path", injected.getEmittedBin());

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(.{
        .root_source_file = b.path("src/tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_profile", .module = zui_profile },
            .{ .name = "zui_bench_statistics", .module = statistics },
            .{ .name = "fixture", .module = fixture_options.createModule() },
        },
    }) });
    b.step("test", "Run the unit tests, which run the injected fixture under the profiler and analyze its traces").dependOn(&b.addRunArtifact(unit_tests).step);

    const check_step = b.step("check", "Compile zui-profile, the injected fixture and the tests for the selected target without running them");
    check_step.dependOn(typeChecked(tool));
    check_step.dependOn(&injected.step);
    check_step.dependOn(checkedAsTested(unit_tests));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tests" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);
}
