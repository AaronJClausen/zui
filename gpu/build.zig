const std = @import("std");
const builtin = @import("builtin");
const shader_sources = @import("src/shader_sources.zig");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    const gpu_module = b.addModule("zui_gpu", gpuModuleOptions(b, target, optimize, core_options));
    const core_module = b.dependency("zui_core", core_options.on(target, optimize)).module("zui");
    _ = b.addModule("zui_gpu_test_support", .{
        .root_source_file = b.path("src/test_support.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "zui", .module = core_module },
            .{ .name = "zui_gpu", .module = gpu_module },
        },
    });
    _ = b.addModule("zui_gpu_test_windows", .{
        .root_source_file = b.path("src/test_windows.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "zui", .module = core_module }},
        .link_libc = if (target.result.os.tag == .linux) true else null, // for dlopen of the system's Wayland and X11 clients
    });

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);

    const test_step = b.step("test", "Run the recording backend through the GPU contract's conformance suite, and test the set of backends, the handles, the embedding types and the drawing stage's pipelines");
    const check_step = b.step("check", "Compile the tests, natively and for wasm32-freestanding, without running them");

    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = b.createModule(gpuModuleOptions(b, target, optimize, core_options)) });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    check_step.dependOn(&unit_tests.step);

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-gpu-freestanding",
        .root_module = b.createModule(gpuModuleOptions(b, browser_target, optimize, core_options)),
        .test_runner = .{ .path = b.path("src/freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    check_step.dependOn(&browser_tests.step);

    addShaderSteps(b);
}

/// Not part of `test` or `check`: they need external compilers; the build
/// reads only the committed SPIR-V and DXBC.
fn addShaderSteps(b: *std.Build) void {
    const check_glsl = b.step("shaders-check-glsl", "Validate each GLSL and GLSL ES stage with glslangValidator and each committed SPIR-V file with spirv-val");
    const check_hlsl = b.step("shaders-check-hlsl", "Compile each HLSL stage with fxc, warnings as errors");
    const check_wgsl = b.step("shaders-check-wgsl", "Validate each WGSL stage with naga");
    const check_msl = b.step("shaders-check-msl", "Compile each MSL stage with Xcode's metal, warnings as errors (macOS)");
    const regenerate_spirv = b.step("shaders-spirv", "Compile each stage's Vulkan GLSL into its committed SPIR-V file with glslangValidator");
    const regenerate_dxbc = b.step("shaders-dxbc", "Compile each stage's HLSL into its committed DXBC file with fxc");
    const check_shaders = b.step("shaders-check", "Run shaders-check-glsl, shaders-check-hlsl and shaders-check-wgsl, and on macOS shaders-check-msl");
    const regenerate_shaders = b.step("shaders", "Run shaders-spirv and shaders-dxbc");
    check_shaders.dependOn(check_glsl);
    check_shaders.dependOn(check_hlsl);
    check_shaders.dependOn(check_wgsl);
    if (builtin.os.tag == .macos) check_shaders.dependOn(check_msl);
    regenerate_shaders.dependOn(regenerate_spirv);
    regenerate_shaders.dependOn(regenerate_dxbc);
    const naga = nagaProgram(b);
    const xcrun = b.findProgram(&.{"xcrun"}, &.{}) catch null;

    const sources = b.addWriteFiles();
    const update_spirv = b.addUpdateSourceFiles();
    const update_dxbc = b.addUpdateSourceFiles();
    regenerate_spirv.dependOn(&update_spirv.step);
    regenerate_dxbc.dependOn(&update_dxbc.step);
    inline for (shader_sources.Variant.all) |variant| {
        const stage = comptime variant.stage.glslangName();
        const name = comptime variant.name;
        inline for (.{ shader_sources.Dialect.glsl, shader_sources.Dialect.glsl_es }) |dialect| {
            const source = sources.add(@tagName(dialect) ++ "/" ++ name ++ ".glsl", comptime variant.source(dialect));
            const validate = glslang(b, "glslangValidator " ++ @tagName(dialect) ++ " " ++ name, &.{ "-S", stage });
            validate.addFileArg(source);
            check_glsl.dependOn(&validate.step);
        }
        const validate_spirv = b.addSystemCommand(&.{ "spirv-val", "--target-env", "vulkan1.0" });
        validate_spirv.setName("spirv-val " ++ name);
        validate_spirv.addFileArg(b.path(comptime variant.spirvPath()));
        validate_spirv.stdio = .inherit;
        check_glsl.dependOn(&validate_spirv.step);

        const vulkan_source = sources.add("vulkan/" ++ name ++ ".glsl", comptime variant.source(.vulkan));
        const compile_spirv = glslang(b, "glslangValidator -V " ++ name, &.{ "-V", "-g0", "-S", stage, "-o" });
        const spirv = compile_spirv.addOutputFileArg(name ++ ".spv");
        compile_spirv.addFileArg(vulkan_source);
        update_spirv.addCopyFileToSource(spirv, comptime variant.spirvPath());

        if (variant.shares_hlsl_and_msl_of == null) {
            const hlsl_source = sources.add("hlsl/" ++ name ++ ".hlsl", comptime variant.source(.hlsl));
            const compile_dxbc = b.addSystemCommand(&.{ "fxc", "/nologo", "/WX", "/T", comptime variant.stage.fxcProfile(), "/E", "main", "/Qstrip_debug", "/Qstrip_priv" });
            compile_dxbc.setName("fxc " ++ name);
            const dxbc = compile_dxbc.addPrefixedOutputFileArg("/Fo", name ++ ".dxbc");
            compile_dxbc.addFileArg(hlsl_source);
            compile_dxbc.stdio = .inherit;
            check_hlsl.dependOn(&compile_dxbc.step);
            update_dxbc.addCopyFileToSource(dxbc, comptime variant.dxbcPath());
        }

        const wgsl_source = sources.add("wgsl/" ++ name ++ ".wgsl", comptime variant.source(.wgsl));
        if (naga) |naga_path| {
            const validate_wgsl = b.addSystemCommand(&.{naga_path});
            validate_wgsl.setName("naga " ++ name);
            validate_wgsl.addFileArg(wgsl_source);
            validate_wgsl.stdio = .inherit;
            check_wgsl.dependOn(&validate_wgsl.step);
        }

        if (variant.shares_hlsl_and_msl_of == null) {
            const msl_source = sources.add("msl/" ++ name ++ ".metal", comptime variant.source(.msl));
            if (xcrun) |xcrun_path| {
                const compile_msl = b.addSystemCommand(&.{ xcrun_path, "-sdk", "macosx", "metal", "-std=metal3.0", "-Werror", "-c" });
                compile_msl.setName("metal " ++ name);
                compile_msl.addFileArg(msl_source);
                compile_msl.addArg("-o");
                _ = compile_msl.addOutputFileArg(name ++ ".air");
                compile_msl.stdio = .inherit;
                check_msl.dependOn(&compile_msl.step);
            }
        }
    }
    if (xcrun == null) check_msl.dependOn(&b.addFail("xcrun is not on the path; MSL compiles only on macOS, with Xcode and its Metal toolchain (`xcodebuild -downloadComponent MetalToolchain`)").step);
    if (naga == null) check_wgsl.dependOn(&b.addFail("naga is neither on the path nor in cargo's bin directory; install it with `cargo install naga-cli --locked`").step);
}

/// cargo installs into `~/.cargo/bin`, which is often not on the path.
fn nagaProgram(b: *std.Build) ?[]const u8 {
    const cargo_bin = if (b.graph.environ_map.get("CARGO_HOME")) |cargo_home|
        b.pathJoin(&.{ cargo_home, "bin" })
    else if (b.graph.environ_map.get("HOME")) |home|
        b.pathJoin(&.{ home, ".cargo", "bin" })
    else
        return b.findProgram(&.{"naga"}, &.{}) catch null;
    return b.findProgram(&.{"naga"}, &.{cargo_bin}) catch null;
}

/// glslangValidator prints its errors on stdout, which a checked run would
/// hide.
fn glslang(b: *std.Build, name: []const u8, arguments: []const []const u8) *std.Build.Step.Run {
    const run = b.addSystemCommand(&.{"glslangValidator"});
    run.setName(name);
    run.addArgs(arguments);
    run.stdio = .inherit;
    return run;
}

fn gpuModuleOptions(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, core_options: CoreOptions) std.Build.Module.CreateOptions {
    const core = b.dependency("zui_core", core_options.on(target, optimize));
    const imports = b.allocator.dupe(std.Build.Module.Import, &.{
        .{ .name = "zui", .module = core.module("zui") },
    }) catch @panic("out of memory");
    return .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .imports = imports };
}

/// Core's options, each passed on only when given: core instantiated with
/// other options is a second `zui` module, whose types match no one else's.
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
