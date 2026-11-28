# zui-profile

`zui-profile` is the profiler's native program. Today it has two
commands, which put the machine in a state where measurements repeat and
back: `setup` and `restore`. The analyzer's commands, `report` and
`query`, join them in `26-profile:05-analyzer`.

```sh
zui-profile setup     # say what it would change, and change it once you say yes
zui-profile restore   # put back what setup changed
```

A command it does not know prints the list of commands and exits with
status 2.

## `setup`

`setup` reads the machine's state and prints it:

- on Linux, Turbo Boost, from
  `/sys/devices/system/cpu/intel_pstate/no_turbo` or, without Intel's
  driver, `/sys/devices/system/cpu/cpufreq/boost`; each core's governor;
  and the power source, from `/sys/class/power_supply`, where a
  peripheral's battery, such as a wireless mouse's, does not count;
- on Windows, the active power plan, its boost mode (`PERFBOOSTMODE`)
  and its processor cap (`PROCTHROTTLEMAX`), through `powercfg`, and the
  power source.

Then it says what it would change and why: Turbo Boost off and the
`performance` governor on every core on Linux; on Windows, the High
performance plan made active, where the machine has it (the active plan
is changed where it does not), with boost off and the cap at 100%. On
battery, it says to run on mains, which it cannot switch itself. It
prints the commands it would run, `echo <value> | sudo tee <file>…` on
Linux, and the `powercfg` commands an elevated copy of `zui-profile`
would run on Windows, through Windows' consent prompt.

Before it asks, it writes the values it found to its restore file,
`$XDG_STATE_HOME/zui-profile/restore.json` (`~/.local/state` when unset)
or `%LOCALAPPDATA%\zui-profile\restore.json`. It changes nothing until
you answer `y` or `yes` at its prompt; any other answer, or the end of
its input, removes the file and changes nothing, and no option skips the
prompt. Once it has written, it reads every value again and says if one
did not take.

A machine already steady is left alone, with no restore file. Over an
unrestored file it refuses:

```text
zui-profile: the machine was set up on 2026-11-28 at 06:00 and not restored; run zui-profile restore first
```

The date and time are UTC, as the file records them.

Last, it lists what it cannot change and should be closed or paused:
each process that used more than a twentieth of a core while it watched
for a second, the compositor (Hyprland, KWin, Mutter, Weston, Sway and
others, by their process), each thermal zone within ten degrees of a
trip point that slows or stops the machine, and the CPU's thermal
throttling events since boot.

## `restore`

`restore` writes the saved values back through the same elevation, reads
each again, and removes the restore file once every one is back;
otherwise it keeps the file and names each value that differs. Without a
file it prints `zui-profile: nothing to restore` and exits with status
0\.

## The state, for the analyzer

`MachineState` in `src/machine_state.zig` is the state as a trace
records it. `MachineState.read(io, arena, root)` reads it, and
`steadiness()` gives each reason it is not steady: Turbo Boost on or
unknown, a governor other than `performance`, a battery;
`steadinessOfRun(at_start, at_end)` adds throttling during a run.

## Limits

- On Windows it does not yet watch the processes or the thermal limits.
- A setting it cannot read, such as the governor of a core without
  cpufreq or Turbo Boost in a virtual machine, it cannot change; it says
  Turbo Boost is unknown, which leaves a run unsteady.
- The Windows path is checked by its parsing of `powercfg`'s output, on
  captured samples; it has not run on a Windows machine yet.

## Development

Run from `profile/`:

| Command | What it does |
|---|---|
| `zig build` | build `zui-profile` into `zig-out/bin` |
| `zig build run -- setup` | build and run it with the arguments after `--` |
| `zig build test` | run the tests, which set up and restore a directory laid out like a Linux machine's `/sys` and `/proc`, writing it with `tee` in place of `sudo tee`, and parse `powercfg`'s output |
| `zig build check` | compile `zui-profile` and its tests without running them; add `-Dtarget=x86_64-windows` or `-Dtarget=aarch64-windows` to check Windows |
| `zig build fmt`, `zig build fmt-check` | format the sources, or fail if one is not formatted |

The package does not build on core; the root lists it among
`packages_without_core`, so `test-all` and `check-all` run it without
core's options.
