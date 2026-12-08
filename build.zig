const std = @import("std");
const scaffold_parts = @import("scaffold/parts.zig");

/// Every package directory: `test-all` and `check-all` run in each, and
/// `fmt` formats each.
const packages = [_][]const u8{
    "core",
    "text/glyphs",
    "text/fonts",
    "text/truetype",
    "apps/tour",
    "apps/test_card",
    "apps/review",
    "apps/profile",
    "draw",
    "gpu",
    "gpu/gl",
    "gpu/direct3d",
    "gpu/webgl",
    "gpu/vulkan",
    "themes",
    "examples",
    "examples/template",
    "renderers/cpu",
    "renderers/gpu",
    "renderers/terminal",
    "renderers/webgl",
    "hosts/native",
    "hosts/web",
    "profile",
};

/// Packages that do not build on core, and so take none of its options.
const packages_without_core = [_][]const u8{ "text/glyphs", "text/fonts" };

/// Core's options that every package on core declares and passes on.
const core_options = [_][]const u8{ "zui-debug", "zui-sanitize-thread", "zui-tracy", "zui-profile", "zui-profile-commit" };

const core_modules = [_][]const u8{ "zui", "zui_testing", "zui_widgets", "zui_widgets_data", "zui_widgets_views", "zui_appearance", "zui_async", "zui_tracy", "zui_profile", "zui_locale", "zui_assist", "zui_reflect", "zui_app", "zui_wire", "zui_debug", "zui_motion", "zui_color", "zui_design", "zui_icons", "zui_curves" };

/// Packages with no third-party library, whose module of the same name the
/// aggregator re-exports. One that links a C library is reached through
/// `zui.builder.dependency`, so a user fetches only the libraries they use.
const pure_zig_packages = [_][]const u8{ "zui_glyphs", "zui_fonts" };

/// Pure-Zig packages built on core, re-exported with the options core is
/// given, so that their `zui` is the one the aggregator re-exports.
const pure_zig_packages_on_core = [_][]const u8{ "zui_truetype", "zui_tour", "zui_test_card", "zui_review", "zui_profile_viewer", "zui_draw", "zui_gpu" };

