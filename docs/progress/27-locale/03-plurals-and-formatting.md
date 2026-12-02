## 27-locale:03-plurals-and-formatting — Plurals, numbers and dates

A message's plural form, and its numbers and dates, follow the locale.

**Grounding** (at `3f4f913`). `zui_locale` formats numbers, dates and
plurals through `LocaleData`, one entry a declared locale, which
`locale_data.forTag` gives CLDR's root for every tag
(`core/zui_locale/locale_data.zig`), and reads a reading direction from
a list of right-to-left languages.

**Plan.** CLDR's plural rules, cardinal and ordinal, generated for the
declared locales; numbers with the locale's decimal and grouping
symbols, percentages and a fixed number of fraction digits; dates and
times in the locale's short and medium patterns, on a 12- or 24-hour
clock as the locale says. Each writes into a buffer whose size is known
at comptime, so formatting never allocates or cuts.

**Done when.**

- [x] CLDR's plural test data passes for every generated locale
- [x] the same number and date read correctly in English, German,
  French, Arabic and Japanese, against CLDR's examples

**Waits for** `27-locale:02-catalogs`.

**Spec.** §19.13.

**Status.** Done. `zig build cldr` fetches CLDR 49.0.0's JSON
(`cldr-49.0.0-json-full.zip`, 73 MB, the one archive the release
publishes), a lazy dependency pinned by hash in `core/build.zig.zon`
that no other step fetches, and `core/zui_locale/cldr/generate.zig`
writes from it a table for each of the 421 locales of CLDR's modern
coverage, the 96 plural rule sets they use as Zig functions of an
integer with CLDR's integer samples beside them, an index, and CLDR's
licence: 816 KB, the largest file 91 KB, the largest table 2.2 KB, and
the same bytes on every run. `locale_data.forTag` reads a declared tag's
table, or its nearest parent's by CLDR's `parentLocales`, its truncation
and its likely script, and a tag with none is
`"zui_locale: CLDR has no data for the locale tlh"`; a table is analyzed
only when a catalog declares its locale. A plural message takes the form
its language's cardinal or ordinal rules give its chooser, and lacking a
form they choose for an integer, or having one they never choose, is a
compile error (`locale_lacks_form`, `locale_never_chosen_form`) and a
run-time catalog's refusal in the same words; `other` may always be
given, since Russian's, Polish's, Ukrainian's and Belarusian's rules
choose it for no integer, which SPEC.md §19.13.6 now says. Numbers have
the default numbering system's digits, the locale's symbols, the group
sizes of its decimal and percent patterns and its fewest grouped digits,
which §19.13.6 now lists; dates and times the short and medium patterns,
their join, month and weekday names, `AM` and `PM`, and for `zh-Hant`'s
`B` the flexible day periods, which §19.13.6 now lists too; the first
weekday comes from `weekData` and the direction from the character
order. Every integer of every sample of every generated locale gives its
category; one number, one date and one time read as CLDR writes them in
English, German, French, Arabic and Japanese, and in Arabic-Indic digits
in `ar-EG`. `zig build test`: 932 to 940 tests, 272 to 275 steps.
`zig build counts`: 1,000 lookups of a message with an `int` cost
365,752 instructions a frame, +0.42% for English's grouping; every other
scenario is +0.00%. `zig build check`, median of three after a change to
`core/tests/instantiate.zig`: 41.9 s before, 44.0 s after, on a machine
shared with three other builds.
