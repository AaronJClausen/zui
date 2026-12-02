## 26-profile:06-machine-setup — A steady machine, and back

`zui-profile setup` puts the machine in a state where measurements
repeat, and `zui-profile restore` puts it back as it was.

**Grounding** (at `9647de6`). `core/bench/machine.zig` reads Turbo Boost
from `intel_pstate/no_turbo` or `cpufreq/boost` and the governor
(`:302`, `:307`), and on Windows `PERFBOOSTMODE` and the processor's cap
(`:405`, `:409`); `docs/benchmarking.md` gives the commands that change
them. On this machine the owner switches with a command of their own,
`turbo`, which needs sudo.

**Plan.** `setup` reads the state, says what it would change and why
(Turbo Boost, the governor on every core, the power plan, on a laptop
whether it runs on battery), writes the values it found to a restore
file, and changes them only when the user confirms, through `sudo` or an
elevated prompt it names; it never changes anything silently. `restore`
writes the saved values back, and `setup` refuses to run twice over an
unrestored file. A run records the state it ran in, and the report says
when it was not steady. It also lists what it cannot fix and should be
closed or paused: other heavy processes, a compositor's effects, thermal
limits reached during the run.

**Done when.**

- [x] on Linux and Windows, `setup` then `restore` leaves every value as
  it was, checked by reading each before and after
- [x] a run in an unsteady state is flagged in both reports

**Waits for** `26-profile:01-profiler-in-spec`.

**Spec.** The profiler's section of §19.

**Status.** Done on Linux and Windows. `profile/` is a package of its
own, not on core, whose `zui-profile` dispatches commands, `setup` and
`restore` for now, each in a file of its own. `setup` reads Turbo Boost
(`intel_pstate/no_turbo` or `cpufreq/boost`), each core's governor and
the power source on Linux, leaving out a peripheral's battery, and the
active plan, `PERFBOOSTMODE` and `PROCTHROTTLEMAX` through `powercfg` on
Windows; prints what it would change, why, and the commands it would
run; writes the restore file before asking, and removes it when the
answer is anything but yes, so a declined `setup` leaves nothing behind;
writes through `sudo tee` or an elevated copy of itself; and reads every
value again after writing. It refuses over an unrestored file, and
`restore` without one says so, each in §19.12.9's words. It then lists
the processes over a twentieth of a core in a one-second watch, the
compositor by its process, thermal zones within ten degrees of a slowing
trip point, and throttling since boot; on Windows it does not yet watch
processes or thermal limits. Every path is under a root directory and
the elevation is a command it is given, so 25 tests set up and restore a
directory laid out like `/sys` and `/proc`, written with `tee` in place
of `sudo tee`: declined, confirmed then restored (every value read
before and after), twice, without a file, on `cpufreq/boost`, already
steady, and on battery; Windows' parsing is tested on captured
`powercfg` output, an English and a German list. On this machine,
`setup` declined printed the real state (Turbo Boost on, `powersave` on
cpu0-19, mains, Hyprland, 330 throttling events since boot) and changed
nothing. `MachineState` and its `steadiness()` and `steadinessOfRun()`
are what `26-profile:05-analyzer` flags an unsteady run with, in both
reports, which is the second box, now ticked: the reports read the state
`MACH` holds at `init`, the only reading a trace has, so throttling
during a run is not yet one of their reasons.

On Windows 11 on 2026-12-01, on mains under the High performance plan,
`setup` read Turbo Boost on, boost mode 3 and a cap of 100%, proposed
`PERFBOOSTMODE` 0 on mains and battery, and set it through the consent
prompt; `restore` wrote back 3 on mains and 2 on battery and removed its
file. Read again with `powercfg /qh` after `restore`: the same plan,
`PERFBOOSTMODE` 3 and 2, `PROCTHROTTLEMAX` 100 and 100, as before
`setup`.

On the i9-10900K under Omarchy on 2026-12-01, on mains, `setup` read
Turbo Boost on and `powersave` on cpu0-19, wrote `no_turbo` 1 and
`performance` on every core through `sudo tee` once confirmed, and
listed Hyprland as what it could not change; `bench-compare` then read
turbo off, the `performance` governor and 3,699 to 3,700 MHz over every
run. `restore` wrote back `no_turbo` 0 and `powersave` and removed its
file. All 21 values, read before `setup` and after `restore`, were the
same.