/// A dependency's build does not see the arguments after `--`, and installs
/// into a prefix of its own in the cache, so the aggregator runs and installs
/// core's executables itself.
const core_steps_taking_arguments = [_]struct { step: []const u8, executable: []const u8 }{
    .{ .step = "bench", .executable = "zui-bench" },
    .{ .step = "counts", .executable = "zui-counts" },
    .{ .step = "bench-compare", .executable = "zui-bench-compare" },
    .{ .step = "bench-report", .executable = "zui-bench-report" },
};

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    // Passed on only when given: core instantiated with different options is a second `zui` module, whose types match no one else's.
    const sanitize_thread = b.option(bool, "zui-sanitize-thread", "Build zui and its modules with ThreadSanitizer, through LLVM (Linux)");
    const debug = b.option(bool, "zui-debug", "Keep id names for diagnostics");
    const tracy = b.option(bool, "zui-tracy", "Link Tracy's client, so zui_tracy.Tracer traces into the Tracy profiler");
    const profile = b.option(bool, "zui-profile", "Build zui_profile's collector, so zui_profile.Tracer and zone(@src()) record into a trace");
    const profile_commit = b.option(bool, "zui-profile-commit", "Stamp a profiled build with git's commit, which every commit then rebuilds; false for builds that only check or test it");
    const core = b.dependency("zui_core", .{
        .target = target,
        .optimize = optimize,
        .@"zui-sanitize-thread" = sanitize_thread,
        .@"zui-debug" = debug,
        .@"zui-tracy" = tracy,
        .@"zui-profile" = profile,
        .@"zui-profile-commit" = profile_commit,
        .@"bench-layout-seed" = b.option(u64, "bench-layout-seed", "Move every function of the benchmark by a seed-chosen offset, as bench-compare's layouts do"),
    });
    for (core_modules) |name| b.modules.put(b.graph.arena, name, core.module(name)) catch @panic("OOM");
    for (pure_zig_packages) |name| {
        b.modules.put(b.graph.arena, name, b.dependency(name, .{ .target = target, .optimize = optimize }).module(name)) catch @panic("OOM");
    }
    for (pure_zig_packages_on_core) |name| {
        b.modules.put(b.graph.arena, name, b.dependency(name, .{ .target = target, .optimize = optimize, .@"zui-sanitize-thread" = sanitize_thread, .@"zui-debug" = debug, .@"zui-tracy" = tracy, .@"zui-profile" = profile, .@"zui-profile-commit" = profile_commit }).module(name)) catch @panic("OOM");
    }

    addScaffold(b);

    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any");
    for ([_][]const u8{ "test", "test-unit", "test-unit-1", "test-unit-2", "test-unit-tracy", "test-compile-errors", "check-bench-tools", "check", "profile-zone-cost", "cldr" }) |name| {
        // Core given a filter would be a second `zui` module beside the one
        // the re-exports are checked with, so a filtered run is a process of its own.
        const runs_tests = std.mem.eql(u8, name, "test") or std.mem.startsWith(u8, name, "test-unit");
        const filtered = test_filters != null and runs_tests;
        forwardStep(b, core, name).dependOn(if (filtered) &runInPackage(b, "core", name).step else &core.builder.top_level_steps.get(name).?.step);
    }
    b.top_level_steps.get("check").?.step.dependOn(&reexportsCheck(b, target, optimize).step);
    forwardStep(b, core, "docs").dependOn(&b.addInstallDirectory(.{
        .source_dir = core.namedLazyPath("docs"),
        .install_dir = .prefix,
        .install_subdir = "docs",
    }).step);
    const bench_file_name = b.fmt("zui-bench{s}", .{target.result.exeFileExt()});
    forwardStep(b, core, "bench-install").dependOn(&b.addInstallBinFile(core.namedLazyPath("zui-bench"), bench_file_name).step);
    for (core_steps_taking_arguments) |forwarded| {
        const run = std.Build.Step.Run.create(b, b.fmt("run {s}", .{forwarded.executable}));
        run.addFileArg(core.namedLazyPath(forwarded.executable));
        if (std.mem.eql(u8, forwarded.step, "bench-compare")) {
            run.addArgs(&.{ "--zig", b.graph.zig_exe, "--repository", b.pathFromRoot(".") });
        }
        if (b.args) |arguments| run.addArgs(arguments);
        forwardStep(b, core, forwarded.step).dependOn(&run.step);
    }

    const package_names_option = b.option([]const []const u8, "packages", "Run test-all and check-all only in these package directories (such as apps/tour); given more than once or as one comma-separated value");
    const selected_packages = splitAtCommas(b, package_names_option);
    addStepInEveryPackage(b, "test-all", "test", "Run every package's tests, each in its own directory, side by side, or in the -Dpackages given", selected_packages, .side_by_side);
    addStepInEveryPackage(b, "check-all", "check", "Type-check every package for the selected target, each in its own directory, side by side, or in the -Dpackages given", selected_packages, .side_by_side);

    const hooks = b.step("hooks", "Have git run the hooks in .githooks: format and syntax checks before a commit, the gate before a push; and blame skip the commits in .git-blame-ignore-revs");
    for ([_][2][]const u8{ .{ "core.hooksPath", ".githooks" }, .{ "blame.ignoreRevsFile", ".git-blame-ignore-revs" } }) |setting| {
        const set_git_config = b.addSystemCommand(&.{ "git", "config", setting[0], setting[1] });
        set_git_config.setCwd(b.path("."));
        hooks.dependOn(&set_git_config.step);
    }

    const local_ci = b.addSystemCommand(&.{ "uv", "run", "--quiet", "--script" });
    local_ci.addFileArg(b.path("tools/ci/local_ci.py"));
    if (b.args) |arguments| local_ci.addArgs(arguments);
    local_ci.setCwd(b.path("."));
    local_ci.has_side_effects = true;
    b.step("ci", "Rerun CI's Linux jobs for what HEAD changes since its upstream in a container, and Windows' and macOS' as cross-checks; a push runs gate instead (`-- --help`)").dependOn(&local_ci.step);

    const gate = b.addSystemCommand(&.{"python3"});
    gate.addFileArg(b.path("tools/ci/gate.py"));
    if (b.args) |arguments| gate.addArgs(arguments);
    gate.setCwd(b.path("."));
    gate.has_side_effects = true;
    b.step("gate", "Check what the working tree changes since its upstream, natively: formatting, check for this machine, Windows and macOS, and the Debug tests of the packages it reaches (`-- --help`)").dependOn(&gate.step);

    const clean = b.addSystemCommand(&.{"python3"});
    clean.addFileArg(b.path("tools/clean.py"));
    if (b.args) |arguments| clean.addArgs(arguments);
    clean.setCwd(b.path("."));
    clean.has_side_effects = true;
    b.step("clean", "Delete every package's zig-out, .zig-cache and zig-pkg, keeping bench-compare's noise bands; --ci also local CI's caches (`-- --help`)").dependOn(&clean.step);

    const warm = b.addSystemCommand(&.{"python3"});
    warm.addFileArg(b.path("tools/warm.py"));
    if (b.args) |arguments| warm.addArgs(arguments);
    warm.setCwd(b.path("."));
    warm.has_side_effects = true;
    b.step("warm", "Build what the gate builds in every package, a package at a time, so that a gate after clean starts warm; --ci also local CI's legs (`-- --help`)").dependOn(&warm.step);

    const formatted_paths = [_][]const u8{ "build.zig", "build.zig.zon", "scaffold", "tests" } ++ packages;
    var excluded_paths: [2 * packages.len][]const u8 = undefined;
    for (packages, 0..) |package, index| {
        excluded_paths[2 * index] = b.pathJoin(&.{ package, "zig-out" });
        excluded_paths[2 * index + 1] = b.pathJoin(&.{ package, "zig-pkg" });
    }
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = &formatted_paths, .exclude_paths = &excluded_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = &formatted_paths, .exclude_paths = &excluded_paths, .check = true }).step);
    b.step("fmt-md", "Format every Markdown file with mdformat, through uv").dependOn(&markdownFormatter(b, .format).step);
    b.step("fmt-md-check", "Fail if any Markdown file is not formatted").dependOn(&markdownFormatter(b, .check).step);
}

