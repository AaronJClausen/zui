const std = @import("std");
const zui = @import("zui");
const zui_widgets = @import("zui_widgets");
const zui_design = @import("zui_design");

/// The size of the stage a permutation is declared on, in layout units.
pub const stage_size: [2]f32 = .{ 560, 400 };

/// The stage's padding around the component.
pub const stage_padding: f32 = 16;

/// The element a permutation is declared inside.
pub const stage_id: zui.Id = .of("zui_review.stage");

/// A reviewed component is a type with `declare`, which declares it
/// through any `zui_widgets.Widgets`: with one of its `zuiPreviews` when
/// it declares them, and with nothing more when it does not.
///
/// ```zig
/// pub const Badge = struct {
///     pub const Content = struct { text: []const u8 };
///     pub const zuiPreviews = .{ .short = Content{ .text = "New" }, .long = Content{ .text = "Waiting for review" } };
///
///     pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
///         widgets.badge(ui, .of("preview.badge"), content.text, .{});
///     }
/// };
/// ```
pub fn checkComponent(comptime Component: type) void {
    const name = @typeName(Component);
    if (@typeInfo(Component) != .@"struct") @compileError("zui_review: a reviewed component is a struct type, got " ++ name);
    if (!@hasDecl(Component, "declare")) @compileError("zui_review: " ++ name ++ " has no `declare`; a reviewed component declares itself through any zui_widgets.Widgets, as fn (widgets: anytype, ui: anytype, content: Preview) void with `zuiPreviews` or fn (widgets: anytype, ui: anytype) void without");
    if (@hasDecl(Component, "zuiPreviews")) zui.checkPreviews(Component);
}

/// `Widgets`' skin over zui's design, styling every part in `state`
/// unless it is `.idle`, so a permutation shows its `WidgetState` without
/// input.
pub fn PermutationSkin(comptime Ui: type) type {
    return struct {
        const Skin = @This();

        design_skin: zui_widgets.DesignSkin(Ui),
        state: zui.WidgetState = .idle,

        pub fn zuiIcon(skin: *const Skin, name: zui.design.Icon) ?zui.design.IconGlyph {
            return skin.design_skin.zuiIcon(name);
        }

        pub fn zuiStyle(skin: *const Skin, part: zui_widgets.Part, state: zui.WidgetState, environment: *const zui.Environment) zui_widgets.Style(Ui) {
            return skin.design_skin.zuiStyle(part, if (skin.state == .idle) state else skin.state, environment);
        }
    };
}

