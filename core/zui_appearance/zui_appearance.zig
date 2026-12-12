//! The appearance settings an application composes: any setting
//! `zui_design.settings` describes, drawn as the control its kind deserves,
//! alone, as a row, or in a panel of the settings the application lists.
//!
//! ```zig
//! var app_appearance: zui_appearance.State(zui.design.Tokens(Ui, void)) = .{ .designs = &.{zui_design.default} };
//! const widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)) = .{ .skin = .{ .tokens = &app_appearance.tokens } };
//!
//! const followed = app_appearance.follow(ui.environment());
//! if (followed.pass_on) |change| app.sendNextRecord(.{ .environment = change });
//! const appearance = zui_appearance.of(widgets);
//! if (appearance.panel(ui, .of("look"), zui_appearance.look, &app_appearance)) app.saveChoices();
//! _ = appearance.setting(ui, .of("toolbar.theme"), .theme, &app_appearance);
//! ```

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_widgets = @import("zui_widgets");
const zui_widgets_data = @import("zui_widgets_data");

const Setting = zui_design.Setting;
const SettingGroup = zui_design.SettingGroup;
const ValueOf = zui_design.ValueOf;
const ChoiceOf = zui_design.ChoiceOf;
const Factors = zui.design.Factors;

/// Every setting, in zui's order.
pub const all: []const Setting = std.enums.values(Setting);
/// The look's settings, `design` and `density` first.
pub const look: []const Setting = &settingsIn(.look);
/// The needs, the user's or the system's.
pub const needs: []const Setting = &settingsIn(.needs);

fn settingsIn(comptime group: SettingGroup) [countIn(group)]Setting {
    var listed: [countIn(group)]Setting = undefined;
    var count: usize = 0;
    for (std.enums.values(Setting)) |setting| {
        if (zui_design.descriptionOf(setting).group != group) continue;
        listed[count] = setting;
        count += 1;
    }
    return listed;
}

fn countIn(comptime group: SettingGroup) usize {
    var count: usize = 0;
    for (std.enums.values(Setting)) |setting| {
        if (zui_design.descriptionOf(setting).group == group) count += 1;
    }
    return count;
}

/// The most designs a `design` dropdown lists; `State.unlisted_designs`
/// counts those past it.
pub const most_designs_listed = 32;

/// The accents a color setting offers as swatches when the application
/// gives none of its own.
pub const default_accent_swatches = [_]zui.Color{
    .{ .r = 0x1f, .g = 0x6f, .b = 0xd6, .a = 255 },
    .{ .r = 0x0e, .g = 0x8a, .b = 0x7c, .a = 255 },
    .{ .r = 0x3a, .g = 0x8a, .b = 0x2e, .a = 255 },
    .{ .r = 0xb2, .g = 0x6b, .b = 0x00, .a = 255 },
    .{ .r = 0xc4, .g = 0x3c, .b = 0x2f, .a = 255 },
    .{ .r = 0xc2, .g = 0x2f, .b = 0x7a, .a = 255 },
    .{ .r = 0x7a, .g = 0x4c, .b = 0xd4, .a = 255 },
    .{ .r = 0x5c, .g = 0x67, .b = 0x73, .a = 255 },
};

/// The pages a page setting offers as swatches when the application gives
/// none of its own: three light, then three dark.
pub const default_page_swatches = [_]zui.Color{
    .{ .r = 0xfa, .g = 0xfa, .b = 0xfa, .a = 255 },
    .{ .r = 0xf7, .g = 0xf1, .b = 0xe3, .a = 255 },
    .{ .r = 0xee, .g = 0xf3, .b = 0xf8, .a = 255 },
    .{ .r = 0x1e, .g = 0x1f, .b = 0x22, .a = 255 },
    .{ .r = 0x2b, .g = 0x26, .b = 0x20, .a = 255 },
    .{ .r = 0x14, .g = 0x24, .b = 0x1f, .a = 255 },
};

/// The words a setting's control shows for its name, its description and
/// each of its values.
pub fn SettingWord(comptime Value: type) type {
    return struct {
        label: []const u8,
        description: []const u8 = "",
        values: ValueWords(Value),
    };
}

/// A label for each tag of an enum's value; nothing for any other value,
/// which is shown as a number, a color or a design's name.
pub fn ValueWords(comptime Value: type) type {
    return if (@typeInfo(Value) == .@"enum") zui_widgets.TagLabels(Value) else void;
}

/// A `SettingWord` for each `Setting`, as a field of its name.
pub const SettingWords = settingWords: {
    const tags = std.enums.values(Setting);
    var names: [tags.len][]const u8 = undefined;
    var types: [tags.len]type = undefined;
    var attributes: [tags.len]std.builtin.Type.StructField.Attributes = undefined;
    for (tags, &names, &types, &attributes) |setting, *name, *Type, *attribute| {
        name.* = @tagName(setting);
        Type.* = SettingWord(ValueOf(setting));
        attribute.* = .{ .default_value_ptr = &englishWordOf(setting) };
    }
    break :settingWords @Struct(.auto, null, &names, &types, &attributes);
};

/// The title of each group of a panel.
pub const GroupWords = struct {
    look: []const u8 = "Appearance",
    needs: []const u8 = "Accessibility",
};

/// Everything the settings show in words, in English. An application
/// replaces it whole, or a field at a time, such as from a catalog of
/// `zui_locale`.
///
/// ```zig
/// app_appearance.words.reset = catalog.text(.reset, .{});
/// app_appearance.words.settings.theme.label = catalog.text(.theme, .{});
/// app_appearance.words.settings.theme.values.dark = catalog.text(.dark, .{});
/// ```
pub const Words = struct {
    system: []const u8 = "System",
    /// "System" with what the system says in place of `{}`.
    system_says: []const u8 = "System ({})",
    /// A name, such as a density's, that the settings it is read from
    /// match none of.
    custom: []const u8 = "Custom",
    reset: []const u8 = "Reset",
    on: []const u8 = "On",
    off: []const u8 = "Off",
    /// The button that opens a color setting's picker.
    more_colors: []const u8 = "More colors",
    /// The first choice of a color that follows no system: the design's own.
    design_own: []const u8 = "Design's own",
    groups: GroupWords = .{},
    settings: SettingWords = .{},
};