/// The tool that makes an app from the template and adds parts to one. An
/// app's `add` step runs it as `zui.namedLazyPath("zui-scaffold")`.
fn addScaffold(b: *std.Build) void {
    const module = b.createModule(.{ .root_source_file = b.path("scaffold/scaffold.zig"), .target = b.graph.host, .optimize = .Debug });
    for (scaffold_parts.shell_files) |path| embedFromTemplate(b, module, path);
    inline for (scaffold_parts.parts) |part| {
        inline for (part.kinds) |kind| embedFromTemplate(b, module, comptime kind.file(part.original));
    }
    for (scaffold_parts.app_documents) |document| module.addAnonymousImport(document.source, .{ .root_source_file = b.path(document.source) });
    const scaffold = b.addExecutable(.{ .name = "zui-scaffold", .root_module = module });
    b.addNamedLazyPath("zui-scaffold", scaffold.getEmittedBin());

    const check_agent_docs = b.addExecutable(.{ .name = "zui-check-agent-docs", .root_module = b.createModule(.{ .root_source_file = b.path("scaffold/check_agent_docs.zig"), .target = b.graph.host, .optimize = .Debug }) });
    b.addNamedLazyPath("zui-check-agent-docs", check_agent_docs.getEmittedBin());

    const run = b.addRunArtifact(scaffold);
    run.addArg("new");
    if (b.args) |arguments| run.addArgs(arguments);
    run.has_side_effects = true;
    b.step("new", "Make an app from the template (`-- ~/my-app`; `--zui .` after it builds the app on this checkout)").dependOn(&run.step);
}

fn embedFromTemplate(b: *std.Build, module: *std.Build.Module, path: []const u8) void {
    module.addAnonymousImport(b.fmt("template/{s}", .{path}), .{ .root_source_file = b.path(b.pathJoin(&.{ "examples/template", path })) });
}

/// Runs mdformat with the plugin and pinned versions in `tools/mdformat/`,
/// over every Markdown file git knows that `.mdformat.toml` does not exclude.
fn markdownFormatter(b: *std.Build, mode: enum { format, check }) *std.Build.Step.Run {
    const run = b.addSystemCommand(&.{ "uvx", "--quiet", "--from" });
    run.addDirectoryArg(b.path("tools/mdformat"));
    run.addArg("mdformat-zui");
    if (mode == .check) run.addArg("--check");
    run.setCwd(b.path("."));
    run.has_side_effects = true;
    return run;
}

