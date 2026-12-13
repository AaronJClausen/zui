const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const backend_module = b.addModule("zui_gpu_vulkan", backendModuleOptions(b, target, optimize, core_options));

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "On Vulkan 1.3, run the backend through the GPU contract's conformance suite, make and run every pipeline of the drawing stage, and draw every scene of the test card, compared with its approved image; skipped where no Vulkan loader or physical device starts");
    const check_step = b.step("check", "Compile the tests without running them");

    const unit_tests_module = b.createModule(backendModuleOptions(b, target, optimize, core_options));
    unit_tests_module.addImport("zui_draw", drawModule(b, target, optimize, core_options));
    unit_tests_module.addImport("zui_gpu_test_support", gpuModule(b, target, optimize, core_options, "zui_gpu_test_support"));
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = unit_tests_module });
    linkThroughLlvmOnLinux(unit_tests);
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const card_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-vulkan-test-card", .root_module = testCardModule(b, target, optimize, core_options, backend_module, "src/test_card_tests.zig") });
    linkThroughLlvmOnLinux(card_tests);
    test_step.dependOn(&b.addRunArtifact(card_tests).step);
    check_step.dependOn(&card_tests.step);

    const conformance_module = testCardModule(b, target, optimize, core_options, backend_module, "src/conformance.zig");
    conformance_module.addImport("zui_gpu_test_windows", gpuModule(b, target, optimize, core_options, "zui_gpu_test_windows"));
    const conformance_tests = b.addTest(.{ .filters = test_filters, .name = "zui-gpu-vulkan-conformance", .root_module = conformance_module });
    linkThroughLlvmOnLinux(conformance_tests);
    const conformance_step = b.step("conformance", "On Vulkan 1.3, run the GPU contract's conformance suite on a window's swapchain, and draw every scene of the test card into the window, read back before each present and compared with its approved image (Win32 on Windows, where a window resized and one destroyed are checked too; elsewhere Wayland, or X11 with ZUI_HOST_BACKEND=x11; skipped without the display server or a Vulkan device)");
    conformance_step.dependOn(&b.addRunArtifact(conformance_tests).step);
    if (target.result.os.tag == .linux or target.result.os.tag == .windows) check_step.dependOn(&conformance_tests.step);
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

fn backendModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
        .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
    }) catch @panic("out of memory");
    return .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = imports,
        .link_libc = if (target.result.os.tag == .linux) true else null, // for dlopen
    };
}

fn gpuModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_gpu", core_options.on(target, optimize)).module(name);
}

fn drawModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) *std.Build.Module {
    return b.dependency("zui_draw", core_options.on(target, optimize)).module("zui_draw");
}

/// A test module importing the test card's headless harness and its
/// approved images.
fn testCardModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, backend_module: *std.Build.Module, root_path: []const u8) *std.Build.Module {
    const test_card_dependency = b.dependency("zui_test_card", core_options.on(target, optimize));
    const test_card_module = test_card_dependency.module("zui_test_card");
    const zui_glyphs = b.dependency("zui_glyphs", .{ .target = target, .optimize = optimize }).module("zui_glyphs");
    const zui_truetype = b.dependency("zui_truetype", core_options.on(target, optimize)).module("zui_truetype");
    const headless = b.createModule(.{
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
    const approved_images = b.addWriteFiles();
    _ = approved_images.addCopyDirectory(test_card_dependency.path("snapshots"), "", .{ .include_extensions = &.{".reference.png"} });
    const approved_root = approved_images.add("approved.zig",
        \\/// The image `zig build approve` in draw/ wrote of the test card's
        \\/// scene named `scene`.
        \\pub fn of(comptime scene: []const u8) []const u8 {
        \\    return @embedFile(scene ++ ".reference.png");
        \\}
        \\
    );
    return b.createModule(.{
        .root_source_file = b.path(root_path),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = coreModule(b, target, optimize, core_options, "zui") },
            .{ .name = "zui_testing", .module = coreModule(b, target, optimize, core_options, "zui_testing") },
            .{ .name = "zui_gpu", .module = b.dependency("zui_gpu", core_options.on(target, optimize)).module("zui_gpu") },
            .{ .name = "zui_draw", .module = drawModule(b, target, optimize, core_options) },
            .{ .name = "zui_gpu_vulkan", .module = backend_module },
            .{ .name = "zui_test_card", .module = test_card_module },
            .{ .name = "test_card_headless", .module = headless },
            .{ .name = "test_card_approved_images", .module = b.createModule(.{ .root_source_file = approved_root }) },
        },
    });
}

fn coreModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions, name: []const u8) *std.Build.Module {
    return b.dependency("zui_core", core_options.on(target, optimize)).module(name);
}

/// Each passed on only when given: other options make a second `zui` module
/// whose types match no one else's.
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
