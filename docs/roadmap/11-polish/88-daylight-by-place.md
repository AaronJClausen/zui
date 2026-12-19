## 11-polish:88-daylight-by-place — Day and night by the sun at a place and a date

The clock's day and night follow the sun where the time is: the sunrise
and sunset of a time zone, or of a place, on the date chosen, across
daylight saving and time zones far wider than their sun, as China's.
Beside the date picker it shows that date's daylight; for travel, it
shows the time here and there.

**Grounding** (at `e9467fb3`, from the owner's review of the tour on
2026-12-14).

- `zui_locale`'s formats take no time zone: "the application converts
  first" (`core/zui_locale/formatting.zig:9`).
- zui has no time-zone data, and no host service for the user's place.

**Plan.**

- **The sun.** Sunrise and sunset from a latitude, a longitude and a
  date, in Zig, without data.
- **Time zones.** A zone's rules come from the host's own database, as a
  host service, none bundled: the IANA files on Linux and macOS, the
  registry on Windows, `Intl` on the web (decision 6, made). A host
  without the service leaves the clock's phases at their fixed hours.
- **The place.** A place the application gives, or the user's from a
  host service, asked for only with consent; otherwise a zone's
  representative place.
- **Here and there.** The clock takes two places and shows the time and
  the daylight at each.

**Done when.**

- [ ] sunrise and sunset within a minute of a published table for ten
  places over a year, daylight saving included
- [ ] the clock beside the date picker shows that date's daylight
- [ ] a here-and-there clock shows both places

**Waits for** `11-polish:87-clock-face`. Decision 6 is made: the host's
own database of time zones, as a host service, none bundled.

**Spec.** §19.2.1, §19.13.

**Status.** Not started; the owner chose the host's database on
2026-12-18 (`docs/roadmap/decisions.md`, *Made*).
