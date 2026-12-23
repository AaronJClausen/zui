const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const zui_arguments = CoreOptions.declare(b).on(target, optimize);

    const run_step = b.step("run", "Open the app's window (`-- --frames 120` closes it after 120 frames)");
    const smoke_step = b.step("smoke", "Draw 120 frames of the app in a window, then close it (needs a display)");
    const look_step = b.step("look", "Draw every screen in every view into zig-out/look, without a window (`-- browse dark` draws those whose names contain either word)");
    const test_step = b.step("test", "Run the app's tests, and check every screen in every view, without a window");
    const check_step = b.step("check", "Type-check the app and compile its tests, without running them");
    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const zui = b.dependency("zui", zui_arguments);

    addScaffoldSteps(b, zui);

    const look_output = b.addOptions();
    look_output.addOption([]const u8, "directory", b.getInstallPath(.prefix, "look"));

    const offscreen_renderer = b.createModule(.{ .root_source_file = b.path("src/renderers/offscreen.zig"), .target = target, .optimize = optimize });
    offscreen_renderer.addImport("zui_draw", zui.module("zui_draw"));

    const tests = b.addTest(.{ .filters = test_filters, .root_module = appModule(b, zui, "src/tests.zig", offscreen_renderer, look_output, target, optimize) });
    test_step.dependOn(&b.addRunArtifact(tests).step);
    // scaffold:template-only
    test_step.dependOn(generatedAppTest(b, zui));
    const check_agent_docs = std.Build.Step.Run.create(b, "check the guides and skills for agents");
    check_agent_docs.addFileArg(zui.namedLazyPath("zui-check-agent-docs"));
    check_agent_docs.addDirectoryArg(zui.path("."));
    check_agent_docs.has_side_effects = true;
    test_step.dependOn(&check_agent_docs.step);
    // scaffold:end
    check_step.dependOn(&tests.step);

    const look = b.addExecutable(.{ .name = "look", .root_module = appModule(b, zui, "src/look.zig", offscreen_renderer, look_output, target, optimize) });
    const run_look = b.addRunArtifact(look);
    run_look.addArg(b.getInstallPath(.prefix, "look"));
    if (b.args) |arguments| run_look.addArgs(arguments);
    run_look.has_side_effects = true;
    look_step.dependOn(&run_look.step);
    check_step.dependOn(typeChecked(look));

    switch (target.result.os.tag) {
        .windows, .linux => {},
        else => {
            run_step.dependOn(&b.addFail("zui_host opens windows on Windows and Linux only").step);
            return;
        },
    }
    const window_renderer = b.createModule(.{ .root_source_file = b.path("src/renderers/window.zig"), .target = target, .optimize = optimize });
    window_renderer.addImport("zui_gpu_renderer", zui.builder.dependency("zui_gpu_renderer", zui_arguments).module("zui_gpu_renderer"));
    const app_module = appModule(b, zui, "src/main.zig", window_renderer, look_output, target, optimize);
    app_module.addImport("zui_host", zui.builder.dependency("zui_host", zui_arguments).module("zui_host"));

    const app = b.addExecutable(.{ .name = "zui-template", .root_module = app_module });
    linkThroughLlvmOnLinux(app);
    b.installArtifact(app);
    const run_app = b.addRunArtifact(app);
    if (b.args) |arguments| run_app.addArgs(arguments);
    run_step.dependOn(&run_app.step);
    const smoke_app = b.addRunArtifact(app);
    smoke_app.addArgs(&.{ "--frames", "120" });
    smoke_app.has_side_effects = true;
    smoke_step.dependOn(&smoke_app.step);
    check_step.dependOn(typeChecked(app));
}

fn addScaffoldSteps(b: *std.Build, zui: *std.Build.Dependency) void {
    const add = std.Build.Step.Run.create(b, "add a part");
    add.addFileArg(zui.namedLazyPath("zui-scaffold"));
    add.addArg("add");
    if (b.args) |arguments| add.addArgs(arguments);
    add.setCwd(b.path("."));
    add.has_side_effects = true;
    b.step("add", "Add a tested screen, component or background work to the app (`-- browse port_calls`; alone, lists the parts)").dependOn(&add.step);

    const guides = std.Build.Step.Run.create(b, "list zui's guides");
    guides.addFileArg(zui.namedLazyPath("zui-scaffold"));
    guides.addArg("guides");
    guides.addDirectoryArg(zui.path("plugins/zui/guides"));
    guides.has_side_effects = true;
    b.step("guides", "List the guides of the zui this app is built on").dependOn(&guides.step);
}

// scaffold:template-only
fn generatedAppTest(b: *std.Build, zui: *std.Build.Dependency) *std.Build.Step {
    const make = std.Build.Step.Run.create(b, "make an app with every part");
    make.addFileArg(zui.namedLazyPath("zui-scaffold"));
    make.addArg("new");
    const directory = make.addOutputDirectoryArg("every_part");
    make.addArg("--zui");
    make.addDirectoryArg(zui.path("."));
    make.addArg("--with-every-part");
    make.expectExitCode(0);

    const test_app = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "test", "fmt-check" });
    test_app.setCwd(directory);
    test_app.removeEnvironmentVariable("ZIG_LOCAL_CACHE_DIR");
    test_app.has_side_effects = true;
    test_app.expectExitCode(0);
    return &test_app.step;
}
// scaffold:end

const zui_modules = [_][]const u8{ "zui", "zui_app", "zui_appearance", "zui_async", "zui_design", "zui_draw", "zui_fonts", "zui_icons", "zui_testing", "zui_truetype", "zui_widgets", "zui_widgets_data", "zui_widgets_views" };

fn appModule(b: *std.Build, zui: *std.Build.Dependency, root: []const u8, renderer: *std.Build.Module, look_output: *std.Build.Step.Options, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const module = b.createModule(.{ .root_source_file = b.path(root), .target = target, .optimize = optimize });
    for (zui_modules) |name| module.addImport(name, zui.module(name));
    module.addImport("renderer", renderer);
    module.addOptions("look_output", look_output);
    return module;
}

/// The same program analyzed in full, with no code generated and nothing
/// linked, which is all a check needs.
fn typeChecked(compile: *std.Build.Step.Compile) *std.Build.Step {
    const analysis = std.Build.Step.Compile.create(compile.step.owner, .{ .name = compile.name, .root_module = compile.root_module, .kind = compile.kind });
    return &analysis.step;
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

/// zui's options, each passed on only when given: zui built with other
/// options is a second `zui` module, whose types match no one else's.
const CoreOptions = struct {
    debug: ?bool,
    sanitize_thread: ?bool,
    tracy: ?bool,
    profile: ?bool,
    profile_commit: ?bool,

    fn declare(b: *std.Build) CoreOptions {
        return .{
            .debug = b.option(bool, "zui-debug", "Keep id names for diagnostics"),
            .sanitize_thread = b.option(bool, "zui-sanitize-thread", "Build zui and its modules with ThreadSanitizer, through LLVM (Linux)"),
            .tracy = b.option(bool, "zui-tracy", "Link Tracy's client into zui, so zui_tracy.Tracer traces into the Tracy profiler"),
            .profile = b.option(bool, "zui-profile", "Build zui_profile's collector into zui, so zui_profile.Tracer and zone(@src()) record into a trace"),
            .profile_commit = b.option(bool, "zui-profile-commit", "Stamp a profiled build with git's commit, which every commit then rebuilds; false for builds that only check or test it"),
        };
    }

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
