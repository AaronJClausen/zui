const std = @import("std");

pub fn build(b: *std.Build) void {
    // Zig caches a test run under its seed, so a random seed would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);
    const windows = target.result.os.tag == .windows;
    const linux = target.result.os.tag == .linux;
    const has_host = windows or linux;

    const core = b.dependency("zui_core", core_options.dependencyArguments(target, optimize));
    const zui_module = core.module("zui");

    const host_module = b.addModule("zui_host", .{
        .root_source_file = b.path("zui_host.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zui", .module = zui_module }},
    });
    if (windows) {
        for ([_][]const u8{ "user32", "gdi32", "shell32", "imm32", "dwmapi", "advapi32", "dxgi", "ole32", "oleaut32", "uiautomationcore" }) |library| host_module.linkSystemLibrary(library, .{});
    }
    if (linux) {
        host_module.link_libc = true;
        for ([_][]const u8{ "wayland-client", "xkbcommon", "X11", "X11-xcb", "xcb", "xcb-xkb", "xcb-cursor", "xkbcommon-x11" }) |library| host_module.linkSystemLibrary(library, .{});
    }

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = host_module });
    linkThroughLlvmOnLinux(unit_tests);
    const test_step = b.step("test", "Run the host's unit tests, and zui's host suite against a window the user never sees");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const conformance_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(.{
        .root_source_file = b.path(if (linux) "linux/conformance.zig" else "windows/conformance.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui_host", .module = host_module },
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_testing", .module = core.module("zui_testing") },
            .{ .name = "zui_async", .module = core.module("zui_async") },
            .{ .name = "zui_widgets", .module = core.module("zui_widgets") },
            .{ .name = "zui_design", .module = core.module("zui_design") },
        },
    }) });
    linkThroughLlvmOnLinux(conformance_tests);
    const conformance_step = b.step("conformance", "Run zui's host suite and the host's own tests against a window the user never sees (Linux: Wayland, or X11 with ZUI_HOST_BACKEND=x11; skipped without the display server)");
    conformance_step.dependOn(&b.addRunArtifact(conformance_tests).step);
    if (has_host) test_step.dependOn(conformance_step);

    const check_step = b.step("check", "Compile the host and its tests without producing output");
    check_step.dependOn(&unit_tests.step);
    if (has_host) check_step.dependOn(&conformance_tests.step);

    const examples: Examples = .{ .b = b, .target = target, .optimize = optimize, .host_module = host_module, .core = core, .check_step = check_step, .core_options = core_options };
    const tour = if (has_host) examples.add("zui-host-tour", "examples/tour.zig", &.{.{ .name = "zui_tour", .module = b.dependency("zui_tour", core_options.dependencyArguments(target, optimize)).module("zui_tour") }}, .{}, "tour", "Run zui's tour on this host (`-- --visit-every-screen 30` visits every screen and quits; `-- --measure-idle` reports its idle CPU time)") else null;
    const test_card_dependency = b.dependency("zui_test_card", core_options.dependencyArguments(target, optimize));
    const draw_dependency = b.dependency("zui_draw", core_options.dependencyArguments(target, optimize));
    const test_card = if (has_host) examples.add("zui-host-test-card", "examples/test_card.zig", &.{
        .{ .name = "zui_test_card", .module = test_card_dependency.module("zui_test_card") },
        .{ .name = "zui_card_check", .module = draw_dependency.module("zui_card_check") },
        .{ .name = "zui_card_images", .module = draw_dependency.module("zui_card_images") },
    }, .{ .snapshots_for_review = test_card_dependency.path("snapshots") }, "test-card", "Run zui's test card on this host (`-- --frames 6` draws every scene once and quits; `-- --check` compares every scene with the CPU reference's, offscreen at every scale and in the window; `-- --review` shows the scenes whose reference drawing differs from the approved files and approves the one asked for)") else null;
    const review = if (has_host) examples.add("zui-host-review", "examples/review.zig", &.{
        .{ .name = "zui_draw", .module = b.dependency("zui_draw", core_options.dependencyArguments(target, optimize)).module("zui_draw") },
        .{ .name = "zui_review", .module = b.dependency("zui_review", core_options.dependencyArguments(target, optimize)).module("zui_review") },
    }, .{}, "review", "Run zui's appearance review of every zui_widgets permutation on this host (`-- --frames 60` draws and quits; `-- --verdicts <path>` keeps the verdicts; `-- --images <dir> --report <dir>` writes the report; `-- --workbench <component> --design <path>` opens the workbench)") else null;
    const theme = if (has_host) examples.add("zui-host-theme", "examples/theme.zig", &.{.{ .name = "zui_async", .module = core.module("zui_async") }}, .{}, "theme", "Show a window styled by examples/theme.zon, restyled when the file changes (`-- --check` scripts it)") else null;
    const profile_viewer = if (has_host) addProfileViewer(b, examples) else null;
    addSmoke(b, linux, theme, tour, test_card, review, profile_viewer);
    if (has_host) _ = examples.add("zui-host-services", "examples/services.zig", &.{
        .{ .name = "zui_async", .module = core.module("zui_async") },
        .{ .name = "zui_widgets", .module = core.module("zui_widgets") },
        .{ .name = "zui_design", .module = core.module("zui_design") },
    }, .{}, "services", "Call every host service from buttons, each answer shown (`-- --check` answers them through the host's fake and quits)");
    if (has_host) _ = examples.add("zui-host-title-bar", "examples/title_bar.zig", &.{
        .{ .name = "zui_widgets", .module = core.module("zui_widgets") },
        .{ .name = "zui_design", .module = core.module("zui_design") },
    }, .{}, "title-bar", "Draw the title bar in the window, which the OS still drags, maximizes and resizes (`-- --check` hit-tests it hidden and quits)");
    if (has_host) _ = examples.add("zui-host-many-windows", "examples/many_windows.zig", &.{
        .{ .name = "zui_async", .module = core.module("zui_async") },
        .{ .name = "zui_widgets", .module = core.module("zui_widgets") },
        .{ .name = "zui_design", .module = core.module("zui_design") },
    }, .{}, "many-windows", "Run one application in two windows, each with its own UI (`-- --check` clicks and closes them and quits, hidden on Windows; `--measure-idle`, `--measure-animation`, `--measure-pointer` on Windows)");
    if (has_host) _ = examples.add("zui-host-material", "examples/material.zig", &.{}, .{}, "material", "Show the desktop through a window, or the solid fallback (`-- --no-system-material`; `-- --check` reports a hidden window's material and quits)");
    if (windows) {
        _ = examples.add("zui-host-remote", "examples/remote.zig", &.{
            .{ .name = "zui_wire", .module = core.module("zui_wire") },
            .{ .name = "zui_tour", .module = b.dependency("zui_tour", core_options.dependencyArguments(target, optimize)).module("zui_tour") },
        }, .{}, "remote", "Run the tour in one process and draw it in this one, over zui_wire (`-- --check tour.bmp` scripts it)");
        _ = examples.add("zui-host-hdr", "examples/hdr.zig", &.{}, .{}, "hdr", "Show HDR white beside SDR white (`-- --measure` reads them back off the desktop in scRGB)");
        _ = examples.add("zui-host-accessible", "examples/accessible.zig", &.{
            .{ .name = "zui_widgets", .module = core.module("zui_widgets") },
            .{ .name = "zui_design", .module = core.module("zui_design") },
        }, .{}, "accessible", "Show zui_widgets controls to UI Automation, for Narrator and Accessibility Insights (`-- --frames 30` quits)");
    }
    if (linux) addTerminateCheck(b, target, optimize, host_module, core, test_step, check_step);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "zui_host.zig", "shared", "windows", "linux", "examples" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);
}

