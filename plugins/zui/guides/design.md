# Decide the design before the code

## The brief

Write these down, a line each, and confirm what you had to guess when
someone is there to ask:

1. Who uses it, where, and how often.
2. The one task it must make quick, and the two after it.
3. Its screens, named with its users' own nouns, and for each the kind:
   browse, document, canvas, dashboard or form.
4. What every screen shows first, and what gives way when room is short.
5. Density: a tool used all day is compact; one used monthly is roomy.
6. Each screen when empty, loading, failed and overfull.
7. Its character in three words, and the accent, shapes and face they
   lead to.

Two apps with different briefs should not look alike. The template's
teal is a placeholder: change it.

## Seeds, not colors

```zig
const base: zui.design.Design = design: {
    var app_design = zui_design.default;
    app_design.name = "the app's design";
    app_design.seeds.accent = .{ .lightness = 0.55, .chroma = 0.12, .hue = 195 };
    app_design.icons = zui_icons.tabler;
    break :design app_design;
};
```

From these, zui resolves every color in light, dark and high contrast,
every text size and every space, and keeps text legible in each.

| Change | Field |
|---|---|
| accent, neutral | `seeds.accent`, `seeds.neutral`, in lightness, chroma and hue |
| how round corners are | `factors.corner_radius`: `.square`, `.sharp`, `.smooth`, `.soft`, `.bubble` |
| how close things are | `factors.spacing`: `.compact` to `.roomy` |
| type scale | `type.ratio`, `type.body_size` |
| fonts | `load`, from `zui_fonts` or your own file with its licence |

`zui_themes` holds whole designs to start from (`professional`,
`tooling`, `nerdy`, `for_children` and more): in `build.zig`,
`zui.builder.dependency("zui_themes", zui_arguments).module("zui_themes")`,
then start `base` from one. Never copy a vendor's fonts, icons, images
or wording.

## In a screen

- One headline, one primary button. Other buttons are `.secondary`.
- Text by role: `.headline`, `.title`, `.body`, `.label`, `.caption`,
  `.numeric`. `.tone = .muted` for what is read second.
- Space by tier: `.s` within a group, `.m` or `.l` between, `.xl`
  around.
- Group with space before lines, and lines before boxes. Not everything
  is a card.
- Color says something: accent for what acts or is chosen, danger,
  warning and success for state. Never color alone.
- Words: the verb on the button ("Export report"), the fix in the error.
