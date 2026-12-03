const std = @import("std");

const compile_error_cases = [_]struct { name: []const u8, expected_error: []const u8 }{
    .{ .name = "renderer_off_the_web", .expected_error = "zui_webgl: Renderer draws through the page that loaded its WebAssembly, so it draws only there; elsewhere, draw onto a page of your own with zui_webgl.RendererOn(Page)" },
};

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tests" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const webgl_module = b.addModule("zui_webgl", webglModuleOptions(b, target, optimize, core_options));
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = webgl_module });
    const test_step = b.step("test", "Run the unit tests, the renderer's conformance on a page that draws nothing, and the compile errors");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    for (compile_error_cases) |case| {
        const failing_object = b.addObject(.{
            .name = case.name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("tests/compile_errors/{s}.zig", .{case.name})),
                .target = target,
                .imports = &.{.{ .name = "zui_webgl", .module = webgl_module }},
            }),
        });
        failing_object.expect_errors = .{ .contains = case.expected_error };
        test_step.dependOn(&failing_object.step);
    }

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-webgl-browser",
        .root_module = b.createModule(webglModuleOptions(b, browser_target, optimize, core_options)),
        .test_runner = .{ .path = b.path("src/freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    const check_step = b.step("check", "Compile the unit tests, natively and for wasm32-freestanding, without running them");
    check_step.dependOn(&unit_tests.step);
    check_step.dependOn(&browser_tests.step);
}

fn webglModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = b.dependency("zui_core", core_options.on(target, optimize)).module("zui") },
        .{ .name = "zui_testing", .module = b.dependency("zui_core", core_options.on(target, optimize)).module("zui_testing") },
        .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") },
        .{ .name = "zui_draw", .module = b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw") },
    }) catch @panic("out of memory");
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
