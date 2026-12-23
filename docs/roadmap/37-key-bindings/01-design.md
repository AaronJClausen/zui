## 37-key-bindings:01-design — Research: keys an application names and its user can change

One system for every keyboard shortcut: an application names what can be
done, says where in its tree each holds, and its user changes the keys.
Research that ends in the spec, with the items that build it (open
decision 17).

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- There are chords and no bindings. `Chord` is a key and its modifiers
  (`core/src/input.zig:586`), and `chordPressed` looks through all the
  frame's keys (`core/src/interaction.zig:1054`), so anyone may ask
  about any key, two may act on one press, and nobody can say it is used
  up.
- **Fixed keys:** the core's intents, to dismiss, adjust and navigate
  (`core/src/context.zig:3579` to `:3633`), and each widget's own, in
  the text field, menus, table, tree and node graph.
- **Focus** knows one level of scope (`core/src/interaction.zig:446`),
  and nothing asks whether focus is somewhere inside an element.
- **The tour** reads its shortcuts at the top and guards its overlays by
  hand (`apps/tour/src/tour.zig:544`). Inspections takes bare C, D, H
  and U with no look at focus (`inspections.zig:334`), so typing in the
  palette over it may judge photos; the first slice tests that and
  enters it as a defect if so.
- **Labels are apart from keys:** menus, tooltips and the palette take
  the shortcut as text (`core/zui_widgets/zui_widgets.zig:6263`), and
  nothing checks that it is true.
- Physical keys are reported beside logical ones (D-12), which bindings
  for games need.
- **Who else needs it:** `22-web:03-text-and-keys` must know which keys
  a frame used; `21-windowing:09-games-input` promises bindings by
  place; `29-agents:08-probes` and `30-assist:09-actions` name an
  application's commands; `33-adaptive` adds going back and focus by
  direction; `11-polish:111-field-selection` brings a table of editing
  keys; and `32-stats:07-launch-key` takes its chord before the
  application.

**Questions to answer,** each with the planned answer to test:

| Question | Planned |
|---|---|
| What code asks for | an action by name, `.save`, never a chord; an application's actions are an enum, each with a title and its default keys |
| Where a binding holds | a context an element declares, active while focus is inside it, beside one for the whole application |
| Where it does not | a context may shut out those around it, as a dialog does, or name actions it turns off; a flag may switch a context by state |
| Which wins | the innermost context first; the user's binding over the default in one context; the first to act uses the key up |
| Typing | a focused field takes the keys that type and edit; chords with Ctrl, Alt or Super go on; composing takes all |
| Sequences | Ctrl+K then S, with what is pending shown and a limit on the wait; designed now, built after the rest |
| Character or place on the keyboard | the character by default, the place where the binding says so |
| Platforms | a primary modifier, Command on a Mac and Ctrl elsewhere, known at run time; keys a browser or a system keeps are marked |
| Saving | only what differs from the defaults, by the action's name, with a version; an unknown name is kept; the application saves it |
| Showing | menus, tooltips and the palette take the action and write its key for the platform and the language |
| Mistakes | two defaults for one key in one context, or an action that does not exist, do not compile |
| Changing them | a searchable list with capture, conflicts, and a reset for one or all, drawn by zui as `zui_appearance` draws settings; Escape and Tab always work |
| Other triggers | mouse buttons and a gamepad's, designed for and built later |
| Widgets' own keys | actions as well, so "in all contexts" holds for a table and a text field; what that costs is measured first |

**Plan.**

- Read how VS Code, Zed, Emacs, JetBrains' tools, Qt, GTK and Unreal's
  Enhanced Input answer these, from their documentation, and where their
  users complain.
- List every key zui and the tour take today, with its context, in this
  file: the list is the test of the design.
- Prototype actions, contexts and labels as a module on the public API,
  over the tour's shortcuts, one dialog and one table, and say what the
  core must gain: probably whether focus is inside an element, and
  marking a key as used.
- Settle with `29-agents:08-probes` whether an application's actions and
  an agent's commands are one list. Planned: they are.
- Write the section of SPEC.md, bring the owner what is theirs to
  choose, and enter the items that build it. Expected: the module and
  the tour on it; the widgets' keys; saving and the panel; sequences;
  other devices.

**Done when.**

- [ ] every question has an answer in SPEC.md, or is open with its
  options, and every key on the list has a place in the design
- [ ] the prototype binds one chord in a pane, in a dialog and for the
  application, and one action alone runs wherever the focus is
- [ ] changing one binding in the prototype changes the menu, the
  tooltip and the palette with no other edit
- [ ] `counts` with no bindings declared are unchanged
- [ ] the owner has chosen, and the building items are in the queue

**Waits for** nothing.

**Spec.** §3.3, §11.2, §11.3, §22.

**Status.** Not started.
