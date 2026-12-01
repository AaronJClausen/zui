# 27-locale: Localization

Stage 27 of SPEC.md §21, added after the platform plan at the owner's
request of 2026-11-27: `zui_locale`, a module that makes adding a
language to an application, and reaching a new region, a matter of
adding a file. It replaces the non-goal that left localization to a
library of the application's choosing (SPEC.md §1).

**Done when:** the tour is shown in English, a pseudo-locale, a
right-to-left language and a complex script, chosen at run time; a
missing or mismatched message is a compile error with an exact message;
plurals, numbers and dates follow the locale; and nothing is allocated
after `init`.

**Status.** In progress: 01 done, 02 done, 03 done, 04 done.

## Items

| Item | Status |
|---|---|
| `27-locale:01-localization-in-spec` Localization, in the spec | done |
| `27-locale:02-catalogs` Message catalogs | done |
| `27-locale:03-plurals-and-formatting` Plurals, numbers and dates | done |
| `27-locale:04-pseudo-locale` A pseudo-locale | done |
| `27-locale:05-every-script` The tour in every script | not started |

---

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

## 27-locale:04-pseudo-locale — A pseudo-locale

A made-up locale shows, before any translation exists, where an
application's layout fails a longer or stranger language.

**Grounding** (at `9647de6`). The terminal's
`zig build tour -- --dump --every-screen` fails when a screen cuts text
short, and `zui_design.audit` reports text cut short in a frame
(ARCHITECTURE.md §6).

**Plan.** `zui_locale`'s pseudo-locale lengthens every message by 40%,
replaces letters with accented ones, and brackets each message so that
text cut short or built by concatenation shows; a right-to-left variant
mirrors the layout. The tour gains it as a language, and its checks run
every screen in it.

**Done when.**

- [x] every screen of the tour passes its checks in the pseudo-locale
  and its right-to-left variant, in pixels and in cells

**Waits for** `27-locale:02-catalogs`.

**Spec.** §19.13.

**Status.** Done, in five slices: slice 1, the pseudo-locales in
`zui_locale`; slice 2, the tour on a catalog; slice 3, the Handbook,
Settings, Dashboard, Telemetry, Cargo flow and Dues statement in it;
slice 4, the Vessels, Schedule, Manifests, Inspections, Captain portal
and Harbour map pages in it; and slice 5, the labels of `tabs`,
`segmented`, `radioGroup` and `dropdownEnum` given by the application,
the tour's from its catalog, and `--locale` in the terminal's dump.
Every screen of the tour, and every state of a page its checks set,
passes them in `en-XA` and `ar-XB`, in pixels and in cells.
`pseudo = true` declares `en-XA` and `ar-XB`, made at comptime in
`core/zui_locale/pseudo.zig` from the base's encoded messages, so a
placeholder is left whole; they take the base's `LocaleData`, `ar-XB`'s
direction right to left; `capacity` counts their bytes. A letter with no
accented form in Latin-1 Supplement or Latin Extended-A stays, which
SPEC.md §19.13.9 now says. A pseudo tag a catalog declares itself is a
compile error with a case (`locale_pseudo_declared`, which replaces
`locale_pseudo`). Ten tests in `core/zui_locale/tests.zig`, and
`core/tests/instantiate.zig` instantiates `pseudo = true`.

Slice 2: the tour's catalog is `apps/tour/src/locales/en.zon`, 174
messages, made into `zui_tour.messages.Messages` with `pseudo = true`
(`apps/tour/src/messages.zig`). Its memory, 14,234 bytes, is in the
`Tour`, which has no allocator: `init` takes it from a buffer sized by
the catalog's own `capacity` of each key, so `Tour.init` keeps its
signature for the packages that call it. The tour follows
`ui.environment().locale`; `--locale <tag>` (`en`, `en-XA`, `ar-XB`) is
`Tour.chooseLanguage`, which selects at once and asks the environment
for the same locale, so the host's own report does not override it. The
root opens with `messages.mirrored()`, so `ar-XB` mirrors the shell.

