//! What every screen of the tour shares, whatever draws it: its sources,
//! screens and sections, typefaces and colors, and the text it measures with.

const std = @import("std");
const zui_glyphs = @import("zui_glyphs");
const zui_fonts = @import("zui_fonts");
pub const zui = @import("zui");
pub const zui_widgets = @import("zui_widgets");
pub const zui_widgets_data = @import("zui_widgets_data");
pub const zui_reflect = @import("zui_reflect");
pub const zui_async = @import("zui_async");
pub const Perf = @import("perf.zig").Perf;
const dashboard = @import("screens/dashboard.zig");
const vessels = @import("screens/vessels.zig");
const manifests = @import("screens/manifests.zig");
const inspections = @import("screens/inspections.zig");
const telemetry = @import("screens/telemetry.zig");
const port_feed = @import("port_feed.zig");
pub const host_services = @import("host_services.zig");

pub const Sources = struct {
    shift_report: dashboard.ShiftReportTask = .{},
    vessel_papers: vessels.PaperLoads = .{},
    customs_ledger: manifests.CustomsLedgerSource = .{},
    manifest_import: manifests.ImportTask = .{},
    gate_photos: inspections.PhotoLoads = .{},
    gate_photo_outcomes: inspections.PhotoOutcomesSource = .{},
    telemetry_rates: telemetry.RateSource = .{},
    port_snapshot: port_feed.SnapshotSource = .{},
    port_events: port_feed.EventSource = .{},
    port_telemetry: port_feed.TelemetrySource = .{},
    host_replies: host_services.ReplySource = .{},
};

/// Every screen of the tour, in the order the rail lists them, which
/// Ctrl+1 to Ctrl+0 and Ctrl+PgUp/PgDn follow. A renderer that does not
/// draw what a screen needs is not offered it: `Kit.offered_screens`.
pub const Screen = enum {
    dashboard,
    schedule,
    harbour_map,
    vessels,
    manifests,
    inspections,
    cargo_flow,
    telemetry,
    incidents,
    settings,
    handbook,
    preferences,
    settings_form,
    one_declaration,
    request_berth,
    voyage_plan,
    /// Sea state 9, the easter egg, which no rail lists.
    clickable_chaos,

    pub const Info = struct {
        title: []const u8,
        tagline: []const u8,
        features: []const []const u8,
        section: Section,
    };
};

/// The rail's headed sections, in its order.
pub const Section = enum {
    operations,
    cargo,
    systems,
    more,
    /// The captain portal's pages, which the rail shows alone, with More,
    /// while a ship's master uses Berthline.
    captain,
    /// What no rail and no list of pages shows.
    easter_egg,

    pub fn name(section: Section) []const u8 {
        return switch (section) {
            .operations => "Operations",
            .cargo => "Cargo",
            .systems => "Systems",
            .more => "More",
            .captain => "Captain portal",
            .easter_egg => "Sea state",
        };
    }
};

/// What the Settings page sets that the tokens do not follow: the profile,
/// the notifications, the units and where the performance readout shows.
pub const Settings = struct {
    profile: Profile = .{},
    notifications: Notifications = .{},
    units: Units = .{},
    performance_readout: PerformanceReadout = .status_bar,
    stress: Stress = .{},

    /// Points the profile's fields at their buffers; `settings` stays put
    /// from here on.
    pub fn init(settings: *Settings) void {
        settings.* = .{};
        settings.profile.name = .init(&settings.profile.name_bytes, "Alex Sorensen");
        settings.profile.email = .init(&settings.profile.email_bytes, "a.sorensen@saltmere.port");
    }
};

pub const Profile = struct {
    name_bytes: [64]u8 = undefined,
    name: zui_widgets.EditableText = undefined,
    email_bytes: [96]u8 = undefined,
    email: zui_widgets.EditableText = undefined,
    role: Role = .harbourmaster,
};

/// Who is using Berthline: the duty harbourmaster, or a ship's master on
/// the captain portal.
pub const Role = enum {
    harbourmaster,
    captain,

    pub fn name(role: Role) []const u8 {
        return switch (role) {
            .harbourmaster => "Harbourmaster",
            .captain => "Captain",
        };
    }
};