const english_settings = .{
    .design = .{ "Design", "The look as a whole: its colors, shapes, type and spacing." },
    .density = .{ "Density", "How closely controls and text are spaced." },
    .spacing = .{ "Spacing", "The room between and inside controls." },
    .text_size = .{ "Text size", "The size of every text, before the system's text scale." },
    .face = .{ "Typeface", "The face text is set in." },
    .corner_shape = .{ "Corner shape", "How a corner curves." },
    .corner_radius = .{ "Corner radius", "How round corners are." },
    .border_width = .{ "Border width", "How wide outlines and dividers are drawn." },
    .accent = .{ "Accent color", "The color of selection, focus and the main action." },
    .theme = .{ "Theme", "Light or dark." },
    .page = .{ "Page color", "The color pages are drawn on; light or dark follows from it." },
    .contrast = .{ "Contrast", "Draws text and edges stronger, from the design's own at 0% to high contrast at 100%." },
    .transparency = .{ "Transparency", "How much shows through menus and bars, from none at 0% to all the design allows at 100%." },
    .text_scale = .{ "Text scale", "Makes text larger or smaller, as the system's text size does." },
    .color_adjustment = .{ "Color adjustment", "Holds status colors apart for a color vision deficiency." },
    .reduced_motion = .{ "Reduce motion", "Animations end at once." },
    .pointer = .{ "Pointer", "Coarse makes every target large enough for a finger." },
};

const english_values = .{
    .red_green_protan = "Red-green, protanopia",
    .red_green_deutan = "Red-green, deuteranopia",
    .blue_yellow = "Blue-yellow",
    .comic_neue = "Comic Neue",
    .application = "The app's own",
};

fn englishWordOf(comptime setting: Setting) SettingWord(ValueOf(setting)) {
    const name = @tagName(setting);
    const words = if (@hasField(@TypeOf(english_settings), name)) @field(english_settings, name) else .{ zui_widgets.labelFromIdentifier(name), "" };
    return .{ .label = words[0], .description = words[1], .values = englishValuesOf(ValueOf(setting)) };
}

fn englishValuesOf(comptime Value: type) ValueWords(Value) {
    if (@typeInfo(Value) != .@"enum") return {};
    var values: ValueWords(Value) = undefined;
    for (@typeInfo(Value).@"enum".fields) |tag| {
        @field(values, tag.name) = if (@hasField(@TypeOf(english_values), tag.name)) @field(english_values, tag.name) else zui_widgets.labelFromIdentifier(tag.name);
    }
    return values;
}

/// What `State.follow` did this frame.
pub const Followed = struct {
    /// The tokens were resolved again.
    resolved: bool,
    /// To send in the next record: the user's reduced motion when they fix
    /// it, and the system's when they set it back.
    pass_on: ?zui.EnvironmentChange = null,
};

