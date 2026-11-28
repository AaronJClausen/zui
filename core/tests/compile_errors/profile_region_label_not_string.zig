const zui_profile = @import("zui_profile");

var cache: [64]u8 = undefined;

export fn labelCache() void {
    zui_profile.region(@as(u32, 7), &cache);
}