pub const Notifications = struct {
    delivery: std.EnumArray(NotificationCategory, Delivery) = .initFill(.in_app),
    quiet_from: zui_widgets_data.Time = .{ .hour = 22, .minute = 0 },
    quiet_until: zui_widgets_data.Time = .{ .hour = 6, .minute = 0 },
};

pub const NotificationCategory = enum {
    requests,
    incidents,
    weather,
    eta_changes,

    pub fn name(category: NotificationCategory) []const u8 {
        return switch (category) {
            .requests => "Requests",
            .incidents => "Incidents",
            .weather => "Weather",
            .eta_changes => "ETA changes",
        };
    }
};

pub const Delivery = enum { in_app, desktop, both, none };

/// How the port's readouts show speed, depth and the time of day.
pub const Units = struct {
    speed: Speed = .knots,
    depth: Depth = .metres,
    clock: Clock = .port_time,
    hours: Hours = .twenty_four,

    pub const Speed = enum { knots, kilometres_per_hour };
    pub const Depth = enum { metres, feet };
    /// Port time is UTC+1.
    pub const Clock = enum { port_time, utc };
    pub const Hours = enum { twenty_four, twelve };

    pub const speed_labels = [_][]const u8{ "Knots", "km/h" };
    pub const depth_labels = [_][]const u8{ "Metres", "Feet" };
    pub const clock_labels = [_][]const u8{ "Port time", "UTC" };
    pub const hours_labels = [_][]const u8{ "24-hour", "12-hour" };
};

/// Where the frame's performance shows.
pub const PerformanceReadout = enum { hidden, status_bar, status_bar_and_strip };

/// What *Settings › Developer › Stress scenarios* loads the Harbour map
/// with, past the limits of what it draws and of the frame: the map draws
/// what fits and says what it left out, and the frame's `Diagnostics`
/// report what it dropped.
pub const Stress = struct {
    /// AIS targets tracked around the port besides its own vessels; the
    /// map draws them up to its display limit.
    extra_vessels: u32 = 0,
    /// Range rings the map draws over the chart, declared after the rest
    /// of the frame, so the frame's element limit drops them first.
    overlays: u32 = 0,

    pub const most_extra_vessels = 8_000;
    pub const most_overlays = 24_000;

    pub fn active(stress: Stress) bool {
        return stress.extra_vessels != 0 or stress.overlays != 0;
    }
};

/// A producer that runs only while the UI reads its source: the UI demands
/// it each frame it reads, releases it once it stops, and the producer
/// checks `keepGoing` before each publication.
pub const DemandedProducer = struct {
    const Phase = enum(u8) { stopped, running, stopping };

    phase: std.atomic.Value(Phase) = .init(.stopped),

    /// UI thread. Returns true when the caller must start the producer.
    pub fn demand(self: *DemandedProducer) bool {
        while (true) switch (self.phase.load(.acquire)) {
            .running => return false,
            .stopping => if (self.phase.cmpxchgWeak(.stopping, .running, .acq_rel, .acquire) == null) return false,
            .stopped => {
                self.phase.store(.running, .release);
                return true;
            },
        };
    }

    /// UI thread.
    pub fn release(self: *DemandedProducer) void {
        _ = self.phase.cmpxchgStrong(.running, .stopping, .acq_rel, .acquire);
    }

    /// Producer thread: false once it should exit, after which it must not publish.
    pub fn keepGoing(self: *DemandedProducer) bool {
        while (true) switch (self.phase.load(.acquire)) {
            .running => return true,
            .stopping => if (self.phase.cmpxchgStrong(.stopping, .stopped, .acq_rel, .acquire) == null) return false,
            .stopped => return false,
        };
    }
};