/// What an application keeps for its appearance: the user's choices, the
/// designs it offers and the one last chosen, and the tokens resolved from
/// them, which its skin draws with. `Tokens` is a
/// `zui.design.Tokens(Ui, ExtraRoles)`.
///
/// ```zig
/// var app_appearance: zui_appearance.State(zui.design.Tokens(Ui, void)) = .{
///     .designs = &.{ zui_design.default, zui_themes.fluent },
///     .design_labels = &.{ "zui", "Fluent" },
/// };
/// ```
pub fn State(comptime Tokens: type) type {
    comptime checkTokens(Tokens);
    return struct {
        const Self = @This();

        choices: zui_design.Choices = .{},
        /// The designs the application offers.
        designs: []const zui.design.Design,
        /// Each design's label, else its `name`.
        design_labels: ?[]const []const u8 = null,
        /// What is not a factor is read from it.
        chosen_design: usize = 0,
        /// The fonts of each face the application offers, given once.
        typefaces: ?*const zui.design.Typefaces = null,
        words: Words = .{},
        /// What the accent offers before its picker.
        accent_swatches: []const zui.Color = &default_accent_swatches,
        /// What the page offers before its picker.
        page_swatches: []const zui.Color = &default_page_swatches,
        tokens: Tokens = .{},
        /// What the tokens were last resolved under; null before the first
        /// `follow`.
        preferences: ?zui_design.Preferences = null,
        /// The designs past `most_designs_listed`, which a `design`
        /// dropdown leaves out.
        unlisted_designs: usize = 0,
        resolved_design: ?usize = null,
        system_reduced_motion: bool = false,
        reduced_motion_sent: ?bool = null,

        /// Makes the `Preferences` from `environment` and the choices,
        /// resolves the tokens when they or the design changed, and says
        /// what to pass on to the environment. Call it each frame before
        /// declaring anything drawn with the tokens.
        pub fn follow(self: *Self, environment: *const zui.Environment) Followed {
            var followed: Followed = .{ .resolved = false };
            if (self.reduced_motion_sent == null) self.system_reduced_motion = environment.reduced_motion;
            if (!std.meta.eql(self.choices.reduced_motion, self.reduced_motion_sent)) {
                followed.pass_on = .{ .reduced_motion = self.choices.reduced_motion orelse self.system_reduced_motion };
                self.reduced_motion_sent = self.choices.reduced_motion;
            }
            if (self.designs.len == 0) return followed;
            const system = self.systemEnvironment(environment);
            const preferences: zui_design.Preferences = .from(&system, self.choices);
            const design_index = self.designIndex();
            const unchanged = self.preferences != null and std.meta.eql(self.preferences.?, preferences) and self.resolved_design == design_index;
            if (unchanged) return followed;
            self.preferences = preferences;
            self.resolved_design = design_index;
            var resolved_design = self.designs[design_index];
            if (self.typefaces) |typefaces| resolved_design.type.typefaces = typefaces;
            _ = zui_design.resolve(resolved_design, preferences, &self.tokens);
            followed.resolved = true;
            return followed;
        }

        /// Makes `design` the design, its presets the look.
        pub fn chooseDesign(self: *Self, design: usize) void {
            self.chosen_design = design;
            self.choices.factors = null;
        }

        /// What `setting` shows: its value, or null for "System" while it
        /// follows the system and for "Custom" while a name matches none. A
        /// chosen page shows the theme it makes.
        pub fn shown(self: *const Self, comptime setting: Setting) ?ValueOf(setting) {
            const name = @tagName(setting);
            return switch (setting) {
                .design => zui_design.designIndexOf(self.factors(), self.designs, self.designIndex()),
                .density => zui_design.densityOf(self.factors()),
                .theme => if (self.choices.page) |page| zui_design.themeOfPage(page) else self.choices.theme,
                else => if (comptime @hasField(Factors, name)) @field(self.factors(), name) else @field(self.choices, name),
            };
        }

        /// The look as chosen, or the design's presets.
        pub fn factors(self: *const Self) Factors {
            return self.choices.factors orelse self.presets();
        }

        /// The swatches a color setting offers before its picker.
        pub fn swatches(self: *const Self, comptime setting: Setting) []const zui.Color {
            return if (setting == .page) self.page_swatches else self.accent_swatches;
        }

        /// The design's own page in the theme last resolved, light before
        /// the first.
        pub fn designPage(self: *const Self) zui.Color {
            const theme = if (self.preferences) |resolved| resolved.theme else .light;
            if (self.designs.len == 0) return zui_design.pageColorOf(zui_design.default, theme);
            return zui_design.pageColorOf(self.designs[self.designIndex()], theme);
        }

        /// The factors the design last chosen presets.
        pub fn presets(self: *const Self) Factors {
            if (self.designs.len == 0) return .{};
            return self.designs[self.designIndex()].factors;
        }

        /// `environment` as the system reports it: while the user fixes
        /// reduced motion, the environment shows theirs.
        pub fn systemEnvironment(self: *const Self, environment: *const zui.Environment) zui.Environment {
            var system = environment.*;
            if (self.reduced_motion_sent != null) system.reduced_motion = self.system_reduced_motion;
            return system;
        }

        /// The label of the design at `index`.
        pub fn designLabel(self: *const Self, index: usize) []const u8 {
            if (self.design_labels) |labels| {
                if (index < labels.len) return labels[index];
            }
            return self.designs[index].name;
        }

        /// `chosen_design`, held to the designs offered.
        pub fn designIndex(self: *const Self) usize {
            return @min(self.chosen_design, self.designs.len -| 1);
        }

        /// Writes `value` for `setting`, a design through `chooseDesign`
        /// and anything else through `zui_design.choose`.
        pub fn write(self: *Self, comptime setting: Setting, value: ChoiceOf(setting)) void {
            if (setting == .design) {
                self.chooseDesign(value);
            } else {
                zui_design.choose(&self.choices, self.presets(), setting, value);
            }
        }

        /// Writes `setting` back: a factor, or a name, to the design's
        /// presets, and a need to null, following the system, as
        /// `zui_design.choose` writes it.
        pub fn reset(self: *Self, comptime setting: Setting) void {
            const name = @tagName(setting);
            switch (setting) {
                .design => self.choices.factors = null,
                .density => if (self.choices.factors) |*chosen| {
                    chosen.spacing = self.presets().spacing;
                    chosen.text_size = self.presets().text_size;
                },
                else => if (comptime @hasField(Factors, name)) {
                    if (self.choices.factors) |*chosen| @field(chosen, name) = @field(self.presets(), name);
                } else {
                    zui_design.choose(&self.choices, self.presets(), setting, @field(zui_design.Choices{}, name));
                },
            }
            if (self.choices.factors) |chosen| {
                if (chosen.eql(self.presets())) self.choices.factors = null;
            }
        }
    };
}

fn checkTokens(comptime Tokens: type) void {
    const is_tokens = @typeInfo(Tokens) == .@"struct" and @hasDecl(Tokens, "ColorsByRole") and @hasDecl(Tokens, "Lift") and @hasDecl(Tokens, "has_extra_roles");
    if (!is_tokens) @compileError("zui_appearance: State needs a zui.design.Tokens(Ui, ExtraRoles), got " ++ @typeName(Tokens));
}

/// `widgets`' appearance settings.
///
/// ```zig
/// const appearance = zui_appearance.of(widgets);
/// ```
pub fn of(widgets: anytype) Appearance(@TypeOf(widgets)) {
    return .{ .widgets = widgets };
}