In the catalog: the shell's title bar, notifications, account menu,
caption buttons, banner, page header, rail, role strip, status bar,
command palette, dialogs and watch, with the rail's rows made in the
language shown (`RailRowsFor.itemsIn`) and every page's name and tagline
(`Screen.Info` no longer holds them, nor `Section` and `Role` a `name`);
every string of Incidents, with placeholders for its times, berths and
speeds, and a plural for its tugs; and every string of Sea state 9, with
a plural for its cards. Left as literals: the wordmark "Berthline"; the
port, scenario and speed names the model makes; compass points, unit
symbols and readout overflow marks; the keys of the shortcuts dialog and
the palette's typed "make waves"; the performance panel and its strip,
which are instrumentation; and what `Shell.sliderRow` formats with a
comptime format. Every other page's text, the Handbook's, Settings' and
the rest, is still in its screen's code.

The checks run in `en-XA` and `ar-XB`: "every screen fits beneath the
shell" in both windows and all four renderers (pixels and cells, with
and without optional commands), and "every screen audits clean" in the
default design, in light and dark, after Tab. Every design is audited in
English only. The layout needed these changes, each held by those
checks: the rail is `fitBetween(236, 360)` wide; the status bar's
telemetry note scrolls rather than widen the window past its minimum;
Incidents' marker buttons wrap, which turns on `flex_wrap` in the Kit;
Sea state 9's controls are `fitBetween(300, 460)` wide. A cell's width
also needed shorter English: the title bar's search button says "Search
Ctrl+K" and the note "Telemetry paused: off screen"; the other copy
changes are the checkbox "Outline where layout put them" for its
lowercase twin and "1 tug" for "1 tugs". The stage check now counts text
past either edge of the stage but the rail's, which is on the other side
in `ar-XB`, and a part of the shell may be 0.01 outside the window.

`zig build test`: 167 to 173 tests, in 1 minute; the six new are the fit
and the audit in the pseudo-locales, `--locale`, every offered language
selecting itself, the environment's locale and the mirroring, and the
brackets on a page. `zig build check` passes, for `wasm32-freestanding`
too. `zig build tour -- --dump --every-screen` in `renderers/terminal/`
passes in English. Its example takes no `--locale`, since
`--every-screen` takes no other argument and the dump declares frames
with no events; the dump passed in `en-XA` and `ar-XB`, every design and
screen, with the language chosen in the example by hand, a change not
committed. Remaining: the other pages' strings in the catalog, which
make the pseudo-locale checks of those pages mean what `Done when` says,
and `--locale` in the terminal's dump.

Slice 3: the Handbook, Settings, Dashboard, Telemetry, Cargo flow and
the dues statement are in the catalog, which goes from 174 to 652
messages and the `Tour`'s memory for it from 14,234 to 56,161 bytes. A
table of text a screen keeps, the Handbook's procedures and examples and
the dues statement's views and charges, holds the message's key, which
`messages.plainText` reads for a key known only at run time. Cargo
flow's nodes take their titles and port labels from the language each
frame, the titles formatted into buffers of the page; its jams are an
enum, and the Dashboard's `describe`, `Kpi.title` and the Telemetry's
`feedName` take the messages. The Settings dropdowns that took their
options from `labelFromIdentifier` (a notification's delivery) and from
tables in `shared.zig` (the units, a notification's category) take them
from the catalog, and those tables are gone. The Dashboard's shift
report and its toasts are messages; its report buffer grew from 1,024 to
2,048 bytes, since `en-XA` lengthens it past the first. Plurals the
English copy lacked are made: a crane, a box, a line held or dropped,
and "1 thing needs you". The layout needed these changes, each held by
the checks of the pseudo-locales: Telemetry's feed chips and filter wrap
(`wrapChildren`) and its side panel scrolls, which keeps a window of
1100×700 whole once the chips take a second row; Cargo flow's crane
nodes are 190 wide, in a column 20 further left, for their two port
labels in cells. A check now fails a run in which a message's text
argument was cut or a number out of range (`Diagnostics.check` after
every screen), which found Incidents' `kind` placeholders of 24 bytes
too short for `en-XA`; they take 64. No English copy changed but those
plurals. One new test shows each page's text from the catalog in
brackets; `zig build test`: 173 to 174 tests, in 2 minutes.
`zig build check`, the terminal's `--dump --every-screen` and `smoke`
there and in `hosts/native/` pass.

Left as literals in these pages: the wordmark "Berthline" and "zui" in
Settings' About rows; names the model makes (scenarios, ports, vessels,
berths, yard blocks, reefer stacks, the speeds "10×", "30×" and "120×");
unit symbols, number formats and a readout's overflow marks (`%`, `/h`,
`/s`, `kW`, `MW`, `kn`, `°C`, "99+"), money as `£12,345.00`, and the
clock's `UTC`, `AM` and `PM`; the shortcuts' keys; the code a Dues view
shows beside its name (`.theme = .dark`); the zui feature names the
Handbook lists for each page; Settings' Port rules grid, whose labels
are `zui_inspector` declarations read at comptime; and Telemetry's log:
each line is made when a reading arrives, kept in the ring and matched
by the filter, in the words of the system that sent it, with its `INFO`
and `WARN` tags. Three more are the words of `zui_widgets`, not the
tour's: the Handbook's section and view tabs and Settings' Density,
Layout direction, Map rendering, Role, Readout and Corners segments are
labeled from the enum's identifiers, in English, since `tabs`,
`segmented` and `dropdownEnum` take no labels.

