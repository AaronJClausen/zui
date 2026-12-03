const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);
    const force_opengl = b.option(bool, "gl", "Render with OpenGL instead of D3D11 or Metal") orelse false;

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths, .exclude_paths = &generated_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .exclude_paths = &generated_paths, .check = true }).step);

    const check = b.step("check", "Compile the backend, its tests and the renderer suite without running them");
    if (target.result.os.tag == .freestanding) return;

    const core = b.dependency("zui_core", core_options.on(target, optimize));
    const sokol_dependency = b.lazyDependency("sokol", .{ .target = target, .optimize = optimize, .gl = force_opengl }) orelse return;
    const zui_module = core.module("zui");
    const glyphs_module = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs");
    const draw_module = b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw");

    const backend_module = b.addModule("zui_sokol", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_glyphs", .module = glyphs_module },
            .{ .name = "zui_draw", .module = draw_module },
            .{ .name = "sokol", .module = sokol_dependency.module("sokol") },
        },
    });
    addRendererOptions(b, backend_module, force_opengl);

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = backend_module });
    linkThroughLlvmOnLinux(unit_tests);
    b.step("test", "Run the backend's unit tests").dependOn(&b.addRunArtifact(unit_tests).step);
    check.dependOn(&unit_tests.step);

    // The renderer suite reads frames back with glReadPixels, so it always
    // renders with OpenGL, and needs a window: on Linux CI, under Xvfb.
    const gl_sokol_dependency = b.lazyDependency("sokol", .{ .target = target, .optimize = optimize, .gl = true }) orelse return;
    const gl_backend_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = zui_module },
            .{ .name = "zui_glyphs", .module = glyphs_module },
            .{ .name = "zui_draw", .module = draw_module },
            .{ .name = "sokol", .module = gl_sokol_dependency.module("sokol") },
        },
    });
    addRendererOptions(b, gl_backend_module, true);
    const truetype_dependency = b.dependency("zui_truetype", core_options.on(target, optimize));
    const conformance = b.addExecutable(.{
        .name = "zui-sokol-conformance",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/conformance.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "zui_sokol", .module = gl_backend_module },
                .{ .name = "zui", .module = zui_module },
                .{ .name = "zui_testing", .module = core.module("zui_testing") },
                .{ .name = "zui_app", .module = core.module("zui_app") },
                .{ .name = "zui_truetype", .module = truetype_dependency.module("zui_truetype") },
                .{ .name = "zui_draw", .module = draw_module },
            },
        }),
    });
    linkThroughLlvmOnLinux(conformance);
    check.dependOn(&conformance.step);
    b.step("conformance", "Run zui's renderer suite against the renderer, in a window, with OpenGL").dependOn(&b.addRunArtifact(conformance).step);

    const regenerate_shaders = b.step("shaders", "Regenerate each src/*.glsl.zig from its GLSL with sokol-shdc");
    if (b.lazyImport(@This(), "sokol")) |sokol| {
        const shdc_subpath = sokol.shdc.getShdcSubPath() catch |err| std.debug.panic("sokol-shdc cannot run here: {t}", .{err});
        const shdc = sokol_dependency.builder.dependency("shdc", .{}).path(shdc_subpath);
        const includes = shaderIncludes(b);
        const update_sources = b.addUpdateSourceFiles();
        regenerate_shaders.dependOn(&update_sources.step);
        for (shaders, generated_paths) |shader, generated| {
            const run_shdc = std.Build.Step.Run.create(b, b.fmt("sokol-shdc {s}.glsl", .{shader}));
            run_shdc.addFileArg(shdc);
            run_shdc.addArgs(&.{ "-l", "glsl410:hlsl5:metal_macos", "-f", "sokol_zig", "--no-log-cmdline", "--input" });
            run_shdc.addFileArg(b.path(b.fmt("{s}.glsl", .{shader})));
            for (includes) |include| run_shdc.addFileInput(b.path(include));
            run_shdc.addArg("--output");
            update_sources.addCopyFileToSource(run_shdc.addOutputFileArg(std.fs.path.basename(generated)), generated);
        }
    }
}

/// Checked in as `.glsl.zig`, so that building zui_sokol never runs sokol-shdc.
const shaders = [_][]const u8{ "src/primitives", "src/material", "src/backdrop", "src/backdrop_blur", "src/present_scrgb" };
const shader_include_dir = "src/include";

/// sokol-shdc reads `@include`d files itself, so the build cannot see them unless each is declared as an input.
fn shaderIncludes(b: *std.Build) []const []const u8 {
    const io = b.graph.io;
    var dir = b.build_root.handle.openDir(io, shader_include_dir, .{ .iterate = true }) catch |err|
        std.debug.panic("cannot list {s}: {t}", .{ shader_include_dir, err });
    defer dir.close(io);
    var includes: std.ArrayList([]const u8) = .empty;
    var entries = dir.iterate();
    while (entries.next(io) catch |err| std.debug.panic("cannot list {s}: {t}", .{ shader_include_dir, err })) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".glsl")) continue;
        includes.append(b.allocator, b.fmt("{s}/{s}", .{ shader_include_dir, entry.name })) catch @panic("OOM");
    }
    return includes.items;
}

/// Checked in as sokol-shdc writes them, so formatting leaves them alone.
pub const generated_paths = generated: {
    var paths: [shaders.len][]const u8 = undefined;
    for (shaders, &paths) |shader, *path| path.* = shader ++ ".glsl.zig";
    break :generated paths;
};
/// Zig 0.16's own ELF linker rejects the R_X86_64_PC64 relocations in the
/// `.sframe` section that GCC 16's crt1.o carries, and LLD crashes the
/// compiler unless the LLVM backend produced the objects.
fn linkThroughLlvmOnLinux(compile: *std.Build.Step.Compile) void {
    if (compile.rootModuleTarget().os.tag == .linux) {
        compile.use_llvm = true;
        compile.use_lld = true;
    }
}

/// On Windows the renderer draws into a native host's window with a
/// context of its own: OpenGL through opengl32 and gdi32, or Direct3D 11
/// composed into the window through DirectComposition. On Linux it draws
/// into a native host's Wayland surface or X11 window with OpenGL through
/// EGL, asking Xlib for an X11 window's visual.
fn addRendererOptions(b: *std.Build, module: *std.Build.Module, opengl: bool) void {
    const options = b.addOptions();
    options.addOption(bool, "opengl", opengl);
    module.addOptions("zui_sokol_options", options);
    const os = module.resolved_target.?.result.os.tag;
    if (os == .linux) {
        module.linkSystemLibrary("EGL", .{});
        module.linkSystemLibrary("wayland-egl", .{});
        module.linkSystemLibrary("X11", .{});
        return;
    }
    if (os != .windows) return;
    if (opengl) {
        module.linkSystemLibrary("opengl32", .{});
        module.linkSystemLibrary("gdi32", .{});
    } else {
        module.addCSourceFile(.{ .file = b.path("src/composition.c") });
        module.linkSystemLibrary("d3d11", .{});
        module.linkSystemLibrary("dxgi", .{});
        module.linkSystemLibrary("user32", .{});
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
