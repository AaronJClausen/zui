/// The template's files every new app starts with, as paths in
/// `examples/template`.
pub const shell_files = [_][]const u8{
    "build.zig",
    "src/app.zig",
    "src/components.zig",
    "src/design.zig",
    "src/harness.zig",
    "src/kit.zig",
    "src/look.zig",
    "src/main.zig",
    "src/renderers/offscreen.zig",
    "src/renderers/window.zig",
    "src/screens.zig",
    "src/screens/settings.zig",
    "src/tests.zig",
    "src/ui.zig",
    "src/work.zig",
};

pub const Part = struct {
    /// What `zig build add` calls it.
    name: []const u8,
    /// Its name in the template, which the new name replaces.
    original: []const u8,
    description: []const u8,
    kinds: []const Kind,
};

pub const Kind = enum {
    screen,
    work,
    component,

    pub fn directory(kind: Kind) []const u8 {
        return switch (kind) {
            .screen => "src/screens/",
            .work => "src/work/",
            .component => "src/components/",
        };
    }

    pub fn file(comptime kind: Kind, comptime original: []const u8) []const u8 {
        return comptime kind.directory() ++ original ++ ".zig";
    }
};

pub const parts = [_]Part{
    .{ .name = "blank", .original = "blank", .description = "a screen with an empty state to replace", .kinds = &.{.screen} },
    .{ .name = "browse", .original = "browse", .description = "a screen with a list to search beside the chosen item's details", .kinds = &.{.screen} },
    .{ .name = "dashboard", .original = "dashboard", .description = "a screen of a few numbers with their history, and a chart", .kinds = &.{.screen} },
    .{ .name = "form", .original = "form", .description = "a screen of fields, checked when sent, each mistake beside its field", .kinds = &.{.screen} },
    .{ .name = "loaded", .original = "loaded", .description = "background work that loads once, and the screen that shows it loading, failed, empty and ready", .kinds = &.{ .work, .screen } },
    .{ .name = "live", .original = "live", .description = "background work that keeps sending readings, and the screen that shows the newest", .kinds = &.{ .work, .screen } },
    .{ .name = "component", .original = "choice_card", .description = "a control of your own: its look in roles, its semantics, its preview", .kinds = &.{.component} },
};

/// The files written beside a new app's sources. They are kept here under other
/// names, so they never instruct an agent that works on zui itself.
pub const app_documents = [_]struct { source: []const u8, destination: []const u8 }{
    .{ .source = "scaffold/app/agents.md", .destination = "AGENTS.md" },
    .{ .source = "scaffold/app/claude.md", .destination = "CLAUDE.md" },
    .{ .source = "scaffold/app/gitignore", .destination = ".gitignore" },
};
