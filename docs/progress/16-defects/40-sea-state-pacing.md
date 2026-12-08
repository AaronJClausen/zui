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

- [x] the cause is recorded with the timestamps that show it
- [x] `test-host` passes ten runs in ten with the machine idle and ten
  in ten with every core busy, none of them cached
- [x] a host made to present twice in one refresh still fails the check

**Waits for** nothing.

**Spec.** §16.3, §19.4.

**Status.** Done 2026-12-07. Opened 2026-12-07.

The host was right and the check wrong. With each present logged beside
its animation frame, no two presents shared one in five runs, two with
the machine as it was and three with 20 busy loops; three of the five
failed the old check. Each pair it failed on had animation frames one
refresh apart, and a first frame that took longer to draw than the
second (milliseconds on the worker's clock):

| Load | Animation frames | Turns began | Presented | Presents apart |
|---|---|---|---|---|
| 13 | 34967.31, 34983.97 | 34967.44, 34984.48 | 34978.58, 34990.57 | 11.99 |
| 14 to 29 | 52085.49, 52102.15 | 52085.82, 52102.53 | 52095.75, 52108.25 | 12.50 |
| 34 | 48710.46, 48727.13 | 48711.32, 48727.52 | 48722.93, 48733.73 | 10.80 |

The worker now records each present with the latest animation frame's
timestamp (`zuiHost.presents`), and the check compares those timestamps,
still against 0.75 of a refresh. Two presents on one animation frame are
0 ms apart.

Both commands `test-host` runs, repeated outside `zig build`, passed ten
runs in ten with 20 busy loops (a load of 11 as the first run began, 24
to 29 as the others did, and 25 to 32 as each ended), and ten in ten
without them. Other work kept the machine at a load of 8 to 20 during
the second ten, so they were not idle. Ten more, with no other build or
test running, passed ten in ten, at a load of 8 to 13 with the browser
drawing in software. The nearest animation frames were 17 ms apart in
all of the first twenty.

A worker broken by hand, which told the clock its frame was shown and
took a second turn in the same animation frame, fails. Breaking it once,
in the middle of the 4 s, failed three runs in three:

```text
check_host: the worker presented two frames on animation frames 0.0 ms apart on Sea state 9, faster than the display's 16.7 ms
```

Breaking it on every animation frame fails the count before it:

```text
check_host: the worker drew 98 frames in 4 s on Sea state 9, more than the 2 animation frames the display gave it
```
