## 11-polish:116-controls-under-scrollbar — A control beneath a scrollbar can still be used

A scroll area's bar takes the pointer along its whole strip, even while
nothing of it is drawn, and takes no space. This finds what should
happen to a button, a field or a link that lies partly beneath it.

**How to take it.** This item settles open decision 20 in
`docs/roadmap/decisions.md` with the owner, then builds what was chosen.
Slices 1 and 2 research and prototype; then stop and put the options to
the owner.

**Why.** The owner, on 2026-12-27, choosing the bar of
`16-defects:101-scrollbar-look`: the strip is physically always there
and clickable, and only its look fades in. That raises what to do with
an interactive element beneath it, which is harder than the bar itself,
and is to be decided later. The owner's own thoughts: a warning when the
application is compiled, or moving the element out of the way.

**Grounding** (from the design of `16-defects:101-scrollbar-look`; its
**Status** lists the controls found beneath a strip).

- Until this is decided the strip wins: a press on it never reaches what
  is beneath, and nothing says so to the developer or the user.
- A row as wide as its list loses little, since the rest of the row
  takes the press. A small button at the row's end may lose all of
  itself.
- A frame knows each element's rectangle only once it is laid out, and
  an application's content is known only as it runs, so the compiler
  sees neither a strip nor what lies beneath it. A compile-time warning
  would need another sign, such as what a scroll area is declared to
  hold. A check as the application runs, in its tests or in the audit,
  sees both.

**The questions.**

1. What do the systems whose bars overlay content do (macOS, iOS,
   Android, GNOME, Windows, the browsers): which wins the pointer, from
   when, and what do their guidelines ask of content at that edge? What
   do users report going wrong?
2. Who wins, by input and by state? Touch does not press the strip the
   way a mouse does; a bar that is showing may differ from one that is
   not.
3. **Nudging.** Content is inset only where a control would be covered.
   What does that do to alignment in a list where one row has a button
   and the next has none, to a layout that is laid out once, and to
   content that starts to scroll as it grows?
4. **Telling the developer.** A diagnostic of the frame, an audit
   failure, a test helper, or a compile error where the declaration
   alone proves it. How many false reports does each make on the tour
   and the review?
5. **The other ways.** A strip that lets a press through to a control
   beneath and keeps drags; one narrower over a control; one that gives
   way unless the pointer came along the edge; an area that reserves the
   space when asked. What does each cost a user who aims at the bar?
6. What do the keyboard and a screen reader meet, and does any way leave
   a target smaller than the design's least?

**Plan.**

1. **Research** questions 1 and 2 from primary sources, each finding
   cited here, and count the controls beneath a strip in the tour, the
   review and the template.
2. **Prototype** the ways worth trying in a throwaway application: a
   list with a button at each row's end, a form, and a table, by mouse
   and by touch.
3. **The options** to the owner, with a recommendation.
4. **Build** what is chosen, with SPEC.md and the guides.

**Done when.**

- [ ] the questions are answered here, with their sources
- [ ] open decision 20 is settled by the owner and recorded under *Made*
- [ ] a test finds every control beneath a strip usable by mouse, or
  reported as the decision says
- [ ] `counts` within 2% of the parent commit

**Waits for** `16-defects:101-scrollbar-look`.

**Spec.** §13, §19, §22.

**Status.** Not started. Next, slice 1, the research.
