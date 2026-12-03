const std = @import("std");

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
    check_step.dependOn(&tool.step);
    check_step.dependOn(&injected.step);
    check_step.dependOn(&unit_tests.step);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tests" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);
}

/// Core's options as the package depending on this one gave them, each
/// passed on only when given: core instantiated with other options is a
/// second `zui` module, whose types match no one else's.
const CoreOptions = struct {
    debug: ?bool,
    sanitize_thread: ?bool,
    tracy: ?bool,
    profile: ?bool,
    profile_commit: ?bool,

    fn declare(b: *std.Build) CoreOptions {
        return .{
            .debug = b.option(bool, "zui-debug", "Keep id names for diagnostics, as core does"),
            .sanitize_thread = b.option(bool, "zui-sanitize-thread", "Build zui and its modules with ThreadSanitizer, through LLVM (Linux)"),
            .tracy = b.option(bool, "zui-tracy", "Link Tracy's client into zui, so zui_tracy.Tracer traces into the Tracy profiler"),
            .profile = b.option(bool, "zui-profile", "Build zui_profile's collector into zui, so zui_profile.Tracer and zone(@src()) record into a trace"),
            .profile_commit = b.option(bool, "zui-profile-commit", "Stamp a profiled build with git's commit, which every commit then rebuilds; false for builds that only check or test it"),
        };
    }

    /// `b.dependency`'s arguments for a package on core.
    fn on(options: CoreOptions, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) DependencyArguments {
        return .{ .target = target, .optimize = optimize, .@"zui-debug" = options.debug, .@"zui-sanitize-thread" = options.sanitize_thread, .@"zui-tracy" = options.tracy, .@"zui-profile" = options.profile, .@"zui-profile-commit" = options.profile_commit };
    }

    const DependencyArguments = struct {
        target: std.Build.ResolvedTarget,
        optimize: std.builtin.OptimizeMode,
        @"zui-debug": ?bool,
        @"zui-sanitize-thread": ?bool,
        @"zui-tracy": ?bool,
        @"zui-profile": ?bool,
        @"zui-profile-commit": ?bool,
    };
};
