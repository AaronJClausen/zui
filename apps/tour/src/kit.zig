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
    /// `zui_debug`'s inspector and its zone timer.
    inspector: bool,
    /// The renderer as the tour names it to the user.
    renderer_name: []const u8,
};

/// The `Ui` the tour declares through for `spec`, the screens it offers, and
/// the `Shell` each screen declares with.
pub fn Kit(comptime spec: Spec) type {
    return struct {
        pub const zui = @import("zui");
        pub const zui_widgets = @import("zui_widgets");
        pub const zui_widgets_data = @import("zui_widgets_data");
        pub const zui_widgets_views = @import("zui_widgets_views");
        pub const zui_design = @import("zui_design");
        pub const zui_appearance = @import("zui_appearance");
        pub const zui_reflect = @import("zui_reflect");
        pub const zui_async = @import("zui_async");
        pub const zui_motion = @import("zui_motion");
        pub const zui_icons = @import("zui_icons");
        pub const port = port_feed.port;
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
        pub const ZoneTimer = if (spec.inspector) zui_debug.ZoneTimer(zui_tracy.Tracer) else void;
        pub const Tracer = zui_profile.TracerOver(ZoneTimer);

        pub const config = zui_app.contextConfig(Renderer, .{
            .Text = Text,
            .Sources = Sources,
            .features = .{ .semantics = true, .chrome_regions = true, .flex_wrap = true, .nested_corners = true, .Tracer = Tracer },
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
        /// Of every card and panel.
        pub const panel_corner_shape: zui.CornerShape = .continuous;
        pub const draws_transforms = config.commands.contains(.transform);
        pub const Material = config.MaterialHandle;
        pub const PatternMaterial = shared.PatternMaterialOf(Material);
        pub const draws_material_patterns = config.commands.contains(.material) and shared.offersPatterns(PatternMaterial);

        pub fn materialOfPattern(pattern: PatternMaterial) Material {
            return if (PatternMaterial == Material) pattern else pattern.material();
        }

        /// The screens this renderer draws everything of, in `--cycle` order,
        /// the easter egg included.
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

        pub const rail = @import("tour.zig").RailRows(@This());
        pub const rail_screens_id = @import("tour.zig").rail_screens_id;

        pub fn positionOf(screen: Screen) usize {
            return std.mem.indexOfScalar(Screen, offered_screens, screen) orelse 0;
        }

        /// The digit of the Ctrl+digit chord that reaches `screen`: 1 to 9,
        /// then 0, for the first ten.
        pub fn shortcutDigit(screen: Screen) ?u8 {
            const position = positionOf(screen);
            return if (position < 10) @intCast((position + 1) % 10) else null;
        }

        pub fn info(screen: Screen) Screen.Info {
            return switch (screen) {
                .dashboard => .{ .section = .operations },
                .schedule => .{ .section = .operations },
                .harbour_map => .{ .section = .operations },
                .vessels => .{ .section = .operations },
                .manifests => .{ .section = .cargo },
                .inspections => .{ .section = .cargo },
                .cargo_flow => .{ .section = .cargo },
                .telemetry => .{ .section = .systems },
                .incidents => .{ .section = .systems },
                .settings => .{ .section = .more },
                .handbook => .{ .section = .more },
                .clickable_chaos => .{ .section = .easter_egg },
                .request_berth => .{ .section = .captain },
                .voyage_plan => .{ .section = .captain },
            };
        }

        pub const Tokens = zui.design.Tokens(Ui, void);

        pub const designs = tour_designs;

        pub const AppearanceState = zui_appearance.State(Tokens);

        pub const appearance_offered: AppearanceState = .{ .designs = designs.all_designs, .design_labels = designs.labels };

        /// The text scales the tour's layout fits.
        pub const text_scale_range: [2]f32 = .{ 0.5, 2 };

        pub fn fittedEnvironment(environment: *const zui.Environment) zui.Environment {
            var fitted = environment.*;
            fitted.text_scale = std.math.clamp(fitted.text_scale, text_scale_range[0], text_scale_range[1]);
            return fitted;
        }

        /// The background a renderer clears to before the tour declares its
        /// first frame.
        pub fn backgroundOf(environment: *const zui.Environment) zui.Color {
            var tokens: Tokens = .{};
            _ = zui_design.resolve(designs.all[0].design, .from(&fittedEnvironment(environment), .{}), &tokens);
            return tokens.colors.get(.idle).get(.background);
        }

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

        pub const DesignsWithIcons = [designs.all.len]zui.design.Design;
        pub const DesignsWithIconsByTheme = std.EnumArray(zui.Environment.Theme, DesignsWithIcons);

        /// Each set of offered designs the tour may show, drawing its icons in
        /// the tour's icon font.
        pub const DesignSets = struct {
            opaque_window: DesignsWithIcons,
            on_material: DesignsWithIconsByTheme,
            on_tinted_material: DesignsWithIconsByTheme,
        };

        pub fn designSetsIn(fonts: Fonts) DesignSets {
            return .{
                .opaque_window = withIcons(designs.all_designs, fonts),
                .on_material = .init(.{
                    .light = withIcons(designs.all_designs_on_material.get(.light), fonts),
                    .dark = withIcons(designs.all_designs_on_material.get(.dark), fonts),
                }),
                .on_tinted_material = .init(.{
                    .light = withIcons(designs.all_designs_on_tinted_material.get(.light), fonts),
                    .dark = withIcons(designs.all_designs_on_tinted_material.get(.dark), fonts),
                }),
            };
        }

        fn withIcons(offered: []const zui.design.Design, fonts: Fonts) DesignsWithIcons {
            var drawn_with_icons: DesignsWithIcons = undefined;
            for (offered, &drawn_with_icons) |design, *with_icons| {
                with_icons.* = design;
                with_icons.icons = zui_icons.tabler;
                with_icons.type.fonts.icons = fontIndex(fonts.tabler_icons);
            }
            return drawn_with_icons;
        }

        fn fontIndex(font: Ui.FontId) u32 {
            return switch (@typeInfo(Ui.FontId)) {
                .@"enum" => @intFromEnum(font),
                else => font,
            };
        }

        /// Everything a screen needs besides its own state, rebuilt each frame.
        pub const Shell = struct {
            io: std.Io,
            tokens: *const Tokens,
            colors: Colors,
            preferences: zui_design.Preferences,
            appearance: *AppearanceState,
            units: Units,
            stress: Stress,
            widgets: Widgets,
            fonts: Fonts,
            text_scale: f32,
            /// Loops hold still: the user's degree of reduced motion drops
            /// slow motion.
            reduced_motion: bool,
            /// Since the tour started, by the frame record's clock.
            seconds: f64,
            perf: *const Perf,
            port: PortView,
            sources: *Sources,
            waker: zui.Waker,
            environment_changes: *EnvironmentQueue,
            requested_screen: *?Screen,
            host_services: *shared.host_services.HostServices,
            messages: *Messages,

            /// `appearance` must have followed this frame's environment.
            pub fn init(messages: *Messages, io: std.Io, seconds: f64, fonts: Fonts, appearance: *AppearanceState, units: Units, stress: Stress, perf: *const Perf, port_view: PortView, sources: *Sources, waker: zui.Waker, environment_changes: *EnvironmentQueue, requested_screen: *?Screen, host_services: *shared.host_services.HostServices, on_system_material: bool) Shell {
                const preferences = appearance.preferences.?;
                return .{
                    .io = io,
                    .tokens = &appearance.tokens,
                    .colors = appearance.tokens.colors.get(.idle),
                    .preferences = preferences,
                    .appearance = appearance,
                    .units = units,
                    .stress = stress,
                    .widgets = .{ .skin = .{ .tokens = &appearance.tokens, .on_window_material = on_system_material } },
                    .fonts = fonts,
                    .text_scale = preferences.text_scale,
                    .reduced_motion = preferences.reduced_motion.drops(.slow),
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

            /// What the root paints behind the whole window.
            pub fn windowBackground(self: *const Shell) zui.Color {
                return self.colors.get(if (self.widgets.skin.on_window_material) .surface_chrome else .background);
            }

            /// A bar of the window's chrome, with a line along `edges`, or bare
            /// on the system's material, where the bars and the page are one
            /// surface.
            pub fn barDecoration(self: *const Shell, edges: zui.Edges) ?Ui.Decoration {
                if (self.widgets.skin.on_window_material) return null;
                return .{ .background = self.colors.get(.surface_chrome), .border = .{ .color = self.colors.get(.outline_muted), .widths = edges } };
            }

            pub fn cardSurface(self: *const Shell) zui.Color {
                return self.widgets.skin.cardSurface(.surface);
            }

            /// The message `key` in this frame's language.
            ///
            /// ```zig
            /// shell.label(ui, .caption, shell.message(.incidents_none_yet, .{}));
            /// ```
            pub fn message(self: *const Shell, comptime key: Messages.Key, arguments: anytype) []const u8 {
                return self.messages.text(key, arguments);
            }

            /// Labels of `Enum`'s tags, each the message
            /// `prefix ++ tag ++ suffix` with `-` as `_`.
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

            pub fn print(self: *const Shell, ui: *Ui, tone: Tone, comptime format: []const u8, arguments: anytype) void {
                self.printColored(ui, tone, self.defaultColor(tone), format, arguments);
            }

            pub fn printColored(self: *const Shell, ui: *Ui, tone: Tone, color: zui.Color, comptime format: []const u8, arguments: anytype) void {
                var buffer: [printed_text_capacity]u8 = undefined;
                // copied by `ui.text`, so the stack buffer may die
                ui.text(printFitting(&buffer, format, arguments), self.style(tone, color));
            }

            /// A line whose ink lies in the middle of the box that centers it.
            pub fn labelCentered(self: *const Shell, ui: *Ui, tone: Tone, color: zui.Color, content: []const u8) void {
                zui_widgets.centeredText(ui, content, self.style(tone, color), .both);
            }

            pub fn printCentered(self: *const Shell, ui: *Ui, tone: Tone, color: zui.Color, comptime format: []const u8, arguments: anytype) void {
                var buffer: [printed_text_capacity]u8 = undefined;
                self.labelCentered(ui, tone, color, printFitting(&buffer, format, arguments));
            }

            /// Text for a row of mixed sizes that centers its children: each
            /// line stands on the baseline of the row's largest text, one in
            /// the style of the widgets' `lead`.
            ///
            /// ```zig
            /// const row = shell.beside(ui, .readout);
            /// row.label(ui, .caption, "wind to");
            /// widgets.readout(ui, wind_id, .{ .widest = "888", .unit = "kn" }, "{d}", .{knots});
            /// ```
            pub fn beside(self: *const Shell, ui: *const Ui, lead: zui_widgets.Part) RowText {
                return .{ .shell = self, .lead = self.widgets.style(ui, lead, .idle).text };
            }

            /// As `beside`, for a row whose largest text is the tour's own.
            ///
            /// ```zig
            /// const row = shell.besideTone(.heading);
            /// row.label(ui, .heading, title);
            /// row.label(ui, .caption, tagline);
            /// ```
            pub fn besideTone(self: *const Shell, lead: Tone) RowText {
                return .{ .shell = self, .lead = self.style(lead, self.defaultColor(lead)) };
            }

            pub const RowText = struct {
                shell: *const Shell,
                lead: TextStyle,

                pub fn label(row: RowText, ui: *Ui, tone: Tone, content: []const u8) void {
                    row.labelColored(ui, tone, row.shell.defaultColor(tone), content);
                }

                pub fn labelColored(row: RowText, ui: *Ui, tone: Tone, color: zui.Color, content: []const u8) void {
                    zui_widgets.textOnBaseline(ui, content, row.shell.style(tone, color), row.lead);
                }

                pub fn print(row: RowText, ui: *Ui, tone: Tone, comptime format: []const u8, arguments: anytype) void {
                    var buffer: [printed_text_capacity]u8 = undefined;
                    row.label(ui, tone, printFitting(&buffer, format, arguments));
                }
            };

            pub const printed_text_capacity = 512;

            /// Formatted texts cut to fit `printed_text_capacity` since the tour started.
            pub fn printedTextCuts() u32 {
                return printed_text_cuts.load(.monotonic);
            }

            var printed_text_cuts: std.atomic.Value(u32) = .init(0);

            /// The formatted text, or its whole characters that fit `buffer`, counted in `printedTextCuts`.
            pub fn printFitting(buffer: []u8, comptime format: []const u8, arguments: anytype) []const u8 {
                var writer: std.Io.Writer = .fixed(buffer);
                writer.print(format, arguments) catch {
                    _ = printed_text_cuts.fetchAdd(1, .monotonic);
                    return buffer[0..wholeCharactersEnd(writer.buffered())];
                };
                return writer.buffered();
            }

            fn wholeCharactersEnd(bytes: []const u8) usize {
                var lead = bytes.len;
                while (lead > 0 and bytes.len - lead < 3 and bytes[lead - 1] & 0xC0 == 0x80) lead -= 1;
                if (lead == 0) return bytes.len;
                const sequence_length = std.unicode.utf8ByteSequenceLength(bytes[lead - 1]) catch return bytes.len;
                return if (lead - 1 + sequence_length > bytes.len) lead - 1 else bytes.len;
            }

            /// Declare its contents, then `ui.close()`.
            pub fn openCard(self: *const Shell, ui: *Ui, title: []const u8, sizing: zui.Sizing2) void {
                self.openCardLaidOut(ui, title, sizing, card_content);
            }

            /// `openCard` for one at the edge of what scrolls, whose controls keep
            /// clear of the scrollbar's strip.
            pub fn openCardBesideBar(self: *const Shell, ui: *Ui, title: []const u8, sizing: zui.Sizing2) void {
                self.openCardLaidOut(ui, title, sizing, self.cardClearOfStrip(ui));
            }

            fn openCardLaidOut(self: *const Shell, ui: *Ui, title: []const u8, sizing: zui.Sizing2, content: zui.Layout) void {
                var layout = content;
                layout.sizing = sizing;
                ui.open(.{ .layout = layout, .decoration = self.cardDecoration() });
                if (title.len != 0) self.label(ui, .heading, title);
            }

            /// Declare its contents, then call `end` on what it returns.
            pub fn scrollingCard(self: *const Shell, ui: *Ui, id: zui.Id, title: []const u8, sizing: zui.Sizing2) ScrollPane {
                const pane = self.scrollPane(ui, .{ .id = id, .scroll = .{}, .layout = .{ .sizing = sizing }, .decoration = self.cardDecoration() }, self.cardClearOfStrip(ui));
                if (title.len != 0) self.label(ui, .heading, title);
                return pane;
            }

            const card_content: zui.Layout = .{ .direction = .top_to_bottom, .padding = .all(16), .child_gap = 10 };

            fn cardClearOfStrip(self: *const Shell, ui: *Ui) zui.Layout {
                var layout = card_content;
                layout.padding.right = @max(layout.padding.right, self.scrollStripRoom(ui));
                return layout;
            }

            fn cardDecoration(self: *const Shell) Ui.Decoration {
                return .{ .background = self.cardSurface(), .border = .{ .color = self.colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = panel_corner_shape };
            }

            /// Opens `view`, which scrolls what is declared until `end` is
            /// called, with a bar on each of its axes. The content, laid out as
            /// `content`, fills the view where it is smaller.
            ///
            /// ```zig
            /// const list = shell.scrollPane(ui, .{ .id = list_id, .scroll = .{}, .layout = .{ .sizing = .grow_both } }, .{ .direction = .top_to_bottom });
            /// defer list.end(ui);
            /// ```
            pub fn scrollPane(self: *const Shell, ui: *Ui, view: Ui.Element, content: zui.Layout) ScrollPane {
                // Across the view's direction the content may narrow to it, where
                // along it zui keeps a scrolled child at its full size.
                var scrolled = view;
                scrolled.layout.?.direction = .top_to_bottom;
                var filling = content;
                filling.sizing = .grow_both;
                // Otherwise one long word widens every row, past where the view
                // is cut off.
                if (!view.scroll.?.horizontal) filling.sizing.width.max = view.layout.?.sizing.width.max;
                ui.open(scrolled);
                ui.open(.{ .id = ScrollPane.contentId(view.id), .layout = filling });
                return .{ .widgets = self.widgets, .id = view.id, .scroll = view.scroll.? };
            }

            pub const ScrollPane = struct {
                widgets: Widgets,
                id: zui.Id,
                scroll: zui.Scroll,

                pub fn contentId(id: zui.Id) zui.Id {
                    return id.child("content");
                }

                pub fn end(pane: ScrollPane, ui: *Ui) void {
                    ui.close();
                    if (pane.scroll.horizontal) pane.widgets.scrollbar(ui, pane.id, contentId(pane.id), .x, .{});
                    if (pane.scroll.vertical) pane.widgets.scrollbar(ui, pane.id, contentId(pane.id), .y, .{});
                    ui.close();
                }
            };

            /// The room beneath `content_id` for the strip of the bar along the
            /// bottom of `view_id`: none unless it scrolled sideways last frame.
            pub fn sidewaysStripRoom(self: *const Shell, ui: *Ui, view_id: zui.Id, content_id: zui.Id) f32 {
                const view = ui.rectOf(view_id) orelse return 0;
                const content = ui.rectOf(content_id) orelse return 0;
                return if (content.width - view.width >= 0.5) self.scrollStripRoom(ui) else 0;
            }

            /// How far a scrollbar's strip takes the pointer in from the edge,
            /// which a small control keeps clear of.
            pub fn scrollStripRoom(self: *const Shell, ui: *Ui) f32 {
                return self.widgets.style(ui, .scroll_track, .idle).size[0];
            }

            pub fn requestScreen(self: *const Shell, screen: Screen) void {
                self.requested_screen.* = screen;
            }

            pub fn chip(self: *const Shell, ui: *Ui, content: []const u8, emphasis: Emphasis) void {
                ui.open(.{
                    .layout = .{ .padding = .symmetric(8, 3) },
                    .decoration = .{ .background = emphasis.container(self.colors), .border = .{ .color = emphasis.fill(self.colors), .widths = .all(1) }, .corner_radius = .all(10) },
                });
                self.labelCentered(ui, .caption, emphasis.onContainer(self.colors), content);
                ui.close();
            }

            pub fn sliderRow(self: *const Shell, ui: *Ui, id: zui.Id, name: []const u8, value: *f32, minimum: f64, maximum: f64, step: f64, comptime format: []const u8) void {
                self.widgets.labeledRow(ui, name);
                defer ui.close();
                _ = self.widgets.slider(ui, id, value, .{ .min = minimum, .max = maximum, .step = step });
                ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(40) }, .child_alignment = .{ .x = .end } } });
                self.beside(ui, .row_label).print(ui, .caption, format, .{value.*});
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

            pub fn changeEnvironment(self: *const Shell, change: zui.EnvironmentChange) void {
                self.environment_changes.push(change);
            }

            /// 0 under reduced motion.
            pub fn motionSeconds(self: *const Shell) f32 {
                return if (self.reduced_motion) 0 else @floatCast(self.seconds);
            }
        };
    };
}
