const std = @import("std");

/// Misuse that must fail to compile with the review's own message. The
/// build system matches the *end* of an error line, so each
/// `expected_error` is a complete message.
const compile_error_cases = [_]struct { name: []const u8, expected_error: []const u8 }{
    .{ .name = "component_without_declare", .expected_error = "zui_review: component_without_declare.Swatch has no `declare`; a reviewed component declares itself through any zui_widgets.Widgets, as fn (widgets: anytype, ui: anytype, content: Preview) void with `zuiPreviews` or fn (widgets: anytype, ui: anytype) void without" },
    .{ .name = "text_without_add_font", .expected_error = "zui_review: text_without_add_font.MeasuringOnly has no `addFont`; the review's Text is a font system that adds font files and measures with them, such as zui_truetype.Text" },
    .{ .name = "text_not_a_struct", .expected_error = "zui_review: the Text must be a font system's struct, such as zui_truetype.Text, got u16" },
};

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const review_module = b.addModule("zui_review", reviewModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tests", "tools", "snapshots" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Run a scripted review headlessly, compare its verdicts and report with snapshots/, check that check-verdicts fails on a review not yet done, and check the compile errors");
    const check_step = b.step("check", "Compile the tests and the tools natively, and the tests for wasm32-freestanding, without running them");
    const approve_step = b.step("approve", "Write the scripted review's verdicts and report into snapshots/, as the tests now make them");
    const check_verdicts_step = b.step("check-verdicts", "Examine every zui_widgets, zui_widgets_data and zui_widgets_views permutation at glance against a verdict file (`-- <file> [--report <dir>]`), and fail on one stale, unanswered, flagged or failing the audit");
    const truetype_dependency = b.dependency("zui_truetype", core_options.on(target, optimize));

    const tests = b.addTest(.{ .filters = test_filters, .root_module = testsModule(b, "src/tests.zig", target, optimize, core_options, review_module, truetype_dependency) });
    test_step.dependOn(&b.addRunArtifact(tests).step);
    check_step.dependOn(&tests.step);

    const approve_snapshots = b.addExecutable(.{
        .name = "approve-snapshots",
        .root_module = testsModule(b, "src/approve_snapshots.zig", target, optimize, core_options, review_module, truetype_dependency),
    });
    const write_snapshots = b.addRunArtifact(approve_snapshots);
    write_snapshots.addArg(b.pathFromRoot("snapshots"));
    approve_step.dependOn(&write_snapshots.step);
    check_step.dependOn(&approve_snapshots.step);

    const check_verdicts = b.addExecutable(.{
        .name = "check-verdicts",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/check_verdicts.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui_review", .module = review_module },
                .{ .name = "zui_design", .module = coreModule(b, target, optimize, core_options, "zui_design") },
                .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
            },
        }),
    });
    check_step.dependOn(&check_verdicts.step);
    const run_check_verdicts = b.addRunArtifact(check_verdicts);
    if (b.args) |arguments| run_check_verdicts.addArgs(arguments);
    check_verdicts_step.dependOn(&run_check_verdicts.step);

    const check_unreviewed = b.addRunArtifact(check_verdicts);
    check_unreviewed.addFileArg(b.path("tests/verdicts/none.zon"));
    check_unreviewed.expectExitCode(1);
    check_unreviewed.expectStdErrMatch("; the review fails");
    test_step.dependOn(&check_unreviewed.step);

    for (compile_error_cases) |case| {
        const failing_object = b.addObject(.{
            .name = case.name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("tests/compile_errors/{s}.zig", .{case.name})),
                .target = target,
                .imports = &.{
                    .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
                    .{ .name = "zui_review", .module = review_module },
                },
            }),
        });
        failing_object.expect_errors = .{ .contains = case.expected_error };
        test_step.dependOn(&failing_object.step);
    }

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_truetype_dependency = b.dependency("zui_truetype", core_options.on(browser_target, optimize));
    const browser_review_module = b.createModule(reviewModuleOptions(b, browser_target, optimize, core_options));
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-review-freestanding",
        .root_module = testsModule(b, "src/tests.zig", browser_target, optimize, core_options, browser_review_module, browser_truetype_dependency),
        .test_runner = .{ .path = b.path("src/freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    check_step.dependOn(&browser_tests.step);
}

fn testsModule(b: *std.Build, root_source_file: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, review_module: *std.Build.Module, truetype_dependency: *std.Build.Dependency) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path(root_source_file),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_review", .module = review_module },
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_app", .module = coreModule(b, target, optimize, core_options, "zui_app") },
            .{ .name = "zui_design", .module = coreModule(b, target, optimize, core_options, "zui_design") },
            .{ .name = "zui_widgets", .module = coreModule(b, target, optimize, core_options, "zui_widgets") },
            .{ .name = "review_snapshots", .module = b.createModule(.{ .root_source_file = b.path("snapshots/approved.zig") }) },
            .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
            .{ .name = "zui_themes", .module = b.dependency("zui_themes", core_options.on(target, optimize)).module("zui_themes") },
        },
    });
}

fn coreModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_core", core_options.on(target, optimize)).module(name);
}

fn reviewModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.alloc(std.Build.Module.Import, 9) catch @panic("out of memory");
    for (imports[0..6], [_][]const u8{ "zui", "zui_app", "zui_widgets", "zui_widgets_data", "zui_widgets_views", "zui_design" }) |*import, name| {
        import.* = .{ .name = name, .module = coreModule(b, target, optimize, core_options, name) };
    }
    imports[6] = .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") };
    imports[7] = .{ .name = "zui_fonts", .module = b.dependency("zui_fonts", .{ .target = target, .optimize = optimize }).module("zui_fonts") };
    imports[8] = .{ .name = "zui_draw", .module = b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw") };
    return .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .imports = imports };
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
