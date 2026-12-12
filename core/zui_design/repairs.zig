const zui = @import("zui");
const contrast = @import("contrast.zig");
const palette = @import("palette.zig");
const color_adjustment = @import("color_adjustment.zig");

const ColorRole = zui.design.ColorRole;
const Category = zui.design.Category;

pub const Repair = struct {
    kind: Kind = .contrast,
    /// For a categorical-palette pair; `foreground` and `background` are the
    /// accent's roles it takes its rules from.
    category: ?Category = null,
    /// A contrast repair's role drawn on `background`; else the first status
    /// fill.
    foreground: ColorRole,
    /// A contrast repair's role `foreground` is drawn on; else the second
    /// status fill.
    background: ColorRole,
    /// The side of the turn whose rules solved it, at the end of the contrast
    /// dial nearer `contrast`.
    scheme: palette.Scheme,
    /// The contrast dial's position when solved, from 0 to 1.
    contrast: f32,
    target: contrast.Target = .{ .lightness_contrast = 0, .ratio = 1 },
    before: contrast.Contrast = .{ .lightness_contrast = 0, .ratio = 1 },
    /// For a color adjustment repair, where its pair was nearest in lightness
    /// as the design gave it.
    nearest: ?color_adjustment.Nearest = null,
    foreground_moved: ?LightnessMove = null,
    background_moved: ?LightnessMove = null,
    alpha_raised: ?AlphaRaise = null,
    /// An extra role's name; `foreground` or `background` is then the built-in
    /// role it is colored as.
    foreground_name: ?[]const u8 = null,
    background_name: ?[]const u8 = null,
    foreground_pinned: bool = false,
    background_pinned: bool = false,

    pub const Kind = enum {
        /// A pair moved until it met its contrast target.
        contrast,
        /// Two status fills moved apart in lightness under every simulation.
        color_adjustment,
        /// Two status fills no lightness move separates: they need a cue that
        /// is not color.
        needs_non_color_cue,
        /// Pins kept the pair from its target: both colors pinned, no
        /// lightness of the free one passing, or an extra role pinned on a
        /// built-in role, which does not move.
        pinned,
        /// A user-chosen page on whose surfaces no lightness of `foreground`
        /// met its target: `background` is the first surface short, and
        /// `background_moved` the page's move away from its side's text.
        page,
        /// A translucent `background` through which `foreground` met its target
        /// at no lightness over black or white, drawn less translucent than
        /// its material asks: `alpha_raised`.
        material,
    };

    pub fn foregroundName(self: Repair) []const u8 {
        return self.foreground_name orelse @tagName(self.foreground);
    }

    pub fn backgroundName(self: Repair) []const u8 {
        return self.background_name orelse @tagName(self.background);
    }
};

pub const LightnessMove = struct {
    from: f32,
    to: f32,
};

pub const AlphaRaise = struct {
    from: f32,
    to: f32,
};

pub const Repairs = struct {
    pub const capacity = 32;

    kept: [capacity]Repair = undefined,
    kept_count: u32 = 0,
    dropped: u32 = 0,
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

    pub fn isEmpty(self: *const Repairs) bool {
        return self.kept_count == 0 and self.dropped == 0 and self.passed_over_pins.isEmpty();
    }
};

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