/// Zig 0.16's ELF linker rejects the R_X86_64_PC64 relocations in the `.sframe`
/// section of GCC 16's crt1.o. LLD crashes the compiler on objects LLVM did not make.
fn linkThroughLlvmOnLinux(compile: *std.Build.Step.Compile) void {
    if (compile.rootModuleTarget().os.tag == .linux) {
        compile.use_llvm = true;
        compile.use_lld = true;
    }
}

fn contains(arguments: []const []const u8, wanted: []const u8) bool {
    for (arguments) |argument| if (std.mem.eql(u8, argument, wanted)) return true;
    return false;
}

const Examples = struct {
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    host_module: *std.Build.Module,
    core: *std.Build.Dependency,
    check_step: *std.Build.Step,
    core_options: CoreOptions,

    const Options = struct {
        run_after_install: bool = false,
        /// The directory a `--review` run reads and writes the approved files of, which the step names in `--snapshots <dir>` unless the arguments do.
        snapshots_for_review: ?std.Build.LazyPath = null,
    };

    fn add(examples: Examples, name: []const u8, source: []const u8, extra_imports: []const std.Build.Module.Import, options: Options, step_name: []const u8, description: []const u8) *std.Build.Step.Compile {
        const b = examples.b;
        const common_imports = [_]std.Build.Module.Import{
            .{ .name = "zui_host", .module = examples.host_module },
            .{ .name = "zui", .module = examples.core.module("zui") },
            .{ .name = "zui_app", .module = examples.core.module("zui_app") },
            gpuRendererImport(b, examples.target, examples.optimize, examples.core_options),
            .{ .name = "zui_truetype", .module = b.dependency("zui_truetype", examples.core_options.dependencyArguments(examples.target, examples.optimize)).module("zui_truetype") },
        };
        const imports = std.mem.concat(b.allocator, std.Build.Module.Import, &.{ &common_imports, extra_imports }) catch @panic("out of memory");
        const executable = b.addExecutable(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(source),
                .target = examples.target,
                .optimize = examples.optimize,
                .imports = imports,
            }),
        });
        linkThroughLlvmOnLinux(executable);
        const run = b.addRunArtifact(executable);
        if (options.run_after_install) {
            const install = b.addInstallArtifact(executable, .{});
            b.getInstallStep().dependOn(&install.step);
            run.step.dependOn(&install.step);
        } else {
            b.installArtifact(executable);
        }
        if (b.args) |arguments| run.addArgs(arguments);
        if (options.snapshots_for_review) |snapshots| if (b.args) |arguments| {
            if (contains(arguments, "--review") and !contains(arguments, "--snapshots")) {
                run.addArg("--snapshots");
                run.addDirectoryArg(snapshots);
            }
        };
        b.step(step_name, description).dependOn(&run.step);
        examples.check_step.dependOn(&executable.step);
        return executable;
    }
};