/// The appearance settings, drawn through a `zui_widgets.Widgets(Ui, Skin)`.
pub fn Appearance(comptime WidgetsType: type) type {
    const is_widgets = @typeInfo(WidgetsType) == .@"struct" and @hasDecl(WidgetsType, "Ui") and @hasDecl(WidgetsType, "Skin") and
        WidgetsType == zui_widgets.Widgets(WidgetsType.Ui, WidgetsType.Skin);
    if (!is_widgets) @compileError("zui_appearance: of needs a zui_widgets.Widgets(Ui, Skin), got " ++ @typeName(WidgetsType));
    return struct {
        const Self = @This();
        pub const Widgets = WidgetsType;
        pub const Ui = WidgetsType.Ui;

        widgets: Widgets,

        /// Declares `which` as the control its kind names: a segmented
        /// control for a choice among few, a dropdown for one among many, a
        /// slider with a stop at each step, a slider between a range's ends,
        /// swatches with a picker in a popover for a color, and a switch.
        /// A setting that follows the system offers "System" first, with
        /// what the system says; a name read from other settings shows
        /// "Custom" while they match none. Returns whether the choice
        /// changed, after writing it into `state`, a `*State(Tokens)`.
        ///
        /// ```zig
        /// _ = appearance.setting(ui, .of("toolbar.theme"), .theme, &app_appearance);
        /// ```
        pub fn setting(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype) bool {
            return self.control(ui, id, which, state, false, null);
        }

        /// A control under its label stacks the parts of a slider or a
        /// switch; `compact_room` is the width of a choice or a color in
        /// the narrower form it takes when its usual one is too wide, null
        /// for the usual form.
        fn control(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, under_label: bool, compact_room: ?f32) bool {
            return switch (comptime zui_design.descriptionOf(which).kind) {
                .few => self.few(ui, id, which, state, compact_room != null),
                .many => self.many(ui, id, which, state, compact_room != null),
                .steps => self.steps(ui, id, which, state, under_label),
                .range => self.range(ui, id, which, state, under_label),
                .color => self.color(ui, id, which, state, compact_room),
                .on_off => self.onOff(ui, id, which, state, under_label),
            };
        }

        /// `setting` beside its label and a line of what it changes. A row
        /// without the room for that puts the setting under its label, and
        /// then in a narrower form.
        ///
        /// ```zig
        /// _ = appearance.row(ui, .of("page.spacing"), .spacing, &app_appearance);
        /// ```
        pub fn row(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype) bool {
            const room_id = id.child("room");
            ui.open(.{ .id = room_id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
            defer ui.close();
            const room = if (ui.rectOf(room_id)) |rect| @min(rect.width, ui.viewport()[0] - rect.x) else null;
            return self.rowWith(ui, id, which, state, false, room);
        }

        fn rowWith(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, divider_above: bool, room: ?f32) bool {
            const word = wordOf(state, which);
            const row_id = id.child("row");
            const fit = ui.state(id.child("arrangement"), RowFit);
            const pointer_held = if (ui.primaryPointer()) |pointer| !pointer.buttons.isEmpty() else false;
            const row_width = if (ui.rectOf(row_id)) |rect| rect.width else null;
            const rearranged = (!pointer_held and fit.forgetIfChanged(.of(state, which))) or fit.rearrange(room, row_width, !pointer_held);
            if (rearranged) ui.requestFrame();
            self.widgets.labeledRowWith(ui, word.label, .{ .description = word.description, .divider_above = divider_above, .id = row_id, .control_below = fit.arrangement != .beside });
            defer ui.close();
            return self.control(ui, id, which, state, fit.arrangement != .beside, if (fit.arrangement == .compact) room else null);
        }

        /// Rows of the settings listed, in zui's order and in a group box
        /// for each `zui_design.SettingGroup`, whatever the list's order,
        /// and a reset that writes each back: a factor to the design's
        /// preset, a need to null. A row's control is
        /// `id.child("<setting>")`, the reset `id.child("reset")`.
        ///
        /// ```zig
        /// if (appearance.panel(ui, .of("look"), zui_appearance.look, &app_appearance)) app.saveChoices();
        /// if (appearance.panel(ui, .of("toolbar"), &.{ .theme, .density }, &app_appearance)) app.saveChoices();
        /// ```
        pub fn panel(self: Self, ui: *Ui, id: zui.Id, comptime settings: []const Setting, state: anytype) bool {
            comptime checkPanel(settings);
            var changed = false;
            ui.open(.{ .id = id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = self.widgets.style(ui, .row_label, .idle).gap } });
            inline for (comptime std.enums.values(SettingGroup)) |group| {
                const in_group = comptime listedIn(settings, group);
                if (in_group.len != 0) {
                    const group_id = id.child(@tagName(group));
                    const box = self.widgets.groupBox(ui, group_id, @field(state.words.groups, @tagName(group)), .{});
                    const rows_id = group_id.child("rows");
                    const room = if (ui.rectOf(rows_id)) |rect| rect.width else null;
                    ui.open(.{ .id = rows_id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .percent(1) }, .child_gap = self.widgets.style(ui, .group_box_body, .idle).gap } });
                    inline for (in_group, 0..) |which, index| {
                        if (self.rowWith(ui, id.child(@tagName(which)), which, state, index != 0, room)) changed = true;
                    }
                    ui.close();
                    box.end(ui);
                }
            }
            const before_reset = state.choices;
            inline for (settings) |which| state.reset(which);
            const at_reset = std.meta.eql(before_reset, state.choices);
            state.choices = before_reset;
            if (self.widgets.button(ui, id.child("reset"), state.words.reset, .{ .variant = .secondary, .size = .small, .disabled = at_reset })) {
                inline for (settings) |which| state.reset(which);
                changed = true;
            }
            ui.close();
            return changed;
        }

        fn few(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, as_dropdown: bool) bool {
            const Value = ValueOf(which);
            const shown = state.shown(which);
            const every_value: u8 = (1 << std.enums.values(Value).len) - 1;
            if (comptime which != .face) return self.segmentsShowing(ui, id, which, state, every_value, shown, as_dropdown);
            return switch (offeredFaces(state, shown)) {
                inline 1...every_value => |offered| self.segmentsShowing(ui, id, which, state, offered, shown, as_dropdown),
                else => unreachable,
            };
        }

        fn segmentsShowing(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, comptime offered: u8, shown: ?ValueOf(which), as_dropdown: bool) bool {
            const names_others = comptime zui_design.descriptionOf(which).named_from.len != 0;
            if (names_others and shown == null) return self.segments(ui, id, which, state, offered, true, shown, as_dropdown);
            return self.segments(ui, id, which, state, offered, false, shown, as_dropdown);
        }

        fn segments(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, comptime offered: u8, comptime with_custom: bool, shown: ?ValueOf(which), as_dropdown: bool) bool {
            const Value = ValueOf(which);
            const has_system = comptime followsSystem(which);
            const first_value: usize = @intFromBool(has_system);
            const values = comptime offeredValues(Value, offered);
            const Segment = SegmentOf(which, &values, with_custom);
            var labels: zui_widgets.TagLabels(Segment) = undefined;
            var system_bytes: [label_capacity]u8 = undefined;
            inline for (@typeInfo(Segment).@"enum".fields, 0..) |segment, index| {
                @field(labels, segment.name) = if (has_system and index == 0)
                    systemLabel(ui, which, state, &system_bytes)
                else if (with_custom and index == values.len + first_value)
                    state.words.custom
                else
                    @field(wordOf(state, which).values, @tagName(values[index - first_value]));
            }
            const last_segment = @typeInfo(Segment).@"enum".fields.len - 1;
            const shown_index: ?usize = if (shown) |value| std.mem.indexOfScalar(Value, &values, value) else null;
            const selected_index: usize = if (shown_index) |index| first_value + index else if (has_system) 0 else last_segment;
            var selected: Segment = @enumFromInt(@min(selected_index, last_segment));
            if (as_dropdown) {
                var listed: [last_segment + 1][]const u8 = undefined;
                inline for (@typeInfo(Segment).@"enum".fields, 0..) |segment, index| listed[index] = @field(labels, segment.name);
                var dropdown_index: usize = @intFromEnum(selected);
                if (!self.widgets.dropdown(ui, id, &dropdown_index, &listed, dropdownOptions(which, state, true))) return false;
                selected = @enumFromInt(dropdown_index);
            } else if (!self.widgets.segmented(ui, id, &selected, .{ .label = wordOf(state, which).label, .labels = labels })) return false;
            const chosen_index: usize = @intFromEnum(selected);
            if (has_system and chosen_index == 0) return writeSystem(state, which);
            if (chosen_index - first_value >= values.len) return false;
            state.write(which, values[chosen_index - first_value]);
            return true;
        }

        fn many(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact: bool) bool {
            const has_system = comptime followsSystem(which);
            const first_value: usize = @intFromBool(has_system);
            var labels: [most_designs_listed + 2][]const u8 = undefined;
            var system_bytes: [label_capacity]u8 = undefined;
            var count: usize = 0;
            if (has_system) {
                labels[0] = systemLabel(ui, which, state, &system_bytes);
                count = 1;
            }
            const value_count = valueCountOf(which, state);
            for (0..value_count) |index| {
                labels[count] = manyValueLabel(which, state, index);
                count += 1;
            }
            const shown = state.shown(which);
            const custom_shown = comptime zui_design.descriptionOf(which).named_from.len != 0;
            const shows_custom = custom_shown and shown == null;
            if (shows_custom) {
                labels[count] = state.words.custom;
                count += 1;
            }
            var selected: usize = if (shown) |value| first_value + manyIndexOf(which, value) else if (has_system) 0 else count - 1;
            if (!self.widgets.dropdown(ui, id, &selected, labels[0..count], dropdownOptions(which, state, compact))) return false;
            if (has_system and selected == 0) return writeSystem(state, which);
            if (selected >= value_count + first_value) return false;
            state.write(which, manyValueAt(which, selected - first_value));
            return true;
        }

        fn dropdownOptions(comptime which: Setting, state: anytype, compact: bool) Widgets.DropdownOptions {
            return .{ .label = wordOf(state, which).label, .width = if (compact) .grow else .fit, .wraps_label = compact };
        }

        fn steps(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact: bool) bool {
            const Value = ValueOf(which);
            const values = comptime std.enums.values(Value);
            self.openControls(ui, compact);
            defer ui.close();
            var changed = self.systemCheckbox(ui, id, which, state, state.shown(which));
            if (compact) self.openControls(ui, false);
            defer if (compact) ui.close();
            var index = indexOfTag(Value, state.shown(which) orelse systemValue(ui, which, state) orelse values[0]);
            if (self.widgets.slider(ui, id, &index, .{ .min = 0, .max = @floatFromInt(values.len - 1), .step = 1, .ticks = true, .bubble = false, .label = wordOf(state, which).label })) {
                index = @min(index, values.len - 1);
                state.write(which, values[index]);
                changed = true;
            }
            var value_bytes: [label_capacity]u8 = undefined;
            var widest: f32 = 0;
            inline for (values) |value| {
                var measured_bytes: [label_capacity]u8 = undefined;
                widest = @max(widest, self.measuredWidth(ui, valueLabel(which, state, value, &measured_bytes)));
            }
            self.valueText(ui, valueLabel(which, state, values[index], &value_bytes), widest);
            return changed;
        }

        fn range(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact: bool) bool {
            const ends = comptime zui_design.descriptionOf(which).range;
            self.openControls(ui, compact);
            defer ui.close();
            var changed = self.systemCheckbox(ui, id, which, state, state.shown(which));
            if (compact) self.openControls(ui, false);
            defer if (compact) ui.close();
            var value: f32 = state.shown(which) orelse systemValue(ui, which, state) orelse ends[0];
            if (self.widgets.slider(ui, id, &value, .{ .min = ends[0], .max = ends[1], .step = (ends[1] - ends[0]) / range_stops, .bubble = false, .label = wordOf(state, which).label })) {
                state.write(which, value);
                changed = true;
            }
            var percent_bytes: [label_capacity]u8 = undefined;
            var end_bytes: [label_capacity]u8 = undefined;
            const widest = @max(self.measuredWidth(ui, percentText(ends[0], &percent_bytes)), self.measuredWidth(ui, percentText(ends[1], &end_bytes)));
            self.valueText(ui, percentText(value, &percent_bytes), widest);
            return changed;
        }

        fn onOff(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact: bool) bool {
            self.openControls(ui, compact);
            defer ui.close();
            var changed = self.systemCheckbox(ui, id, which, state, state.shown(which));
            var on: bool = state.shown(which) orelse systemValue(ui, which, state) orelse false;
            if (self.widgets.toggle(ui, id, "", &on, .{ .label = wordOf(state, which).label })) {
                state.write(which, on);
                changed = true;
            }
            return changed;
        }

        const PickerState = struct { open: bool, color: zui.Color };

        fn color(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact_room: ?f32) bool {
            const has_system = comptime followsSystem(which);
            const shown = state.shown(which);
            const swatches = state.swatches(which);
            var changed = false;
            for (swatches, 0..) |swatch, index| {
                if (ui.clicked(id.indexedChild("swatch", index)) and !std.meta.eql(shown, @as(?zui.Color, swatch))) {
                    state.write(which, swatch);
                    changed = true;
                }
            }
            const compact = compact_room != null;
            const direction: zui.Direction = if (compact) .top_to_bottom else .left_to_right;
            ui.open(.{ .id = id, .semantics = .{ .role = .group, .label = wordOf(state, which).label }, .layout = .{ .direction = direction, .sizing = .{ .width = if (compact) .grow else .fit }, .child_gap = self.controlGap(ui), .child_alignment = if (compact) .{} else .{ .y = .center } } });
            defer ui.close();
            const unchosen = shown == null;
            const unchosen_variant: zui_widgets.ButtonVariant = if (unchosen) .primary else .secondary;
            if (has_system) {
                var system_bytes: [label_capacity]u8 = undefined;
                if (self.widgets.button(ui, id.child("system"), systemLabel(ui, which, state, &system_bytes), .{ .variant = unchosen_variant, .size = .small }) and !unchosen) {
                    changed = writeSystem(state, which);
                }
            } else if (self.widgets.button(ui, id.child("own"), state.words.design_own, .{ .variant = unchosen_variant, .size = .small }) and !unchosen) {
                state.write(which, null);
                changed = true;
            }
            if (!compact) self.declareSwatches(ui, id, swatches, shown, 0, swatches.len, false);
            const more_id = id.child("more");
            const picker = ui.state(id.child("picker_state"), PickerState);
            const opening = ui.clicked(more_id) and !picker.open;
            if (opening) picker.color = shown orelse systemValue(ui, which, state) orelse if (which == .page) state.designPage() else if (swatches.len != 0) swatches[0] else .black;
            _ = self.widgets.button(ui, more_id, state.words.more_colors, .{ .variant = .secondary, .size = .small });
            if (self.widgets.popover(ui, id.child("popover"), more_id, &picker.open, .{ .label = wordOf(state, which).label })) |popover| {
                if (zui_widgets_data.of(self.widgets).colorPicker(ui, id.child("picker"), &picker.color, .{ .alpha = false, .label = wordOf(state, which).label })) {
                    state.write(which, picker.color);
                    changed = true;
                }
                if (opening) ui.requestFocus(id.child("picker").child("hue"));
                popover.end(ui);
            }
            if (compact_room) |room| {
                const swatch_width = self.widgets.style(ui, .color_swatch, .idle).size[0];
                const gap = self.controlGap(ui);
                const per_line: usize = @max(1, @as(usize, @intFromFloat(@floor((room + gap) / (swatch_width + gap)))));
                var line_start: usize = 0;
                while (line_start < swatches.len) : (line_start += per_line) self.declareSwatches(ui, id, swatches, shown, line_start, @min(swatches.len, line_start + per_line), true);
            }
            return changed;
        }

        fn declareSwatches(self: Self, ui: *Ui, id: zui.Id, swatches: []const zui.Color, shown: ?zui.Color, first: usize, end: usize, in_line: bool) void {
            if (in_line) self.openControls(ui, false);
            for (swatches[first..end], first..) |swatch, index| self.declareSwatch(ui, id.indexedChild("swatch", index), swatch, std.meta.eql(shown, @as(?zui.Color, swatch)));
            if (in_line) ui.close();
        }

        fn declareSwatch(self: Self, ui: *Ui, swatch_id: zui.Id, swatch_color: zui.Color, selected: bool) void {
            const swatch_look = self.widgets.style(ui, if (selected) .color_swatch_selected else .color_swatch, ui.widgetState(swatch_id));
            var hex_bytes: [label_capacity]u8 = undefined;
            const focus_shown = ui.focused(swatch_id) and ui.focusVisible();
            ui.box(.{
                .id = swatch_id,
                .focusable = true,
                .cursor = .pointer,
                .semantics = .{ .role = .button, .label = hexText(swatch_color, &hex_bytes), .state = .{ .selected = selected } },
                .decoration = .{
                    .background = contextColor(swatch_color),
                    .border = if (focus_shown) swatch_look.focus_ring else swatch_look.border,
                    .corner_radius = swatch_look.corner_radius,
                    .corner_shape = swatch_look.corner_shape,
                },
                .layout = .{ .sizing = .{ .width = .fixed(swatch_look.size[0]), .height = .fixed(swatch_look.size[1]) } },
            });
        }

        /// A checkbox reading "System (<what it says>)", checked while
        /// `which` follows the system; unchecking it fixes what the system
        /// says.
        fn systemCheckbox(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, shown: ?ValueOf(which)) bool {
            if (comptime !followsSystem(which)) return false;
            var following = shown == null;
            var system_bytes: [label_capacity]u8 = undefined;
            if (!self.widgets.checkbox(ui, id.child("system"), systemLabel(ui, which, state, &system_bytes), &following, .{})) return false;
            if (following) return writeSystem(state, which);
            const Value = ValueOf(which);
            const fixed: Value = systemValue(ui, which, state) orelse switch (@typeInfo(Value)) {
                .@"enum" => std.enums.values(Value)[0],
                .bool => false,
                .float => zui_design.descriptionOf(which).range[0],
                else => return false,
            };
            state.write(which, fixed);
            return true;
        }

        fn openControls(self: Self, ui: *Ui, one_above_another: bool) void {
            const direction: zui.Direction = if (one_above_another) .top_to_bottom else .left_to_right;
            ui.open(.{ .layout = .{ .direction = direction, .sizing = .{ .width = .grow }, .child_gap = self.controlGap(ui), .child_alignment = if (one_above_another) .{} else .{ .y = .center } } });
        }

        fn controlGap(self: Self, ui: *Ui) f32 {
            return self.widgets.style(ui, .row_label, .idle).gap;
        }

        fn measuredWidth(self: Self, ui: *Ui, content: []const u8) f32 {
            return ui.measureText(content, self.widgets.style(ui, .label, .idle).text)[0];
        }

        fn valueText(self: Self, ui: *Ui, content: []const u8, widest: f32) void {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(@max(value_text_width, widest)) } } });
            self.widgets.label(ui, content);
            ui.close();
        }

        fn contextColor(given: zui.Color) Ui.Color {
            return if (Ui.Color == zui.Color) given else Ui.Color.fromColor(given);
        }
    };
}

