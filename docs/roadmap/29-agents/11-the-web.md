## 29-agents:11-the-web — Agents on the web host

An agent uses an application running in a browser as it does a native
one.

**Grounding** (at `46e0842`). The web host runs an application in a
worker and writes the page's input as records
(`hosts/web/src/record_stream.zig`); its checks already drive the page
from Node (`hosts/web/web/`).

**Plan.** The protocol over a WebSocket from the page, opened only when
the page is served for development; `zui-agent attach ws://…`.

**Done when.**

- [ ] the stage's *Done when* passes against the tour in headless
  Chromium

**Waits for** `29-agents:06-scripts`, `22-web:01-one-run-path`.

**Spec.** As `29-agents:02-attach-and-outline`, §19.6.

**Status.** Not started.
