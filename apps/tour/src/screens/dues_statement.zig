const std = @import("std");
const zui = @import("zui");
const messages_module = @import("../messages.zig");

const Key = messages_module.Messages.Key;

const Density = enum { comfortable, compact };

/// What one view of the statement is declared under: the settings a ship's
/// master might keep, which are not the harbourmaster's. A null theme or
/// contrast follows the environment's.
const View = struct {
    name: Key,
    parameter: []const u8,
    theme: ?zui.Environment.Theme = null,
    contrast: ?f32 = null,
    text_factor: f32 = 1,
    mirrored: bool = false,
    density: Density = .comfortable,
};

const views = [_]View{
    .{ .name = .dues_view_dark, .parameter = ".theme = .dark", .theme = .dark },
    .{ .name = .dues_view_light, .parameter = ".theme = .light", .theme = .light },
    .{ .name = .dues_view_high_contrast, .parameter = ".contrast = 1", .contrast = 1 },
    .{ .name = .dues_view_large_text, .parameter = ".text_factor = 1.5", .text_factor = 1.5 },
    .{ .name = .dues_view_right_to_left, .parameter = ".mirrored = true", .mirrored = true },
    .{ .name = .dues_view_compact, .parameter = ".density = .compact", .density = .compact, .text_factor = 0.9 },
};

/// The six views of one statement, as many as the master's settings
/// differ from the harbourmaster's in.
pub const view_count = views.len;
const columns = 3;

/// A view's panel, which scrolls its statement.
pub fn viewId(index: usize) zui.Id {
    return .indexed("dues.view", index);
}

/// The button that settles the statement, in the view at `index`, or
/// undoes the settlement once it is settled.
pub fn settleId(index: usize) zui.Id {
    return .indexed("dues.settle", index);
}

/// What a vessel's call is charged, from her size and the services she takes.
pub const Call = struct {
    name: []const u8,
    length_metres: u16,
    tugs: u8,
    reefer_units: u16,
};

const Charge = struct { name: Key, pence: u32 };
const most_charges = 5;
const port_dues_pence_per_metre = 3_450;
const pilotage_pence = 68_000;
const towage_pence_per_tug = 112_500;
const berth_hire_pence_per_metre = 1_820;
const reefer_power_pence_per_unit = 960;

/// Port dues by her length, pilotage, towage by her tugs, berth hire, and
/// the reefers' shore power when she carries any.
fn chargesOf(call: Call, room: *[most_charges]Charge) []const Charge {
    var count: usize = 0;
    room[count] = .{ .name = .dues_charge_port_dues, .pence = @as(u32, call.length_metres) * port_dues_pence_per_metre };
    count += 1;
    room[count] = .{ .name = .dues_charge_pilotage, .pence = pilotage_pence };
    count += 1;
    if (call.tugs != 0) {
        room[count] = .{ .name = .dues_charge_towage, .pence = @as(u32, call.tugs) * towage_pence_per_tug };
        count += 1;
    }
    room[count] = .{ .name = .dues_charge_berth_hire, .pence = @as(u32, call.length_metres) * berth_hire_pence_per_metre };
    count += 1;
    if (call.reefer_units != 0) {
        room[count] = .{ .name = .dues_charge_reefer_power, .pence = @as(u32, call.reefer_units) * reefer_power_pence_per_unit };
        count += 1;
    }
    return room[0..count];
}

fn totalOf(charges: []const Charge) u32 {
    var total: u32 = 0;
    for (charges) |charge| total += charge.pence;
    return total;
}

pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    const Tone = kit.Tone;
    const Widgets = kit.Widgets;
    return struct {
        /// One port dues statement, declared by one function under six
        /// sets of a master's settings at once, all reading the same state:
        /// settled in one view, it is settled in every view.
        pub const DuesStatement = struct {
            settled: bool = false,
            from_account: bool = true,
            copy_to_agent: bool = false,
            /// Each view's widgets' tokens, for its theme, contrast, text
            /// size and density.
            view_tokens: [views.len]ViewTokens = @splat(.{}),

            pub fn declare(self: *DuesStatement, ui: *Ui, shell: *const Shell, call: Call) void {
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    defer ui.close();
                    shell.labelColored(ui, .caption, shell.colors.get(.on_surface_muted), shell.message(.dues_introduction, .{}));
                }
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .child_gap = 12 } });
                defer ui.close();
                var index: usize = 0;
                while (index < views.len) : (index += columns) {
                    ui.open(.{ .layout = .{ .sizing = .grow_both, .child_gap = 12 } });
                    defer ui.close();
                    for (views[index..@min(index + columns, views.len)], index..) |view, view_index| {
                        self.viewPanel(ui, shell, call, view, view_index);
                    }
                }
            }

            fn viewPanel(self: *DuesStatement, ui: *Ui, shell: *const Shell, call: Call, view: View, view_index: usize) void {
                const colors = shell.colors;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow_equal, .height = .grow }, .child_gap = 6 } });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = 8, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    shell.label(ui, .body, messages_module.plainText(shell.messages, view.name));
                    shell.spacer(ui);
                    ui.text(view.parameter, .{ .font = shell.fonts.mono, .size = 12 * shell.text_scale, .color = colors.get(.on_surface_muted), .wrap = .none });
                }
                const look: Look = .of(view, shell, &self.view_tokens[view_index]);
                ui.open(.{
                    .id = viewId(view_index),
                    .layout = .{ .direction = .top_to_bottom, .sizing = .grow_both, .padding = .all(look.gap), .mirrored = if (view.mirrored) .yes else .inherit },
                    .decoration = .{ .background = look.colors.get(.background), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8) },
                    .scroll = .{},
                });
                defer ui.close();
                self.statement(ui, shell, look, call, view_index);
            }

            /// The one declaration every view shares.
            fn statement(self: *DuesStatement, ui: *Ui, shell: *const Shell, look: Look, call: Call, view_index: usize) void {
                const colors = look.colors;
                var room: [most_charges]Charge = undefined;
                const charges = chargesOf(call, &room);
                const total = totalOf(charges);
                ui.open(.{
                    .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .padding = .all(look.padding), .child_gap = look.gap },
                    .decoration = .{ .background = colors.get(.surface), .border = .{ .color = colors.get(.outline_muted), .widths = .all(1) }, .corner_radius = .all(8) },
                });
                defer ui.close();
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = look.gap, .child_alignment = .{ .y = .center } } });
                    defer ui.close();
                    look.label(ui, .heading, colors.get(.on_surface), shell.message(.dues_title, .{}));
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    look.pill(ui, if (self.settled) shell.message(.dues_settled, .{}) else shell.message(.dues_due_on_sailing, .{}), if (self.settled) .success else .warning);
                }
                look.label(ui, .caption, colors.get(.on_surface_muted), call.name);
                for (charges) |charge| {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = look.gap } });
                    defer ui.close();
                    look.label(ui, .caption, colors.get(.on_surface_muted), messages_module.plainText(shell.messages, charge.name));
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    look.amount(ui, .caption, colors.get(.on_surface), charge.pence);
                }
                ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(1) } }, .decoration = .{ .background = colors.get(.outline_muted) } });
                {
                    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow }, .child_gap = look.gap } });
                    defer ui.close();
                    look.label(ui, .body, colors.get(.on_surface), shell.message(.dues_total, .{}));
                    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                    look.amount(ui, .body, colors.get(.on_surface), total);
                }
                {
                    const row_growth = look.toggleRowHeight() - look.toggleTrackHeight();
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow }, .child_gap = @max(0, look.gap - row_growth) } });
                    defer ui.close();
                    look.toggle(ui, .indexed("dues.account", view_index), shell.message(.dues_from_account, .{}), &self.from_account);
                    look.toggle(ui, .indexed("dues.agent", view_index), shell.message(.dues_copy_to_agent, .{}), &self.copy_to_agent);
                }
                const widgets = look.widgets();
                var amount_bytes: [32]u8 = undefined;
                const action = if (self.settled) shell.message(.dues_undo_settlement, .{}) else shell.message(.dues_settle, .{ .amount = messages_module.textOf(Money{ .pence = total }, &amount_bytes) });
                if (widgets.button(ui, settleId(view_index), action, .{ .width = .grow })) self.settled = !self.settled;
            }
        };

        /// Everything a view's declaration reads besides the shared state.
        /// A view's tokens, resolved again only when the design chosen or
        /// the view's preferences change.
        const ViewTokens = struct {
            tokens: kit.Tokens = .{},
            preferences: ?kit.zui_design.Preferences = null,
            design: usize = 0,

            fn follow(view_tokens: *ViewTokens, appearance: *const kit.AppearanceState, preferences: kit.zui_design.Preferences) void {
                const design = appearance.designIndex();
                if (view_tokens.preferences) |current| if (design == view_tokens.design and std.meta.eql(current, preferences)) return;
                view_tokens.preferences = preferences;
                view_tokens.design = design;
                var resolved_design = appearance.designs[design];
                if (appearance.typefaces) |typefaces| resolved_design.type.typefaces = typefaces;
                _ = kit.zui_design.resolve(resolved_design, preferences, &view_tokens.tokens);
            }
        };

        const Look = struct {
            colors: kit.Colors,
            text_scale: f32,
            padding: f32,
            gap: f32,
            control_height: f32,
            fonts: kit.Fonts,
            tokens: *const kit.Tokens,

            fn of(view: View, shell: *const Shell, view_tokens: *ViewTokens) Look {
                const compact = view.density == .compact;
                const text_scale = shell.text_scale * view.text_factor;
                var preferences = shell.preferences;
                if (view.theme) |theme| {
                    preferences.theme = theme;
                    preferences.page = null;
                }
                if (view.contrast) |contrast| preferences.contrast = contrast;
                preferences.text_scale = text_scale;
                if (compact) {
                    var factors = shell.appearance.factors();
                    factors.spacing = .compact;
                    preferences.factors = factors;
                }
                view_tokens.follow(shell.appearance, preferences);
                return .{
                    .tokens = &view_tokens.tokens,
                    .colors = view_tokens.tokens.colors.get(.idle),
                    .text_scale = text_scale,
                    .padding = if (compact) 8 else 14,
                    .gap = if (compact) 4 else 8,
                    .control_height = @round(@as(f32, if (compact) 24 else 30) * text_scale),
                    .fonts = shell.fonts,
                };
            }

            fn style(look: Look, tone: Tone, color: zui.Color) Ui.TextStyle {
                return .{
                    .size = tone.size() * look.text_scale,
                    .color = color,
                    .font = switch (tone) {
                        .hero, .title, .heading => look.fonts.bold,
                        .body, .caption, .tiny => look.fonts.body,
                    },
                };
            }

            fn label(look: Look, ui: *Ui, tone: Tone, color: zui.Color, content: []const u8) void {
                ui.text(content, look.style(tone, color));
            }

            fn amount(look: Look, ui: *Ui, tone: Tone, color: zui.Color, pence: u32) void {
                var buffer: [32]u8 = undefined;
                var styled = look.style(tone, color);
                styled.wrap = .none;
                ui.text(std.fmt.bufPrint(&buffer, "{f}", .{Money{ .pence = pence }}) catch "", styled);
            }

            fn pill(look: Look, ui: *Ui, content: []const u8, emphasis: kit.Emphasis) void {
                ui.open(.{
                    .layout = .{ .padding = .symmetric(8, 2) },
                    .decoration = .{ .background = emphasis.container(look.colors), .corner_radius = .all(9) },
                });
                var styled = look.style(.tiny, emphasis.onContainer(look.colors));
                styled.wrap = .none;
                ui.text(content, styled);
                ui.close();
            }

            fn toggleTrackHeight(look: Look) f32 {
                return @round(look.control_height * 0.6);
            }

            /// A toggle's row is at least the target floor tall, however
            /// small its track; its gap to the next toggle gives back
            /// what it grew.
            fn toggleRowHeight(look: Look) f32 {
                return @max(look.toggleTrackHeight(), look.tokens.target_floors.get(.pointer));
            }

            /// A switch: its knob sits at the start when off and the end
            /// when on, so a mirrored view moves it the other way.
            fn toggle(look: Look, ui: *Ui, id: zui.Id, content: []const u8, on: *bool) void {
                if (ui.clicked(id)) on.* = !on.*;
                const colors = look.colors;
                const track_height = look.toggleTrackHeight();
                ui.open(.{
                    .id = id,
                    .focusable = true,
                    .cursor = .pointer,
                    .semantics = .{ .role = .toggle, .label = content, .state = .{ .checked = on.* } },
                    .layout = .{ .sizing = .{ .width = .grow, .height = .fitBetween(look.toggleRowHeight(), std.math.inf(f32)) }, .child_gap = look.gap, .child_alignment = .{ .y = .center } },
                    .decoration = .{ .border = if (ui.focused(id)) .{ .color = colors.get(.focus), .widths = .all(1) } else null, .corner_radius = .all(4) },
                });
                defer ui.close();
                look.label(ui, .caption, colors.get(.on_surface), content);
                ui.box(.{ .layout = .{ .sizing = .{ .width = .grow } } });
                ui.open(.{
                    .layout = .{ .sizing = .{ .width = .fixed(track_height * 1.8), .height = .fixed(track_height) }, .padding = .all(2), .child_alignment = .{ .x = if (on.*) .end else .start } },
                    .decoration = .{ .background = if (on.*) colors.get(.accent) else colors.get(.outline), .corner_radius = .all(track_height / 2) },
                });
                ui.box(.{
                    .layout = .{ .sizing = .{ .width = .fixed(track_height - 4), .height = .fixed(track_height - 4) } },
                    .decoration = .{ .background = if (on.*) colors.get(.on_accent) else colors.get(.surface), .corner_radius = .all((track_height - 4) / 2) },
                });
                ui.close();
            }

            fn widgets(look: Look) Widgets {
                return .{ .skin = .{ .tokens = look.tokens } };
            }
        };
    };
}

/// Pounds and pence with a comma between each three digits: "£12,345.00".
const Money = struct {
    pence: u32,

    pub fn format(money: Money, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const pounds = money.pence / 100;
        if (pounds >= 1000) {
            try writer.print("£{d},{d:0>3}", .{ pounds / 1000, pounds % 1000 });
        } else {
            try writer.print("£{d}", .{pounds});
        }
        try writer.print(".{d:0>2}", .{money.pence % 100});
    }
};
