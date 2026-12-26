## 31-compute:08-adopted-loss — Losing a device zui adopted

A lost device the program made is replaced by the program, and the UI
comes back with its state.

**Grounding** (at `d2cd78e`). As `31-compute:01-in-spec`'s.

**Plan.** On `DeviceLost` with an adopted device, `zui_app` stops the
backend, calls `zuiDevice` with `.lost`, holds the UI while it returns
null, and restarts on the device it returns, as
`19-present:04-loss-and-resize` restores a device zui made.

**Done when.**

- [ ] a device removed in a test (`ID3D12Device5::RemoveDevice`, a lost
  Vulkan device in a test layer) is replaced and the UI redrawn with its
  state, on both backends

**Waits for** `31-compute:10-program-device`, which builds `zuiDevice`
for the start, `19-present:04-loss-and-resize`.

**Spec.** §16.8, §19.5.

**Status.** Not started.
