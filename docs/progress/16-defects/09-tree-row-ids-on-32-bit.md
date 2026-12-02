## 16-defects:09-tree-row-ids-on-32-bit — A tree row's id is the same on 32-bit and 64-bit targets

A tree's rows have the same ids in a wasm32 build as in a native one, so
the web worker's frames match the native tour's on a page with a tree.

**Grounding** (at `56ece10`). `treeRowId`
(`core/zui_widgets_data/zui_widgets_data.zig:2422`) mixes in an extra
`"high"` part when `usize` is narrower than 64 bits, so every row's id
differs between `wasm32-freestanding` and a 64-bit build. The web host's
`test-demo` compares the worker's frames with native ones byte for byte,
so `hosts/web/web/check_worker.mjs` leaves Manifests, the tour's page
with a tree, out of its walk.

**Plan.** Derive a row's id from the full 64-bit key the same way on
every target, as `zui.Id` does for other keys.

**Done when.**

- [x] a test of `treeRowId` passes under
  `zig build test -Dtarget=x86-linux` with the ids a 64-bit build gives
- [x] `check_worker.mjs` walks Manifests and `test-demo` passes

**Waits for** nothing.

**Spec.** §5, §19.2.2.

**Status.** Done. `zui.Id.keyedChild` mixes a full 64-bit key as
`indexedChild` mixes a `usize` one, and `indexedChild` is now
`keyedChild` on its index, so every 64-bit id is unchanged. `treeRowId`
is `tree_id.keyedChild("row", key)`, with no `"high"` part on narrow
targets. A test pins five row ids, keys `0` to `0xdead_beef_0000_0042`,
to the hashes a 64-bit build gave before the change; it failed on
`-Dtarget=x86-linux` with the old `treeRowId` and passes there now.
`check_worker.mjs` walks Manifests, and `hosts/web` `test-demo` matches
the native frames byte for byte in Debug and ReleaseSafe. Core's
`zig build test` passes in Debug, ReleaseSafe and on x86-linux (956 of
958, 2 skipped) and in ReleaseFast (958 of 958); `apps/tour`
`zig build test` 108 of 108. No other widget truncates a 64-bit key into
an id: the toasts' keys are `u32` and every other `indexedChild` takes a
`usize` index.
