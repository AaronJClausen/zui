const std = @import("std");
const zui = @import("zui");
const zui_widgets_data = @import("zui_widgets_data");

const ids = zui.ids(.{
    "voyage.form",
    "voyage.dates",
    "voyage.sails",
    "voyage.departs",
    "voyage.livery",
    "voyage.papers",
    "voyage.manifest_card",
});

const Date = zui_widgets_data.Date;

/// The tour keeps no calendar of its own, so it plans from a fixed day.
const planning_day: Date = .{ .year = 2026, .month = 11, .day = 27 };

const livery_colors = [_]zui.Color{ .rgb(0x1d3f6e), .rgb(0xc8102e), .rgb(0xf2b700), .rgb(0x2e9e6a), .rgb(0xf4f4f8), .rgb(0x15151c) };

/// What the drop zone takes when dragged onto it: the manifest's own card.
const ManifestCard = struct { containers: u32 };

pub fn Using(comptime kit: type) type {
    const Ui = kit.Ui;
    const Shell = kit.Shell;
    return struct {
        /// A voyage planned with the pickers of `zui_widgets_data`: its
        /// dates as a range in a calendar, the day it sails in a date
        /// picker, its departure in a time picker stepped by a quarter of
        /// an hour, its hull's livery in a color picker, and its papers
        /// dropped as files, or its manifest's card dragged, onto a drop
        /// zone.
        pub const Voyage = struct {
            last_chosen: Date = .{ .year = 2026, .month = 12, .day = 3 },
            dates: zui_widgets_data.DateRange = .{ .start = .{ .year = 2026, .month = 12, .day = 3 }, .end = .{ .year = 2026, .month = 12, .day = 17 } },
            sails_on: Date = .{ .year = 2026, .month = 12, .day = 3 },
            departs_at: zui_widgets_data.Time = .{ .hour = 9, .minute = 45 },
            hull_color: zui.Color = livery_colors[0],
            papers_dropped: u32 = 0,
            last_paper_bytes: [96]u8 = undefined,
            last_paper_len: usize = 0,
            manifest_attached: bool = false,
            choosing_files: bool = false,

            pub fn declare(self: *Voyage, ui: *Ui, shell: *const Shell) void {
                const data = zui_widgets_data.of(shell.widgets);
                shell.pageHeading(ui, "VOYAGE", "Pickers", "A voyage's dates in a calendar, the day it sails, its departure, its hull's livery and its papers, each from a picker.");
                const area = shell.widgets.scrollArea(ui, ids.@"voyage.form", .{ .direction = .left_to_right, .child_gap = 24, .label = "Voyage" });
                defer area.end(ui);
                self.schedule(ui, shell, data);
                self.hullLivery(ui, shell, data);
                self.papers(ui, shell, data);
            }

            fn schedule(self: *Voyage, ui: *Ui, shell: *const Shell, data: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 12 } });
                defer ui.close();
                widgets.labelWith(ui, "Dates at sea", .{ .role = .title });
                if (data.calendar(ui, ids.@"voyage.dates", &self.last_chosen, .{ .range = &self.dates, .today = planning_day, .earliest = planning_day, .label = "Dates at sea" })) {
                    self.sails_on = self.dates.start;
                }
                const nights = self.dates.end.dayNumber() - self.dates.start.dayNumber();
                var start_buffer: [zui_widgets_data.iso_date_capacity]u8 = undefined;
                var end_buffer: [zui_widgets_data.iso_date_capacity]u8 = undefined;
                shell.print(ui, .caption, "{s} to {s}, {d} night{s} at sea", .{ self.dates.start.isoText(&start_buffer), self.dates.end.isoText(&end_buffer), nights, if (nights == 1) "" else "s" });
                widgets.labeledRow(ui, "Sails on");
                if (data.datePicker(ui, ids.@"voyage.sails", &self.sails_on, .{ .today = planning_day, .earliest = planning_day, .label = "Sails on" })) {
                    const length = self.dates.end.dayNumber() - self.dates.start.dayNumber();
                    self.dates = .{ .start = self.sails_on, .end = self.sails_on.addDays(length) };
                    self.last_chosen = self.sails_on;
                }
                ui.close();
                widgets.labeledRow(ui, "Departs at");
                _ = data.timePicker(ui, ids.@"voyage.departs", &self.departs_at, .{ .step_minutes = 15, .label = "Departs at" });
                ui.close();
            }

            fn hullLivery(self: *Voyage, ui: *Ui, shell: *const Shell, data: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .child_gap = 12 } });
                defer ui.close();
                widgets.labelWith(ui, "Hull livery", .{ .role = .title });
                _ = data.colorPicker(ui, ids.@"voyage.livery", &self.hull_color, .{ .alpha = false, .swatches = &livery_colors, .label = "Hull livery" });
                ui.box(.{
                    .decoration = .{ .background = shownColor(self.hull_color), .corner_radius = .all(6) },
                    .layout = .{ .sizing = .{ .width = .fixed(240), .height = .fixed(16) } },
                });
            }

            fn papers(self: *Voyage, ui: *Ui, shell: *const Shell, data: anytype) void {
                const widgets = shell.widgets;
                ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(320) }, .child_gap = 12 } });
                defer ui.close();
                widgets.labelWith(ui, "Papers", .{ .role = .title });
                const card_id = ids.@"voyage.manifest_card";
                if (Ui.features.gestures) {
                    ui.open(.{
                        .id = card_id,
                        .gestures = .{ .drag = true },
                        .cursor = .grab,
                        .decoration = .{ .background = shell.widgets.skin.tokens.colors.get(.idle).get(.surface_raised), .corner_radius = .all(8) },
                        .layout = .{ .padding = .all(12) },
                    });
                    widgets.label(ui, "Manifest, 1,000,000 containers");
                    ui.close();
                    if (ui.dragging(card_id) != null) ui.startDrag(card_id, ManifestCard{ .containers = 1_000_000 });
                }
                const Payload = if (Ui.features.gestures) ManifestCard else void;
                if (data.dropZone(ui, ids.@"voyage.papers", Payload, .{ .accept = &.{ "image/*", ".pdf" }, .message = "Drop the bill of lading here, or" })) |drop| switch (drop) {
                    .files => |files| {
                        var paths = files.paths();
                        while (paths.next()) |path| {
                            self.papers_dropped += 1;
                            self.last_paper_len = @min(path.len, self.last_paper_bytes.len);
                            @memcpy(self.last_paper_bytes[0..self.last_paper_len], path[0..self.last_paper_len]);
                        }
                    },
                    .payload => self.manifest_attached = true,
                    .browse => self.choosing_files = true,
                };
                widgets.labelWith(ui, "Takes images and PDFs: drop a file from the desktop, or drag the manifest's card onto it.", .{ .role = .caption, .tone = .muted, .wrap = .words });
                if (self.papers_dropped != 0) shell.print(ui, .caption, "{d} paper{s} attached, the last {s}", .{ self.papers_dropped, if (self.papers_dropped == 1) "" else "s", self.last_paper_bytes[0..self.last_paper_len] });
                if (self.manifest_attached) widgets.labelWith(ui, "The manifest is attached.", .{ .role = .caption, .tone = .accent });
                if (self.choosing_files) widgets.labelWith(ui, "The host's file chooser would open here.", .{ .role = .caption, .tone = .accent, .wrap = .words });
            }

            fn shownColor(color: zui.Color) Ui.Color {
                return if (Ui.Color == zui.Color) color else Ui.Color.fromColor(color);
            }
        };
    };
}
