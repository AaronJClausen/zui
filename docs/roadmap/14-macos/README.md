# 14-macos: macOS, for later

Not to be built until the owner chooses to take up macOS: there is no
macOS hardware to run or check it on. Nothing here is in the queue, is
next, or counts against a stage; stage 10 and stage 11 are done without
it. The platform plan (`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.15)
adds `14-macos:05-metal`, stage 14 of SPEC.md §21: its row is in the
queue, waiting on `14-macos:01-macos-host`, and its shaders are compiled
on CI's macOS runners from `18-gpu:02-shaders` on, so the GPU contract
is held to Metal's model before there is hardware. When macOS is taken
up, these items return to the queue in this order, each given its
Grounding, Plan and Done when as it is taken.

What fixes a contract's shape for macOS is already in the code, as a
stub with nothing behind it, so taking up macOS changes no contract:

- `zui.Surface.cocoa`, an `NSView` by pointer, and `.cocoa` among the
  surface kinds (`core/src/surface.zig`);
- `HostCapabilities.system_material` and `Environment.system_material`,
  which name vibrancy beside Mica;
- `Modifiers.super`, which a macOS host reports for Command;
- bench's `Machine`, which reads a Mac's OS version and caches
  (`core/bench/machine.zig`), and `--counters`, which says that kperf's
  counters are not read (`core/bench/counters.zig`).

`zui_host.Host` stays a compile error on macOS until
`14-macos:01-macos-host` adds its directory to `hosts/native/`. CI's
macOS runners stay: they are GitHub's, and they check that the core and
its modules build and pass there.

## Items

| Item | Status |
|---|---|
| `14-macos:01-macos-host` The macOS host | set aside |
| `14-macos:02-macos-hardware-counters` macOS's hardware counters | set aside |
| `14-macos:03-macos-skin` macOS's skin | set aside |
| `14-macos:04-macos-ime` The IME on macOS | set aside |
| `14-macos:05-metal` Metal | not started; waits on `14-macos:01-macos-host` |
