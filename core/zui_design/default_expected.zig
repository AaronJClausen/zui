const std = @import("std");
const zui = @import("zui");
const design = zui.design;

/// Each role's resolved color in idle, hovered, focused, pressed and
/// disabled, as `0xRRGGBBAA`.
pub const ByRole = std.EnumArray(ApprovedRole, [5]u32);

/// The roles the showcase approved colors of: every `ColorRole` but those
/// the surface kinds added.
pub const ApprovedRole = approved: {
    const added_with_the_kinds = [_][]const u8{ "surface_chrome", "surface_alternate" };
    var names: []const []const u8 = &.{};
    for (std.meta.fieldNames(design.ColorRole)) |name| {
        for (added_with_the_kinds) |added| {
            if (std.mem.eql(u8, added, name)) break;
        } else names = names ++ .{name};
    }
    break :approved @Enum(u8, .exhaustive, names, &std.simd.iota(u8, names.len));
};

/// The `ColorRole` of the same name.
pub fn colorRoleOf(role: ApprovedRole) design.ColorRole {
    return std.meta.stringToEnum(design.ColorRole, @tagName(role)).?;
}

pub const resolved = struct {
    pub const light: ByRole = .init(.{
        .background = .{ 0xf5f8feff, 0xe1e4e9ff, 0xdcdfe4ff, 0xcdd0d5ff, 0xf5f8feff },
        .surface = .{ 0xffffffff, 0xf3f6fcff, 0xf0f4f9ff, 0xeaedf2ff, 0xffffffff },
        .surface_raised = .{ 0xffffffff, 0xe7ebf0ff, 0xe2e5ebff, 0xd3d6dbff, 0xffffffff },
        .surface_sunken = .{ 0xeef1f7ff, 0xdadee3ff, 0xd6d9deff, 0xc7cbd0ff, 0xeef1f7ff },
        .surface_overlay = .{ 0xffffffff, 0xe7ebf0ff, 0xe2e5ebff, 0xd3d6dbff, 0xffffffff },
        .surface_inverse = .{ 0x24272aff, 0x323539ff, 0x35383cff, 0x404347ff, 0x24272aff },
        .on_surface = .{ 0x181b1eff, 0x181b1eff, 0x181b1eff, 0x181b1eff, 0x1b1b1b61 },
        .on_surface_muted = .{ 0x53555aff, 0x53555aff, 0x53555aff, 0x53555aff, 0x55555561 },
        .on_surface_inverse = .{ 0xf2f5fbff, 0xf2f5fbff, 0xf2f5fbff, 0xf2f5fbff, 0xf5f5f561 },
        .on_surface_accent = .{ 0x004ca7ff, 0x004ca7ff, 0x004ca7ff, 0x004ca7ff, 0x51515161 },
        .accent = .{ 0x2269cdff, 0x2c6fd0ff, 0x2e71d0ff, 0x3575d2ff, 0x6d6d6d61 },
        .on_accent = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .accent_container = .{ 0xdae9ffff, 0xd2e4ffff, 0xd0e3ffff, 0xcadfffff, 0xe8e8e861 },
        .on_accent_container = .{ 0x003981ff, 0x003981ff, 0x003981ff, 0x003981ff, 0x3d3d3d61 },
        .secondary_container = .{ 0xe8effaff, 0xdae3efff, 0xd7dfecff, 0xced6e3ff, 0xeeeeee61 },
        .on_secondary_container = .{ 0x233146ff, 0x233146ff, 0x233146ff, 0x233146ff, 0x30303061 },
        .danger = .{ 0xb63b35ff, 0xbc4840ff, 0xbd4b43ff, 0xc1544cff, 0x6c6c6c61 },
        .on_danger = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .danger_container = .{ 0xffebe8ff, 0xffe5e2ff, 0xffe4e0ff, 0xffe0dbff, 0xf0f0f061 },
        .on_danger_container = .{ 0x8b1f1cff, 0x8b1f1cff, 0x8b1f1cff, 0x8b1f1cff, 0x4d4d4d61 },
        .warning = .{ 0xffca7fff, 0xffce8bff, 0xffd08eff, 0xffd396ff, 0xd4d4d461 },
        .on_warning = .{ 0x211300ff, 0x211300ff, 0x211300ff, 0x211300ff, 0x16161661 },
        .warning_container = .{ 0xffefdbff, 0xffe7c7ff, 0xfee5c4ff, 0xf9e0bdff, 0xf2f2f261 },
        .on_warning_container = .{ 0x624000ff, 0x624000ff, 0x624000ff, 0x624000ff, 0x48484861 },
        .success = .{ 0x00823aff, 0x00863cff, 0x00873cff, 0x00893eff, 0x6c6c6c61 },
        .on_success = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .success_container = .{ 0xdef8e2ff, 0xd6f2dbff, 0xd4f1d9ff, 0xcfedd3ff, 0xf0f0f061 },
        .on_success_container = .{ 0x005423ff, 0x005423ff, 0x005423ff, 0x005423ff, 0x45454561 },
        .selection = .{ 0xc5ddffff, 0xb9d5ffff, 0xb6d3ffff, 0xafcefbff, 0xdbdbdb61 },
        .on_selection = .{ 0x14161aff, 0x14161aff, 0x14161aff, 0x14161aff, 0x16161661 },
        .outline = .{ 0x83868bff, 0x83868bff, 0x83868bff, 0x83868bff, 0x86868661 },
        .outline_muted = .{ 0xdce0e5ff, 0xdce0e5ff, 0xdce0e5ff, 0xdce0e5ff, 0xdce0e5ff },
        .focus = .{ 0x2a71d6ff, 0x2a71d6ff, 0x2a71d6ff, 0x2a71d6ff, 0x74747461 },
        .scrim = .{ 0x0b0d116b, 0x0b0d116b, 0x0b0d116b, 0x0b0d116b, 0x0b0d116b },
        .shadow = .{ 0x0b0d11ff, 0x0b0d11ff, 0x0b0d11ff, 0x0b0d11ff, 0x0b0d11ff },
        .rim = .{ 0x0b0d1112, 0x0b0d1112, 0x0b0d1112, 0x0b0d1112, 0x0b0d1112 },
    });
    pub const dark: ByRole = .init(.{
        .background = .{ 0x101316ff, 0x1f2125ff, 0x222529ff, 0x2e3034ff, 0x101316ff },
        .surface = .{ 0x181a1eff, 0x25282bff, 0x282b2fff, 0x333539ff, 0x181a1eff },
        .surface_raised = .{ 0x202226ff, 0x2e3034ff, 0x313438ff, 0x3c3f43ff, 0x202226ff },
        .surface_sunken = .{ 0x0c0e12ff, 0x1a1d20ff, 0x1e2124ff, 0x2a2c30ff, 0x0c0e12ff },
        .surface_overlay = .{ 0x272a2dff, 0x35373bff, 0x383b3fff, 0x43464aff, 0x272a2dff },
        .surface_inverse = .{ 0xe8ebf1ff, 0xd9dce2ff, 0xd5d9deff, 0xcaced3ff, 0xe8ebf1ff },
        .on_surface = .{ 0xf0f4f9ff, 0xf0f4f9ff, 0xf0f4f9ff, 0xf0f4f9ff, 0xf3f3f361 },
        .on_surface_muted = .{ 0xd3d6dbff, 0xd3d6dbff, 0xd3d6dbff, 0xd3d6dbff, 0xd6d6d661 },
        .on_surface_inverse = .{ 0x1b1d21ff, 0x1b1d21ff, 0x1b1d21ff, 0x1b1d21ff, 0x1d1d1d61 },
        .on_surface_accent = .{ 0xc0d9ffff, 0xc0d9ffff, 0xc0d9ffff, 0xc0d9ffff, 0xd7d7d761 },
        .accent = .{ 0x2269cdff, 0x2c6fd0ff, 0x2e71d0ff, 0x3575d2ff, 0x6d6d6d61 },
        .on_accent = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .accent_container = .{ 0x193763ff, 0x274470ff, 0x2a4873ff, 0x34517cff, 0x38383861 },
        .on_accent_container = .{ 0xdae9ffff, 0xdae9ffff, 0xdae9ffff, 0xdae9ffff, 0xe8e8e861 },
        .secondary_container = .{ 0x242c37ff, 0x313945ff, 0x343c48ff, 0x3e4652ff, 0x2b2b2b61 },
        .on_secondary_container = .{ 0xe0e9f6ff, 0xe0e9f6ff, 0xe0e9f6ff, 0xe0e9f6ff, 0xe8e8e861 },
        .danger = .{ 0xba453eff, 0xbd4d45ff, 0xbe4f46ff, 0xc0544cff, 0x71717161 },
        .on_danger = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .danger_container = .{ 0x4c1d19ff, 0x5a2b26ff, 0x5d2e29ff, 0x673833ff, 0x2e2e2e61 },
        .on_danger_container = .{ 0xffdbd6ff, 0xffdbd6ff, 0xffdbd6ff, 0xffdbd6ff, 0xe4e4e461 },
        .warning = .{ 0xffc673ff, 0xffca80ff, 0xffcc84ff, 0xffcf8dff, 0xd1d1d161 },
        .on_warning = .{ 0x180d00ff, 0x180d00ff, 0x180d00ff, 0x180d00ff, 0x0f0f0f61 },
        .warning_container = .{ 0x3e2907ff, 0x4c3616ff, 0x4f3919ff, 0x5a4324ff, 0x2e2e2e61 },
        .on_warning_container = .{ 0xfee3bfff, 0xfee3bfff, 0xfee3bfff, 0xfee3bfff, 0xe8e8e861 },
        .success = .{ 0x06823bff, 0x16853fff, 0x198540ff, 0x218744ff, 0x6c6c6c61 },
        .on_success = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .success_container = .{ 0x0f3419ff, 0x1d4126ff, 0x214429ff, 0x2c4e33ff, 0x2b2b2b61 },
        .on_success_container = .{ 0xcfeed4ff, 0xcfeed4ff, 0xcfeed4ff, 0xcfeed4ff, 0xe4e4e461 },
        .selection = .{ 0x1f447bff, 0x2f5285ff, 0x335588ff, 0x3f5f90ff, 0x45454561 },
        .on_selection = .{ 0xf5f9feff, 0xf5f9feff, 0xf5f9feff, 0xf5f9feff, 0xf8f8f861 },
        .outline = .{ 0x9ea2a7ff, 0x9ea2a7ff, 0x9ea2a7ff, 0x9ea2a7ff, 0xa1a1a161 },
        .outline_muted = .{ 0x34373bff, 0x34373bff, 0x34373bff, 0x34373bff, 0x34373bff },
        .focus = .{ 0x7fb3ffff, 0x7fb3ffff, 0x7fb3ffff, 0x7fb3ffff, 0xb1b1b161 },
        .scrim = .{ 0x0000019e, 0x0000019e, 0x0000019e, 0x0000019e, 0x0000019e },
        .shadow = .{ 0x000000ff, 0x000000ff, 0x000000ff, 0x000000ff, 0x000000ff },
        .rim = .{ 0xffffff13, 0xffffff13, 0xffffff13, 0xffffff13, 0xffffff13 },
    });
    pub const light_high_contrast: ByRole = .init(.{
        .background = .{ 0xffffffff, 0xe5e8edff, 0xdfe2e8ff, 0xced1d7ff, 0xffffffff },
        .surface = .{ 0xffffffff, 0xf4f8fdff, 0xf3f6fbff, 0xedf1f6ff, 0xffffffff },
        .surface_raised = .{ 0xffffffff, 0xe5e8edff, 0xdfe2e8ff, 0xced1d7ff, 0xffffffff },
        .surface_sunken = .{ 0xf0f4f9ff, 0xdadee3ff, 0xd5d8ddff, 0xc5c8cdff, 0xf0f4f9ff },
        .surface_overlay = .{ 0xffffffff, 0xe5e8edff, 0xdfe2e8ff, 0xced1d7ff, 0xffffffff },
        .surface_inverse = .{ 0x090b0fff, 0x181a1eff, 0x1c1e22ff, 0x282b2eff, 0x090b0fff },
        .on_surface = .{ 0x06070aff, 0x06070aff, 0x06070aff, 0x06070aff, 0x07070761 },
        .on_surface_muted = .{ 0x2b2e32ff, 0x2b2e32ff, 0x2b2e32ff, 0x2b2e32ff, 0x2e2e2e61 },
        .on_surface_inverse = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .on_surface_accent = .{ 0x002e6bff, 0x002e6bff, 0x002e6bff, 0x002e6bff, 0x31313161 },
        .accent = .{ 0x004395ff, 0x004aa3ff, 0x014ca6ff, 0x1152aaff, 0x48484861 },
        .on_accent = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .accent_container = .{ 0xe0ecffff, 0xe2eeffff, 0xe3eeffff, 0xe5efffff, 0xebebeb61 },
        .on_accent_container = .{ 0x00183fff, 0x00183fff, 0x00183fff, 0x00183fff, 0x1b1b1b61 },
        .secondary_container = .{ 0xedf4ffff, 0xe6edf9ff, 0xe4ecf7ff, 0xdfe7f3ff, 0xf3f3f361 },
        .on_secondary_container = .{ 0x091629ff, 0x091629ff, 0x091629ff, 0x091629ff, 0x16161661 },
        .danger = .{ 0x901114ff, 0x96201eff, 0x972320ff, 0x9b2b27ff, 0x4d4d4d61 },
        .on_danger = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .danger_container = .{ 0xffedebff, 0xffefecff, 0xffefedff, 0xfff0eeff, 0xf2f2f261 },
        .on_danger_container = .{ 0x5d0004ff, 0x5d0004ff, 0x5d0004ff, 0x5d0004ff, 0x2e2e2e61 },
        .warning = .{ 0xffe3beff, 0xffe5c3ff, 0xffe6c5ff, 0xffe8c9ff, 0xe8e8e861 },
        .on_warning = .{ 0x030100ff, 0x030100ff, 0x030100ff, 0x030100ff, 0x02020261 },
        .warning_container = .{ 0xfff1dfff, 0xfff2e2ff, 0xfff3e2ff, 0xfff4e4ff, 0xf3f3f361 },
        .on_warning_container = .{ 0x362200ff, 0x362200ff, 0x362200ff, 0x362200ff, 0x26262661 },
        .success = .{ 0x005a26ff, 0x005f28ff, 0x006029ff, 0x00632bff, 0x4a4a4a61 },
        .on_success = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .success_container = .{ 0xe3f8e7ff, 0xe6f9e9ff, 0xe6f9e9ff, 0xe8f9ebff, 0xf2f2f261 },
        .on_success_container = .{ 0x003011ff, 0x003011ff, 0x003011ff, 0x003011ff, 0x26262661 },
        .selection = .{ 0xdae9ffff, 0xddebffff, 0xdeebffff, 0xe0edffff, 0xe8e8e861 },
        .on_selection = .{ 0x010203ff, 0x010203ff, 0x010203ff, 0x010203ff, 0x02020261 },
        .outline = .{ 0x3b3d41ff, 0x3b3d41ff, 0x3b3d41ff, 0x3b3d41ff, 0x3d3d3d61 },
        .outline_muted = .{ 0x83868bff, 0x83868bff, 0x83868bff, 0x83868bff, 0x83868bff },
        .focus = .{ 0x004395ff, 0x004395ff, 0x004395ff, 0x004395ff, 0x48484861 },
        .scrim = .{ 0x00000099, 0x00000099, 0x00000099, 0x00000099, 0x00000099 },
        .shadow = .{ 0x0b0d11ff, 0x0b0d11ff, 0x0b0d11ff, 0x0b0d11ff, 0x0b0d11ff },
        .rim = .{ 0x00000033, 0x00000033, 0x00000033, 0x00000033, 0x00000033 },
    });
    pub const dark_high_contrast: ByRole = .init(.{
        .background = .{ 0x010203ff, 0x0a0c0fff, 0x0e1013ff, 0x1a1c20ff, 0x010203ff },
        .surface = .{ 0x020305ff, 0x0e1013ff, 0x121417ff, 0x1e2024ff, 0x020305ff },
        .surface_raised = .{ 0x07090cff, 0x16181cff, 0x1a1c20ff, 0x26282cff, 0x07090cff },
        .surface_sunken = .{ 0x000101ff, 0x06080bff, 0x0a0c0fff, 0x16191cff, 0x000101ff },
        .surface_overlay = .{ 0x0d1013ff, 0x1c1f22ff, 0x202326ff, 0x2c2f33ff, 0x0d1013ff },
        .surface_inverse = .{ 0xffffffff, 0xeef2f7ff, 0xebeff4ff, 0xe1e5eaff, 0xffffffff },
        .on_surface = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .on_surface_muted = .{ 0xe5e8edff, 0xe5e8edff, 0xe5e8edff, 0xe5e8edff, 0xe8e8e861 },
        .on_surface_inverse = .{ 0x020305ff, 0x020305ff, 0x020305ff, 0x020305ff, 0x03030361 },
        .on_surface_accent = .{ 0xdae9ffff, 0xdae9ffff, 0xdae9ffff, 0xdae9ffff, 0xe8e8e861 },
        .accent = .{ 0x004395ff, 0x004aa3ff, 0x014ca6ff, 0x1152aaff, 0x48484861 },
        .on_accent = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .accent_container = .{ 0x07254fff, 0x18345dff, 0x1c3861ff, 0x28436bff, 0x26262661 },
        .on_accent_container = .{ 0xeff6ffff, 0xeff6ffff, 0xeff6ffff, 0xeff6ffff, 0xf5f5f561 },
        .secondary_container = .{ 0x131b26ff, 0x212935ff, 0x252d39ff, 0x303845ff, 0x1b1b1b61 },
        .on_secondary_container = .{ 0xeff6ffff, 0xeff6ffff, 0xeff6ffff, 0xeff6ffff, 0xf5f5f561 },
        .danger = .{ 0x901114ff, 0x96201eff, 0x972320ff, 0x9b2b27ff, 0x4d4d4d61 },
        .on_danger = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .danger_container = .{ 0x3b0d0bff, 0x4a1d1aff, 0x4e211dff, 0x592d29ff, 0x1f1f1f61 },
        .on_danger_container = .{ 0xffedebff, 0xffedebff, 0xffedebff, 0xffedebff, 0xf2f2f261 },
        .warning = .{ 0xffe3beff, 0xffe5c3ff, 0xffe6c5ff, 0xffe8c9ff, 0xe8e8e861 },
        .on_warning = .{ 0x030100ff, 0x030100ff, 0x030100ff, 0x030100ff, 0x02020261 },
        .warning_container = .{ 0x2d1b00ff, 0x3d2908ff, 0x412d0dff, 0x4d381aff, 0x1f1f1f61 },
        .on_warning_container = .{ 0xfff3e4ff, 0xfff3e4ff, 0xfff3e4ff, 0xfff3e4ff, 0xf5f5f561 },
        .success = .{ 0x005a26ff, 0x005f28ff, 0x006029ff, 0x00632bff, 0x4a4a4a61 },
        .on_success = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .success_container = .{ 0x00250bff, 0x10331aff, 0x14371eff, 0x214229ff, 0x1d1d1d61 },
        .on_success_container = .{ 0xe3f8e7ff, 0xe3f8e7ff, 0xe3f8e7ff, 0xe3f8e7ff, 0xf2f2f261 },
        .selection = .{ 0x0e3368ff, 0x214375ff, 0x254778ff, 0x325281ff, 0x35353561 },
        .on_selection = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffff61 },
        .outline = .{ 0xb4b8bdff, 0xb4b8bdff, 0xb4b8bdff, 0xb4b8bdff, 0xb7b7b761 },
        .outline_muted = .{ 0x6f7276ff, 0x6f7276ff, 0x6f7276ff, 0x6f7276ff, 0x6f7276ff },
        .focus = .{ 0xb5d3ffff, 0xb5d3ffff, 0xb5d3ffff, 0xb5d3ffff, 0xd1d1d161 },
        .scrim = .{ 0x000000b8, 0x000000b8, 0x000000b8, 0x000000b8, 0x000000b8 },
        .shadow = .{ 0x000000ff, 0x000000ff, 0x000000ff, 0x000000ff, 0x000000ff },
        .rim = .{ 0xffffff38, 0xffffff38, 0xffffff38, 0xffffff38, 0xffffff38 },
    });
};