/// The typefaces the tour's text is set in, each given to the font system
/// once, in this order.
pub const Typeface = enum {
    body,
    bold,
    mono,
    italic,
    bold_italic,
    comic_neue,
    comic_neue_bold,

    /// The typeface's family name, as a screen shows it.
    pub fn name(typeface: Typeface) []const u8 {
        return switch (typeface) {
            .body => "Atkinson Hyperlegible",
            .bold => "Atkinson Hyperlegible Bold",
            .mono => "Liberation Mono",
            .italic => "Atkinson Hyperlegible Italic",
            .bold_italic => "Atkinson Hyperlegible Bold Italic",
            .comic_neue => "Comic Neue",
            .comic_neue_bold => "Comic Neue Bold",
        };
    }

    fn bytes(typeface: Typeface) []const u8 {
        return switch (typeface) {
            .body => zui_fonts.atkinson_hyperlegible_regular,
            .bold => zui_fonts.atkinson_hyperlegible_bold,
            .mono => zui_fonts.liberation_mono_regular,
            .italic => zui_fonts.atkinson_hyperlegible_italic,
            .bold_italic => zui_fonts.atkinson_hyperlegible_bold_italic,
            .comic_neue => zui_fonts.comic_neue_regular,
            .comic_neue_bold => zui_fonts.comic_neue_bold,
        };
    }
};

/// The font id `Renderer`'s contexts name a font by.
pub fn FontIdOf(comptime Renderer: type) type {
    return if (@hasDecl(Renderer, "FontId")) Renderer.FontId else u16;
}

/// The tour's text contract: `FontSystem`, a font system's text such as
/// `zui_truetype.Text`, given every `Typeface` by `init` and laid out
/// for the placement `Renderer` draws. Its `fonts` are the ids adding them
/// returned.
pub fn Text(comptime FontSystem: type, comptime Renderer: type) type {
    comptime checkFontSystem(FontSystem);
    const FontId = FontIdOf(Renderer);
    return struct {
        const Self = @This();
        pub const zui_thread_safe = @hasDecl(FontSystem, "zui_thread_safe") and FontSystem.zui_thread_safe;

        /// The id of each `Typeface` in the font system.
        pub const Fonts = std.enums.EnumFieldStruct(Typeface, FontId, null);

        font_system: FontSystem = .{},
        fonts: Fonts = undefined,

        pub fn init(self: *Self) !void {
            self.* = .{};
            if (@hasField(FontSystem, "placement")) self.font_system.placement = zui_glyphs.placementOf(Renderer);
            if (@hasDecl(FontSystem, "init")) try self.font_system.init();
            errdefer self.deinit();
            inline for (comptime std.enums.values(Typeface)) |typeface| {
                @field(self.fonts, @tagName(typeface)) = try self.font_system.addFont(typeface.bytes());
            }
        }

        pub fn deinit(self: *Self) void {
            if (@hasDecl(FontSystem, "deinit")) self.font_system.deinit();
        }

        pub fn zuiMeasure(self: *Self, run: []const u8, key: zui.MeasureKey(FontId)) [2]f32 {
            return self.font_system.zuiMeasure(run, key);
        }

        pub fn zuiFingerprint(self: *const Self) u64 {
            return self.font_system.zuiFingerprint();
        }

        /// The font system's fonts, for a renderer that draws them.
        pub fn glyphFonts(self: *const Self) zui_glyphs.Fonts {
            return .of(&self.font_system);
        }
    };
}

fn checkFontSystem(comptime FontSystem: type) void {
    const name = @typeName(FontSystem);
    if (@typeInfo(FontSystem) != .@"struct") @compileError("zui_tour: the Text must be a font system's struct, such as zui_truetype.Text, got " ++ name);
    for ([_][]const u8{ "addFont", "zuiMeasure", "zuiFingerprint" }) |declaration| {
        if (!@hasDecl(FontSystem, declaration)) @compileError("zui_tour: " ++ name ++ " has no `" ++ declaration ++ "`; the tour's Text is a font system that adds font files and measures with them, such as zui_truetype.Text");
    }
}

