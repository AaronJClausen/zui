const std = @import("std");

pub fn build(b: *std.Build) void {
    // A test's run is cached under its seed, so a seed new to every build would rerun every test.
    if (b.graph.environ_map.get("GITHUB_ACTIONS") == null) b.graph.random_seed = 0;
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filters = b.option([]const []const u8, "test-filter", "Compile and run only the tests whose names contain this text; given more than once, those that contain any") orelse &.{};

    const fonts_module = b.addModule("zui_fonts", .{ .root_source_file = b.path("zui_fonts.zig"), .target = target, .optimize = optimize });
    const unit_tests = b.addTest(.{ .filters = test_filters, .root_module = fonts_module });
    b.step("test", "Run the unit tests").dependOn(&b.addRunArtifact(unit_tests).step);

    const browser_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const browser_tests = b.addTest(.{
        .filters = test_filters,
        .name = "zui-fonts-freestanding",
        .root_module = b.createModule(.{ .root_source_file = b.path("zui_fonts.zig"), .target = browser_target, .optimize = optimize }),
        .test_runner = .{ .path = b.path("freestanding_test_runner.zig"), .mode = .simple },
    });
    browser_tests.entry = .disabled;
    browser_tests.rdynamic = true;
    const check_step = b.step("check", "Compile the unit tests, natively and for wasm32-freestanding, without running them");
    check_step.dependOn(&unit_tests.step);
    check_step.dependOn(&browser_tests.step);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "zui_fonts.zig", "freestanding_test_runner.zig" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);
}