fn addProfileViewer(b: *std.Build, examples: Examples) ProfileViewerWithFixture {
    const viewer_dependency = b.dependency("zui_profile_viewer", examples.core_options.dependencyArguments(examples.target, examples.optimize));
    const viewer = examples.add("zui-profile-viewer", "examples/profile_viewer.zig", &.{.{ .name = "zui_profile_viewer", .module = viewer_dependency.module("zui_profile_viewer") }}, .{ .run_after_install = true }, "profile-viewer", "Run zui's profile viewer on a trace and its report (`-- <trace> [<report.json>]`; `-- <trace> --visit-every-screen 30` shows every screen and quits)");
    return .{ .executable = viewer, .fixture_trace = viewer_dependency.path("tests/fixture.trace"), .fixture_report = viewer_dependency.path("tests/fixture.report.json") };
}

const ProfileViewerWithFixture = struct {
    executable: *std.Build.Step.Compile,
    fixture_trace: std.Build.LazyPath,
    fixture_report: std.Build.LazyPath,
};

/// Every run has side effects, because its result depends on the display.
fn addSmoke(b: *std.Build, linux: bool, theme: ?*std.Build.Step.Compile, tour: ?*std.Build.Step.Compile, test_card: ?*std.Build.Step.Compile, review: ?*std.Build.Step.Compile, profile_viewer: ?ProfileViewerWithFixture) void {
    const smoke_step = b.step("smoke", "Run the theme's check, the tour through every screen, the test card's scenes, their pixels against the reference's, and script, the review and the profile viewer through every screen, each in a window (needs a display)");
    const Run = struct { executable: ?*std.Build.Step.Compile, arguments: []const []const u8, linux_only: bool };
    const runs = [_]Run{
        .{ .executable = theme, .arguments = &.{"--check"}, .linux_only = false },
        .{ .executable = tour, .arguments = &.{ "--visit-every-screen", "30" }, .linux_only = false },
        .{ .executable = test_card, .arguments = &.{ "--frames", "6" }, .linux_only = false },
        .{ .executable = test_card, .arguments = &.{"--check"}, .linux_only = false },
        .{ .executable = test_card, .arguments = &.{"--script"}, .linux_only = true },
        .{ .executable = review, .arguments = &.{ "--frames", "30" }, .linux_only = false },
    };
    var previous_run: ?*std.Build.Step.Run = null;
    for (runs) |run| {
        const executable = run.executable orelse continue;
        if (run.linux_only and !linux) continue;
        const run_step = b.addRunArtifact(executable);
        run_step.addArgs(run.arguments);
        run_step.has_side_effects = true;
        if (previous_run) |previous| run_step.step.dependOn(&previous.step);
        previous_run = run_step;
    }
    if (profile_viewer) |viewer| {
        const run_step = b.addRunArtifact(viewer.executable);
        run_step.addFileArg(viewer.fixture_trace);
        run_step.addFileArg(viewer.fixture_report);
        run_step.addArgs(&.{ "--visit-every-screen", "10" });
        run_step.has_side_effects = true;
        if (previous_run) |previous| run_step.step.dependOn(&previous.step);
        previous_run = run_step;
    }
    if (previous_run) |last| smoke_step.dependOn(&last.step);
}

fn addTerminateCheck(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, host_module: *std.Build.Module, core: *std.Build.Dependency, test_step: *std.Build.Step, check_step: *std.Build.Step) void {
    const terminate_check = b.addExecutable(.{
        .name = "zui-host-terminate-check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("linux/terminate_check.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui_host", .module = host_module },
                .{ .name = "zui", .module = core.module("zui") },
                .{ .name = "zui_app", .module = core.module("zui_app") },
            },
        }),
    });
    linkThroughLlvmOnLinux(terminate_check);
    const run_terminate_check = b.addRunArtifact(terminate_check);
    const terminate_check_step = b.step("terminate-check", "End an application whose window is never shown by SIGTERM and by SIGINT, each within a second (skipped without a display server)");
    terminate_check_step.dependOn(&run_terminate_check.step);
    test_step.dependOn(terminate_check_step);
    check_step.dependOn(&terminate_check.step);
}

fn gpuRendererImport(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.Import {
    return .{ .name = "zui_gpu_renderer", .module = b.dependency("zui_gpu_renderer", core_options.dependencyArguments(target, optimize)).module("zui_gpu_renderer") };
}

/// Each option is passed on only when given: core built with other options is a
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

    fn dependencyArguments(options: CoreOptions, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) DependencyArguments {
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
