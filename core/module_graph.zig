const std = @import("std");

/// One of zui's modules: its root file, the modules its code imports, and
/// those only its tests import.
pub const Module = struct {
    name: []const u8,
    root_source_file: []const u8,
    imports: []const []const u8 = &.{},
    /// Its tests are compiled as part of it, so its own code could reach
    /// these too.
    test_imports: []const []const u8 = &.{},
    /// Users reach it through the package; one that is not exists only for
    /// another module's tests.
    exposed: bool = true,
};

/// Why `graph` cannot be built, or null when it can: a module declared
/// twice, an import of a module the graph does not declare, or a cycle.
pub fn problem(comptime graph: []const Module) ?[]const u8 {
    @setEvalBranchQuota(100_000);
    for (graph, 0..) |module, index| {
        for (graph[0..index]) |earlier| {
            if (std.mem.eql(u8, earlier.name, module.name)) return std.fmt.comptimePrint("zui: the module graph declares {s} twice", .{module.name});
        }
        for (importsOf(module)) |imported| {
            if (indexOf(graph, imported) == null) return std.fmt.comptimePrint("zui: {s} imports {s}, which the module graph does not declare", .{ module.name, imported });
        }
    }
    for (0..graph.len) |start| {
        if (cycleFrom(graph, &.{start})) |cycle| return cycle;
    }
    return null;
}

/// The modules of `graph`, made with `options`, each given only the
/// imports the graph declares for it, so any other `@import` of a module
/// fails to compile.
pub fn Modules(comptime graph: []const Module) type {
    if (problem(graph)) |message| @compileError(message);
    return struct {
        const Self = @This();

        modules: [graph.len]*std.Build.Module,

        pub fn add(b: *std.Build, options: std.Build.Module.CreateOptions) Self {
            var self: Self = undefined;
            inline for (graph, &self.modules) |declared, *module| {
                var module_options = options;
                module_options.root_source_file = b.path(declared.root_source_file);
                module.* = if (declared.exposed) b.addModule(declared.name, module_options) else b.createModule(module_options);
            }
            inline for (graph, self.modules) |declared, module| {
                inline for (comptime importsOf(declared)) |imported| module.addImport(imported, self.get(imported));
            }
            return self;
        }

        pub fn get(self: Self, comptime name: []const u8) *std.Build.Module {
            return self.modules[comptime indexOf(graph, name) orelse @compileError("zui: the module graph declares no " ++ name)];
        }

        /// Lets `root`, a test's or a check's, import every exposed module.
        pub fn addExposedImportsTo(self: Self, root: *std.Build.Module) void {
            inline for (graph, self.modules) |declared, module| {
                if (declared.exposed) root.addImport(declared.name, module);
            }
        }
    };
}

fn importsOf(comptime module: Module) []const []const u8 {
    return module.imports ++ module.test_imports;
}

fn indexOf(comptime graph: []const Module, comptime name: []const u8) ?usize {
    for (graph, 0..) |module, index| {
        if (std.mem.eql(u8, module.name, name)) return index;
    }
    return null;
}

fn cycleFrom(comptime graph: []const Module, comptime path: []const usize) ?[]const u8 {
    for (importsOf(graph[path[path.len - 1]])) |imported| {
        const next = indexOf(graph, imported).?;
        if (std.mem.indexOfScalar(usize, path, next)) |cycle_start| return describeCycle(graph, path[cycle_start..] ++ .{next});
        if (cycleFrom(graph, path ++ .{next})) |cycle| return cycle;
    }
    return null;
}

fn describeCycle(comptime graph: []const Module, comptime cycle: []const usize) []const u8 {
    var described: []const u8 = "zui: the module graph has a cycle, ";
    for (cycle, 0..) |index, position| {
        described = described ++ (if (position == 0) "" else " -> ") ++ graph[index].name;
    }
    return described;
}

test "a graph whose imports all point down has no problem" {
    try std.testing.expectEqual(null, comptime problem(&.{
        .{ .name = "zui", .root_source_file = "zui.zig" },
        .{ .name = "zui_color", .root_source_file = "zui_color.zig", .imports = &.{"zui"} },
        .{ .name = "zui_design", .root_source_file = "zui_design.zig", .imports = &.{ "zui", "zui_color" }, .test_imports = &.{"zui_testing"} },
        .{ .name = "zui_testing", .root_source_file = "zui_testing.zig", .imports = &.{"zui"} },
    }));
}

test "an import of an undeclared module is a problem" {
    try std.testing.expectEqualStrings("zui: zui_design imports zui_colour, which the module graph does not declare", comptime problem(&.{
        .{ .name = "zui", .root_source_file = "zui.zig" },
        .{ .name = "zui_design", .root_source_file = "zui_design.zig", .imports = &.{ "zui", "zui_colour" } },
    }).?);
}

test "a module declared twice is a problem" {
    try std.testing.expectEqualStrings("zui: the module graph declares zui_color twice", comptime problem(&.{
        .{ .name = "zui_color", .root_source_file = "zui_color.zig" },
        .{ .name = "zui_color", .root_source_file = "zui_color/zui_color.zig" },
    }).?);
}

test "a cycle is a problem, named along its imports" {
    try std.testing.expectEqualStrings("zui: the module graph has a cycle, zui_widgets -> zui_design -> zui_widgets", comptime problem(&.{
        .{ .name = "zui", .root_source_file = "zui.zig" },
        .{ .name = "zui_widgets", .root_source_file = "zui_widgets.zig", .imports = &.{ "zui", "zui_design" } },
        .{ .name = "zui_design", .root_source_file = "zui_design.zig", .imports = &.{"zui"}, .test_imports = &.{"zui_widgets"} },
    }).?);
}

test "a module importing itself is a cycle" {
    try std.testing.expectEqualStrings("zui: the module graph has a cycle, zui_color -> zui_color", comptime problem(&.{
        .{ .name = "zui_color", .root_source_file = "zui_color.zig", .imports = &.{"zui_color"} },
    }).?);
}
