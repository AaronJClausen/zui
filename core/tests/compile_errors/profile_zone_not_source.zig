const zui_profile = @import("zui_profile");

export fn decode() void {
    const zone = zui_profile.zone("decode");
    defer zone.end();
}
