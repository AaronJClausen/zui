## 34-consumers:04-guides-on-web — The guides on the web

An agent with no checkout reads the guides from the published page.

**Grounding** (2026-12-07). `.github/workflows/pages.yml` publishes only
after CI ran `hosts/web`'s site check, and CI ignores a push of Markdown
alone, so a changed guide would not be published.

**Plan.** `zig build site` copies the guides beside the page, with an
`llms.txt` listing them; a change to a guide publishes the page.

**Done when.**

- [ ] `llms.txt` and each guide it names are served as text
- [ ] a push that changes only a guide publishes it

**Waits for** nothing.

**Spec.** None.

**Status.** Not started.
