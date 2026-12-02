# 05-wire: The wire

Stage 5 of SPEC.md §21: relay, replay, `zui_wire`, wire host and
renderer, file watching as a source.

**Done when:** a session replays to identical commands; the demo draws
in another process.

**Status.** Done. Feeds, planned here first, are retired: sources
(`02-frame-record:11-sources-in-core`) are the mechanism for outside
data.

## Items

| Item | Status |
|---|---|
| `05-wire:01-relay` Relay | done |
| `05-wire:02-zui-wire` `zui_wire` | done |
| `05-wire:03-replay-in-testing` Replay in `zui_testing` | done |
| `05-wire:04-rendering-elsewhere` Rendering somewhere else | done |
| `05-wire:05-watching-files` Watching files | done |
| `05-wire:06-wire-payload-types` The wire's renderer declares its context's payload types | done |
