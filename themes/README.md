# zui_themes

Designs an application resolves with `zui_design` in place of
`zui_design.default`, each a `zui.design.Design` made from presets,
seeds, type, shapes, spacing and motion alone. A design is data in the
core's vocabulary, so the module imports only `zui`.

The design languages of the desktops zui runs on:

| Design | Language | Accent | Body text | Corners |
|---|---|---|---|---|
| `zui_themes.fluent` | Windows 11's Fluent 2, as WinUI 3 draws it | #0078D4 | 14 on a 1.2 scale | 4 for controls and cards, 8 for flyouts and dialogs |
| `zui_themes.libadwaita` | GNOME's, as libadwaita draws it | #3584E4 | Adwaita Sans' 11 pt, 14.67, on a 1.18 scale | 8 for buttons, 16 for cards and popovers, pill chips |
| `zui_themes.breeze` | KDE Plasma's Breeze | #3DAEE9 | Noto Sans' 10 pt, 13.33, on a 1.16 scale | 4 everywhere |

And fifteen for kinds of software, each pushing a different part of the
vocabulary. The first nine are `Kind.application`, then `fun`,
`maximalist` and `niche` are `website`, and `futuristic`, `dystopian`
and `alien` are `game`:

| Design | For | Accent | Body text | Face | Corners | Spacing |
|---|---|---|---|---|---|---|
| `zui_themes.professional` | office software, a CRM, accounting | #3B5B8C, chroma 0.09 | 14 on a 1.15 scale | the application's | `sharp`, `smooth` menus and dialogs | comfortable is the default's compact |
| `zui_themes.tooling` | editors, debuggers, profilers | #0E7C86 | 13 on a 1.125 scale, data in monospace | the application's | `square` but the indicator | roomy is the default's compact |
| `zui_themes.colourful` | creative and playful software | #C026D3, chroma 0.26, on a mint neutral | 16 on a 1.25 scale | the application's | `smooth` and `soft`, continuous | the default's |
| `zui_themes.for_children` | learning games, readers, drawing | #7C4DFF on a cream neutral | 18 on a 1.25 scale | Comic Neue | `soft` and pills, continuous | compact is the default's comfortable |
| `zui_themes.nerdy` | terminal companions, package managers | #00C853 on a green-black neutral, success moved to cyan | 14 on a 1.2 scale | monospace throughout | `sharp` and `square`, chamfered | the default's |
| `zui_themes.social` | chats, feeds, forums | #F7267A, chroma 0.24 | 15 on a 1.2 scale | the application's | pills for buttons, chips, avatars | the default's |
| `zui_themes.angular` | tactical tools, dashboards, sports | #E4572E on grey | 15 on a 1.333 scale | the application's | `smooth` and `soft`, every corner chamfered, chips and indicators cut to hexagons and diamonds | the default's |
| `zui_themes.boring` | admin panels, plain forms | #5F6B7A, chroma 0.028 | 14 on a 1.125 scale | the application's | the default's | the default's, no animation |
| `zui_themes.hobby` | journals, planners, controllers | #8A5A2B on linen, earth-toned categories | 15 on a 1.2 scale | the application's | `smooth` | the default's, unhurried |
| `zui_themes.fun` | quizzes, toys, landing pages | #FF7A1A on a pale sky | 16 on a 1.333 scale | the application's | `soft`, pill chips and indicators | the default's, pressed to 90% |
| `zui_themes.maximalist` | festivals, portfolios, labels | #6A00F4, chroma 0.28, on a rose-lilac neutral | 16 on a 1.5 scale | the application's | pill controls on `sharp` cards, continuous | wider than the default's at every tier |
| `zui_themes.niche` | forums, zines, wikis | #9ACD00 on mauve, all three status hues moved | 14 on a 1.5 scale | the application's | `square` boxes, pill chips, images and indicators | the default's |
| `zui_themes.futuristic` | space and sci-fi games | #00A8E8 on a cold white | 15 on a 1.25 scale | the application's | `smooth`, continuous | the default's, crisp |
| `zui_themes.dystopian` | regime, ruin and survival games | #A39A3B on concrete | 14 on a 1.333 scale | monospace throughout | `sharp` and `square` | the default's, heavy |
| `zui_themes.alien` | first contact, exploration games | #7DDF3A on violet, all three status hues moved | 15 on a 1.25 scale | the application's | `soft` and pills, continuous | the default's, swaying |

