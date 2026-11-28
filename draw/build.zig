const std = @import("std");

/// Misuse that must fail to compile with zui_draw's own message. The build
/// system matches the *end* of an error line, so each `expected_error` is a
/// complete message.
const compile_error_cases = [_]struct { name: []const u8, expected_error: []const u8 }{
    .{ .name = "builder_not_on_commands", .expected_error = "zui_draw: SceneBuilder takes a context's command type, such as Ui.RenderCommand, got u32" },
    .{ .name = "primitive_color_not_a_color", .expected_error = "zui_draw: a primitive's color is zui.Color or zui.ExtendedColor, got [4]u8" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const core_options: CoreOptions = .declare(b);

    const draw_module = b.addModule("zui_draw", drawModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src", "tests", "bench" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Build primitives from commands of every kind, and every scene of the test card and screen of the tour on renderers that draw every command and none, and check the compile errors");
    const check_step = b.step("check", "Compile the tests, natively and for wasm32-freestanding, without running them");

    const unit_tests = b.addTest(.{ .root_module = unitTestsModule(b, target, optimize, core_options) });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const conformance_tests = b.addTest(.{ .name = "zui-draw-conformance", .root_module = conformanceModule(b, target, optimize, core_options, draw_module) });
    const run_conformance = b.addRunArtifact(conformance_tests);
    test_step.dependOn(&run_conformance.step);
    check_step.dependOn(&conformance_tests.step);
    b.step("conformance", "Run zui's renderer suite on the CPU reference's renderer, read back from its own target").dependOn(&run_conformance.step);

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_tests = b.addTest(.{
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

    // The frames of the test card and the tour measure with zui_truetype,
    // whose stb a package depending on zui_draw must not be made to fetch.
    if (b.pkg_hash.len != 0) return;
    const truetype_dependency = truetypeDeclaring(b, core_options.on(target, optimize)) orelse return;
    const frame_tests = b.addTest(.{ .name = "zui-draw-frames", .root_module = frameTestsModule(b, target, optimize, core_options, draw_module, truetype_dependency) });
    test_step.dependOn(&b.addRunArtifact(frame_tests).step);
    check_step.dependOn(&frame_tests.step);
}

fn drawModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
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

fn frameTestsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, draw_module: *std.Build.Module, truetype_dependency: *std.Build.Dependency) *std.Build.Module {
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
    return b.createModule(.{
        .root_source_file = b.path("src/frame_tests.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_draw", .module = draw_module },
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_glyphs", .module = zui_glyphs },
            .{ .name = "zui_truetype", .module = zui_truetype },
            .{ .name = "zui_test_card", .module = test_card_module },
            .{ .name = "test_card_headless", .module = test_card_headless },
            .{ .name = "zui_tour", .module = b.dependency("zui_tour", core_options.on(target, optimize)).module("zui_tour") },
        },
    });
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

fn coreModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_core", core_options.on(target, optimize)).module(name);
}

/// The font system the frames measure with, once it has declared its
/// module: until stb is fetched it returns from `build()` before
/// declaring it.
fn truetypeDeclaring(b: *std.Build, args: anytype) ?*std.Build.Dependency {
    const dependency = b.dependency("zui_truetype", args);
    return if (dependency.builder.modules.contains("zui_truetype")) dependency else null;
}

/// Core's options as the package depending on this one gave them, each
/// passed on only when given: core instantiated with other options is a
/// second `zui` module, whose types match no one else's.
const CoreOptions = struct {
    debug: ?bool,
    sanitize_thread: ?bool,
    tracy: ?bool,

    fn declare(b: *std.Build) CoreOptions {
        return .{
            .debug = b.option(bool, "zui-debug", "Keep id names for diagnostics, as core does"),
            .sanitize_thread = b.option(bool, "zui-sanitize-thread", "Build zui and its modules with ThreadSanitizer, through LLVM (Linux)"),
            .tracy = b.option(bool, "zui-tracy", "Link Tracy's client into zui, so zui_tracy.Tracer traces into the Tracy profiler"),
        };
    }

    /// `b.dependency`'s arguments for a package on core.
    fn on(options: CoreOptions, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) DependencyArguments {
        return .{ .target = target, .optimize = optimize, .@"zui-debug" = options.debug, .@"zui-sanitize-thread" = options.sanitize_thread, .@"zui-tracy" = options.tracy };
    }

    const DependencyArguments = struct {
        target: std.Build.ResolvedTarget,
        optimize: std.builtin.OptimizeMode,
        @"zui-debug": ?bool,
        @"zui-sanitize-thread": ?bool,
        @"zui-tracy": ?bool,
    };
};