const label_capacity = 64;
const value_text_width = 96;
const overflow_tolerance = 0.5;

/// How a row holds its control, from the roomiest to the narrowest.
const Arrangement = enum(u8) {
    /// Beside the label.
    beside,
    /// Under the label, as wide as it needs.
    below,
    /// Under the label, in the narrower form its kind has.
    compact,
};

/// What sets the width of a row's parts: a change of any of it makes a row
/// forget the widths it learned.
const RowInputs = struct {
    text_scale: f32,
    spacing: u8,
    text_size: u8,
    face: u8,
    pointer: u8,
    design: usize,
    words: u64,

    fn of(state: anytype, comptime which: Setting) RowInputs {
        const factors = state.factors();
        const preferences: zui_design.Preferences = state.preferences orelse .{};
        const word = wordOf(state, which);
        var words: std.hash.Wyhash = .init(0);
        words.update(word.label);
        words.update(word.description);
        return .{
            .text_scale = preferences.text_scale,
            .spacing = @intFromEnum(factors.spacing),
            .text_size = @intFromEnum(factors.text_size),
            .face = @intFromEnum(factors.face),
            .pointer = @intFromEnum(preferences.pointer),
            .design = state.designIndex(),
            .words = words.final(),
        };
    }
};

/// What a row learns of the room it has from its width in the previous
/// frame: a row wider than its room is held in a narrower arrangement, and
/// goes back to a roomier one once the room reaches the width that
/// arrangement needed, learned under the same `inputs`. While a pointer
/// is held it neither forgets nor goes roomier, so a control being dragged
/// stays where it is.
const RowFit = struct {
    arrangement: Arrangement,
    beside_needs: f32,
    below_needs: f32,
    inputs: RowInputs,

    /// Whether `inputs` differ from the ones the row learned under, in
    /// which case it starts again from beside.
    fn forgetIfChanged(fit: *RowFit, inputs: RowInputs) bool {
        if (std.meta.eql(fit.inputs, inputs)) return false;
        fit.* = .{ .arrangement = .beside, .beside_needs = 0, .below_needs = 0, .inputs = inputs };
        return true;
    }

    /// Whether the arrangement changed.
    fn rearrange(fit: *RowFit, room: ?f32, row_width: ?f32, may_widen: bool) bool {
        const available = room orelse return false;
        const width = row_width orelse return false;
        const overflows = width > available + overflow_tolerance;
        const before = fit.arrangement;
        switch (fit.arrangement) {
            .beside => if (overflows) {
                fit.beside_needs = width;
                fit.arrangement = .below;
            },
            .below => if (overflows) {
                fit.below_needs = width;
                fit.arrangement = .compact;
            } else if (may_widen and fit.beside_needs != 0 and available >= fit.beside_needs) {
                fit.arrangement = .beside;
            },
            .compact => if (may_widen and fit.below_needs != 0 and available >= fit.below_needs) {
                fit.arrangement = .below;
            },
        }
        return fit.arrangement != before;
    }
};
/// A range's slider moves by this fraction of its span per step.
const range_stops = 30;

