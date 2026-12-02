## 01-measure:07-shuffled-scenarios — Each scenario on its own, in a shuffled order

**Plan.** `bench --scenario <name>` and `--order-seed <n>`, and
`bench-compare` running one scenario at a time from each side's
installed benchmark, in a new order every round. **Done when:** a commit
compared with itself calls nothing.

`bench --list-scenarios` names each scenario as compared, reported or
startup; startup scenarios always run last, since their page faults are
part of what they time. `zig build bench-install` installs the
benchmark. When both sides support it, each round runs one scenario at a
time, alternating which side goes first; an older base keeps the
whole-run alternation. `4294abe` against itself (100 rounds, turbo on,
pinned) called nothing. The report still lists times in the first
round's order, not the table's.

**Spec.** §20.3.
