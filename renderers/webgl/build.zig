const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const webgl_module = b.addModule("zui_webgl", webglModuleOptions(b, target, optimize, core_options));
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = webgl_module });
    linkThroughLlvmOnLinux(unit_tests);
    const test_step = b.step("test", "Run the unit tests: the renderer's contract, WebGL 2 not starting off WebAssembly, and a lost device dropping frames and starting again on a recording backend");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-webgl-browser",
        .root_module = b.createModule(webglModuleOptions(b, browser_target, optimize, core_options)),
        .test_runner = .{ .path = b.path("src/freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    const check_step = b.step("check", "Compile the unit tests, natively and for wasm32-freestanding, and the conformance suite hosts/web's test-gpu runs in a browser, without running them");
    check_step.dependOn(&unit_tests.step);
    check_step.dependOn(&browser_tests.step);

    const browser_conformance = browserConformance(b, browser_target, optimize, core_options, test_filters);
    check_step.dependOn(&browser_conformance.step);
    b.addNamedLazyPath("browser_conformance", browser_conformance.getEmittedBin());
}

/// The renderer suite a page runs, test by test, through the backend's test
/// runner, with its executor's imports.
fn browserConformance(b: *std.Build, browser_target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, test_filters: []const []const u8) *std.Build.Step.Compile {
    const core_dependency = b.dependency("zui_core", core_options.on(browser_target, optimize));
    const backend_dependency = b.dependency("zui_gpu_webgl", core_options.on(browser_target, optimize));
    const conformance = b.addTest(.{
        .filters = test_filters,
        .name = "zui-webgl-conformance",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/conformance.zig"),
            .target = browser_target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui", .module = core_dependency.module("zui") },
                .{ .name = "zui_app", .module = core_dependency.module("zui_app") },
                .{ .name = "zui_testing", .module = core_dependency.module("zui_testing") },
                .{ .name = "zui_draw", .module = b.dependency("zui_draw", core_options.on(browser_target, optimize)).module("zui_draw") },
                .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(browser_target, optimize)).module("zui_gpu") },
                .{ .name = "zui_gpu_webgl", .module = backend_dependency.module("zui_gpu_webgl") },
                .{ .name = "zui_truetype", .module = b.dependency("zui_truetype", core_options.on(browser_target, optimize)).module("zui_truetype") },
                .{ .name = "zui_webgl", .module = b.createModule(webglModuleOptions(b, browser_target, optimize, core_options)) },
            },
        }),
        .test_runner = .{ .path = backend_dependency.path("src/browser_test_runner.zig"), .mode = .simple },
    });
    conformance.entry = .disabled;
    conformance.rdynamic = true;
    conformance.stack_size = 4 << 20;
    return conformance;
}

/// Zig 0.16's own ELF linker rejects the R_X86_64_PC64 relocations in the
/// `.sframe` section that GCC 16's crt1.o carries, and LLD crashes the
/// compiler unless the LLVM backend produced the objects.
fn linkThroughLlvmOnLinux(compile: *std.Build.Step.Compile) void {
    if (compile.rootModuleTarget().os.tag == .linux) {
        compile.use_llvm = true;
        compile.use_lld = true;
    }
}

fn webglModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = b.dependency("zui_core", core_options.on(target, optimize)).module("zui") },
        .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") },
        .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
        .{ .name = "zui_gpu_renderer", .module = b.dependency("zui_gpu_renderer", core_options.on(target, optimize)).module("zui_gpu_renderer") },
        .{ .name = "zui_gpu_webgl", .module = b.dependency("zui_gpu_webgl", core_options.on(target, optimize)).module("zui_gpu_webgl") },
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