fn checkPanel(comptime settings: []const Setting) void {
    if (settings.len == 0) @compileError("zui_appearance: a panel lists no settings");
    for (settings, 0..) |listed, index| {
        for (settings[0..index]) |earlier| {
            if (earlier == listed) @compileError("zui_appearance: the panel lists `" ++ @tagName(listed) ++ "` twice");
        }
    }
}

fn listedIn(comptime settings: []const Setting, comptime group: SettingGroup) []const Setting {
    comptime {
        var listed: []const Setting = &.{};
        for (std.enums.values(Setting)) |candidate| {
            if (zui_design.descriptionOf(candidate).group != group) continue;
            if (std.mem.indexOfScalar(Setting, settings, candidate) != null) listed = listed ++ .{candidate};
        }
        return listed;
    }
}

fn followsSystem(comptime which: Setting) bool {
    return zui_design.descriptionOf(which).follows_system != null;
}

fn wordOf(state: anytype, comptime which: Setting) SettingWord(ValueOf(which)) {
    return @field(state.words.settings, @tagName(which));
}

/// The segments of a choice among few: "System" first where it follows
/// the system, each value offered, then "Custom" where it is a name no
/// value matches.
fn SegmentOf(comptime which: Setting, comptime values: []const ValueOf(which), comptime with_custom: bool) type {
    const has_system = followsSystem(which);
    const count = values.len + @intFromBool(has_system) + @intFromBool(with_custom);
    var names: [count][]const u8 = undefined;
    var next: usize = 0;
    if (has_system) {
        names[next] = "(system)";
        next += 1;
    }
    for (values) |value| {
        names[next] = @tagName(value);
        next += 1;
    }
    if (with_custom) names[next] = "(custom)";
    return @Enum(u8, .exhaustive, &names, &std.simd.iota(u8, count));
}

