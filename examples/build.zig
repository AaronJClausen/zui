const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const zui_arguments = CoreOptions.declare(b).on(target, optimize);
    const has_host = switch (target.result.os.tag) {
        .windows, .linux => true,
        else => false,
    };

    const test_step = b.step("test", "Run the samples' tests, without a window");
    const check_step = b.step("check", "Compile the samples and their tests without running them");
    const smoke_step = b.step("smoke", "Draw 120 frames of each sample in a window, then close it (needs a display)");
    const look_step = b.step("look", "Draw each sample's screens into zig-out/look, without a window");
    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "samples" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const core = b.dependency("zui_core", zui_arguments);
    const support = b.createModule(.{ .root_source_file = b.path("samples/support/support.zig"), .target = target, .optimize = optimize });
    for ([_][]const u8{ "zui", "zui_design", "zui_testing" }) |name| support.addImport(name, core.module(name));
    const window_renderer = b.createModule(.{ .root_source_file = b.path("samples/renderers/window.zig"), .target = target, .optimize = optimize });
    window_renderer.addImport("zui_gpu_renderer", b.dependency("zui_gpu_renderer", zui_arguments).module("zui_gpu_renderer"));
    const offscreen_renderer = b.createModule(.{ .root_source_file = b.path("samples/renderers/offscreen.zig"), .target = target, .optimize = optimize });
    offscreen_renderer.addImport("zui_draw", b.dependency("zui_draw", zui_arguments).module("zui_draw"));

    const sample_tests = b.addTest(.{ .filters = test_filters, .root_module = sampleModule(b, core, support, "samples/root.zig", offscreen_renderer, target, optimize, zui_arguments) });
    test_step.dependOn(&b.addRunArtifact(sample_tests).step);
    check_step.dependOn(&sample_tests.step);

    // The remote sample's stream carries the viewer's renderer's commands, so its tests are built over the window's renderer, which is the only one whose image handles can cross a connection.
    const remote_tests = b.addTest(.{ .filters = test_filters, .root_module = sampleModule(b, core, support, "samples/remote/tests.zig", window_renderer, target, optimize, zui_arguments) });
    linkThroughLlvmOnLinux(remote_tests);
    test_step.dependOn(&b.addRunArtifact(remote_tests).step);
    check_step.dependOn(&remote_tests.step);

    const look = b.addExecutable(.{ .name = "look", .root_module = sampleModule(b, core, support, "samples/look.zig", offscreen_renderer, target, optimize, zui_arguments) });
    const run_look = b.addRunArtifact(look);
    run_look.addArg(b.getInstallPath(.prefix, "look"));
    if (b.args) |arguments| run_look.addArgs(arguments);
    run_look.has_side_effects = true;
    look_step.dependOn(&run_look.step);
    check_step.dependOn(&look.step);

    if (!has_host) return;
    const host = b.dependency("zui_host", zui_arguments).module("zui_host");
    for (samples) |sample| {
        const root = b.fmt("samples/{s}/main.zig", .{sample.name});
        const module = sampleModule(b, core, support, root, window_renderer, target, optimize, zui_arguments);
        module.addImport("zui_host", host);
        const executable = b.addExecutable(.{ .name = b.fmt("zui-sample-{s}", .{sample.name}), .root_module = module });
        linkThroughLlvmOnLinux(executable);
        b.installArtifact(executable);
        const run = b.addRunArtifact(executable);
        if (b.args) |arguments| run.addArgs(arguments);
        // The first `--file` is the one read, so this is only the default.
        if (std.mem.eql(u8, sample.name, "settings")) run.addArgs(&.{ "--file", b.cache_root.join(b.allocator, &.{"settings.zon"}) catch @panic("out of memory") });
        b.step(sample.name, sample.description).dependOn(&run.step);
        const smoke = b.addRunArtifact(executable);
        smoke.addArgs(&.{ "--frames", "120" });
        smoke.has_side_effects = true;
        smoke_step.dependOn(&smoke.step);
        check_step.dependOn(&executable.step);
    }
}

const Sample = struct { name: []const u8, description: []const u8 };

const samples = [_]Sample{
    .{ .name = "settings", .description = "Open the settings sample's window (`-- --file <path>` names the ZON file, `.zig-cache/settings.zon` by default; `-- --frames 120` closes the window after 120 frames)" },
    .{ .name = "feed", .description = "Open the feed sample's window (`-- --frames 120` closes it after 120 frames)" },
    .{ .name = "windows", .description = "Open the windows sample's main window, from which its inspector opens (`-- --frames 120` closes them after 120 frames)" },
    .{ .name = "remote", .description = "Run the remote sample's application in a process of its own and draw it here (`-- --serve <port>` or `-- --connect <port>` runs one end; `-- --frames 120` closes the window after 120 frames)" },
};

const zui_modules = [_][]const u8{ "zui", "zui_app", "zui_appearance", "zui_async", "zui_design", "zui_icons", "zui_reflect", "zui_testing", "zui_widgets", "zui_widgets_data", "zui_wire" };

fn sampleModule(
    b: *std.Build,
    core: *std.Build.Dependency,
    support: *std.Build.Module,
    root: []const u8,
    renderer: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    zui_arguments: CoreOptions.DependencyArguments,
) *std.Build.Module {
    const module = b.createModule(.{ .root_source_file = b.path(root), .target = target, .optimize = optimize });
    for (zui_modules) |name| module.addImport(name, core.module(name));
    module.addImport("zui_fonts", b.dependency("zui_fonts", .{ .target = target, .optimize = optimize }).module("zui_fonts"));
    module.addImport("zui_truetype", b.dependency("zui_truetype", zui_arguments).module("zui_truetype"));
    module.addImport("zui_draw", b.dependency("zui_draw", zui_arguments).module("zui_draw"));
    module.addImport("support", support);
    module.addImport("renderer", renderer);
    return module;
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
