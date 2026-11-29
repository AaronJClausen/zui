/// What kind of software a design is made for, which an application that
/// offers several designs groups them by, in this order.
pub const Kind = enum { desktop, application, website, game };

/// The face a design sets its text in, which the application maps to a
/// font it has: a design is data, so it names a face and embeds none.
/// `code` and `numeric` stay in the application's monospace font
/// whatever the face.
///
/// ```zig
/// app_design.type.fonts = switch (zui_themes.profiles.nerdy.face) {
///     .application => .{ .regular = @intFromEnum(FontId.atkinson_regular), .strong = @intFromEnum(FontId.atkinson_bold), .monospace = @intFromEnum(FontId.liberation_mono) },
///     .monospace => .{ .regular = @intFromEnum(FontId.liberation_mono), .strong = @intFromEnum(FontId.liberation_mono), .monospace = @intFromEnum(FontId.liberation_mono) },
///     .comic_neue => .{ .regular = @intFromEnum(FontId.comic_neue), .strong = @intFromEnum(FontId.comic_neue_bold), .monospace = @intFromEnum(FontId.liberation_mono) },
/// };
/// ```
pub const Face = enum {
    /// The application's own text face, in its regular, bold and italics.
    application,
    /// The application's monospace face, in every text role and weight.
    monospace,
    /// Comic Neue, `zui_fonts.comic_neue_regular` and
    /// `zui_fonts.comic_neue_bold`, which has no italic in zui.
    comic_neue,
};

/// What a design asks of the application beside its `zui.design.Design`.
pub const Profile = struct {
    kind: Kind,
    face: Face = .application,
};
