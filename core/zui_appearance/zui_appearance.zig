//! Appearance settings, each drawn as the control its kind deserves.
//!
//! ```zig
//! var app_appearance: zui_appearance.State(zui.design.Tokens(Ui, void)) = .{ .designs = &.{zui_design.default} };
//! const widgets: zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui)) = .{ .skin = .{ .tokens = &app_appearance.tokens } };
//!
//! const followed = app_appearance.follow(ui.environment());
//! if (followed.pass_on) |change| app.sendNextRecord(.{ .environment = change });
//! const appearance = zui_appearance.of(widgets);
//! if (appearance.panel(ui, .of("appearance"), zui_appearance.all, &app_appearance)) app.saveChoices();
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
/// The design and the density, names for the settings of the other groups.
pub const presets: []const Setting = listedIn(all, .presets);
pub const color_and_theme: []const Setting = listedIn(all, .color_and_theme);
pub const size_spacing_and_shape: []const Setting = listedIn(all, .size_spacing_and_shape);
pub const text_and_layout: []const Setting = listedIn(all, .text_and_layout);
pub const motion_and_performance: []const Setting = listedIn(all, .motion_and_performance);

/// The most designs a `design` dropdown lists; `State.unlisted_designs`
/// counts those past it.
pub const most_designs_listed = 32;

/// The accent swatches offered when the application gives none.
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

/// The page swatches offered when the application gives none: three
/// light, then three dark.
pub const default_page_swatches = [_]zui.Color{
    .{ .r = 0xfa, .g = 0xfa, .b = 0xfa, .a = 255 },
    .{ .r = 0xf7, .g = 0xf1, .b = 0xe3, .a = 255 },
    .{ .r = 0xee, .g = 0xf3, .b = 0xf8, .a = 255 },
    .{ .r = 0x1e, .g = 0x1f, .b = 0x22, .a = 255 },
    .{ .r = 0x2b, .g = 0x26, .b = 0x20, .a = 255 },
    .{ .r = 0x14, .g = 0x24, .b = 0x1f, .a = 255 },
};

/// The words a setting's control shows.
pub fn SettingWord(comptime Value: type) type {
    return struct {
        label: []const u8,
        description: []const u8 = "",
        values: ValueWords(Value),
    };
}

/// A label for each tag of an enum value; `void` for any other value.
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

/// The title of each group in a panel.
pub const GroupWords = struct {
    presets: []const u8 = "Presets",
    color_and_theme: []const u8 = "Color and theme",
    size_spacing_and_shape: []const u8 = "Size, spacing and shape",
    text_and_layout: []const u8 = "Text and layout",
    motion_and_performance: []const u8 = "Animation, motion and performance",
};

/// Everything the settings show in words, in English, for an application
/// to replace.
///
/// ```zig
/// app_appearance.words.reset = catalog.text(.reset, .{});
/// app_appearance.words.settings.theme.label = catalog.text(.theme, .{});
/// app_appearance.words.settings.theme.values.dark = catalog.text(.dark, .{});
/// ```
pub const Words = struct {
    system: []const u8 = "System",
    /// `{}` is replaced by what the system says.
    system_says: []const u8 = "System ({})",
    /// Shown while a derived setting, such as density, matches no value.
    custom: []const u8 = "Custom",
    reset: []const u8 = "Reset",
    on: []const u8 = "On",
    off: []const u8 = "Off",
    more_colors: []const u8 = "More colors",
    design_own: []const u8 = "Design's own",
    /// The reason a setting that animations need is disabled.
    animations_are_off: []const u8 = "Animations are off.",
    /// The label and the description of the motion group's sample row.
    motion_sample: []const u8 = "Sample",
    motion_sample_description: []const u8 = "Press the mark, or change a setting above, to see how animations move.",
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
    .motion_style = .{ "Animation style", "How animations move: smoothly, with a bounce, or instantly." },
    .motion_target = .{ "Animation speed", "How long animations take, every one between half and twice this pace." },
    .reduced_motion = .{ "Animations", "Which animations play: all, all but the slow ones, only the quick ones, or none." },
    .pointer = .{ "Pointer", "Coarse makes every target large enough for a finger." },
};