/// The tags of `Value` whose bits `offered` sets, in their order.
fn offeredValues(comptime Value: type, comptime offered: u8) [@popCount(offered)]Value {
    var values: [@popCount(offered)]Value = undefined;
    var next: usize = 0;
    for (std.enums.values(Value), 0..) |value, index| {
        if (offered & (1 << index) == 0) continue;
        values[next] = value;
        next += 1;
    }
    return values;
}

/// A bit for each face given a typeface, by the application or its
/// design, and for `application`, which every face without one is set
/// in, and for the face shown.
fn offeredFaces(state: anytype, shown: ?zui.design.Face) u8 {
    var offered: u8 = 1 << @intFromEnum(zui.design.Face.application);
    if (shown) |face| offered |= @as(u8, 1) << @intCast(@intFromEnum(face));
    const typefaces = state.typefaces orelse if (state.designs.len != 0) state.designs[state.designIndex()].type.typefaces orelse return offered else return offered;
    for (std.enums.values(zui.design.Face), 0..) |face, index| {
        if (typefaces.get(face) != null) offered |= @as(u8, 1) << @intCast(index);
    }
    return offered;
}

fn indexOfTag(comptime Value: type, value: Value) usize {
    return std.mem.indexOfScalar(Value, std.enums.values(Value), value) orelse 0;
}

