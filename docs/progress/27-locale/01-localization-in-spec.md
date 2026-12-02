## 27-locale:01-localization-in-spec — Localization, in the spec

SPEC.md states `zui_locale`: its catalogs, its formatting and how an
application chooses a locale.

**Grounding** (at `bba1378`). SPEC.md §1's non-goals no longer list
localization (`SPEC.md:90`): stage 15 removed the row, and
ARCHITECTURE.md §6 already gives number, date and plural formatting to
`zui_locale`, stage 27. `Environment.locale` is a BCP 47 tag of up to 23
bytes that zui only reports (SPEC.md §7.2), and the Windows and web
hosts report it (`hosts/native/windows/host.zig:785`,
`hosts/web/src/host.zig:1164`); `ReadingDirection` mirrors the root.
SPEC.md §19 leaves formatting a picker's date for a locale to the
application, which passes its month and weekday names as `DateNames`
(`SPEC.md:3884`).

**Plan.** Remove the non-goal and write SPEC.md §19's section for
`zui_locale`, a module on the public API: a catalog per language as a
ZON file, its keys an enum made at comptime from the base language's;
placeholders typed, so a message's arguments are checked where it is
used; a fallback chain from the most specific tag to the base language
(`fr-CA`, `fr`, `en`); catalogs compiled in, or loaded at run time into
a fixed buffer and checked as they load; the plural rules and the number
and date patterns of Unicode's CLDR, generated into tables at build time
for the locales an application declares; formatting into the frame's
text, with each message's longest result across its languages known at
comptime. The pickers' `DateNames` come from the locale. An application
follows `Environment.locale` or chooses its own, and the reading
direction follows the language.

**Done when.**

- [x] SPEC.md has the section, with every API and each compile error's
  message, and §1 lists no non-goal that excludes localization
- [x] ARCHITECTURE.md §6 names where it lives

**To settle.** Whether to take CLDR's data whole for the declared
locales or a subset; default: plural rules, decimal and grouping
symbols, and the short and medium date and time patterns.

**Waits for** nothing.

**Spec.** §1, §7.2, §19.2.1, §19.13.

**Status.** Done. SPEC.md §19.13 specifies `zui_locale`: catalogs, typed
placeholders and their compile errors, the fallback chain, run-time
catalogs and `zui_locale.Diagnostics`, CLDR's plurals, numbers and dates
and the pseudo-locales; the *To settle* took its default, recorded in
`roadmap/decisions.md`.