Each changes the default's seeds (its accent, its neutral and, where it
says so, its status hues), its type scale, its shape roles, its presets
(`Design.factors`: its face, its corner shape and its control's corner
radius), its spacing table where it spaces differently, and its motion,
and keeps the resolver's rules and its pages, so each meets the same
contrast targets as the default in light and dark at both ends of the
contrast dial, at every density and under every color adjustment the
user may choose, and at nine positions of the dial between. Each value's
source is in a note beside it in `fluent.zig`, `libadwaita.zig` and
`breeze.zig`: learn.microsoft.com's Windows design pages for Fluent;
libadwaita's stylesheets (`_colors.scss`, `_palette.scss`,
`_common.scss`, `widgets/_labels.scss`), its CSS variables and
`org.gnome.desktop.interface` for libadwaita; Breeze's colour schemes
and `breezemetrics.h`, Kirigami's `Units` and `Heading`, and
plasma-integration's default fonts for Breeze. The sRGB color each of
the other fifteen seeds is converted from is in its `*_tests.zig`.
Fluent alone gives its chrome and overlays a material, WinUI's light
base acrylic, blurred by 30 under an alpha of 0.9; every other design is
opaque. The accent seeds are the sRGB colors converted to OKLCH, which
the tests check against `zui_color`'s conversion.

## Kinds and faces

Beside each `Design`, `zui_themes.profiles` gives its `Profile` under
the design's name: the `Kind` of software it is for (`desktop`,
`application`, `website` or `game`), which an application offering
several designs groups them by.

A design bundles no font. Its presets name the `zui.design.Face` it sets
its text in, `factors.face`, and the application gives the fonts it has
of each face once, as `zui.design.Typefaces`, pointing each design it
offers at them:

| `zui.design.Face` | Regular and strong | Bundled as |
|---|---|---|
| `application` | the application's own text face | |
| `monospace` | the application's monospace font for every role | `zui_fonts.liberation_mono_regular` |
| `comic_neue` | Comic Neue Regular and Bold, with no italic | `zui_fonts.comic_neue_regular`, `zui_fonts.comic_neue_bold` |

`code` and `numeric` stay in the monospace font whatever the face.

```zig
const typefaces: zui.design.Typefaces = .init(.{
    .application = .{ .fonts = .{ .regular = @intFromEnum(FontId.body), .strong = @intFromEnum(FontId.body_bold), .monospace = @intFromEnum(FontId.mono) } },
    .monospace = .{ .fonts = .{ .regular = @intFromEnum(FontId.mono), .strong = @intFromEnum(FontId.mono), .monospace = @intFromEnum(FontId.mono) } },
    .comic_neue = .{ .fonts = .{ .regular = @intFromEnum(FontId.comic_neue), .strong = @intFromEnum(FontId.comic_neue_bold), .monospace = @intFromEnum(FontId.mono) } },
});
var app_design = zui_themes.for_children;
app_design.type.typefaces = &typefaces;
```

A new design is one file, `src/<name>.zig`, declaring
`pub const <name>: zui.design.Design` and `pub const profile: Profile`,
and one test file, `src/<name>_tests.zig` on `design_checks.zig`;
`src/root.zig` exports both, the design and its entry in `profiles`, and
`src/tests.zig` imports the tests. A face it needs that zui does not
bundle is added to `text/fonts/` and to `zui.design.Face`.

## Using one

Point it at the application's typefaces, then resolve the design
whenever the preferences change, as with the default:

```zig
const app_design: zui.design.Design = design: {
    var language = switch (builtin.os.tag) {
        .windows => zui_themes.fluent,
        else => zui_themes.libadwaita,
    };
    language.type.typefaces = &typefaces;
    break :design language;
};

const preferences: zui_design.Preferences = .from(ui.environment(), app.choices);
if (!std.meta.eql(preferences, app.preferences)) {
    app.preferences = preferences;
    _ = zui_design.resolve(app_design, preferences, &app.tokens);
}
```

The user's accent, which the Windows and Linux hosts report in
`zui.Environment.accent`, replaces the design's accent seed through
`Preferences.from`, and an accent the user chooses, `factors.accent`,
replaces both.

A user changes the look one factor at a time with `zui_design.choose`,
over the design's presets; `densityOf` and `designIndexOf` name what the
factors make, or answer null, "Custom":

```zig
zui_design.choose(&app.choices, app_design.factors, .density, .compact);
zui_design.choose(&app.choices, app_design.factors, .corner_radius, .soft);
const named = zui_design.designIndexOf(app.choices.factors orelse app_design.factors, &offered, app.last_chosen);
```

The package is reached by path, naming the repository's `themes/`
directory in the application's `build.zig.zon`, and its module is
`zui_themes`.

## Limits

- **The desktops' fonts are not bundled.** Segoe UI, Adwaita Sans and
  Noto Sans are the systems' own, so each design sizes the application's
  fonts to the language's x-height when it gives their faces
  (`Design.type.faces`), or draws them at the language's body size when
  it does not.
- **Corners come in five sizes.** A shape role takes a `CornerSize`, so
  libadwaita's 9-unit buttons draw at 8 and its 12- and 15-unit cards
  and popovers at 16; Breeze's 5 draws at 4.
- **The rules are the resolver's.** A design changes seeds and may give
  its pages (`Design.bases`), never a rule, and none of these gives a
  page, so each design's surfaces and text take the default's lightness
  on its own hues: nerdy's page is green-black in dark and a pale green
  in light, not a terminal's black in both. Fluent's success hue is
  moved from WinUI's 143 to 148 so that, under those rules, it stays
  apart from danger under tritanopia.
- **Targets are the resolver's.** Target floors follow
  `Preferences.pointer`, not the design, and control heights the
  spacing, so for children's large targets come from its spacing, its
  text and an application choosing `.pointer = .coarse` for its users.
- **Categories are not held apart under a color adjustment.**
  Colourful's eight categories are told apart by hue in typical vision,
  and each is named in text beside it; maximalist's are the same, and
  hobby's earth tones, at a chroma of 0.1 or less, are told apart least
  of all.
- **A look that needs drawing is not here.** Every design is seeds,
  type, shape, spacing and motion. What a design cannot say in them, a
  bevel, a texture, a frame or a pixel grid, waits for
  `11-polish:50-decorated-designs`; futuristic and alien are a game's
  colors, type and corners, not its panels' glow or its creatures'
  ornament, and dystopian has no grime.
- **Motion** takes each design's durations and the nearest of
  `zui.motion.Easing`'s curves.
- macOS's design is `14-macos:03-macos-skin`; decorated designs, with
  bevels and textures, are `11-polish:50-decorated-designs`.

## Independence

Every design here is an independent re-creation, made from the
languages' public documentation and open-source stylesheets, measured
and written in zui's own vocabulary. zui is not affiliated with or
endorsed by Microsoft, GNOME or KDE; Windows, Fluent, Segoe, GNOME,
libadwaita, Adwaita, KDE, Plasma and Breeze are trademarks of their
owners, named only to say which language a design follows.

No design ships or draws anything of theirs: no font, icon, image,
sound, text or code copied from a vendor, and nothing extracted from an
operating system or its SDKs. A look is reproduced from its values (its
colors, sizes, spacing, corners and motion), never from its assets.

## Building

```sh
zig build test    # resolves each design in every scheme and density, at comptime too, checks each one's own claims, its tokens at each density against those recorded before the factors, and that designIndexOf names it
zig build check
```

The tests import `zui_design` and `zui_color`; the `zui_themes` module
does not.
