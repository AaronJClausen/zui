const std = @import("std");

/// Misuse that must fail to compile with zui_draw's own message. The build
/// system matches the *end* of an error line, so each `expected_error` is a
/// complete message.
const compile_error_cases = [_]struct { name: []const u8, expected_error: []const u8 }{
    .{ .name = "builder_not_on_commands", .expected_error = "zui_draw: SceneBuilder takes a context's command type, such as Ui.RenderCommand, got u32" },
    .{ .name = "primitive_color_not_a_color", .expected_error = "zui_draw: a primitive's color is zui.Color or zui.ExtendedColor, got [4]u8" },
    .{ .name = "build_without_path_columns", .expected_error = "zui_draw: a frame whose commands draw paths is built by buildWithPaths, with its Frame.paths()" },
    .{ .name = "path_builder_without_edges", .expected_error = "zui_draw: a builder that draws paths needs a SceneMemoryOf(void, true)" },
};

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const draw_module = b.addModule("zui_draw", drawModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tests", "bench" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Build primitives from commands of every kind, and every scene of the test card and screen of the tour on renderers that draw every command and none, and check the compile errors");
    const check_step = b.step("check", "Compile the tests, natively and for wasm32-freestanding, without running them");

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = unitTestsModule(b, target, optimize, core_options) });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const conformance_tests = b.addTest(.{ .filters = test_filters, .name = "zui-draw-conformance", .root_module = conformanceModule(b, target, optimize, core_options, draw_module) });
    const run_conformance = b.addRunArtifact(conformance_tests);
    test_step.dependOn(&run_conformance.step);
    check_step.dependOn(&conformance_tests.step);
    b.step("conformance", "Run zui's renderer suite on the CPU reference's renderer, read back from its own target").dependOn(&run_conformance.step);

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-draw-freestanding",
        .root_module = unitTestsModule(b, browser_target, optimize, core_options),
        .test_runner = .{ .path = b.path("src/freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    check_step.dependOn(&browser_tests.step);

    const bench_executable = b.addExecutable(.{ .name = "zui-draw-bench", .root_module = benchModule(b, "bench/bench.zig", target, core_options) });
    const run_bench = b.addRunArtifact(bench_executable);
    if (b.args) |arguments| run_bench.addArgs(arguments);
    b.step("bench", "Time building SPEC.md §20.2's frames into primitives, in ReleaseFast: -- [--check-targets] [--json <path>] [--core <n>]").dependOn(&run_bench.step);
    check_step.dependOn(&bench_executable.step);

    // A fixed CPU model and no libc, so every runner executes the same
    // instructions; Valgrind supports every extension of x86-64-v3.
    const counts_target = b.resolveTargetQuery(.{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .abi = .none,
        .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v3 },
    });
    const counts_module = benchModule(b, "bench/counts.zig", counts_target, core_options);
    counts_module.valgrind = true;
    const counts_executable = b.addExecutable(.{ .name = "zui-draw-counts", .root_module = counts_module });
    const run_counts = b.addRunArtifact(counts_executable);
    if (b.args) |arguments| run_counts.addArgs(arguments);
    b.step("counts", "Count each scenario's instructions per frame for building its primitives, under Callgrind (x86_64 Linux with Valgrind): -- [--json <path>] [--compare <path>]").dependOn(&run_counts.step);
    check_step.dependOn(&counts_executable.step);

    for (compile_error_cases) |case| {
        const failing_object = b.addObject(.{
            .name = case.name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("tests/compile_errors/{s}.zig", .{case.name})),
                .target = target,
                .imports = &.{
                    .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
                    .{ .name = "zui_draw", .module = draw_module },
                },
            }),
        });
        failing_object.expect_errors = .{ .contains = case.expected_error };
        test_step.dependOn(&failing_object.step);
    }

    const exactness_step = b.step("test-exactness", "Run the tests that hold the reference's pixels exactly: its own and the builder's, and the test card's approved images");
    exactness_step.dependOn(&b.addRunArtifact(unit_tests).step);
    const wasm_step = b.step("test-wasm", "Run the tests that hold the reference's pixels exactly, built for wasm32-wasi, in Node");
    const wasm_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .wasi });
    const wasm_unit_tests = b.addTest(.{ .filters = test_filters, .name = "zui-draw-wasm", .root_module = unitTestsModule(b, wasm_target, optimize, core_options) });
    wasm_step.dependOn(&runInNode(b, wasm_unit_tests).step);

    const truetype_dependency = b.dependency("zui_truetype", core_options.on(target, optimize));
    const card = testCardModules(b, target, optimize, core_options, truetype_dependency);
    b.modules.put(b.allocator, b.dupe("test_card_headless"), card.headless) catch @panic("out of memory");
    const card_images_module = b.addModule("zui_card_images", cardImagesModuleOptions(b, card, draw_module));
    _ = b.addModule("zui_card_check", cardCheckModuleOptions(b, card, draw_module, core_options, card_images_module));
    const card_check_tests = b.addTest(.{ .filters = test_filters, .name = "zui-draw-card-check", .root_module = b.createModule(cardCheckModuleOptions(b, card, draw_module, core_options, card_images_module)) });
    test_step.dependOn(&b.addRunArtifact(card_check_tests).step);
    check_step.dependOn(&card_check_tests.step);
    const card_images_tests = b.addTest(.{ .filters = test_filters, .name = "zui-draw-card-images", .root_module = b.createModule(cardImagesModuleOptions(b, card, draw_module)) });
    test_step.dependOn(&b.addRunArtifact(card_images_tests).step);
    check_step.dependOn(&card_images_tests.step);
    const frame_tests = b.addTest(.{ .filters = test_filters, .name = "zui-draw-frames", .root_module = frameTestsModule(b, target, optimize, core_options, draw_module, card) });
    test_step.dependOn(&b.addRunArtifact(frame_tests).step);
    check_step.dependOn(&frame_tests.step);

    const approved_images_tests = b.addTest(.{ .filters = test_filters, .name = "zui-draw-approved-images", .root_module = approvedImagesModule(b, card, draw_module, true) });
    const run_approved_images = b.addRunArtifact(approved_images_tests);
    test_step.dependOn(&run_approved_images.step);
    exactness_step.dependOn(&run_approved_images.step);
    check_step.dependOn(&approved_images_tests.step);

    const approve_images = b.addExecutable(.{ .name = "approve-images", .root_module = approvedImagesModule(b, card, draw_module, false) });
    const write_images = b.addRunArtifact(approve_images);
    write_images.addDirectoryArg(card.snapshots);
    b.step("approve", "Write each scene of the test card, drawn by the reference, into apps/test_card/snapshots/ as <scene>.reference.png, where its pixels changed").dependOn(&write_images.step);
    check_step.dependOn(&approve_images.step);

    const vector_bench = b.addExecutable(.{ .name = "zui-draw-vector-bench", .root_module = benchModule(b, "bench/vector.zig", target, core_options) });
    const run_vector_bench = b.addRunArtifact(vector_bench);
    if (b.args) |arguments| run_vector_bench.addArgs(arguments);
    b.step("bench-vector", "Time building the six scenes of lines, curves, shapes and trails in today's boxes, and the CPU reference drawing them, at scales of 1 to 2, in ReleaseFast: -- [--frames <count>] [--scene <kind>] [--builds-only]").dependOn(&run_vector_bench.step);
    check_step.dependOn(&vector_bench.step);

    const release_truetype = b.dependency("zui_truetype", core_options.on(target, .ReleaseFast));
    const reference_bench = b.addExecutable(.{ .name = "zui-draw-reference-bench", .root_module = referenceBenchModule(b, target, core_options, release_truetype) });
    const run_reference_bench = b.addRunArtifact(reference_bench);
    if (b.args) |arguments| run_reference_bench.addArgs(arguments);
    b.step("bench-reference", "Time the CPU reference drawing every screen of the tour at 1440x900, building and executing, in ReleaseFast: -- [--frames <count>]").dependOn(&run_reference_bench.step);

    const wasm_truetype = b.dependency("zui_truetype", core_options.on(wasm_target, optimize));
    const wasm_card = testCardModules(b, wasm_target, optimize, core_options, wasm_truetype);
    const wasm_draw_module = b.createModule(drawModuleOptions(b, wasm_target, optimize, core_options));
    const wasm_approved_images_tests = b.addTest(.{ .filters = test_filters, .name = "zui-draw-approved-images-wasm", .root_module = approvedImagesModule(b, wasm_card, wasm_draw_module, true) });
    wasm_step.dependOn(&runInNode(b, wasm_approved_images_tests).step);
}