Slice 4: the Vessels, Schedule, Manifests, Inspections, Captain portal
and Harbour map pages are in the catalog, which goes from 652 to 1,206
messages and the `Tour`'s memory for it from 56,161 to 101,558 bytes.
Sea state 9, the one page left that is only offered by `Kit.offers`, was
already there since slice 2, and `clickable_chaos.zig` has no literal
copy. A table of text a page keeps holds the message's key: the
register's kinds and statuses, the crew's ranks, the hazard classes and
the captures' defects, which `messages.plainText` reads; the register's
and the containers' columns, their rows and the Manifests' palette are
made from the catalog each frame, a row carrying the `Messages` its
cells say their words in. The Schedule's conflicts and refusals take the
messages (`describeConflict`, `describeRefusal`) and are copied into the
page's own buffers, sized by the catalog's `capacity`, where it keeps
them; the Manifests' hold and bay titles and the Harbour map's berth
labels are formatted each frame; its import's toasts are one message for
each way a file ended, since a sentence joined from pieces is what the
brackets expose. A text argument that holds a message has room for
`en-XA`'s version of it, about three times its English bytes, since an
accented letter takes two and the lengthening and the brackets add more.
Plurals the English copy lacked are made: a vessel's moves to discharge
and reefer units to plug in, the tugs free and the tugs a request asks
for, the rows of a manifest's scope, the containers an import read and
the moves released. No other English copy changed. The layout needed
these changes, each held by the checks of the pseudo-locales: the
Harbour map's toolbar wraps and its side panel is 400 wide (300 before)
and takes its first help caption as two, since the run of `~` that
lengthens a message is a word that cannot break; the chart's menu says
its note in a wrapped caption beneath a separator, since `section` is a
single line that `en-XA` makes wider than the menu's panel; and four
rows of the request form wrap. The fit check now names the screen whose
text argument was cut, instead of failing once at its end.

`zig build test`: 174 to 175 tests, in about 3 minutes. The new test,
"the pages' other states fit and audit clean in en-XA and ar-XB", sets
each page's states that the default frame does not show (each tab of a
vessel and her dues as her master sees them, the Timeline, a refusal's
banner and the clearance dialog, the import panel, the command palette
and a container's papers, the loupe, the form's notes and the delay's
outcomes, a vessel or several selected and the chart's menu) and checks
the frame's diagnostics, a cut argument, text past the stage, the page
scrolling sideways and the audit, in both pseudo-locales, in pixels and
in cells; it passes in English too. The test of the brackets now probes
a message of each page. `zig build check`, the terminal's
`--dump --every-screen`, `smoke` there and in `hosts/native/`, and
`test-site` in `hosts/web/` pass.

