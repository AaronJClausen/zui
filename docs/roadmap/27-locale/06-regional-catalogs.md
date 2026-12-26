## 27-locale:06-regional-catalogs — A regional catalog lists only what differs

`en-GB` over the base `en` holds the messages that differ and no others,
and no catalog takes a message from one written in another script.

**Grounding** (at `24871ee1`; decision 2, made on 2026-12-26). Both were
run against a copy of `core/zui_locale`.

- `anIntermediateHas` (`core/zui_locale/catalog.zig:278`) passes over
  the base, so an `en-GB` with `color` alone, over an `en` with `save`
  and `color`, is refused: `en-GB has no message save, which en has`.
- It takes any prefix of the tag, whatever its script. A `zh-Hant`
  without `open`, over `zh` and the base `en`, compiles, and shows
  Traditional 儲存 beside Simplified 打开. `Diagnostics.fallbacks`, which
  counts catalogs loaded at run time, stays 0.
- `core/zui_locale/cldr/locales.zig` has what tells scripts apart:
  `likely_scripts`, and `zh-Hant`'s and `sr-Latn`'s parent as `und`.

**Plan.**

1. SPEC.md §19.13.1's rule in the code: a catalog may leave out a
   message that another of its own language and script in its chain has,
   the base among them. The error for `zh-Hant` says why `zh` does not
   serve.
2. The same at run time. A message missing from the catalog shown comes
   from the rest of its chain in that catalog's script, then from the
   base, so a loaded `zh-Hant` takes none from `zh`. A user whose
   language has no catalog of its script is still shown the one there
   is, whole, as today.
3. A way to list what a regional catalog takes from its parent, such as
   a declaration a test can print, so a new "Pick a color" can be found
   before a release. It fails nothing.

**Done when.**

- [ ] an `en-GB` of one message over a base `en` compiles, and shows its
  own message and the base's others
- [ ] an `fr` that lacks a message of the base `en` is still a compile
  error
- [ ] a `zh-Hant` that lacks a message is a compile error though `zh`
  has it, and so is an `sr-Latn` over `sr`, each pinned by a test
- [ ] a `zh-Hant` loaded at run time takes a missing message from the
  base and not from `zh`
- [ ] SPEC.md §19.13.1, §19.13.4 and §19.13.11 say what the code does

**Waits for** nothing.

**Spec.** §19.13.1, §19.13.4, §19.13.11.

**Status.** Not started.
