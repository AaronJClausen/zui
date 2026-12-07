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

- [ ] tests give each service bytes that are not UTF-8, and a signed
  escape, and it keeps core's promise
- [ ] a watch refused for want of room publishes `.rescan`
- [ ] `sd_IN@devanagari`, `ks_IN@devanagari` and `ku_TR` have the
  direction of their script

**Waits for** nothing.

**Spec.** §16.3, §17.2.

**Status.** Not started. Opened 2026-12-07.