fn writeSystem(state: anytype, comptime which: Setting) bool {
    if (state.shown(which) == null) return false;
    state.write(which, null);
    return true;
}

/// What the system says for `which`, or null where it says nothing.
fn systemValue(ui: anytype, comptime which: Setting, state: anytype) ?ValueOf(which) {
    const follows_system = comptime zui_design.descriptionOf(which).follows_system;
    if (comptime follows_system == null) return null;
    const system = state.systemEnvironment(ui.environment());
    return (comptime follows_system.?)(&system);
}

/// "System (<what the system says>)", or "System" where it says nothing.
fn systemLabel(ui: anytype, comptime which: Setting, state: anytype, bytes: *[label_capacity]u8) []const u8 {
    const words = &state.words;
    const value = systemValue(ui, which, state) orelse return words.system;
    var value_bytes: [label_capacity]u8 = undefined;
    const value_label = valueLabel(which, state, value, &value_bytes);
    const placeholder = std.mem.indexOf(u8, words.system_says, "{}") orelse return words.system;
    const before = words.system_says[0..placeholder];
    const after = words.system_says[placeholder + 2 ..];
    return std.fmt.bufPrint(bytes, "{s}{s}{s}", .{ before, value_label, after }) catch words.system;
}

fn valueLabel(comptime which: Setting, state: anytype, value: ValueOf(which), bytes: *[label_capacity]u8) []const u8 {
    const Value = ValueOf(which);
    return switch (@typeInfo(Value)) {
        .@"enum" => switch (value) {
            inline else => |tag| @field(wordOf(state, which).values, @tagName(tag)),
        },
        .bool => if (value) state.words.on else state.words.off,
        .float => percentText(value, bytes),
        else => if (Value == zui.Color) hexText(value, bytes) else if (which == .design) state.designLabel(value) else "",
    };
}

fn valueCountOf(comptime which: Setting, state: anytype) usize {
    if (which == .design) {
        state.unlisted_designs = state.designs.len -| most_designs_listed;
        return @min(state.designs.len, most_designs_listed);
    }
    return std.enums.values(ValueOf(which)).len;
}

fn manyValueLabel(comptime which: Setting, state: anytype, index: usize) []const u8 {
    if (which == .design) return state.designLabel(index);
    const Value = ValueOf(which);
    return switch (std.enums.values(Value)[index]) {
        inline else => |tag| @field(wordOf(state, which).values, @tagName(tag)),
    };
}

fn manyIndexOf(comptime which: Setting, value: ValueOf(which)) usize {
    if (which == .design) return value;
    return indexOfTag(ValueOf(which), value);
}

fn manyValueAt(comptime which: Setting, index: usize) ValueOf(which) {
    if (which == .design) return index;
    return std.enums.values(ValueOf(which))[index];
}

fn percentText(value: f32, bytes: *[label_capacity]u8) []const u8 {
    return std.fmt.bufPrint(bytes, "{d:.0}%", .{value * 100}) catch "";
}

fn hexText(value: zui.Color, bytes: *[label_capacity]u8) []const u8 {
    return std.fmt.bufPrint(bytes, "#{x:0>2}{x:0>2}{x:0>2}", .{ value.r, value.g, value.b }) catch "";
}

/// Each component as review shows it: its `zuiPreviews`, the content it is
/// seen with, and `declare`, which declares it with one of them through any
/// `zui_widgets.Widgets`.
///
/// ```zig
/// const Glance = zui_design.Permutations(zui_appearance.previews.Row, .glance);
/// zui_appearance.previews.Row.declare(widgets, ui, Glance.preview(Glance.at(index)));
/// ```
pub const previews = struct {
    pub const Row = struct {
        pub const Content = struct { setting: zui_design.Setting };

        /// One setting of each kind.
        pub const zuiPreviews = .{
            .few = Content{ .setting = firstOfKind(.few) },
            .many = Content{ .setting = firstOfKind(.many) },
            .steps = Content{ .setting = firstOfKind(.steps) },
            .range = Content{ .setting = firstOfKind(.range) },
            .color = Content{ .setting = firstOfKind(.color) },
            .on_off = Content{ .setting = firstOfKind(.on_off) },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var state = previewState(@TypeOf(ui));
            switch (content.setting) {
                inline else => |which| _ = of(widgets).row(ui, .of("preview.appearance.setting"), which, &state),
            }
        }
    };

    pub const Panel = struct {
        pub const Content = struct { group: SettingGroup };

        pub const zuiPreviews = .{
            .look = Content{ .group = .look },
            .needs = Content{ .group = .needs },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var state = previewState(@TypeOf(ui));
            switch (content.group) {
                .look => _ = of(widgets).panel(ui, .of("preview.appearance.look"), look, &state),
                .needs => _ = of(widgets).panel(ui, .of("preview.appearance.needs"), needs, &state),
            }
        }
    };

    pub const all = .{ Row, Panel };

    fn previewState(comptime UiPointer: type) State(zui.design.Tokens(@typeInfo(UiPointer).pointer.child, void)) {
        return .{ .designs = &.{zui_design.default} };
    }

    fn firstOfKind(comptime kind: zui_design.SettingKind) zui_design.Setting {
        for (std.enums.values(zui_design.Setting)) |candidate| {
            if (zui_design.descriptionOf(candidate).kind == kind) return candidate;
        }
        @compileError("zui_appearance: no setting is described as ." ++ @tagName(kind));
    }
};

test {
    _ = @import("tests.zig");
}