/// Runs a test built for wasm32-wasi with Node's WASI, which prints each
/// test and fails on any failure.
fn runInNode(b: *std.Build, tests: *std.Build.Step.Compile) *std.Build.Step.Run {
    const run = b.addSystemCommand(&.{ "node", "--no-warnings" });
    run.addFileArg(b.path("tools/run_wasi.mjs"));
    run.addArtifactArg(tests);
    return run;
}

fn drawModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
        .{ .name = "zui_async", .module = coreModule(b, target, optimize, core_options, "zui_async") },
        .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") },
    }) catch @panic("out of memory");
    return .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .imports = imports };
}

fn unitTestsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) *std.Build.Module {
    return b.createModule(drawModuleOptions(b, target, optimize, core_options));
}

fn conformanceModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, draw_module: *std.Build.Module) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("src/conformance.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs") },
            .{ .name = "zui_draw", .module = draw_module },
        },
    });
}

/// The test card's modules for a target, its headless harness among
/// them, and where its snapshots are.
const TestCardModules = struct {
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    core_options: CoreOptions,
    test_card: *std.Build.Module,
    headless: *std.Build.Module,
    glyphs: *std.Build.Module,
    truetype: *std.Build.Module,
    snapshots: std.Build.LazyPath,
};

fn testCardModules(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, truetype_dependency: *std.Build.Dependency) TestCardModules {
    const test_card_dependency = b.dependency("zui_test_card", core_options.on(target, optimize));
    const test_card_module = test_card_dependency.module("zui_test_card");
    const zui_glyphs = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs");
    const zui_truetype = truetype_dependency.module("zui_truetype");
    const test_card_headless = b.createModule(.{
        .root_source_file = test_card_dependency.path("src/headless.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_app", .module = coreModule(b, target, optimize, core_options, "zui_app") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "zui_glyphs", .module = zui_glyphs },
            .{ .name = "zui_truetype", .module = zui_truetype },
            .{ .name = "zui_test_card", .module = test_card_module },
        },
    });
    return .{
        .target = target,
        .optimize = optimize,
        .core_options = core_options,
        .test_card = test_card_module,
        .headless = test_card_headless,
        .glyphs = zui_glyphs,
        .truetype = zui_truetype,
        .snapshots = test_card_dependency.path("snapshots"),
    };
}