/// Compiles one module that imports core's `zui` and the apps through the
/// aggregator, so `check` fails when an app is built on a second `zui`.
fn reexportsCheck(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Step.Compile {
    const module = b.createModule(.{ .root_source_file = b.path("tests/reexports.zig"), .target = target, .optimize = optimize });
    for ([_][]const u8{ "zui", "zui_app" } ++ pure_zig_packages_on_core) |name| module.addImport(name, b.modules.get(name).?);
    return b.addObject(.{ .name = "zui-reexports", .root_module = module });
}

fn forwardStep(b: *std.Build, core: *std.Build.Dependency, name: []const u8) *std.Build.Step {
    return b.step(name, core.builder.top_level_steps.get(name).?.description);
}

/// Runs `zig build <package_step>` in each package's directory as a process
/// of its own, so no package is fetched or configured until the step runs.
/// With `selected_packages` given, only in those; one that is no package
/// fails the step.
fn addStepInEveryPackage(
    b: *std.Build,
    name: []const u8,
    package_step: []const u8,
    description: []const u8,
    selected_packages: ?[]const []const u8,
    packages_run: PackagesRun,
) void {
    const step = b.step(name, description);
    const selected = selected_packages orelse {
        for (packages) |package| step.dependOn(&runInPackageWith(b, package, package_step, packages_run).step);
        return;
    };
    for (selected) |selected_name| {
        if (!isPackage(selected_name)) step.dependOn(&b.addFail(b.fmt("-Dpackages names {s}, which is no package; the packages are {s}", .{
            selected_name,
            std.mem.join(b.allocator, ", ", &packages) catch @panic("OOM"),
        })).step);
    }
    for (packages) |package| {
        const is_selected = for (selected) |selected_name| {
            if (std.mem.eql(u8, package, selected_name)) break true;
        } else false;
        if (is_selected) step.dependOn(&runInPackageWith(b, package, package_step, packages_run).step);
    }
}

/// How a step in every package runs them. `test-all` and `check-all` run
/// theirs side by side: no package's tests need a quiet machine.
const PackagesRun = enum {
    /// Each package's output appears as it is written, but only one package
    /// runs at a time: the build runner locks an inherited stderr for the
    /// whole of a child.
    one_at_a_time,
    /// Each package's output is captured and shown when it ends.
    side_by_side,
};

fn runInPackageWith(b: *std.Build, package: []const u8, package_step: []const u8, packages_run: PackagesRun) *std.Build.Step.Run {
    const run = runInPackage(b, package, package_step);
    if (packages_run == .side_by_side) {
        run.has_side_effects = true;
        run.expectExitCode(0);
    }
    return run;
}

fn isPackage(name: []const u8) bool {
    return for (packages) |package| {
        if (std.mem.eql(u8, package, name)) break true;
    } else false;
}

/// Every name in `values`, each split at its commas, empty names dropped;
/// null when the option was not given.
fn splitAtCommas(b: *std.Build, values: ?[]const []const u8) ?[]const []const u8 {
    const given = values orelse return null;
    var names: std.ArrayList([]const u8) = .empty;
    for (given) |value| {
        var parts = std.mem.tokenizeScalar(u8, value, ',');
        while (parts.next()) |name| names.append(b.allocator, name) catch @panic("OOM");
    }
    return names.items;
}

/// `zig build <package_step>` in `package`'s directory, with the target,
/// the optimize mode, the test filter and core's options this build was
/// given.
fn runInPackage(b: *std.Build, package: []const u8, package_step: []const u8) *std.Build.Step.Run {
    const run = b.addSystemCommand(&.{ b.graph.zig_exe, "build", package_step });
    const builds_on_core = for (packages_without_core) |without| {
        if (std.mem.eql(u8, package, without)) break false;
    } else true;
    for ([_][]const u8{ "target", "cpu", "optimize", "test-filter" } ++ core_options) |option| {
        if (!builds_on_core and std.mem.startsWith(u8, option, "zui-")) continue;
        const given = b.user_input_options.get(option) orelse continue;
        switch (given.value) {
            .scalar => |value| run.addArg(b.fmt("-D{s}={s}", .{ option, value })),
            .list => |values| for (values.items) |value| run.addArg(b.fmt("-D{s}={s}", .{ option, value })),
            else => {},
        }
    }
    // On GitHub Actions every package runs under the one random seed its failure reports.
    run.addArgs(&.{ "--seed", b.fmt("0x{x}", .{b.graph.random_seed}) });
    // A local cache named outside the checkout is shared by every checkout.
    run.removeEnvironmentVariable("ZIG_LOCAL_CACHE_DIR");
    run.setCwd(b.path(package));
    run.setName(b.fmt("zig build {s} in {s}", .{ package_step, package }));
    return run;
}
