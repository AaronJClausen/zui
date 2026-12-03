const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    _ = b.addModule("zui_gpu_webgl", backendModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tools" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Check the backend implements the GPU contract, does not start off WebAssembly, and keeps the layout of the records its executor reads; its suite runs in a browser, in hosts/web's test-gpu");
    const check_step = b.step("check", "Compile the tests, natively, and the browser's suite for wasm32-freestanding, and write the executor's layout, without running them");

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(backendModuleOptions(b, target, optimize, core_options)) });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const browser_tests = browserTests(b, optimize, core_options, test_filters);
    check_step.dependOn(&browser_tests.step);
    b.addNamedLazyPath("browser_tests", browser_tests.getEmittedBin());

    const write_layout = writeLayout(b, core_options);
    check_step.dependOn(&write_layout.step);
    b.addNamedLazyPath("webgl2_layout", write_layout.captureStdOut(.{ .basename = "webgl2_layout.mjs" }));
}

/// The suite a page runs, test by test, through its runner's exports,
/// with the executor's imports.
fn browserTests(b: *std.Build, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, test_filters: []const []const u8) *std.Build.Step.Compile {
    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const backend = b.createModule(backendModuleOptions(b, browser_target, optimize, core_options));
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-gpu-webgl-browser",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/browser_tests.zig"),
            .target = browser_target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui", .module = b.dependency("zui_core", core_options.on(browser_target, optimize)).module("zui") },
                .{ .name = "zui_gpu", .module = gpuModule(b, browser_target, optimize, core_options) },
                .{ .name = "zui_gpu_webgl", .module = backend },
            },
        }),
        .test_runner = .{ .path = b.path("src/browser_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    browser_tests.stack_size = 4 << 20;
    return browser_tests;
}

/// A program run on this machine that writes `webgl2_layout.mjs` from the
/// backend's records to its standard output.
fn writeLayout(b: *std.Build, core_options: CoreOptions) *std.Build.Step.Run {
    const host = b.graph.host;
    const records = b.createModule(.{
        .root_source_file = b.path("src/records.zig"),
        .target = host,
        .imports = &.{.{ .name = "zui_gpu", .module = gpuModule(b, host, .Debug, core_options) }},
    });
    const writer = b.addExecutable(.{
        .name = "write-webgl2-layout",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/write_layout.zig"),
            .target = host,
            .imports = &.{
                .{ .name = "zui_gpu", .module = gpuModule(b, host, .Debug, core_options) },
                .{ .name = "records", .module = records },
            },
        }),
    });
    return b.addRunArtifact(writer);
}

fn backendModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = b.dependency("zui_core", core_options.on(target, optimize)).module("zui") },
        .{ .name = "zui_gpu", .module = gpuModule(b, target, optimize, core_options) },
    }) catch @panic("out of memory");
    return .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .imports = imports };
}

fn gpuModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) *std.Build.Module {
    return b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu");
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