fn frameTestsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, draw_module: *std.Build.Module, card: TestCardModules) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("src/frame_tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_draw", .module = draw_module },
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_glyphs", .module = card.glyphs },
            .{ .name = "zui_truetype", .module = card.truetype },
            .{ .name = "zui_test_card", .module = card.test_card },
            .{ .name = "test_card_headless", .module = card.headless },
            .{ .name = "zui_tour", .module = b.dependency("zui_tour", core_options.on(target, optimize)).module("zui_tour") },
        },
    });
}

/// The test card drawn by the reference: its approved images' test, which
/// embeds them from the card's snapshots, or the program that writes them.
fn approvedImagesModule(b: *std.Build, card: TestCardModules, draw_module: *std.Build.Module, comptime is_test: bool) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = b.path(if (is_test) "src/approved_images_tests.zig" else "src/approve_images.zig"),
        .target = card.target,
        .optimize = card.optimize,
        .imports = &.{
            .{ .name = "zui_draw", .module = draw_module },
            .{ .name = "zui_test_card", .module = card.test_card },
            .{ .name = "test_card_headless", .module = card.headless },
        },
    });
    if (is_test) module.addImport("test_card_approved_images", embeddedApprovedImages(b, card));
    return module;
}

/// The module with each scene's approved image embedded, from the card's
/// snapshots.
fn embeddedApprovedImages(b: *std.Build, card: TestCardModules) *std.Build.Module {
    const approved_images = b.addWriteFiles();
    _ = approved_images.addCopyDirectory(card.snapshots, "", .{ .include_extensions = &.{".reference.png"} });
    const approved_root = approved_images.add("approved.zig",
        \\/// The image `zig build approve` wrote of the test card's scene
        \\/// named `scene`.
        \\pub fn of(comptime scene: []const u8) []const u8 {
        \\    return @embedFile(scene ++ ".reference.png");
        \\}
        \\
    );
    return b.createModule(.{ .root_source_file = approved_root });
}