/// Every permutation of `components` at `level`, one after another,
/// each component's in `zui_design.Permutations`' order: what a review
/// steps through, by a flat index.
///
/// ```zig
/// const Reviewed = zui_review.Catalog(&.{ zui_widgets.previews.Button, zui_widgets.previews.Chip }, .glance);
/// for (0..Reviewed.count) |index| std.debug.print("{f}\n", .{Reviewed.key(index)});
/// ```
pub fn Catalog(comptime reviewed: []const type, comptime reviewed_level: zui_design.Level) type {
    comptime for (reviewed) |Component| checkComponent(Component);
    return struct {
        pub const components = reviewed;
        pub const level = reviewed_level;
        pub const component_count = reviewed.len;

        /// Where each component's permutations start, and past the last, `count`.
        pub const starts: [component_count + 1]usize = starts: {
            var result: [component_count + 1]usize = undefined;
            var next: usize = 0;
            for (reviewed, 0..) |Component, index| {
                result[index] = next;
                next += zui_design.Permutations(Component, reviewed_level).count;
            }
            result[component_count] = next;
            break :starts result;
        };

        pub const count = starts[component_count];

        /// The most permutations one component has.
        pub const most_permutations_of_a_component: usize = most: {
            var most: usize = 0;
            for (0..component_count) |component| most = @max(most, starts[component + 1] - starts[component]);
            break :most most;
        };

        /// The first component whose type name is `name` or ends in `.`
        /// and `name`, so `Button` names `zui_widgets.previews.Button`.
        pub fn componentNamed(name: []const u8) ?usize {
            for (0..component_count) |component| {
                const full = componentName(component);
                if (std.mem.eql(u8, full, name)) return component;
                if (full.len > name.len and std.mem.endsWith(u8, full, name) and full[full.len - name.len - 1] == '.') return component;
            }
            return null;
        }

        /// The component of permutation `index`, by its place in `components`.
        pub fn componentOf(index: usize) usize {
            std.debug.assert(index < count);
            var component: usize = 0;
            while (starts[component + 1] <= index) component += 1;
            return component;
        }

        /// The type name of the component at `component` in `components`.
        pub fn componentName(component: usize) []const u8 {
            inline for (reviewed, 0..) |Component, candidate| {
                if (candidate == component) return @typeName(Component);
            }
            unreachable;
        }

        /// Permutation `index`'s axes and preview.
        pub fn permutation(index: usize) zui_design.Permutation {
            const component = componentOf(index);
            inline for (reviewed, 0..) |Component, candidate| {
                if (candidate == component) return zui_design.Permutations(Component, reviewed_level).at(index - starts[candidate]);
            }
            unreachable;
        }

        /// Permutation `index`'s key, under its component's type name.
        pub fn key(index: usize) zui_design.PermutationKey {
            const component = componentOf(index);
            inline for (reviewed, 0..) |Component, candidate| {
                if (candidate == component) {
                    const Listed = zui_design.Permutations(Component, reviewed_level);
                    return Listed.key(Listed.at(index - starts[candidate]));
                }
            }
            unreachable;
        }

        /// The permutation of the same component and preview at every
        /// default axis, if the level lists it.
        pub fn defaultsOf(index: usize) ?usize {
            const component = componentOf(index);
            const preview = permutation(index).preview;
            for (starts[component]..starts[component + 1]) |candidate| {
                const listed = permutation(candidate);
                if (listed.preview == preview and std.meta.eql(listed.axes, zui_design.Axes{})) return candidate;
            }
            return null;
        }

        /// Declares permutation `index`'s component in `ui`, styled by
        /// `tokens`, a `zui.design.Tokens` of `ui`'s context, in its state.
        pub fn declare(ui: anytype, tokens: anytype, index: usize) void {
            const Ui = @typeInfo(@TypeOf(ui)).pointer.child;
            const shown = permutation(index);
            const widgets: zui_widgets.Widgets(Ui, PermutationSkin(Ui)) = .{ .skin = .{ .design_skin = .{ .tokens = tokens }, .state = shown.axes.state } };
            const component = componentOf(index);
            inline for (reviewed, 0..) |Component, candidate| {
                if (candidate == component) {
                    if (comptime @hasDecl(Component, "zuiPreviews")) {
                        Component.declare(widgets, ui, zui_design.Permutations(Component, reviewed_level).preview(shown));
                    } else {
                        Component.declare(widgets, ui);
                    }
                    return;
                }
            }
            unreachable;
        }

        /// Opens the stage permutation `index` is declared on, in its
        /// page's color and reading direction; the caller declares it and
        /// closes the stage.
        pub fn openStage(ui: anytype, tokens: anytype, index: usize) void {
            const shown = permutation(index);
            ui.open(.{
                .id = stage_id,
                .layout = .{
                    .direction = .top_to_bottom,
                    .sizing = .{ .width = .fixed(stage_size[0]), .height = .fixed(stage_size[1]) },
                    .padding = .all(stage_padding),
                    .mirrored = if (shown.axes.direction == .right_to_left) .yes else .no,
                },
                .decoration = .{ .background = tokens.colors.get(.idle).get(.background) },
                .clip = .both,
            });
        }
    };
}

/// `tuple`, a tuple of types such as `zui_widgets.previews.all`, as a
/// slice, which `Catalog` and `Config.components` take.
pub fn typesOf(comptime tuple: anytype) []const type {
    comptime {
        var types: [tuple.len]type = undefined;
        for (&types, 0..) |*slot, index| slot.* = tuple[index];
        const result = types;
        return &result;
    }
}
