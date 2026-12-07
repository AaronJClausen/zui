## 16-defects:40-sea-state-pacing — `test-host` holds while Sea state 9 moves

The web host's check fails only when the host presents faster than the
display.

**Grounding** (at `697249cd`, from the comment clean-up of `hosts/`).
`check_host.mjs:361-367` fails when two frames on Sea state 9 are
presented less than 0.75 of a refresh apart. On 2026-12-07, on a machine
another build kept busy (a load of 9 to 14 on 20 cores), it failed 4
runs in 5 at `d6b13ba1`, with frames 3.8 to 5.8 ms apart at a refresh of
16.7 ms, and 2 in 3 at `697249cd`. CI passed at `697249cd`. The check
takes the shortest interval in 4 s between the instants the worker
presented at, not those the display showed. A turn that a busy machine
runs late, followed by one on time, would read as two frames close
together; so would a host that draws twice in one refresh.

**Plan.** First find which it is: log each turn's animation-frame
timestamp beside its present, with the machine idle and with every core
busy. If two presents share an animation frame, the host's clock let a
frame through, and the host is fixed. If each has its own, the check
compares the animation frames' timestamps, not the presents'. The
threshold is not loosened and no retry is added. `zig build` caches a
run that passed, so each run needs to be made anew.

**Done when.**

- [ ] the cause is recorded with the timestamps that show it
- [ ] `test-host` passes ten runs in ten with the machine idle and ten
  in ten with every core busy, none of them cached
- [ ] a host made to present twice in one refresh still fails the check

**Waits for** nothing.

**Spec.** §16.3, §19.4.

**Status.** Not started. Opened 2026-12-07.