/// `zui_card_images`: the card's scenes drawn by the reference, compared
/// with the approved files of a directory at run time, and approved there:
/// what `zig build approve` and the hosts' `test-card -- --review` share.
fn cardImagesModuleOptions(b: *std.Build, card: TestCardModules, draw_module: *std.Build.Module) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui_draw", .module = draw_module },
        .{ .name = "zui_test_card", .module = card.test_card },
        .{ .name = "test_card_headless", .module = card.headless },
    }) catch @panic("out of memory");
    return .{ .root_source_file = b.path("src/test_card_images.zig"), .target = card.target, .optimize = card.optimize, .imports = imports };
}

/// `zui_card_check`: the card's scenes drawn by a renderer and compared
/// with the reference's, for the packages of renderers and hosts.
fn cardCheckModuleOptions(b: *std.Build, card: TestCardModules, draw_module: *std.Build.Module, core_options: CoreOptions, card_images_module: *std.Build.Module) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui_card_images", .module = card_images_module },
        .{ .name = "zui", .module = coreModule(b, card.target, card.optimize, core_options, "zui") },
        .{ .name = "zui_testing", .module = coreModule(b, card.target, card.optimize, core_options, "zui_testing") },
        .{ .name = "zui_draw", .module = draw_module },
        .{ .name = "zui_test_card", .module = card.test_card },
        .{ .name = "test_card_headless", .module = card.headless },
        .{ .name = "test_card_approved_images", .module = embeddedApprovedImages(b, card) },
    }) catch @panic("out of memory");
    return .{ .root_source_file = b.path("src/card_check.zig"), .target = card.target, .optimize = card.optimize, .imports = imports };
}

/// The benchmarks always measure ReleaseFast, on the core's own scenes.
fn benchModule(b: *std.Build, root_source_file: []const u8, target: std.Build.ResolvedTarget, core_options: CoreOptions) *std.Build.Module {
    const core = b.dependency("zui_core", core_options.on(target, .ReleaseFast));
    const scenes = b.createModule(.{
        .root_source_file = core.path("bench/scenes.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{
            .{ .name = "zui", .module = core.module("zui") },
            .{ .name = "zui_async", .module = core.module("zui_async") },
        },
    });
    const machine = b.createModule(.{ .root_source_file = core.path("bench/machine.zig"), .target = target, .optimize = .ReleaseFast });
    return b.createModule(.{
        .root_source_file = b.path(root_source_file),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{
            .{ .name = "zui", .module = core.module("zui") },
            .{ .name = "zui_draw", .module = b.createModule(drawModuleOptions(b, target, .ReleaseFast, core_options)) },
            .{ .name = "zui_glyphs", .module = b.dependency("zui_glyphs", .{ .target = target, .optimize = .ReleaseFast }).module("zui_glyphs") },
            .{ .name = "zui_bench_scenes", .module = scenes },
            .{ .name = "zui_bench_machine", .module = machine },
        },
    });
}

/// The tour on the CPU reference's renderer, always in ReleaseFast.
fn referenceBenchModule(b: *std.Build, target: std.Build.ResolvedTarget, core_options: CoreOptions, truetype_dependency: *std.Build.Dependency) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("bench/reference.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{
            .{ .name = "zui", .module = coreModule(b, target, .ReleaseFast, core_options, "zui") },
            .{ .name = "zui_draw", .module = b.createModule(drawModuleOptions(b, target, .ReleaseFast, core_options)) },
            .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
            .{ .name = "zui_tour", .module = b.dependency("zui_tour", core_options.on(target, .ReleaseFast)).module("zui_tour") },
        },
    });
}

fn coreModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_core", core_options.on(target, optimize)).module(name);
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