/// Whether `Material` is a pattern between two colors, as the Harbour map
/// draws one: `.pattern` from its `Pattern` enum, `.first` and
/// `.second`, `.phase` in turns and `.scale` in layout units.
pub fn offersPatterns(comptime Material: type) bool {
    if (@typeInfo(Material) != .@"struct" or !@hasDecl(Material, "Pattern") or @typeInfo(Material.Pattern) != .@"enum") return false;
    for ([_][]const u8{ "pattern", "first", "second", "phase", "scale" }) |field| {
        if (!@hasField(Material, field)) return false;
    }
    return @FieldType(Material, "pattern") == Material.Pattern;
}

/// Each color role's color at rest, from the tokens the tour resolved:
/// `colors.get(.on_surface)`.
pub const Colors = std.EnumArray(zui.design.ColorRole, zui.Color);

/// What a color marks, with the roles that draw it as a fill, as a
/// container with text on it, or as text on a surface.
pub const Emphasis = enum {
    neutral,
    accent,
    success,
    warning,
    danger,

    pub fn fill(emphasis: Emphasis, colors: Colors) zui.Color {
        return colors.get(switch (emphasis) {
            .neutral => .outline,
            .accent => .accent,
            .success => .success,
            .warning => .warning,
            .danger => .danger,
        });
    }

    pub fn container(emphasis: Emphasis, colors: Colors) zui.Color {
        return colors.get(switch (emphasis) {
            .neutral => .secondary_container,
            .accent => .accent_container,
            .success => .success_container,
            .warning => .warning_container,
            .danger => .danger_container,
        });
    }

    /// Text on `container`.
    pub fn onContainer(emphasis: Emphasis, colors: Colors) zui.Color {
        return colors.get(switch (emphasis) {
            .neutral => .on_secondary_container,
            .accent => .on_accent_container,
            .success => .on_success_container,
            .warning => .on_warning_container,
            .danger => .on_danger_container,
        });
    }

    /// Text on any surface.
    pub fn text(emphasis: Emphasis, colors: Colors) zui.Color {
        return colors.get(switch (emphasis) {
            .neutral => .on_surface_muted,
            .accent => .on_surface_accent,
            .success => .on_success_container,
            .warning => .on_warning_container,
            .danger => .on_danger_container,
        });
    }
};

pub const Tone = enum {
    hero,
    title,
    heading,
    body,
    caption,
    tiny,

    pub fn size(tone: Tone) f32 {
        return switch (tone) {
            .hero => 56,
            .title => 28,
            .heading => 18,
            .body => 15,
            .caption => 13,
            .tiny => 11,
        };
    }
};

/// Environment changes the application makes up, for the host to append to
/// the next frame record's events as if the OS had reported them.
pub const EnvironmentQueue = struct {
    changes: [16]zui.EnvironmentChange = undefined,
    count: usize = 0,

    pub fn push(self: *EnvironmentQueue, change: zui.EnvironmentChange) void {
        if (self.count == self.changes.len) return;
        self.changes[self.count] = change;
        self.count += 1;
    }

    pub fn drain(self: *EnvironmentQueue) []const zui.EnvironmentChange {
        const pending = self.changes[0..self.count];
        self.count = 0;
        return pending;
    }
};

/// A color around the hue wheel, for things that should look different
/// from their neighbours. `hue` wraps at 1.
pub fn hueColor(hue: f32, saturation: f32, value: f32) zui.Color {
    const wrapped = hue - @floor(hue);
    const sector = wrapped * 6;
    const chroma = value * saturation;
    const secondary = chroma * (1 - @abs(@mod(sector, 2) - 1));
    const lightness_offset = value - chroma;
    const rgb: [3]f32 = switch (@as(u3, @intFromFloat(@min(sector, 5.999)))) {
        0 => .{ chroma, secondary, 0 },
        1 => .{ secondary, chroma, 0 },
        2 => .{ 0, chroma, secondary },
        3 => .{ 0, secondary, chroma },
        4 => .{ secondary, 0, chroma },
        else => .{ chroma, 0, secondary },
    };
    return .{
        .r = @intFromFloat((rgb[0] + lightness_offset) * 255),
        .g = @intFromFloat((rgb[1] + lightness_offset) * 255),
        .b = @intFromFloat((rgb[2] + lightness_offset) * 255),
    };
}
