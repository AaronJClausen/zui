## 16-defects:37-linux-service-answers — The Linux services' text, paths, watches and locales

A Linux service answers with what core promises, and says so when it
cannot watch.

**Grounding** (at `697249cd`, from the comment audit of `hosts/`: read
in the code, not reproduced).

- **Text that is not UTF-8.** Core promises UTF-8, but
  `answerClipboardRead` (`data_device.zig:256`), the X11 clipboard, the
  paths a file dialog answers with (`addFileUri`, `services.zig:560`)
  and inotify's names are not checked.
- **Signed escapes.** `%+5` decodes, because `std.fmt.parseInt` accepts
  a sign (`services.zig:597`, `dbus.zig:453`, `data_device.zig:480`).
- **A watch inotify refuses.** `addDirectory` (`file_watch.zig:158`)
  returns false with no `.rescan`, as at the user's watch limit. "Not a
  directory" must stay silent, since entries of unknown type are tried.
- **A file reported twice.** A file made in a new subdirectory after its
  watch is added and before it is listed is `.added` by the listing
  (`:195`) and by its event.
- **Reading direction.** `sd_IN@devanagari` and `ks_IN@devanagari` read
  right to left, since `locale.zig:29-40` drops the modifier, and so
  does `ku_TR`, whose script is thought to be Latin.

**Plan.** Decide once what becomes of bytes that are not UTF-8, for text
and for paths, from SPEC.md and what the Windows host does, and do it in
one place. Read escapes by hexadecimal digit. Report a refused watch as
`.rescan`, but for "not a directory". The duplicate is either removed or
documented as allowed by `zui.FileChange`. Check the locales against
glibc's.

**Done when.**

- [x] tests give each service bytes that are not UTF-8, and a signed
  escape, and it keeps core's promise
- [x] a watch refused for want of room publishes `.rescan`
- [x] `sd_IN@devanagari`, `ks_IN@devanagari` and `ku_TR` have the
  direction of their script

**Waits for** nothing.

**Spec.** §16.3, §17.2.

**Status.** Done 2026-12-07, in `hosts/native/`.

- Text that is not UTF-8: `shared/received_text.zig` holds the one rule.
  `utf8Repaired` makes each invalid sequence (a bad lead byte, or a lead
  with the continuation bytes after it) one U+FFFD, as the Windows host
  does for a lone surrogate, stays within the buffer, cuts at a
  character, and leaves out and counts a character cut off by the
  transfer's bound. Both clipboards (`data_device.zig`,
  `x11_selections.zig`) read through it into a second buffer of their
  own, which replaced `wholeCharactersLen`. A path that is not UTF-8
  after its escapes are decoded is left out and counted, as one that
  does not fit is, in a file dialog's answer (`services.zig`) and in a
  drop (`data_device.zig`, which the X11 host shares); a watched name
  that is not UTF-8 is a `.rescan` (`joinedIfItCanBeNamed`). Tests: the
  rule's own, one for each of the two clipboards in their conformance
  suites, the dialog's and the drop's paths, and the watch's names.
- Escapes: `byteOfHexDigits` in the same file is the one decoder, used
  by `services.zig`, `dbus.zig` and `data_device.zig`; `%+5` is no
  longer an escape. A dialog's URI holding one is left out as any bad
  escape is, a drop's path keeps it as the text it is, as it keeps
  `%zz`, and a D-Bus address with one is skipped.
- A refused watch: `addDirectory` says `.watching`, `.nothing_to_watch`
  or `.refused`, and `watchSubdirectory` publishes the `.rescan` for a
  refusal; `start` publishes nothing and fails as before. `NOTDIR` and
  `NOENT` are silent: the entry was no directory, or is gone, and its
  parent's watch reported it as what it was. `ACCES`, `NOSPC`, `NOMEM`
  and the rest are a `.rescan`, since changes in that directory will go
  unseen. The system's limit cannot be reached in a test, so one test
  refuses a watch by giving `inotify_add_watch` no descriptor, and
  another pins the table of errors.
- A file reported twice: not removed. Telling the listing's `.added`
  from the event's would need the names the listing reported held until
  the events behind it are read, which fixed memory does not allow
  simply. **For the orchestrator:** `zui.FileChange`'s doc comment
  (`core/src/host.zig`) should say that a host may report an `.added`
  more than once, and the application read it as "is there". The host's
  README says so for this host.
- Locales, against glibc's `/usr/share/i18n/locales` and `SUPPORTED`:
  `@devanagari` is the script `Deva`, so `sd_IN@devanagari` is
  `sd-Deva-IN` and reads left to right, as `ks_IN@devanagari`. `ku` is
  no longer right to left in all its territories: glibc's only `ku_TR`
  is Latin, and Kurdish reads right to left only in `IQ` and `IR`; the
  same holds for `az_IR` (glibc's, Arabic script) and `pa_PK` (glibc's
  Shahmukhi), which read left to right before. A bare `ku` is now left
  to right.
- Verified: `zig build test` (108 pass in the unit tests, 143 in the
  conformance suite), the conformance binary with `ZUI_HOST_BACKEND=x11`
  (143 pass, 11 skipped), `zig build check` and
  `check -Dtarget=x86_64-windows`.