pub const TextStyle = struct { size: f32, line_height: f32, letter_spacing: f32 };

pub const text_styles_at_1: std.EnumArray(design.TypeRole, TextStyle) = .init(.{
    .caption = .{ .size = 11.11, .line_height = 16, .letter_spacing = 0.111 },
    .label = .{ .size = 13.33, .line_height = 20, .letter_spacing = 0.089 },
    .label_strong = .{ .size = 13.33, .line_height = 20, .letter_spacing = 0.089 },
    .body = .{ .size = 16, .line_height = 24, .letter_spacing = 0 },
    .body_strong = .{ .size = 16, .line_height = 24, .letter_spacing = 0 },
    .code = .{ .size = 16, .line_height = 24, .letter_spacing = 0 },
    .numeric = .{ .size = 16, .line_height = 24, .letter_spacing = 0 },
    .title = .{ .size = 19.2, .line_height = 28, .letter_spacing = -0.077 },
    .headline = .{ .size = 23.04, .line_height = 32, .letter_spacing = -0.203 },
    .display = .{ .size = 33.18, .line_height = 40, .letter_spacing = -0.664 },
});
pub const text_styles_at_1_5: std.EnumArray(design.TypeRole, TextStyle) = .init(.{
    .caption = .{ .size = 16.67, .line_height = 24, .letter_spacing = -0.014 },
    .label = .{ .size = 20, .line_height = 28, .letter_spacing = -0.1 },
    .label_strong = .{ .size = 20, .line_height = 28, .letter_spacing = -0.1 },
    .body = .{ .size = 24, .line_height = 32, .letter_spacing = -0.24 },
    .body_strong = .{ .size = 24, .line_height = 32, .letter_spacing = -0.24 },
    .code = .{ .size = 24, .line_height = 32, .letter_spacing = -0.24 },
    .numeric = .{ .size = 24, .line_height = 32, .letter_spacing = -0.24 },
    .title = .{ .size = 27.38, .line_height = 36, .letter_spacing = -0.389 },
    .headline = .{ .size = 31.23, .line_height = 40, .letter_spacing = -0.594 },
    .display = .{ .size = 40.63, .line_height = 48, .letter_spacing = -0.813 },
});

