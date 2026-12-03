const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "examples" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const core = b.dependency("zui_core", core_options.on(target, optimize));
    const zui_module = core.module("zui");
    const zui_testing_module = core.module("zui_testing");
    const zui_glyphs_module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs");
    const zui_app_module = core.module("zui_app");

    const backend_module = b.addModule("zui_terminal", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_glyphs", .module = zui_glyphs_module },
        },
    });

    const test_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_glyphs", .module = zui_glyphs_module },
            .{ .name = "zui_testing", .module = zui_testing_module },
        },
    });
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = test_module });
    const test_step = b.step("test", "Run the backend's unit tests and zui's renderer suite");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const conformance_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(.{
        .root_source_file = b.path("src/conformance.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_terminal", .module = backend_module },
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_testing", .module = zui_testing_module },
            .{ .name = "zui_app", .module = zui_app_module },
        },
    }) });
    const run_conformance = b.addRunArtifact(conformance_tests);
    b.step("conformance", "Run zui's renderer suite against the renderer").dependOn(&run_conformance.step);
    test_step.dependOn(&run_conformance.step);

    const check_step = b.step("check", "Compile the backend and the targets without producing output");
    check_step.dependOn(&unit_tests.step);
    const tour_step = b.step("tour", "Run zui's tour in this terminal (Ctrl+C or Ctrl+Q quits); --dump --screen <name> prints a screen's glyphs");
    const test_card_step = b.step("test-card", "Run zui's test card in this terminal (Ctrl+C or Ctrl+Q quits); --dump --frames 6 prints every scene's glyphs, --dump --check compares their cells with snapshots/");
    const truetype_dependency = b.dependency("zui_truetype", core_options.on(target, optimize));
    const tour = b.addExecutable(.{
        .name = "zui-terminal-tour",
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/tour.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui_terminal", .module = backend_module },
                .{ .name = "zui", .module = zui_module },
                .{ .name = "zui_app", .module = zui_app_module },
                .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
                .{ .name = "zui_tour", .module = b.dependency("zui_tour", core_options.on(target, optimize)).module("zui_tour") },
            },
        }),
    });
    b.installArtifact(tour);
    check_step.dependOn(&tour.step);
    const run_tour = b.addRunArtifact(tour);
    run_tour.stdio = .inherit;
    if (b.args) |arguments| run_tour.addArgs(arguments);
    tour_step.dependOn(&run_tour.step);

    const test_card_dependency = b.dependency("zui_test_card", core_options.on(target, optimize));
    const test_card = b.addExecutable(.{
        .name = "zui-terminal-test-card",
        .root_module = b.createModule(.{
            .root_source_file = b.path("examples/test_card.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui_terminal", .module = backend_module },
                .{ .name = "zui", .module = zui_module },
                .{ .name = "zui_app", .module = zui_app_module },
                .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
                .{ .name = "zui_test_card", .module = test_card_dependency.module("zui_test_card") },
            },
        }),
    });
    b.installArtifact(test_card);
    check_step.dependOn(&test_card.step);
    const run_test_card = b.addRunArtifact(test_card);
    run_test_card.stdio = .inherit;
    if (b.args) |arguments| {
        run_test_card.addArgs(arguments);
        if (namesSnapshotAction(arguments)) {
            run_test_card.addArg("--snapshots");
            run_test_card.addDirectoryArg(test_card_dependency.path("snapshots"));
        }
    }
    test_card_step.dependOn(&run_test_card.step);

    const smoke_step = b.step("smoke", "Print every screen of the tour a terminal is offered, failing on text cut short, compare the test card's cells with its snapshots, and run its script");
    const smoke_tour = b.addRunArtifact(tour);
    smoke_tour.addArgs(&.{ "--dump", "--every-screen" });
    _ = smoke_tour.captureStdOut(.{});
    smoke_tour.has_side_effects = true;
    const smoke_snapshots = b.addRunArtifact(test_card);
    smoke_snapshots.addArgs(&.{ "--dump", "--check", "--snapshots" });
    smoke_snapshots.addDirectoryArg(test_card_dependency.path("snapshots"));
    _ = smoke_snapshots.captureStdOut(.{});
    smoke_snapshots.has_side_effects = true;
    smoke_snapshots.step.dependOn(&smoke_tour.step);
    const smoke_script = b.addRunArtifact(test_card);
    smoke_script.addArgs(&.{ "--dump", "--script" });
    _ = smoke_script.captureStdOut(.{});
    smoke_script.has_side_effects = true;
    smoke_script.step.dependOn(&smoke_snapshots.step);
    smoke_step.dependOn(&smoke_script.step);
}

/// Whether the test card's arguments check or approve its snapshots, which
/// are read from and written into the card's own `snapshots/`.
fn namesSnapshotAction(arguments: []const []const u8) bool {
    for (arguments) |argument| {
        if (std.mem.eql(u8, argument, "--check") or std.mem.eql(u8, argument, "--approve")) return true;
    }
    return false;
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
