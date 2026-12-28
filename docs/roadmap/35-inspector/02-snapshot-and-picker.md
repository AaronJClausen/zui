## 35-inspector:02-snapshot-and-picker — A snapshot of the frame, and the element under the pointer

The inspector reads one bounded copy of a frame, and knows which element
is really under the pointer.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- A row keeps an element's id, name, depth, kind, size and 32 bytes of
  its text; only the hovered element's configs are kept
  (`core/zui_debug/zui_debug.zig:249`, `:281`). There is no parent and
  no rectangle.
- The hovered element is the last declared whose rectangle holds the
  pointer (`:376`). Clips, stacking order and transforms are not asked,
  so what is scrolled away or covered can win.
- `Frame.inspect` gives each element's parent, subtree, rectangles,
  layout, decoration, effects and floating (`core/src/context.zig:549`),
  and neither its clip nor where its transform puts it.

**Plan.**

- `Snapshot`, apart from the view: every element with its parent,
  subtree, rectangle, clip, transform and configs, fixed at `init`, what
  does not fit counted.
- `ElementView` gains the resolved clip, the space its transforms put it
  in and its stacking context, worked out when asked.
- A picker that answers in the order things are painted, through clips
  and transforms, and lists all the elements under a point from the
  innermost out.
- Elements keep their identity between frames by id, and those without
  an id by their place under their parent.

**Done when.**

- [ ] a test with a scrolled-away, a covered, a transformed and a
  floating element finds the one seen under the pointer
- [ ] a frame past the snapshot's limits keeps what fits and says how
  much did not
- [ ] nothing is allocated after `init`, and `counts` are unchanged with
  the inspector closed

**Waits for** `35-inspector:01-inspector-in-spec`.

**Spec.** §19.7.2, §19.7.3 and their limits (§19.7.9); §8.3 and §8.4,
whose rules the clip, the space and the paint order follow.

**Status.** Not started.
