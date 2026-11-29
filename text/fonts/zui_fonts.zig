//! The typefaces zui bundles, each the bytes of its TrueType file. Only
//! what an application references is embedded in it.
//!
//! ```zig
//! var text: zui_truetype.Text = .{};
//! const body = try text.addFont(zui_fonts.atkinson_hyperlegible_regular);
//! const code = try text.addFont(zui_fonts.liberation_mono_regular);
//! ```

const std = @import("std");

/// Atkinson Hyperlegible Regular, from the Braille Institute, under the SIL
/// Open Font License 1.1 (`OFL.txt`).
pub const atkinson_hyperlegible_regular: []const u8 = @embedFile("AtkinsonHyperlegible-Regular.ttf");

/// Atkinson Hyperlegible Bold, from the Braille Institute, under the SIL
/// Open Font License 1.1 (`OFL.txt`).
pub const atkinson_hyperlegible_bold: []const u8 = @embedFile("AtkinsonHyperlegible-Bold.ttf");

/// Atkinson Hyperlegible Italic, from the Braille Institute, under the SIL
/// Open Font License 1.1 (`OFL.txt`).
pub const atkinson_hyperlegible_italic: []const u8 = @embedFile("AtkinsonHyperlegible-Italic.ttf");

/// Atkinson Hyperlegible Bold Italic, from the Braille Institute, under the
/// SIL Open Font License 1.1 (`OFL.txt`).
pub const atkinson_hyperlegible_bold_italic: []const u8 = @embedFile("AtkinsonHyperlegible-BoldItalic.ttf");

/// Liberation Mono Regular, from Red Hat, under the SIL Open Font License
/// 1.1 (`LiberationMono-LICENSE.txt`).
pub const liberation_mono_regular: []const u8 = @embedFile("LiberationMono-Regular.ttf");

/// Comic Neue Regular 2.003, by Craig Rozynski and Hrant Papazian, under
/// the SIL Open Font License 1.1 (`ComicNeue-OFL.txt`): rounded, informal
/// letters in the shapes a child learns to write. From
/// github.com/google/fonts at 23bf052, `ofl/comicneue/ComicNeue-Regular.ttf`,
/// SHA-256 a0ee5a37c8b27c4db0700137d928598b1e23b0089e1546a8961909176b779360.
pub const comic_neue_regular: []const u8 = @embedFile("ComicNeue-Regular.ttf");

/// Comic Neue Bold 2.003, by Craig Rozynski and Hrant Papazian, under the
/// SIL Open Font License 1.1 (`ComicNeue-OFL.txt`). From
/// github.com/google/fonts at 23bf052, `ofl/comicneue/ComicNeue-Bold.ttf`,
/// SHA-256 3e7e5fccfd7e0788f317b43312151c1bd5cf058c9697a8d83eac3939050bd61e.
pub const comic_neue_bold: []const u8 = @embedFile("ComicNeue-Bold.ttf");

/// 51 of Tabler Icons' glyphs, by Paweł Kuna, under the MIT licence
/// (`TablerIcons-LICENSE.txt`): those `zui_icons.Name` lists, at the
/// codepoints `zui_icons.codepoint` gives. Cut from `@tabler/icons-webfont`
/// 3.52.0's `dist/fonts/tabler-icons.ttf` with
/// `pyftsubset tabler-icons.ttf --unicodes=<each codepoint> --no-hinting --layout-features='' --output-file=TablerIcons-Subset.ttf`.
///
/// ```zig
/// const icons = try text.addFont(zui_fonts.tabler_icons);
/// ui.text(zui_icons.utf8(.search), .{ .font = icons, .size = 20 });
/// ```
pub const tabler_icons: []const u8 = @embedFile("TablerIcons-Subset.ttf");

/// The licence each font is distributed under, to ship beside an
/// application that embeds the font.
pub const licences = struct {
    pub const atkinson_hyperlegible: []const u8 = @embedFile("OFL.txt");
    pub const liberation_mono: []const u8 = @embedFile("LiberationMono-LICENSE.txt");
    pub const comic_neue: []const u8 = @embedFile("ComicNeue-OFL.txt");
    pub const tabler_icons: []const u8 = @embedFile("TablerIcons-LICENSE.txt");
};

test "every font is a TrueType file" {
    const true_type_version = [_]u8{ 0, 1, 0, 0 };
    for ([_][]const u8{ atkinson_hyperlegible_regular, atkinson_hyperlegible_bold, atkinson_hyperlegible_italic, atkinson_hyperlegible_bold_italic, liberation_mono_regular, comic_neue_regular, comic_neue_bold, tabler_icons }) |font| {
        try std.testing.expectEqualSlices(u8, &true_type_version, font[0..4]);
    }
    try std.testing.expect(std.mem.indexOf(u8, licences.atkinson_hyperlegible, "SIL OPEN FONT LICENSE") != null);
    try std.testing.expect(std.mem.indexOf(u8, licences.liberation_mono, "Red Hat") != null);
    try std.testing.expect(std.mem.indexOf(u8, licences.tabler_icons, "MIT License") != null);
}

test "Comic Neue's two faces are its own, under its licence" {
    inline for (.{ comic_neue_regular, comic_neue_bold }, .{ "Comic Neue Regular", "Comic Neue Bold" }) |font, full_name| {
        try std.testing.expect(containsUtf16BigEndian(font, full_name));
    }
    try std.testing.expect(std.mem.indexOf(u8, licences.comic_neue, "The Comic Neue Project Authors") != null);
    try std.testing.expect(std.mem.indexOf(u8, licences.comic_neue, "SIL OPEN FONT LICENSE") != null);
}

test "the italics are Atkinson Hyperlegible's, under its licence" {
    inline for (.{ atkinson_hyperlegible_italic, atkinson_hyperlegible_bold_italic }, .{ "Atkinson Hyperlegible Italic", "Atkinson Hyperlegible Bold Italic" }) |font, full_name| {
        try std.testing.expect(containsUtf16BigEndian(font, full_name));
    }
    try std.testing.expect(std.mem.indexOf(u8, licences.atkinson_hyperlegible, "Braille Institute") != null);
}

fn containsUtf16BigEndian(haystack: []const u8, comptime ascii: []const u8) bool {
    const encoded = comptime encoded: {
        var bytes: [ascii.len * 2]u8 = undefined;
        for (ascii, 0..) |character, index| bytes[2 * index ..][0..2].* = .{ 0, character };
        break :encoded bytes;
    };
    return std.mem.indexOf(u8, haystack, &encoded) != null;
}
