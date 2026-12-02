## 27-locale:02-catalogs — Message catalogs

An application's text comes from catalogs, one per language, checked at
comptime.

**Grounding** (at `9647de6`). As `27-locale:01-localization-in-spec`'s.
Contract mistakes are compile errors pinned by a case each
(`core/tests/compile_errors/`, `compile_error_cases` in
`core/build.zig`).

**Plan.** `core/zui_locale/`: the catalog type, keys and typed
placeholders; a missing key, an extra key, or a placeholder whose name
or type differs from the base language's is a `@compileError` naming the
language, the key and what differs; run-time catalogs are checked the
same way as they load, and one that fails is refused whole and reported.
The fallback chain is resolved once per locale change, not per message.

**Done when.**

- [x] each compile error has its case, with its complete message
- [x] a run-time catalog with a missing key falls back for that key and
  is reported in `Diagnostics`
- [x] looking a message up costs no more than an array index, shown by
  `zig build counts`

**Waits for** `27-locale:01-localization-in-spec`.

**Spec.** §19.13.

**Status.** Done. `core/zui_locale/`, the `zui_locale` module, tested in
shard 1 of the unit tests: `Catalog`, its `Key`, the seven typed
placeholders, `text`, `format` and `capacity`; the fallback chain,
resolved into a table of one entry a key once per change of locale;
`follow`, `select`, `choose`, `selected`, `direction` and `mirrored`;
catalogs loaded at run time, refused whole or by message as §19.13.7
says; `Diagnostics`; and the limits of §19.13.10. Every compile error of
§19.13.11 that needs no CLDR data has its case
(`core/tests/compile_errors/locale_*.zig`), and so do fourteen of the
module's own: a `}` with no `{`; an `int`'s or a `date`'s option; a
plural message lacking `other`, with an unknown field, with no chooser
or two, or with a form not a string; a message not UTF-8; one of more
than 255 placeholders, or with one placeholder written two ways;
arguments not a struct; an unknown field of the configuration or of
`runtime`; and `pseudo = true`, until `27-locale:04-pseudo-locale`. A
catalog whose only parent is the base, such as `en-GB` over `en`, must
have every key, as §19.13.1 says.

Formatting goes through `zui_locale.LocaleData`, one entry a declared
locale. Until `27-locale:03-plurals-and-formatting` every entry is
CLDR's root, with ASCII digits, no grouping, `-`, `.` and `%` after,
`yyyy-MM-dd` and `y MMM d`, `HH:mm` and `HH:mm:ss`, English names and
Monday first, and its reading direction from a list of right-to-left
languages and scripts; a plural message takes `one` for 1 and `other`
otherwise. 03 replaces `locale_data.forTag` with CLDR's tables.

`zig build counts` gains two scenarios: 1,000 lookups of messages
without placeholders cost 10,726 instructions a frame, of which
`beginFrame` is about 7,190, so about 3.2 a lookup with the store of its
result; 1,000 of a message with an `int` cost 364,238, about 357 a
lookup. Every other scenario is +0.00%. `zig build test`: 895 to 922
tests, 234 to 271 steps.
