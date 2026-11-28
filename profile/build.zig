const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const tool_module = b.createModule(.{ .root_source_file = b.path("src/main.zig"), .target = target, .optimize = optimize });
    const tool = b.addExecutable(.{ .name = "zui-profile", .root_module = tool_module });
    b.installArtifact(tool);

    const run_tool = b.addRunArtifact(tool);
    if (b.args) |arguments| run_tool.addArgs(arguments);
    b.step("run", "Run zui-profile with the arguments after --, such as `zig build run -- setup`").dependOn(&run_tool.step);

    const unit_tests = b.addTest(.{ .root_module = b.createModule(.{ .root_source_file = b.path("src/tests.zig"), .target = target, .optimize = optimize }) });
    b.step("test", "Run the unit tests").dependOn(&b.addRunArtifact(unit_tests).step);

    const check_step = b.step("check", "Compile zui-profile and its tests for the selected target without running them");
    check_step.dependOn(&tool.step);
    check_step.dependOn(&unit_tests.step);

    const formatted_paths: []const []const u8 = &.{ "build.zig", "build.zig.zon", "src" };
    b.step("fmt", "Format all Zig sources").dependOn(&b.addFmt(.{ .paths = formatted_paths }).step);
    b.step("fmt-check", "Fail if any Zig source is not formatted").dependOn(&b.addFmt(.{ .paths = formatted_paths, .check = true }).step);
}
