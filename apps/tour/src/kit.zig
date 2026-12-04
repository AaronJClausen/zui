//! `Kit`: the `Ui` the tour declares through, made for one renderer and
//! one font system, which screens that renderer is offered, and the
//! `Shell` each screen declares with.

const std = @import("std");
const zui_app = @import("zui_app");
const zui_debug = @import("zui_debug");
const zui_profile = @import("zui_profile");
const zui_tracy = @import("zui_tracy");
const shared = @import("shared.zig");
const tour_designs = @import("designs.zig");
const messages_module = @import("messages.zig");

/// What a `Kit` is made for.
pub const Spec = struct {
    Renderer: type,
    /// A font system, such as `zui_truetype.Text`.
    FontSystem: type,
    /// `zui_debug`'s inspector, and its zone timer, which passes each zone
    /// on to Tracy.
    inspector: bool,
    /// The renderer as the tour names it to the user.
    renderer_name: []const u8,
};

/// The `Ui` the tour declares through for `spec`, which screens it offers,
/// and the `Shell` each screen declares with.
pub fn Kit(comptime spec: Spec) type {
    return struct {
        pub const zui = @import("zui");
        pub const zui_widgets = @import("zui_widgets");
        pub const zui_widgets_data = @import("zui_widgets_data");
        pub const zui_widgets_views = @import("zui_widgets_views");
        pub const zui_design = @import("zui_design");
        pub const zui_reflect = @import("zui_reflect");
        pub const zui_async = @import("zui_async");
        pub const zui_motion = @import("zui_motion");
        /// The port model's types: vessels, berths, rules, commands and events.
        pub const port = port_feed.port;
        /// The model as the tour runs it, and what pages see of it.
        pub const port_feed = @import("port_feed.zig");
        pub const PortView = port_feed.PortView;
        pub const Messages = messages_module.Messages;
        pub const Perf = shared.Perf;
        pub const Sources = shared.Sources;
        pub const Screen = shared.Screen;
        pub const Section = shared.Section;
        pub const Settings = shared.Settings;
        pub const Units = shared.Units;
        pub const Stress = shared.Stress;
        pub const DemandedProducer = shared.DemandedProducer;
        pub const Typeface = shared.Typeface;
        pub const Colors = shared.Colors;
        pub const Emphasis = shared.Emphasis;
        pub const Tone = shared.Tone;
        pub const EnvironmentQueue = shared.EnvironmentQueue;
        pub const hueColor = shared.hueColor;

        pub const Renderer = spec.Renderer;
        pub const renderer_name = spec.renderer_name;
        pub const Text = shared.Text(spec.FontSystem, spec.Renderer);
        pub const Fonts = Text.Fonts;
        /// Times each zone for `zui_debug`'s panel, and passes it on to Tracy.
        pub const ZoneTimer = if (spec.inspector) zui_debug.ZoneTimer(zui_tracy.Tracer) else void;
        /// Records each zone into `zui_profile`'s trace when a build asks
        /// for it, and passes it on to the zone timer.
        pub const Tracer = zui_profile.TracerOver(ZoneTimer);

        pub const config = zui_app.contextConfig(Renderer, .{
            .Text = Text,
            .Sources = Sources,
            .features = .{ .semantics = true, .chrome_regions = true, .flex_wrap = true, .Tracer = Tracer },
            .limits = .{
                .max_elements = 16384,
                .max_depth = 128,
                .max_text_bytes = 256 * 1024,
                .max_render_commands = 32768,
                .state_slots = 4096,
                .measure_cache_entries = 8192,
                .string_cache_entries = 4096,
                .exit_ghost_commands = 1024,
            },
        });
        pub const Ui = zui.Context(config);
        pub const Inspector = if (spec.inspector) zui_debug.Inspector(Ui) else void;
        pub const Widgets = zui_widgets.Widgets(Ui, zui_widgets.DesignSkin(Ui));
        pub const TextStyle = Ui.TextStyle;

        pub const draws_frost = config.commands.contains(.backdrop_blur);
        pub const draws_every_corner_shape = config.corner_shapes.eql(.initFull());
        /// Of every card and panel. A renderer that draws only round
        /// corners draws these round and reports it in `Diagnostics`.
        pub const panel_corner_shape: zui.CornerShape = .continuous;
        pub const draws_transforms = config.commands.contains(.transform);
        /// The renderer's materials, which the Harbour map's *Satellite*
        /// sea shows only when they offer the patterns it picks between.
        pub const Material = config.MaterialHandle;
        /// The patterns the renderer's materials offer: its material
        /// handle itself, or the `PatternMaterial` the handle declares.
        pub const PatternMaterial = shared.PatternMaterialOf(Material);
        pub const draws_material_patterns = config.commands.contains(.material) and shared.offersPatterns(PatternMaterial);

        /// `pattern` as the renderer's material handle.
        pub fn materialOfPattern(pattern: PatternMaterial) Material {
            return if (PatternMaterial == Material) pattern else pattern.material();
        }

        /// The screens this renderer draws everything of, in the order
        /// Ctrl+PgDn steps through them.
        pub const offered_screens: []const Screen = offered: {
            var screens: []const Screen = &.{};
            for (std.enums.values(Screen)) |screen| {
                if (offers(screen)) screens = screens ++ .{screen};
            }
            break :offered screens;
        };

        pub fn offers(comptime screen: Screen) bool {
            return switch (screen) {
                .clickable_chaos => draws_transforms,
                else => true,
            };
        }

        /// The rail's rows for these screens, and the id of the list they
        /// are the rows of.
        pub const rail = @import("tour.zig").RailRows(@This());
        pub const rail_screens_id = @import("tour.zig").rail_screens_id;

        /// The screen's place in `offered_screens`.
        pub fn positionOf(screen: Screen) usize {
            return std.mem.indexOfScalar(Screen, offered_screens, screen) orelse 0;
        }

        /// Ctrl+1 to Ctrl+9, then Ctrl+0, reach the first ten screens; the
        /// rest have no digit.
        pub fn shortcutDigit(screen: Screen) ?u8 {
            const position = positionOf(screen);
            return if (position < 10) @intCast((position + 1) % 10) else null;
        }

        pub fn info(screen: Screen) Screen.Info {
            return switch (screen) {
                .dashboard => .{ .section = .operations, .features = &.{ "card", "sparkline", "Task" } },
                .schedule => .{ .section = .operations, .features = &.{ "drag and drop", "dialog", "timeline" } },
                .harbour_map => .{ .section = .operations, .features = &.{ "Gestures", "Effects", "minimap" } },
                .vessels => .{ .section = .operations, .features = &.{ "table", "tabs", "KeyedLoads" } },
                .manifests => .{ .section = .cargo, .features = &.{ "table", "tree", "propertyGrid" } },
                .inspections => .{ .section = .cargo, .features = &.{ "KeyedLoads", "cancellation", "keyboard" } },
                .cargo_flow => .{ .section = .cargo, .features = &.{ "nodeGraph", "drag", "Port commands" } },
                .telemetry => .{ .section = .systems, .features = &.{ "Stream", "Latest", "framesSinceRead" } },
                .incidents => .{ .section = .systems, .features = &.{ "timeline", "replay", "determinism" } },
                .settings => .{ .section = .more, .features = &.{ "navigationList", "groupBox", "labeledRowWith" } },
                .handbook => .{ .section = .more, .features = &.{ "tabs", "breadcrumbs", "card" } },
                .clickable_chaos => .{ .section = .easter_egg, .features = &.{ "Transform", "hit inversion" } },
                .request_berth => .{ .section = .captain, .features = &.{ "datePicker", "numberStepper", "dropZone" } },
                .voyage_plan => .{ .section = .captain, .features = &.{ "calendar", "chart", "colorPicker" } },
            };
        }

        pub const Tokens = zui.design.Tokens(Ui, void);

        /// Every design the tour can be drawn in, zui's default first.
        pub const designs = tour_designs;

        /// The tokens the tour and its widgets are styled from, resolved
        /// again only when the design or the preferences they follow change.
        pub const Appearance = struct {
            tokens: Tokens = .{},
            preferences: ?zui_design.Preferences = null,
            /// Its place in `designs.all`.
            design: usize = 0,
            /// The tour's fonts of each face, which every design is set in.
            typefaces: zui.design.Typefaces = .initFill(null),

            pub fn follow(self: *Appearance, design: usize, preferences: zui_design.Preferences, fonts: Fonts) void {
                if (self.preferences) |current| if (design == self.design and std.meta.eql(current, preferences)) return;
                self.preferences = preferences;
                self.design = design;
                self.typefaces = typefacesOf(fonts);
                _ = zui_design.resolve(designWith(&self.typefaces, design), preferences, &self.tokens);
            }

            pub fn colors(self: *const Appearance) Colors {
                return self.tokens.colors.get(.idle);
            }
        };

        /// What the user chose in Settings over what the system reports:
        /// each preference the system reports is null while it follows the
        /// system's. The density, the corners and the accent are the look's
        /// factors, moved from the chosen design's presets.
        pub const PreferenceChoices = struct {
            /// Its place in `designs.all`; zui's default is the first.
            design: usize = 0,
            theme: ?zui.Environment.Theme = null,
            contrast: ?zui.Environment.Contrast = null,
            text_scale: ?f32 = null,
            /// Sent to the environment too, which core's motion reads.
            reduced_motion: ?bool = null,
            reduced_transparency: ?bool = null,
            accent: ?zui.Color = null,
            density: zui.design.Density = .comfortable,
            color_adjustment: zui_design.ColorAdjustment = .off,
            /// `.coarse` makes every target as large as a finger needs.
            pointer: zui.design.Pointer = .fine,
            corners: zui_design.CornerStep = .as_designed,

            /// These choices as `zui_design` takes them: the chosen
            /// design's presets moved by the density, the corners and the
            /// accent, null where nothing moves them.
            pub fn designChoices(self: PreferenceChoices) zui_design.Choices {
                const presets = designs.all[self.design].design.factors;
                var choices: zui_design.Choices = .{
                    .theme = self.theme,
                    .contrast = self.contrast,
                    .reduced_transparency = self.reduced_transparency,
                    .text_scale = self.text_scale,
                    .reduced_motion = self.reduced_motion,
                    .pointer = self.pointer,
                    .color_adjustment = self.color_adjustment,
                };
                zui_design.choose(&choices, presets, .density, self.density);
                zui_design.choose(&choices, presets, .corner_radius, self.corners.of(presets.corner_radius));
                zui_design.choose(&choices, presets, .accent, self.accent orelse presets.accent);
                if (choices.factors.?.eql(presets)) choices.factors = null;
                return choices;
            }
        };

        /// The text scales the tour's layout still fits.
        pub const text_scale_range: [2]f32 = .{ 0.5, 2 };

        /// The user's `choices` over `environment`, the system's as the
        /// host reported it, the text scale held where the tour's layout
        /// still fits.
        pub fn preferencesOf(environment: *const zui.Environment, choices: PreferenceChoices) zui_design.Preferences {
            var preferences: zui_design.Preferences = .from(environment, choices.designChoices());
            preferences.text_scale = std.math.clamp(preferences.text_scale, text_scale_range[0], text_scale_range[1]);
            return preferences;
        }

        /// The tour's background under `environment`'s preferences, in the
        /// design it starts in, for a renderer to clear to before the tour
        /// has declared a frame.
        pub fn backgroundOf(environment: *const zui.Environment) zui.Color {
            return backgroundWith(environment, .{});
        }

        /// The tour's background under `environment`'s preferences and the
        /// user's `choices`, in the design they choose.
        pub fn backgroundWith(environment: *const zui.Environment, choices: PreferenceChoices) zui.Color {
            var tokens: Tokens = .{};
            _ = zui_design.resolve(designs.all[choices.design].design, preferencesOf(environment, choices), &tokens);
            return tokens.colors.get(.idle).get(.background);
        }

        /// The design at `design` in `designs.all`, setting its text in
        /// `typefaces`, the tour's fonts of each face.
        pub fn designWith(typefaces: *const zui.design.Typefaces, design: usize) zui.design.Design {
            var with_fonts = designs.all[design].design;
            with_fonts.type.typefaces = typefaces;
            return with_fonts;
        }

        /// The tour's `fonts` of each face.
        pub fn typefacesOf(fonts: Fonts) zui.design.Typefaces {
            const mono = fontIndex(fonts.mono);
            return .init(.{
                .application = .{ .fonts = .{
                    .regular = fontIndex(fonts.body),
                    .strong = fontIndex(fonts.bold),
                    .monospace = mono,
                    .italic = fontIndex(fonts.italic),
                    .strong_italic = fontIndex(fonts.bold_italic),
                } },
                .monospace = .{ .fonts = .{ .regular = mono, .strong = mono, .monospace = mono } },
                .comic_neue = .{ .fonts = .{ .regular = fontIndex(fonts.comic_neue), .strong = fontIndex(fonts.comic_neue_bold), .monospace = mono } },
            });
        }

        fn fontIndex(font: Ui.FontId) u32 {
            return switch (@typeInfo(Ui.FontId)) {
                .@"enum" => @intFromEnum(font),
                else => font,
            };
        }

        /// Everything a screen needs besides its own state, rebuilt each
        /// frame from the environment the host last reported and the
        /// tokens resolved for it.
        pub const Shell = struct {
            io: std.Io,
            tokens: *const Tokens,
            colors: Colors,
            /// The preferences the tokens were resolved for.
            preferences: zui_design.Preferences,
            /// The tour's, which the Settings page changes.
            preference_choices: *PreferenceChoices,
            /// What the host last reported, which a choice the user fixed
            /// hides from `ui.environment()`.
            system_environment: *const zui.Environment,
            /// How the port's readouts show their values.
            units: Units,
            /// What the stress scenarios load the Harbour map with.
            stress: Stress,
            widgets: Widgets,
            fonts: Fonts,
            text_scale: f32,
            reduced_motion: bool,
            /// Seconds since the tour started, from the frame record's clock.
            seconds: f64,
            perf: *const Perf,
            /// The port as this frame sees it: its snapshot, its events
            /// and the way to send it commands.
            port: PortView,
            sources: *Sources,
            waker: zui.Waker,
            environment_changes: *EnvironmentQueue,
            requested_screen: *?Screen,
            /// What the page asks of the host's clipboard and file dialogs.
            host_services: *shared.host_services.HostServices,
            /// The tour's messages, in the language this frame shows.
            messages: *Messages,

            /// `appearance` has followed the preferences of this frame.
            pub fn init(messages: *Messages, io: std.Io, seconds: f64, fonts: Fonts, appearance: *const Appearance, preference_choices: *PreferenceChoices, system_environment: *const zui.Environment, units: Units, stress: Stress, perf: *const Perf, port_view: PortView, sources: *Sources, waker: zui.Waker, environment_changes: *EnvironmentQueue, requested_screen: *?Screen, host_services: *shared.host_services.HostServices) Shell {
                const preferences = appearance.preferences orelse preferencesOf(system_environment, preference_choices.*);
                return .{
                    .io = io,
                    .tokens = &appearance.tokens,
                    .colors = appearance.colors(),
                    .preferences = preferences,
                    .preference_choices = preference_choices,
                    .system_environment = system_environment,
                    .units = units,
                    .stress = stress,
                    .widgets = .{ .skin = .{ .tokens = &appearance.tokens } },
                    .fonts = fonts,
                    .text_scale = preferences.text_scale,
                    .reduced_motion = preferences.reduced_motion,
                    .seconds = seconds,
                    .perf = perf,
                    .port = port_view,
                    .sources = sources,
                    .waker = waker,
                    .environment_changes = environment_changes,
                    .requested_screen = requested_screen,
                    .host_services = host_services,
                    .messages = messages,
                };
            }

            /// The message `key` in the language this frame shows.
            ///
            /// ```zig
            /// shell.label(ui, .caption, shell.message(.incidents_none_yet, .{}));
            /// ```
            pub fn message(self: *const Shell, comptime key: Messages.Key, arguments: anytype) []const u8 {
                return self.messages.text(key, arguments);
            }

            /// The labels of `Enum`'s tags for `tabs`, `segmented`,
            /// `radioGroup` and `dropdownEnum` in the language this frame
            /// shows: each the message `prefix`, the tag's name with `-`
            /// as `_`, and `suffix`.
            ///
            /// ```zig
            /// _ = widgets.tabs(ui, tabs_id, &page.tab, .{ .labels = shell.tagLabels(Tab, "schedule_tab_", "") });
            /// ```
            pub fn tagLabels(self: *const Shell, comptime Enum: type, comptime prefix: []const u8, comptime suffix: []const u8) zui_widgets.TagLabels(Enum) {
                var labels: zui_widgets.TagLabels(Enum) = undefined;
                inline for (@typeInfo(Enum).@"enum".fields) |tag| {
                    const key = @field(Messages.Key, prefix ++ underscored(tag.name) ++ suffix);
                    @field(labels, tag.name) = messages_module.plainText(self.messages, key);
                }
                return labels;
            }

            fn underscored(comptime name: []const u8) []const u8 {
                var bytes: [name.len]u8 = name[0..name.len].*;
                std.mem.replaceScalar(u8, &bytes, '-', '_');
                const result = bytes;
                return &result;
            }

            pub fn font(self: *const Shell, typeface: Typeface) Ui.FontId {
                return switch (typeface) {
                    inline else => |named| @field(self.fonts, @tagName(named)),
                };
            }

            pub fn style(self: *const Shell, tone: Tone, color: zui.Color) TextStyle {
                return .{
                    .size = tone.size() * self.text_scale,
                    .color = color,
                    .font = switch (tone) {
                        .hero, .title, .heading => self.fonts.bold,
                        .body, .caption, .tiny => self.fonts.body,
                    },
                    .letter_spacing = 0,
                };
            }

            pub fn defaultColor(self: *const Shell, tone: Tone) zui.Color {
                return switch (tone) {
                    .caption, .tiny => self.colors.get(.on_surface_muted),
                    else => self.colors.get(.on_surface),
                };
            }

            pub fn label(self: *const Shell, ui: *Ui, tone: Tone, content: []const u8) void {
                ui.text(content, self.style(tone, self.defaultColor(tone)));
            }

            pub fn labelColored(self: *const Shell, ui: *Ui, tone: Tone, color: zui.Color, content: []const u8) void {
                ui.text(content, self.style(tone, color));
            }

            /// The formatted text is copied by `ui.text`, so the stack buffer may die here.
            pub fn print(self: *const Shell, ui: *Ui, tone: Tone, comptime format: []const u8, arguments: anytype) void {
                self.printColored(ui, tone, self.defaultColor(tone), format, arguments);
            }

            pub fn printColored(self: *const Shell, ui: *Ui, tone: Tone, color: zui.Color, comptime format: []const u8, arguments: anytype) void {
                var buffer: [512]u8 = undefined;
                ui.text(std.fmt.bufPrint(&buffer, format, arguments) catch format, self.style(tone, color));
            }

            /// Opens a titled panel; declare its contents, then `ui.close()`.
            pub fn openCard(self: *const Shell, ui: *Ui, title: []const u8, sizing: zui.Sizing2) void {
                self.openCardWith(ui, .{ .layout = .{ .sizing = sizing } }, title);
            }

            /// `openCard` that scrolls its contents vertically when the
            /// window is too short, instead of making the whole screen taller.
            pub fn openScrollingCard(self: *const Shell, ui: *Ui, id: zui.Id, title: []const u8, sizing: zui.Sizing2) void {
                self.openCardWith(ui, .{ .id = id, .layout = .{ .sizing = sizing }, .scroll = .{} }, title);
            }

            fn openCardWith(self: *const Shell, ui: *Ui, element: Ui.Element, title: []const u8) void {
                var card = element;
                card.layout = .{ .direction = .top_to_bottom, .sizing = element.layout.?.sizing, .padding = .all(16), .child_gap = 10 };
                card.decoration = .{ .background = self.colors.get(.surface), .border = .{ .color = self.colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = panel_corner_shape };
                ui.open(card);
                if (title.len != 0) self.label(ui, .heading, title);
            }

            /// Shows `screen` from the next frame on.
            pub fn requestScreen(self: *const Shell, screen: Screen) void {
                self.requested_screen.* = screen;
            }

            pub fn chip(self: *const Shell, ui: *Ui, content: []const u8, emphasis: Emphasis) void {
                ui.open(.{
                    .layout = .{ .padding = .symmetric(8, 3) },
                    .decoration = .{ .background = emphasis.container(self.colors), .border = .{ .color = emphasis.fill(self.colors), .widths = .all(1) }, .corner_radius = .all(10) },
                });
                self.labelColored(ui, .caption, emphasis.onContainer(self.colors), content);
                ui.close();
            }

            /// A labeled slider with its value printed in `format` beside it.
            pub fn sliderRow(self: *const Shell, ui: *Ui, id: zui.Id, name: []const u8, value: *f32, minimum: f64, maximum: f64, step: f64, comptime format: []const u8) void {
                self.widgets.labeledRow(ui, name);
                defer ui.close();
                _ = self.widgets.slider(ui, id, value, .{ .min = minimum, .max = maximum, .step = step });
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(40) }, .child_alignment = .{ .x = .end } } });
                self.print(ui, .caption, format, .{value.*});
                ui.close();
            }

            pub fn spacer(_: *const Shell, ui: *Ui) void {
                ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .grow } } });
            }

            pub fn divider(self: *const Shell, ui: *Ui) void {
                ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(1) } }, .decoration = .{ .background = self.colors.get(.outline_muted) } });
            }

            pub fn meter(self: *const Shell, ui: *Ui, fraction: f32, color: zui.Color, height: f32) void {
                const clamped = std.math.clamp(fraction, 0, 1);
                ui.open(.{
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(height) } },
                    .decoration = .{ .background = self.colors.get(.surface_sunken), .corner_radius = .all(height / 2) },
                });
                if (clamped > 0) ui.box(.{
                    .layout = .{ .sizing = .{ .width = .percent(clamped), .height = .grow } },
                    .decoration = .{ .background = color, .corner_radius = .all(height / 2) },
                });
                ui.close();
            }

            /// Asks the next frame for an environment change, as an OS
            /// would report one; the tokens follow it.
            pub fn changeEnvironment(self: *const Shell, change: zui.EnvironmentChange) void {
                self.environment_changes.push(change);
            }

            /// 0 under reduced motion, so animations hold still.
            pub fn motionSeconds(self: *const Shell) f32 {
                return if (self.reduced_motion) 0 else @floatCast(self.seconds);
            }
        };
    };
}