const english_values_of_setting = .{
    .motion_style = .{ .none = "Instant" },
    .reduced_motion = .{ .none = "All", .some = "No slow ones", .most = "Quick ones only", .all = "Off" },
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
    return .{ .label = words[0], .description = words[1], .values = englishValuesOf(setting) };
}

fn englishValuesOf(comptime setting: Setting) ValueWords(ValueOf(setting)) {
    const Value = ValueOf(setting);
    if (@typeInfo(Value) != .@"enum") return {};
    const own = if (@hasField(@TypeOf(english_values_of_setting), @tagName(setting))) @field(english_values_of_setting, @tagName(setting)) else .{};
    var values: ValueWords(Value) = undefined;
    for (@typeInfo(Value).@"enum".fields) |tag| {
        @field(values, tag.name) = if (@hasField(@TypeOf(own), tag.name))
            @field(own, tag.name)
        else if (@hasField(@TypeOf(english_values), tag.name))
            @field(english_values, tag.name)
        else
            zui_widgets.labelFromIdentifier(tag.name);
    }
    return values;
}

/// What `State.follow` did this frame.
pub const Followed = struct {
    resolved: bool,
    /// To send in the next record: the user's degree of reduced motion when
    /// they choose one, null when they set it back to the system's.
    pass_on: ?zui.EnvironmentChange = null,
};

