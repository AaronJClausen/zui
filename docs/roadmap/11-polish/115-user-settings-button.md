## 11-polish:115-user-settings-button — Every application gives its users the controls they need

A user of any zui application finds, in one known place, the settings
that let them override its design for their own needs. An application
gets this without effort, and leaving it out is a deliberate act.

**How to take it.** This item settles open decision 19 in
`docs/roadmap/decisions.md` with the owner, then builds what was chosen.
Slices 1 and 2 research and prototype; then stop and put the options to
the owner.

**Why.** The owner, on 2026-12-26: zui does the work of accommodating
impaired users at its foundation, and good software for them is still
rare. When it takes one line, there is no good reason to leave it out,
and zui should say so.

**What the owner proposed,** to be researched before it is built:

- zui gives a settings icon in the bottom right corner of the
  application, which opens the settings that matter most to
  accessibility, all of what a user needs in one place, to override the
  developer's design;
- it is one component, added in one line, and an application without it
  does not compile;
- an application turns the requirement off only by a line in its
  committed configuration whose name shames its author, such as
  `im_a_very_lazy_developer_who_prefers_to_remove_accessibility_controls_from_visually_impaired_users_despite_it_being_an_easy_fix_and_should_be_ashamed_of_myself`,
  which is fair only while adding it is truly easy.

**What the owner has since settled,** the same day: zui's controls are
there always, and an application leaves them out in one of two ways.

| The application | Writes | zui |
|---|---|---|
| does nothing | nothing | shows its own controls |
| offers every setting of a least list itself | a line such as `basic_user_accessibility_controls_are_self_implemented`, naming what offers them | checks that they do, then shows none of its own |
| offers its users nothing | the line that shames | shows none |

The third line stays witty and shameful, at the owner's choice, who
accepts that some will dislike it. Its exact words are question 8's.

**Grounding** (at `540ea337`).

- **The panel exists.** `zui_appearance.of(widgets).panel(…)` draws any
  settings zui describes, and `follow` applies them
  (`core/zui_appearance/zui_appearance.zig`). The template already has a
  settings screen of five
  (`examples/template/src/screens/settings.zig`).
- **Nothing puts it in an application.** One that leaves it out compiles
  and says nothing. `zui_app` names no `zui_appearance`.
- **Nothing keeps a choice.** The template saves none, so a user would
  set their needs again at every start. The host's storage service,
  `zuiStorage`, is planned and not built (SPEC.md §16.3).
- **The compiler can check the list, not the screen.** Tried on
  2026-12-26, outside the repository, on Zig 0.16.0: an application
  names the screen that offers the settings, and one missing from the
  screen's list is a compile error that names it. A screen that lists
  them all and draws none compiles, since nothing at comptime knows what
  a frame will declare or whether a user can get there.
- **It reaches the design's roles alone.** Colors written by hand and
  `.unchecked` ones stay as they are at any contrast
  (`11-polish:114-contrast-balance`), so today the panel would promise
  more than it does.

**The questions.**

*Where it is and what it holds*

1. Which settings do people with impaired sight, movement, attention or
   color vision change most, and in what words do they look for them?
   What is on the first page, and what behind it?
2. Is a floating button the right form? What do users say of the
   accessibility buttons that websites float over their pages, which
   disabled users have often criticized, and what must zui's do that
   those do not? What does it cover: a chat box, a primary button, a
   scrollbar, a status bar, a small window?
3. Its other forms: an entry in the title bar or the menu, a key that is
   the same in every zui application, a place in the application's own
   settings. How does a user who cannot see the button find it, and how
   does it stand in right-to-left layouts?
4. Does it always show, or until the user has opened it once or put it
   away? Can they always get it back?
5. The system's own settings come first, and most users who need them
   have set them there. What is left for the button, and can a choice be
   kept once for every zui application on the machine?

*How an application is asked for it*

6. **On unless removed, or an error until added?** If `zui_app` puts it
   in every application, a new one has it with no line at all, nothing
   fails to compile, and only taking it out needs a word. What of an
   application that uses the core without `zui_app`?
7. **How "self-implemented" is proved.** The compiler checks that each
   setting of the least list is offered. That each is drawn, reached by
   keyboard, and changes the application needs it to run: a check in the
   application's own tests that starts at its first screen, a debug
   build that shows zui's controls again until it has seen them all, or
   both. A control of the application's own must say which setting it
   moves, so an application that does not use `zui_appearance`'s can
   pass. What belongs on the least list, and what of a kiosk, a tool
   panel, a test or an app inside another, which may rightly have no
   place for it?
8. **What the shameful line says.** It should make a developer, or
   whoever reviews their code, put the controls back. It names a lapse
   and not a motive: "prefers to remove … from visually impaired users"
   would have an application's maker declare an intent to exclude, where
   "could not be bothered" shames as well and declares none. It speaks
   for every user the controls serve, not only those with impaired
   sight. Most code is written by agents, who feel no shame: try the
   line on agents told that the controls are unwanted, count what they
   do, and whether the guides should have them ask a person first.
9. Does the build also say it once, or a person's own report of the
   application, so that a user can know the controls were removed?

**Plan.**

1. **Research** questions 1 to 5 from primary sources, people with the
   impairments first, each finding cited here.
2. **Prototype** in the tour and the template: the button and one other
   form, on by default, at 360 units and up, by pointer, touch, keyboard
   and screen reader; and question 8's trial on agents.
3. **The options** to the owner, in images, with a recommendation.
4. **Build** what is chosen: the component, its place in `zui_app`, the
   opt-out and its messages, kept choices, the template, the tour, the
   guides.

**Done when.**

- [ ] the questions are answered here, with their sources
- [ ] open decision 19 is settled by the owner and recorded under *Made*
- [ ] an application from `zig build new` has the controls with no line
  written for them
- [ ] every setting they offer takes hold over the whole application,
  and is still set after a restart
- [ ] they are reached and used by keyboard alone and by a screen
  reader, and cover nothing that cannot be reached
- [ ] each way of leaving them out is pinned by a test, and an
  application that says it offers them itself and does not fails its
  build or its tests, naming the setting
- [ ] zui's documents say what the controls do, and nowhere that they
  make an application accessible or meet a standard or a law

**Waits for** nothing for slices 1 and 2. Slice 4 waits for
`11-polish:114-contrast-balance`, which decides what a user's setting
can promise, `11-polish:107-settings-groups`, and a host's storage.

**Spec.** §16.3, §18.3, §18.10, §19.17, §22.

**Status.** Not started. Next, slice 1, the research.
