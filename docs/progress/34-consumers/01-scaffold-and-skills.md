## 34-consumers:01-scaffold-and-skills — A scaffold, guides and skills for agents outside

An agent that has never seen zui starts an app from tested parts, and
reads guides of the zui it builds on.

**Grounding** (2026-12-07). The template was a counter, copied by hand.
In Vercel's test of January 2026, agents given a documentation index in
`AGENTS.md` passed every task, and those given only a skill did no
better than those given nothing, so the app's `AGENTS.md` is the main
road and the skills the second.

**Plan.** The template becomes the one source of every app: a registry
of screens, parts with every state, checks in eight views, images
without a window. `zig build new` and an app's `zig build add` copy from
it. Guides in `plugins/zui/guides/` quote only its code; six skills
route to them; manifests for Claude Code and for Agent Plugins. None of
it is loaded by an agent working on zui.

**Done when.**

- [x] an app made by `new`, with every part added under another name,
  builds and passes its checks
- [x] each guide's Zig examples are checked against compiled code
- [x] no skill or instruction for applications is loaded in this
  repository

**Waits for** nothing.

**Spec.** None.

**Status.** Done. The template's `test` makes and tests the app with
every part, about 6 s warm, and checks the documents.
