const zui = @import("zui");
const contrast = @import("contrast.zig");
const palette = @import("palette.zig");
const color_adjustment = @import("color_adjustment.zig");

const ColorRole = zui.design.ColorRole;
const Category = zui.design.Category;

/// One pair a resolve moved to meet its target, or could not.
pub const Repair = struct {
    kind: Kind = .contrast,
    /// For a pair of the categorical palette, its category; `foreground`
    /// and `background` are then the accent's roles it takes its rules
    /// from.
    category: ?Category = null,
    /// For a contrast repair, the role drawn on `background`; for the
    /// others, the first of two status fills.
    foreground: ColorRole,
    /// For a contrast repair, the role `foreground` is drawn on; for the
    /// others, the second of two status fills.
    background: ColorRole,
    /// The side of the turn whose rules it was solved by, at the end of
    /// the contrast dial nearer `contrast`.
    scheme: palette.Scheme,
    /// The position of the contrast dial it was solved at, from 0 to 1.
    contrast: f32,
    /// The contrast a contrast repair's pair needs.
    target: contrast.Target = .{ .lightness_contrast = 0, .ratio = 1 },
    /// A contrast repair's pair as the design gave it.
    before: contrast.Contrast = .{ .lightness_contrast = 0, .ratio = 1 },
    /// The simulation under which a color adjustment repair's pair was nearest
    /// in lightness, as the design gave it.
    nearest: ?color_adjustment.Nearest = null,
    /// Null for a side left as it was.
    foreground_moved: ?LightnessMove = null,
    background_moved: ?LightnessMove = null,
    /// A material repair's alpha, as the dials gave it and as drawn.
    alpha_raised: ?AlphaRaise = null,
    /// An extra role's name, where that side is one; `foreground` or
    /// `background` is then the built-in role it is colored as.
    foreground_name: ?[]const u8 = null,
    background_name: ?[]const u8 = null,
    /// Whether the design pins that side's color, so the repair left it.
    foreground_pinned: bool = false,
    background_pinned: bool = false,

    /// What a repair measured.
    pub const Kind = enum {
        /// A pair moved apart until it met its contrast target.
        contrast,
        /// Two status fills moved apart in lightness, so they are told
        /// apart under every simulated color vision.
        color_adjustment,
        /// Two status fills no move in lightness could tell apart while
        /// keeping their contrast: whatever shows them needs a cue that is
        /// not color.
        needs_non_color_cue,
        /// A pair whose pins kept it from its target: both its colors
        /// pinned, no lightness of the one free passing with the pinned
        /// one, or an extra role pinned on a built-in role, which every
        /// component shares and so does not move for it.
        pinned,
        /// A page the user chose, on whose surfaces no lightness of
        /// `foreground` met its target: `background` is the first surface
        /// it fell short on, and `background_moved` the page's own move,
        /// away from the text on its side of the turn.
        page,
        /// A translucent surface, `background`, through which `foreground`
        /// met its target at no lightness over black or over white, drawn
        /// less translucent than its material asks: `alpha_raised`.
        material,
    };

    /// The name a message gives the foreground, an extra role's own.
    pub fn foregroundName(self: Repair) []const u8 {
        return self.foreground_name orelse @tagName(self.foreground);
    }

    /// The name a message gives the background, an extra role's own.
    pub fn backgroundName(self: Repair) []const u8 {
        return self.background_name orelse @tagName(self.background);
    }
};

/// The OKLCH lightness a color had and the one a repair gave it.
pub const LightnessMove = struct {
    from: f32,
    to: f32,
};

/// The alpha a material asked for and the one a repair gave it.
pub const AlphaRaise = struct {
    from: f32,
    to: f32,
};

/// What a resolve changed from its design to meet a target: the first
/// `capacity` repairs, and a count of those past it.
///
/// ```zig
/// const repairs = zui_design.resolve(app.design, preferences, &app.tokens);
/// for (repairs.slice()) |repair| log.info("{t}: {t} and {t} in {s} at contrast {d}", .{ repair.kind, repair.foreground, repair.background, repair.scheme.name(), repair.contrast });
/// ```
pub const Repairs = struct {
    pub const capacity = 32;

    kept: [capacity]Repair = undefined,
    kept_count: u32 = 0,
    /// Repairs made but not kept, past `capacity`.
    dropped: u32 = 0,
    /// The roles of the pins a resolve passed over: each naming no role,
    /// or a role an earlier pin named.
    passed_over_pins: PassedOverPins = .{},

    pub fn record(self: *Repairs, repair: Repair) void {
        if (self.kept_count == capacity) {
            self.dropped += 1;
            return;
        }
        self.kept[self.kept_count] = repair;
        self.kept_count += 1;
    }

    pub fn slice(self: *const Repairs) []const Repair {
        return self.kept[0..self.kept_count];
    }

    /// True when the design met every target as it was given.
    pub fn isEmpty(self: *const Repairs) bool {
        return self.kept_count == 0 and self.dropped == 0 and self.passed_over_pins.isEmpty();
    }
};

/// The role names of the pins a resolve passed over: the first `capacity`,
/// and a count of those past it.
pub const PassedOverPins = struct {
    pub const capacity = 8;

    kept: [capacity][]const u8 = undefined,
    kept_count: u32 = 0,
    dropped: u32 = 0,

    pub fn record(self: *PassedOverPins, role: []const u8) void {
        if (self.kept_count == capacity) {
            self.dropped += 1;
            return;
        }
        self.kept[self.kept_count] = role;
        self.kept_count += 1;
    }

    pub fn slice(self: *const PassedOverPins) []const []const u8 {
        return self.kept[0..self.kept_count];
    }

    pub fn isEmpty(self: *const PassedOverPins) bool {
        return self.kept_count == 0 and self.dropped == 0;
    }
};
