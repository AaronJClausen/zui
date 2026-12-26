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
| `27-locale:05-every-script` The tour in every script | not started |
| `27-locale:06-regional-catalogs` A regional catalog lists only what differs | not started: decision 2 made on 2026-12-26 |