Left as literals in these pages, beyond slice 3's: the names the model
makes (flags, operators, masters, crew, origins and ports of call, the
berths', Saltmere's, the containers' owners, IDs and size codes, and the
goods a box holds); the engine room's log, whose lines are in the words
of the system that sent them and are matched by the level; the
register's IMO and delta columns; the unit symbols, the hours' marks of
the fuel chart and the readouts' overflow marks (`deep`, `late`, `far`,
`far behind`, `gale`, `high`, `+9d`); the shortcuts `Home` and `End`,
the file types `.csv` and `.pdf`, the tariff's address and the contact's
example address; the zoom buttons' `+` and `-`; the sea's waves in
cells; the Port rules' and the container papers' grids, whose labels
`zui_inspector` reads at comptime; and the labels `tabs`, `segmented`
and `dropdownEnum` make from identifiers: a vessel's tabs, the
Schedule's views, the Inspections' *Show*, the request's cargo, the
delay's reasons and the map's style.

Remaining after slice 4: `--locale` in the terminal's dump, and a way to
give `tabs` and `segmented` their labels, which belongs to
`zui_widgets`.

Slice 5: `tabs`, `segmented`, `radioGroup` and `dropdownEnum`, the four
widgets that label an enum's tags with `labelFromIdentifier`, take
`labels`, a `zui_widgets.TagLabels(Enum)`: a struct with a `[]const u8`
field for each tag and no defaults, null by default, which keeps the
labels made from the identifiers. Their options are made for the enum
(`TabsOptions(Enum)`, `SegmentedOptions(Enum)`,
`RadioGroupOptions(Enum)`, `DropdownEnumOptions(Enum)`), so a tag left
out is a compile error, "missing struct field", pinned by
`widgets_tag_labels_missing_tag`, and a tag added to the enum later
fails every call that labels it; a slice of labels would have been
checked only at run time, and `Diagnostics` has no field to report a
wrong count. A call that gives none reads the same labels from comptime
as before. One new test in `core/zui_widgets/tests.zig` shows the given
labels and names each option by them, and `core/tests/instantiate.zig`
gives labels to all four; core's `test-unit-2` went from 406 to 407
tests and its compile-error cases from 242 to 243.

The tour labels its every such control from its catalog through
`Shell.tagLabels(Enum, prefix, suffix)`, a message for each tag: the
Handbook's section and view tabs, a vessel's tabs, the Schedule's views,
Settings' Density, Layout direction, Map rendering, Role, Readout and
Corners, the Inspections' *Show*, the request's cargo, the delay's
reasons and the map's style. The catalog goes from 1,206 to 1,239
messages and the `Tour`'s memory for it from 101,558 to 102,750 bytes;
no English copy changed. The layout needed these changes, each held by
the checks of the pseudo-locales: the Inspections' intro row wraps,
since its *Show* segments in `en-XA` made it wider than the stage, and
so does Settings' preview row, whose chips in `en-XA` made the
Appearance section scroll sideways in cells before this slice, a state
no check had set. "The pages' other states fit and audit clean" now also
sets each section of Settings and each view of each of the Handbook's
sections, and the test of the catalog's text probes a label of each of
these controls. `zig build test` keeps 175 tests.

`zig build tour -- --dump` in `renderers/terminal/` takes
`--locale <tag>`, with `--screen` or with `--every-screen`, choosing the
language with `Tour.chooseLanguage` and passing the environment change
it asks for to the next frame. `--dump --every-screen` passes in `en`,
`en-XA` and `ar-XB`, every design and screen, 247 dumps in each. Left in
English, as slices 3 and 4 say: the performance panel, the log lines,
the names and numbers the model makes, and the grids `zui_inspector`
labels at comptime.

## 27-locale:05-every-script — The tour in every script

The tour is translated into a right-to-left language and a complex
script, and reads correctly in both.

**Grounding** (at `9647de6`). Shaping, bidirectional text and fallback
fonts are stage 12's (`12-font-system:04-shaping` to
`12-font-system:06-fallback-and-system-fonts`); until then Arabic or
Devanagari cannot be drawn correctly.

**Plan.** Catalogs for the tour in Arabic and in Hindi, and in one CJK
language, with their fonts found through stage 12's fallback; the locale
chosen in the tour's preferences, or followed from the environment.

**Done when.**

- [ ] the tour's every screen passes its checks in each language, and
  its text is reviewed by a reader of each

**Waits for** `27-locale:04-pseudo-locale`,
`12-font-system:05-bidirectional-and-complex`,
`12-font-system:06-fallback-and-system-fonts`.

**Spec.** §19.13, §9.

**Status.** Not started.