/// An application's appearance: the user's choices, the designs offered and
/// the tokens resolved from them. `Tokens` is a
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
        designs: []const zui.design.Design,
        /// Each design's label; null uses its `name`.
        design_labels: ?[]const []const u8 = null,
        chosen_design: usize = 0,
        /// Overrides each design's typefaces.
        typefaces: ?*const zui.design.Typefaces = null,
        words: Words = .{},
        accent_swatches: []const zui.Color = &default_accent_swatches,
        page_swatches: []const zui.Color = &default_page_swatches,
        tokens: Tokens = .{},
        /// `Preferences.beneath_chrome`, which no setting chooses.
        beneath_chrome: ?zui.ColorRange = null,
        /// Null before the first `follow`.
        preferences: ?zui_design.Preferences = null,
        /// The designs past `most_designs_listed`.
        unlisted_designs: usize = 0,
        resolved_design: ?usize = null,
        resolved_typefaces: ?*const zui.design.Typefaces = null,
        reduced_motion_sent: ?zui.ReducedMotion = null,

        /// Resolves the tokens when the preferences, the design or the
        /// `typefaces` pointer changed.
        /// Call it each frame before declaring anything drawn with them.
        pub fn follow(self: *Self, environment: *const zui.Environment) Followed {
            var followed: Followed = .{ .resolved = false };
            if (self.choices.reduced_motion != self.reduced_motion_sent) {
                followed.pass_on = .{ .reduced_motion_choice = self.choices.reduced_motion };
                self.reduced_motion_sent = self.choices.reduced_motion;
            }
            if (self.designs.len == 0) return followed;
            const system = self.systemEnvironment(environment);
            var preferences: zui_design.Preferences = .from(&system, self.choices);
            preferences.beneath_chrome = self.beneath_chrome;
            const design_index = self.designIndex();
            const unchanged = self.preferences != null and std.meta.eql(self.preferences.?, preferences) and self.resolved_design == design_index and self.resolved_typefaces == self.typefaces;
            if (unchanged) return followed;
            self.preferences = preferences;
            self.resolved_design = design_index;
            self.resolved_typefaces = self.typefaces;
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

        /// What `setting` shows: null for "System" or "Custom". A chosen
        /// page shows the theme it makes.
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

        /// The chosen design's factors.
        pub fn presets(self: *const Self) Factors {
            if (self.designs.len == 0) return .{};
            return self.designs[self.designIndex()].factors;
        }

        /// `environment` as the system reports it, without the user's degree
        /// of reduced motion.
        pub fn systemEnvironment(_: *const Self, environment: *const zui.Environment) zui.Environment {
            var system = environment.*;
            system.reduced_motion_choice = null;
            return system;
        }

        pub fn designLabel(self: *const Self, index: usize) []const u8 {
            if (self.design_labels) |labels| {
                if (index < labels.len) return labels[index];
            }
            return self.designs[index].name;
        }

        /// `chosen_design`, clamped to the designs offered.
        pub fn designIndex(self: *const Self) usize {
            return @min(self.chosen_design, self.designs.len -| 1);
        }

        pub fn write(self: *Self, comptime setting: Setting, value: ChoiceOf(setting)) void {
            if (setting == .design) {
                self.chooseDesign(value);
            } else {
                zui_design.choose(&self.choices, self.presets(), setting, value);
            }
        }

        /// Resets a factor or a name to the design's presets, and a need to
        /// follow the system, forgetting the value the user had set.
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
                    if (comptime @hasField(zui_design.KeptValues, name)) @field(self.choices.kept, name) = null;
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

        /// Declares `which` as the control its kind names, writing into
        /// `state`, a `*State(Tokens)`. Returns whether the choice changed.
        ///
        /// ```zig
        /// _ = appearance.setting(ui, .of("toolbar.theme"), .theme, &app_appearance);
        /// ```
        pub fn setting(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype) bool {
            return self.control(ui, id, which, state, false, null);
        }

        fn control(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, under_label: bool, compact_form_width: ?f32) bool {
            return switch (comptime zui_design.descriptionOf(which).kind) {
                .few => self.few(ui, id, which, state, compact_form_width),
                .many => self.many(ui, id, which, state, compact_form_width != null),
                .steps => self.steps(ui, id, which, state, under_label),
                .range => self.range(ui, id, which, state, under_label),
                .color => self.color(ui, id, which, state, compact_form_width),
                .on_off => self.onOff(ui, id, which, state, under_label),
            };
        }

        /// `setting` beside its label and description, moved under the label
        /// when the row is too narrow. Returns whether the choice changed.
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
            var description_bytes: [spoken_label_capacity]u8 = undefined;
            const description = describedWithReason(ui, which, state, word.description, &description_bytes);
            const row_id = id.child("row");
            const fit = ui.state(id.child("arrangement"), RowFit);
            const pointer_held = if (ui.primaryPointer()) |pointer| !pointer.buttons.isEmpty() else false;
            const row_width = if (ui.rectOf(row_id)) |rect| rect.width else null;
            const rearranged = (!pointer_held and fit.forgetIfChanged(.of(state, which, description))) or fit.rearrange(room, row_width, !pointer_held);
            if (rearranged) ui.requestFrame();
            self.widgets.labeledRowWith(ui, word.label, .{ .description = description, .divider_above = divider_above, .id = row_id, .control_below = fit.arrangement != .beside });
            defer ui.close();
            return self.control(ui, id, which, state, fit.arrangement != .beside, if (fit.arrangement == .compact) room else null);
        }

        /// Rows of `settings` in zui's order, grouped, with a reset button.
        /// A row's control is `id.child("<setting>")`, a group's box
        /// `id.child("<group>")`, the reset `id.child("reset")`. Returns
        /// whether a choice changed.
        ///
        /// ```zig
        /// if (appearance.panel(ui, .of("colors"), zui_appearance.color_and_theme, &app_appearance)) app.saveChoices();
        /// if (appearance.panel(ui, .of("toolbar"), &.{ .theme, .density }, &app_appearance)) app.saveChoices();
        /// ```
        pub fn panel(self: Self, ui: *Ui, id: zui.Id, comptime settings: []const Setting, state: anytype) bool {
            comptime checkPanel(settings);
            var changed = false;
            ui.open(.{ .id = id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = self.widgets.style(ui, .row_label, .idle).gap } });
            inline for (comptime std.enums.values(SettingGroup)) |group| {
                const in_group = comptime listedIn(settings, group);
                if (in_group.len != 0) {
                    const opened = self.openGroupOf(ui, id, group, in_group, state);
                    if (opened.changed) changed = true;
                    opened.end(ui);
                }
            }
            if (self.resetButton(ui, id, settings, state)) changed = true;
            ui.close();
            return changed;
        }

        /// What `openGroup` opened, which `end` closes.
        pub const OpenGroup = struct {
            /// Whether a choice changed.
            changed: bool,

            pub fn end(_: OpenGroup, ui: *Ui) void {
                ui.close();
                ui.close();
                ui.close();
            }
        };

        /// Opens a group's titled box with a row of each of its settings, their
        /// ids as in `panel`; declare rows of the application's own, then call
        /// `end`:
        ///
        /// ```zig
        /// const text = appearance.openGroup(ui, .of("appearance"), .text_and_layout, &app_appearance);
        /// widgets.labeledRowWith(ui, "Line numbers", .{ .divider_above = true });
        /// _ = widgets.toggle(ui, .of("line_numbers"), "", &app.line_numbers, .{ .label = "Line numbers" });
        /// ui.close();
        /// text.end(ui);
        /// if (text.changed) app.saveChoices();
        /// ```
        pub fn openGroup(self: Self, ui: *Ui, id: zui.Id, comptime group: SettingGroup, state: anytype) OpenGroup {
            return self.openGroupOf(ui, id, group, comptime settingsIn(group), state);
        }

        fn openGroupOf(self: Self, ui: *Ui, id: zui.Id, comptime group: SettingGroup, comptime settings: []const Setting, state: anytype) OpenGroup {
            const group_id = id.child(@tagName(group));
            self.openBoxWithWrappedTitle(ui, group_id, @field(state.words.groups, @tagName(group)));
            const rows_id = group_id.child("rows");
            const room = if (ui.rectOf(rows_id)) |rect| rect.width else null;
            ui.open(.{ .id = rows_id, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .percent(1) }, .child_gap = self.widgets.style(ui, .group_box_body, .idle).gap } });
            var changed = false;
            inline for (settings, 0..) |which, index| {
                if (self.rowWith(ui, id.child(@tagName(which)), which, state, index != 0, room)) changed = true;
            }
            if (comptime showsMotionSample(settings)) self.motionSample(ui, id.child("motion_sample"), state, room);
            return .{ .changed = changed };
        }

        /// `zui_widgets`' group box, whose title takes one line however narrow
        /// the window, with a title that wraps.
        fn openBoxWithWrappedTitle(self: Self, ui: *Ui, id: zui.Id, title: []const u8) void {
            const title_look = self.widgets.style(ui, .group_box_title, .idle);
            const body = self.widgets.style(ui, .group_box_body, .idle);
            ui.open(.{
                .id = id,
                .semantics = .{ .role = .group, .label = title },
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } },
            });
            var title_padding = title_look.padding;
            title_padding.bottom = title_look.gap;
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .padding = title_padding } });
            ui.text(title, title_look.text);
            ui.close();
            const effects: Ui.Effects = .{ .shadow = body.shadow };
            ui.open(.{
                .decoration = zui_widgets.decorationOf(Ui, body, false),
                .effects = if (body.shadow != null) &effects else null,
                .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = body.padding, .child_gap = body.gap },
            });
        }

        /// The button `id.child("reset")`, which writes each of `settings`
        /// back as `State.reset` does, disabled while that changes nothing;
        /// `panel` ends with one. Returns whether it was pressed.
        ///
        /// ```zig
        /// if (appearance.resetButton(ui, .of("appearance"), zui_appearance.all, &app_appearance)) app.saveChoices();
        /// ```
        pub fn resetButton(self: Self, ui: *Ui, id: zui.Id, comptime settings: []const Setting, state: anytype) bool {
            const before_reset = state.choices;
            inline for (settings) |which| state.reset(which);
            const at_reset = std.meta.eql(before_reset, state.choices);
            state.choices = before_reset;
            if (!self.widgets.button(ui, id.child("reset"), state.words.reset, .{ .variant = .secondary, .size = .small, .disabled = at_reset })) return false;
            inline for (settings) |which| state.reset(which);
            return true;
        }

        fn few(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact_room: ?f32) bool {
            const Value = ValueOf(which);
            const shown = state.shown(which);
            const every_value: u8 = (1 << std.enums.values(Value).len) - 1;
            if (comptime which != .face) return self.segmentsShowing(ui, id, which, state, every_value, shown, compact_room);
            return switch (offeredFaces(state, shown)) {
                inline 1...every_value => |offered| self.segmentsShowing(ui, id, which, state, offered, shown, compact_room),
                else => unreachable,
            };
        }

        fn segmentsShowing(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, comptime offered: u8, shown: ?ValueOf(which), compact_room: ?f32) bool {
            const names_others = comptime zui_design.descriptionOf(which).named_from.len != 0;
            if (names_others and shown == null) return self.segments(ui, id, which, state, offered, true, shown, compact_room);
            return self.segments(ui, id, which, state, offered, false, shown, compact_room);
        }

        fn segments(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, comptime offered: u8, comptime with_custom: bool, shown: ?ValueOf(which), compact_room: ?f32) bool {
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
            const compact = compact_room != null;
            if (disabledByAnimationsOff(ui, which, state)) {
                _ = self.widgets.dropdownEnum(ui, id, &selected, .{
                    .disabled = true,
                    .label = wordOf(state, which).label,
                    .labels = labels,
                    .width = if (compact) .grow else .fit,
                    .wraps_label = compact,
                });
                return false;
            }
            if (!self.widgets.choice(ui, id, &selected, .{
                .label = wordOf(state, which).label,
                .labels = labels,
                .room = compact_room orelse std.math.inf(f32),
                .width = if (compact) .grow else .fit,
                .wraps_label = compact,
            })) return false;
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
            var changed = self.systemCheckbox(ui, id, which, state);
            const overridable = overridableOf(ui, which, state);
            if (compact) self.openControls(ui, false);
            defer if (compact) ui.close();
            var index = indexOfTag(Value, overridable.set);
            var label_bytes: [spoken_label_capacity]u8 = undefined;
            if (self.widgets.slider(ui, id, &index, .{ .min = 0, .max = @floatFromInt(values.len - 1), .step = 1, .ticks = true, .bubble = false, .disabled = overridable.overridden_by != null or disabledByAnimationsOff(ui, which, state), .label = spokenLabel(ui, which, state, &label_bytes) })) {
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
            self.valueText(ui, valueLabel(which, state, overridable.overridden_by orelse values[index], &value_bytes), widest);
            return changed;
        }

        fn range(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact: bool) bool {
            const ends = comptime zui_design.descriptionOf(which).range;
            self.openControls(ui, compact);
            defer ui.close();
            var changed = self.systemCheckbox(ui, id, which, state);
            const overridable = overridableOf(ui, which, state);
            if (compact) self.openControls(ui, false);
            defer if (compact) ui.close();
            var value: f32 = overridable.set;
            var label_bytes: [spoken_label_capacity]u8 = undefined;
            if (self.widgets.slider(ui, id, &value, .{ .min = ends[0], .max = ends[1], .step = (ends[1] - ends[0]) / range_steps_per_span, .bubble = false, .disabled = overridable.overridden_by != null, .label = spokenLabel(ui, which, state, &label_bytes) })) {
                state.write(which, value);
                changed = true;
            }
            var percent_bytes: [label_capacity]u8 = undefined;
            var end_bytes: [label_capacity]u8 = undefined;
            const widest = @max(self.measuredWidth(ui, percentText(ends[0], &percent_bytes)), self.measuredWidth(ui, percentText(ends[1], &end_bytes)));
            self.valueText(ui, percentText(overridable.overridden_by orelse value, &percent_bytes), widest);
            return changed;
        }

        fn onOff(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact: bool) bool {
            self.openControls(ui, compact);
            defer ui.close();
            var changed = self.systemCheckbox(ui, id, which, state);
            const overridable = overridableOf(ui, which, state);
            var on: bool = overridable.set;
            var label_bytes: [spoken_label_capacity]u8 = undefined;
            if (self.widgets.toggle(ui, id, "", &on, .{ .disabled = overridable.overridden_by != null, .label = spokenLabel(ui, which, state, &label_bytes) })) {
                state.write(which, on);
                changed = true;
            }
            return changed;
        }

        const PickerState = struct { open: bool, color: zui.Color };

        fn color(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype, compact_form_width: ?f32) bool {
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
            const compact = compact_form_width != null;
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
            if (compact_form_width) |room| {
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

        fn systemCheckbox(self: Self, ui: *Ui, id: zui.Id, comptime which: Setting, state: anytype) bool {
            if (comptime !followsSystem(which)) return false;
            const overridable = overridableOf(ui, which, state);
            var following = overridable.overridden_by != null;
            var system_bytes: [label_capacity]u8 = undefined;
            if (!self.widgets.checkbox(ui, id.child("system"), systemLabel(ui, which, state, &system_bytes), &following, .{})) return false;
            if (following) return writeSystem(state, which);
            state.write(which, overridable.set);
            return true;
        }

        /// A mark that crosses a track, back and forth, when pressed or when a motion setting changes, through the
        /// design's own motion. It holds at the start while animations are off.
        fn motionSample(self: Self, ui: *Ui, id: zui.Id, state: anytype, room: ?f32) void {
            const degree = animationsDegree(ui, state);
            const stopped = degree == .all;
            const track_id = id.child("track");
            const sample = ui.state(id, MotionSample);
            const inputs: MotionSampleInputs = .{ .style = state.shown(.motion_style).?, .pace = state.shown(.motion_target).?, .animations = degree };
            const changed = sample.started and !std.meta.eql(sample.seen, inputs);
            sample.started = true;
            sample.seen = inputs;
            if (stopped) {
                sample.at_far_end = false;
            } else if (changed or ui.clicked(track_id)) {
                sample.at_far_end = !sample.at_far_end;
            }

            const label = self.widgets.style(ui, .row_label, .idle);
            const track_look = self.widgets.style(ui, .toggle_track, .idle);
            const mark_look = self.widgets.style(ui, .toggle_thumb, .idle);
            const mark_side = mark_look.size[0];
            const end_margin = (track_look.size[1] - mark_look.size[1]) / 2 + mark_side / 2;
            const natural_width = 2 * end_margin + mark_side * (1 + sample_marks_of_travel);
            const beside = if (room) |whole| whole - label.size[0] - label.gap >= natural_width else true;
            const available = if (room) |whole| if (beside) whole - label.size[0] - label.gap else whole else natural_width;
            const track_width = @min(natural_width, available);
            const travel = @max(0, track_width - 2 * end_margin - mark_side);
            const crossed = Widgets.animate(ui, id.child("crossing"), f32, if (sample.at_far_end) 1 else 0, landingWhereDropped(mark_look.motion, degree));

            self.widgets.labeledRowWith(ui, state.words.motion_sample, .{
                .description = if (stopped) state.words.animations_are_off else state.words.motion_sample_description,
                .divider_above = true,
                .id = id.child("row"),
                .control_below = !beside,
            });
            defer ui.close();
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_alignment = .{ .x = if (beside) .end else .start } } });
            defer ui.close();
            ui.open(.{
                .id = track_id,
                .interactive = !stopped,
                .cursor = if (stopped) null else .pointer,
                .hit_size = track_look.hit_size,
                .decoration = zui_widgets.decorationOf(Ui, track_look, false),
                .layout = .{ .sizing = .{ .width = .fixed(track_width), .height = .fixed(track_look.size[1]) } },
            });
            defer ui.close();
            const effects: Ui.Effects = .{ .shadow = mark_look.shadow };
            ui.box(.{
                .id = id.child("mark"),
                .floating = .{ .attach_to = .parent, .anchor = .center_left, .attach_point = .center_left, .offset = .{ end_margin + crossed * travel, 0 }, .z = 1, .capture = false },
                .decoration = zui_widgets.decorationOf(Ui, mark_look, false),
                .effects = if (mark_look.shadow != null) &effects else null,
                .layout = .{ .sizing = .{ .width = .fixed(mark_side), .height = .fixed(mark_look.size[1]) } },
            });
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

const MotionSample = struct {
    started: bool,
    at_far_end: bool,
    seen: MotionSampleInputs,
};

const MotionSampleInputs = struct {
    style: zui.design.MotionStyle,
    pace: zui.design.MotionTarget,
    animations: zui.ReducedMotion,
};

const sample_marks_of_travel = 5;

fn showsMotionSample(comptime settings: []const Setting) bool {
    return std.mem.indexOfScalar(Setting, settings, .motion_style) != null or
        std.mem.indexOfScalar(Setting, settings, .motion_target) != null or
        std.mem.indexOfScalar(Setting, settings, .reduced_motion) != null;
}

/// The motion with its pace at `instant` where the degree drops it, as the
/// environment will once the choice has been passed on.
fn landingWhereDropped(motion: zui_widgets.Motion, degree: zui.ReducedMotion) zui_widgets.Motion {
    return switch (motion) {
        .none => .none,
        .tween => |options| landing: {
            var dropped = options;
            if (degree.drops(options.pace)) dropped.pace = .instant;
            break :landing .{ .tween = dropped };
        },
        .spring => |options| landing: {
            var dropped = options;
            if (degree.drops(options.pace)) dropped.pace = .instant;
            break :landing .{ .spring = dropped };
        },
    };
}

fn animationsDegree(ui: anytype, state: anytype) zui.ReducedMotion {
    return state.shown(.reduced_motion) orelse systemValue(ui, .reduced_motion, state) orelse .none;
}

/// The style and the speed of animations do nothing while they are off.
fn disabledByAnimationsOff(ui: anytype, comptime which: Setting, state: anytype) bool {
    if (comptime which != .motion_style and which != .motion_target) return false;
    return animationsDegree(ui, state) == .all;
}

fn describedWithReason(ui: anytype, comptime which: Setting, state: anytype, description: []const u8, bytes: *[spoken_label_capacity]u8) []const u8 {
    if (!disabledByAnimationsOff(ui, which, state)) return description;
    const reason = state.words.animations_are_off;
    if (description.len == 0) return reason;
    return std.fmt.bufPrint(bytes, "{s} {s}", .{ description, reason }) catch reason;
}

const label_capacity = 64;
const spoken_label_capacity = 256;
const value_text_width = 96;
const overflow_tolerance = 0.5;

/// From the roomiest to the narrowest.
const Arrangement = enum(u8) { beside, below, compact };

/// A change of any of these makes a row forget the widths it learned.
const RowInputs = struct {
    text_scale: f32,
    spacing: u8,
    text_size: u8,
    face: u8,
    pointer: u8,
    design: usize,
    words: u64,

    fn of(state: anytype, comptime which: Setting, description: []const u8) RowInputs {
        const factors = state.factors();
        const preferences: zui_design.Preferences = state.preferences orelse .{};
        var words: std.hash.Wyhash = .init(0);
        words.update(wordOf(state, which).label);
        words.update(description);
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

/// A row wider than its room narrows, and widens again only once the room
/// reaches the width it needed. While a pointer is held it never widens, so
/// a dragged control stays put.
const RowFit = struct {
    arrangement: Arrangement,
    beside_needs: f32,
    below_needs: f32,
    inputs: RowInputs,

    fn forgetIfChanged(fit: *RowFit, inputs: RowInputs) bool {
        if (std.meta.eql(fit.inputs, inputs)) return false;
        fit.* = .{ .arrangement = .beside, .beside_needs = 0, .below_needs = 0, .inputs = inputs };
        return true;
    }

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
const range_steps_per_span = 30;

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

fn settingsIn(comptime group: SettingGroup) []const Setting {
    return switch (group) {
        .presets => presets,
        .color_and_theme => color_and_theme,
        .size_spacing_and_shape => size_spacing_and_shape,
        .text_and_layout => text_and_layout,
        .motion_and_performance => motion_and_performance,
    };
}

fn followsSystem(comptime which: Setting) bool {
    return zui_design.descriptionOf(which).follows_system != null;
}

fn wordOf(state: anytype, comptime which: Setting) SettingWord(ValueOf(which)) {
    return @field(state.words.settings, @tagName(which));
}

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

/// A bit for each face with a typeface, plus `application` and the face
/// shown.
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

fn systemValue(ui: anytype, comptime which: Setting, state: anytype) ?ValueOf(which) {
    const follows_system = comptime zui_design.descriptionOf(which).follows_system;
    if (comptime follows_system == null) return null;
    const system = state.systemEnvironment(ui.environment());
    return (comptime follows_system.?)(&system);
}

/// The value of a control with a "System" checkbox beside it.
fn Overridable(comptime Value: type) type {
    return struct {
        /// Where the control stands, and what unticking "System" fixes.
        set: Value,
        /// The system's value while the setting follows it.
        overridden_by: ?Value,
    };
}

fn overridableOf(ui: anytype, comptime which: Setting, state: anytype) Overridable(ValueOf(which)) {
    const chosen = state.shown(which);
    if (comptime !followsSystem(which)) return .{ .set = chosen orelse lowestOf(which), .overridden_by = null };
    if (chosen) |value| return .{ .set = value, .overridden_by = null };
    const kept = @field(state.choices.kept, @tagName(which));
    const system = systemValue(ui, which, state) orelse kept orelse lowestOf(which);
    return .{ .set = kept orelse system, .overridden_by = system };
}

fn lowestOf(comptime which: Setting) ValueOf(which) {
    const Value = ValueOf(which);
    return switch (@typeInfo(Value)) {
        .@"enum" => std.enums.values(Value)[0],
        .bool => false,
        else => zui_design.descriptionOf(which).range[0],
    };
}

/// A setting's label, and what the system says while the setting follows it:
/// "Text scale, System (100%)".
fn spokenLabel(ui: anytype, comptime which: Setting, state: anytype, bytes: *[spoken_label_capacity]u8) []const u8 {
    const label = wordOf(state, which).label;
    if (comptime !followsSystem(which)) return label;
    if (state.shown(which) != null) return label;
    var system_bytes: [label_capacity]u8 = undefined;
    return std.fmt.bufPrint(bytes, "{s}, {s}", .{ label, systemLabel(ui, which, state, &system_bytes) }) catch label;
}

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

        pub const zuiPreviews = .{
            .few = Content{ .setting = firstOfKind(.few) },
            .many = Content{ .setting = firstOfKind(.many) },
            .steps = Content{ .setting = firstOfKind(.steps) },
            .range = Content{ .setting = firstOfKind(.range) },
            .color = Content{ .setting = firstOfKind(.color) },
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
            .presets = Content{ .group = .presets },
            .color_and_theme = Content{ .group = .color_and_theme },
            .size_spacing_and_shape = Content{ .group = .size_spacing_and_shape },
            .text_and_layout = Content{ .group = .text_and_layout },
            .motion_and_performance = Content{ .group = .motion_and_performance },
        };

        pub fn declare(widgets: anytype, ui: anytype, content: Content) void {
            var state = previewState(@TypeOf(ui));
            switch (content.group) {
                inline else => |group| _ = of(widgets).panel(ui, .of("preview.appearance.panel"), comptime settingsIn(group), &state),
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
