const std = @import("std");
const shader_sources = @import("src/shader_sources.zig");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};
    const core_options: CoreOptions = .declare(b);

    _ = b.addModule("zui_gpu", gpuModuleOptions(b, target, optimize, core_options));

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

/// Neither step is part of `test` or `check`: each needs the Khronos tools
/// on the path, and the build reads only the SPIR-V committed beside the
/// sources.
fn addShaderSteps(b: *std.Build) void {
    const check_shaders = b.step("shaders-check", "Validate each GLSL and GLSL ES stage with glslangValidator and each committed SPIR-V file with spirv-val");
    const regenerate_shaders = b.step("shaders", "Compile each stage's Vulkan GLSL into its committed SPIR-V file with glslangValidator");
    const sources = b.addWriteFiles();
    const update_sources = b.addUpdateSourceFiles();
    regenerate_shaders.dependOn(&update_sources.step);
    inline for (shader_sources.Variant.all) |variant| {
        const stage = comptime variant.stage.glslangName();
        const name = comptime variant.name();
        inline for (.{ shader_sources.Dialect.glsl, shader_sources.Dialect.glsl_es }) |dialect| {
            const source = sources.add(@tagName(dialect) ++ "/" ++ name ++ ".glsl", comptime variant.source(dialect));
            const validate = glslang(b, "glslangValidator " ++ @tagName(dialect) ++ " " ++ name, &.{ "-S", stage });
            validate.addFileArg(source);
            check_shaders.dependOn(&validate.step);
        }
        const validate_spirv = b.addSystemCommand(&.{ "spirv-val", "--target-env", "vulkan1.0" });
        validate_spirv.setName("spirv-val " ++ name);
        validate_spirv.addFileArg(b.path(comptime variant.spirvPath()));
        validate_spirv.stdio = .inherit;
        check_shaders.dependOn(&validate_spirv.step);

        const vulkan_source = sources.add("vulkan/" ++ name ++ ".glsl", comptime variant.source(.vulkan));
        const compile = glslang(b, "glslangValidator -V " ++ name, &.{ "-V", "-g0", "-S", stage, "-o" });
        const spirv = compile.addOutputFileArg(name ++ ".spv");
        compile.addFileArg(vulkan_source);
        update_sources.addCopyFileToSource(spirv, comptime variant.spirvPath());
    }
}

/// Its output is shown as it prints it, the name of each file it read
/// and its errors, all on standard output, which a run that checks its
/// output would hide.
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

/// Core's options as the package depending on this one gave them, each
/// passed on only when given: core instantiated with other options is a
/// second `zui` module, whose types match no one else's.
const CoreOptions = struct {
    debug: ?bool,
    sanitize_thread: ?bool,
    tracy: ?bool,
    profile: ?bool,

    fn declare(b: *std.Build) CoreOptions {
        return .{
            .debug = b.option(bool, "zui-debug", "Keep id names for diagnostics, as core does"),
            .sanitize_thread = b.option(bool, "zui-sanitize-thread", "Build zui and its modules with ThreadSanitizer, through LLVM (Linux)"),
            .tracy = b.option(bool, "zui-tracy", "Link Tracy's client into zui, so zui_tracy.Tracer traces into the Tracy profiler"),
            .profile = b.option(bool, "zui-profile", "Build zui_profile's collector into zui, so zui_profile.Tracer and zone(@src()) record into a trace"),
        };
    }

    /// `b.dependency`'s arguments for a package on core.
    fn on(options: CoreOptions, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) DependencyArguments {
        return .{ .target = target, .optimize = optimize, .@"zui-debug" = options.debug, .@"zui-sanitize-thread" = options.sanitize_thread, .@"zui-tracy" = options.tracy, .@"zui-profile" = options.profile };
    }

    const DependencyArguments = struct {
        target: std.Build.ResolvedTarget,
        optimize: std.builtin.OptimizeMode,
        @"zui-debug": ?bool,
        @"zui-sanitize-thread": ?bool,
        @"zui-tracy": ?bool,
        @"zui-profile": ?bool,
    };
};
