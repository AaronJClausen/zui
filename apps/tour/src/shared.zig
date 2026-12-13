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
    request_berth,
    voyage_plan,
    clickable_chaos,

    pub const Info = struct {
        features: []const []const u8,
        section: Section,
    };
};

pub const Section = enum {
    operations,
    cargo,
    systems,
    more,
    captain,
    easter_egg,
};

pub const Settings = struct {
    profile: Profile = .{},
    notifications: Notifications = .{},
    units: Units = .{},
    performance_readout: PerformanceReadout = .status_bar,
    stress: Stress = .{},

    /// `settings` must stay put from here on.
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

pub const Role = enum {
    harbourmaster,
    captain,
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
};

pub const Delivery = enum { in_app, desktop, both, none };

pub const Units = struct {
    speed: Speed = .knots,
    depth: Depth = .metres,
    clock: Clock = .port_time,
    hours: Hours = .twenty_four,

    pub const Speed = enum { knots, kilometres_per_hour };
    pub const Depth = enum { metres, feet };
    pub const Clock = enum {
        port_time,
        utc,

        pub const port_time_ahead_of_utc = std.time.s_per_hour;
    };
    pub const Hours = enum { twenty_four, twelve };
};

pub const PerformanceReadout = enum { hidden, status_bar, status_bar_and_strip };

pub const Stress = struct {
    extra_vessels: u32 = 0,
    range_rings: u32 = 0,

    pub const most_extra_vessels = 8_000;
    pub const most_range_rings = 24_000;

    pub fn active(stress: Stress) bool {
        return stress.extra_vessels != 0 or stress.range_rings != 0;
    }
};

/// A producer that runs only while the UI reads its source.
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

    /// Producer thread: false once it should exit, after which it must not
    /// publish.
    pub fn keepGoing(self: *DemandedProducer) bool {
        while (true) switch (self.phase.load(.acquire)) {
            .running => return true,
            .stopping => if (self.phase.cmpxchgStrong(.stopping, .stopped, .acq_rel, .acquire) == null) return false,
            .stopped => return false,
        };
    }
};

pub const Typeface = enum {
    body,
    bold,
    mono,
    italic,
    bold_italic,
    comic_neue,
    comic_neue_bold,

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

pub fn FontIdOf(comptime Renderer: type) type {
    return if (@hasDecl(Renderer, "FontId")) Renderer.FontId else u16;
}

/// `FontSystem`, such as `zui_truetype.Text`, given every `Typeface` and laid
/// out for the placement `Renderer` draws.
pub fn Text(comptime FontSystem: type, comptime Renderer: type) type {
    comptime checkFontSystem(FontSystem);
    const FontId = FontIdOf(Renderer);
    return struct {
        const Self = @This();
        pub const zui_thread_safe = @hasDecl(FontSystem, "zui_thread_safe") and FontSystem.zui_thread_safe;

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

pub fn PatternMaterialOf(comptime Material: type) type {
    const declares_pattern = switch (@typeInfo(Material)) {
        .@"struct", .@"union", .@"enum", .@"opaque" => @hasDecl(Material, "PatternMaterial"),
        else => false,
    };
    return if (declares_pattern) Material.PatternMaterial else Material;
}

/// Whether `Material` is a pattern between two colors: `.pattern` from its
/// `Pattern` enum, `.first` and `.second`, `.phase` in turns and `.scale` in
/// layout units.
pub fn offersPatterns(comptime Material: type) bool {
    if (@typeInfo(Material) != .@"struct" or !@hasDecl(Material, "Pattern") or @typeInfo(Material.Pattern) != .@"enum") return false;
    for ([_][]const u8{ "pattern", "first", "second", "phase", "scale" }) |field| {
        if (!@hasField(Material, field)) return false;
    }
    return @FieldType(Material, "pattern") == Material.Pattern;
}

pub const Colors = std.EnumArray(zui.design.ColorRole, zui.Color);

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

    pub fn onContainer(emphasis: Emphasis, colors: Colors) zui.Color {
        return colors.get(switch (emphasis) {
            .neutral => .on_secondary_container,
            .accent => .on_accent_container,
            .success => .on_success_container,
            .warning => .on_warning_container,
            .danger => .on_danger_container,
        });
    }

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

/// `hue` wraps at 1.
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
