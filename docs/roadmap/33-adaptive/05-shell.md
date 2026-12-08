## 33-adaptive:05-shell — The shell

An application declares its destinations and panes once, and the shell
arranges them.

**Grounding** (at `cd746798`).

- Every application on zui arranges its own navigation and panes today;
  Manifests does it with one hand-written breakpoint
  (`apps/tour/src/screens/manifests.zig:44`, `:826`).
- `navigationList`, `tabs`, `toolbar` and `splitPane` exist to build it
  from.

**Plan.** The `browse` strategy in the `desktop` and `touch` idioms:

- **`desktop`,** as room shrinks: panes to their least width, the
  sidebar's labels to icons, supporting panes to their toggles, then the
  sidebar to its toggle. A sidebar reopened stays until it is closed,
  and its toggle never moves. Then only wide content, such as a table,
  pans; text always reflows, since a page zoomed to 400% is a narrow
  window too.
- **`touch`:** tabs along the bottom, or a rail where height is scarce;
  one pane at a time or two; a drawer over the page that leaves on
  navigation; back, from every device's back, to the pane before.
- What was collapsed for want of room is kept apart from what the user
  collapsed, and more room undoes only the first.
- The detail's room is reserved before it opens, or it opens away from
  the hand; an arrangement that would move the pressed group is not a
  candidate.
- Content that cannot use more room is centred by the whole reserved
  arrangement, not by what shows.
- The safe area and the on-screen keyboard are kept clear.

**Done when.**

- [ ] at 400 units wide, the same declaration is a desktop window whose
  sidebar survives navigation and a phone whose drawer does not
- [ ] a sweep of every width and height from 240 to 4000 units, up and
  down, finds no overflow, no switching back and forth at a boundary and
  no lost state
- [ ] the shell says why a pane is hidden: "details: needs 260, 190
  left"
- [ ] choosing an arrangement allocates nothing, and its cost is within
  the spec's budget
- [ ] a `switch` by hand that misses an included idiom does not compile

**Waits for** `33-adaptive:02-device-facts`,
`33-adaptive:03-steady-place`, `33-adaptive:04-kept-panes`.

**Spec.** The section on `zui_adaptive`; §19.2.

**Status.** Not started.