/// Each category's resolved fill, the text on it, its container and the
/// text on that, as `0xRRGGBBAA`.
pub const ByCategory = std.EnumArray(design.Category, [4]u32);

pub const categories = struct {
    pub const light: ByCategory = .init(.{
        .blue = .{ 0x2269cdff, 0xffffffff, 0xdae9ffff, 0x003981ff },
        .violet = .{ 0x7654beff, 0xffffffff, 0xe9e3ffff, 0x45277bff },
        .rose = .{ 0xac4072ff, 0xffffffff, 0xffdde9ff, 0x6c1440ff },
        .coral = .{ 0xb73f2aff, 0xffffffff, 0xffe0d9ff, 0x740f00ff },
        .amber = .{ 0x975f00ff, 0xffffffff, 0xfce3c8ff, 0x573400ff },
        .green = .{ 0x14833eff, 0xffffffff, 0xd4f1d8ff, 0x004b1eff },
        .teal = .{ 0x007d7eff, 0xffffffff, 0xcef0efff, 0x004747ff },
        .graphite = .{ 0x666e79ff, 0xffffffff, 0xe5e8ecff, 0x383e46ff },
    });
    pub const dark: ByCategory = .init(.{
        .blue = .{ 0x2269cdff, 0xffffffff, 0x193763ff, 0xdae9ffff },
        .violet = .{ 0x7654beff, 0xffffffff, 0x3b2e5dff, 0xe9e3ffff },
        .rose = .{ 0xac4072ff, 0xffffffff, 0x55263aff, 0xffdde9ff },
        .coral = .{ 0xb73f2aff, 0xffffffff, 0x5a261cff, 0xffe0d9ff },
        .amber = .{ 0x975f00ff, 0xffffffff, 0x4f3005ff, 0xfbe4caff },
        .green = .{ 0x14833eff, 0xffffffff, 0x194224ff, 0xd5f0d9ff },
        .teal = .{ 0x007d7eff, 0xffffffff, 0x064141ff, 0xd0efefff },
        .graphite = .{ 0x666e79ff, 0xffffffff, 0x35383dff, 0xe5e8ecff },
    });
    pub const light_high_contrast: ByCategory = .init(.{
        .blue = .{ 0x004395ff, 0xffffffff, 0xe0ecffff, 0x00183fff },
        .violet = .{ 0x512b92ff, 0xffffffff, 0xece7ffff, 0x22004bff },
        .rose = .{ 0x7f124cff, 0xffffffff, 0xffe2ecff, 0x37001dff },
        .coral = .{ 0x871300ff, 0xffffffff, 0xffe4dfff, 0x380400ff },
        .amber = .{ 0x653e00ff, 0xffffffff, 0xfee7ceff, 0x281600ff },
        .green = .{ 0x005725ff, 0xffffffff, 0xd8f4ddff, 0x00220aff },
        .teal = .{ 0x005353ff, 0xffffffff, 0xd3f3f2ff, 0x002020ff },
        .graphite = .{ 0x414853ff, 0xffffffff, 0xe9ebefff, 0x161b22ff },
    });
    pub const dark_high_contrast: ByCategory = .init(.{
        .blue = .{ 0x004395ff, 0xffffffff, 0x07254fff, 0xeff6ffff },
        .violet = .{ 0x512b92ff, 0xffffffff, 0x2a1c49ff, 0xf6f3ffff },
        .rose = .{ 0x7f124cff, 0xffffffff, 0x411328ff, 0xfff1f6ff },
        .coral = .{ 0x871300ff, 0xffffffff, 0x46130aff, 0xfff2efff },
        .amber = .{ 0x653e00ff, 0xffffffff, 0x382000ff, 0xfff3e6ff },
        .green = .{ 0x005725ff, 0xffffffff, 0x042f12ff, 0xe9fbebff },
        .teal = .{ 0x005353ff, 0xffffffff, 0x002d2dff, 0xe5fafaff },
        .graphite = .{ 0x414853ff, 0xffffffff, 0x23272bff, 0xf3f5f8ff },
    });
};

pub const accent_presets = [_]design.Oklch{
    .{ .lightness = 0.55, .chroma = 0.17, .hue = 258 },
    .{ .lightness = 0.55, .chroma = 0.16, .hue = 295 },
    .{ .lightness = 0.55, .chroma = 0.15, .hue = 355 },
    .{ .lightness = 0.55, .chroma = 0.16, .hue = 32 },
    .{ .lightness = 0.55, .chroma = 0.14, .hue = 70 },
    .{ .lightness = 0.55, .chroma = 0.14, .hue = 150 },
    .{ .lightness = 0.55, .chroma = 0.11, .hue = 195 },
    .{ .lightness = 0.55, .chroma = 0.02, .hue = 258 },
};
