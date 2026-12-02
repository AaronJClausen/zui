# 03-contracts: The contracts

Stage 3 of SPEC.md §21: the renderer, host and surface contracts; the
generated command union and lowering; `zui_app`; conformance suites; the
raylib adapter.

**Done when:** every backend passes its suite and runs the demo through
`zui_app`.

**Status.** Done. Lowering came with stage 8's commands; the sokol and
terminal renderers remain without a host of their own, and the sokol
renderer gained a native surface with `04-native-host:01-windows-host`.

## Items

| Item | Status |
|---|---|
| `03-contracts:01-renderer-contract` The renderer contract and the generated commands | done |
| `03-contracts:02-host-contract` The host contract | done |
| `03-contracts:03-conformance-suites` Conformance suites | done |
| `03-contracts:04-features` `Features` | done |
| `03-contracts:05-zui-app` `zui_app` | done |
| `03-contracts:06-raylib-adapter-host` The raylib adapter host | done |
