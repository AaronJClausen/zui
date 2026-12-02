## 27-locale:05-every-script — The tour in every script

The tour is translated into a right-to-left language and a complex
script, and reads correctly in both.

**Grounding** (at `9647de6`). Shaping, bidirectional text and fallback
fonts are stage 12's (`12-font-system:04-shaping` to
`12-font-system:06-system-font-fallback`); until then Arabic or
Devanagari cannot be drawn correctly.

**Plan.** Catalogs for the tour in Arabic and in Hindi, and in one CJK
language, with their fonts found through stage 12's fallback; the locale
chosen in the tour's preferences, or followed from the environment.

**Done when.**

- [ ] the tour's every screen passes its checks in each language, and
  its text is reviewed by a reader of each

**Waits for** `27-locale:04-pseudo-locale`,
`12-font-system:05-bidirectional-and-complex`,
`12-font-system:06-system-font-fallback`.

**Spec.** §19.13, §9.

**Status.** Not started.
