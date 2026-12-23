## 36-selection:01-text-selection — Research: selecting text anywhere it is allowed

How text outside a field is selected and copied. An element opts in, and
nothing else changes. Research that ends in the spec, with the items
that build it.

**Grounding** (at `7e2ffc83`, from the owner's request of 2026-12-23).

- `ui.text` takes no id (`core/src/context.zig:1802`), so no text can be
  named. Each frame holds its lines as byte ranges and widths
  (`core/src/text.zig:5`), but what a widget may ask of the last frame
  has only rectangles (`core/src/interaction.zig:245`).
- Nothing in the core answers which character is at a point: `caretX`
  and `offsetAt` are SPEC.md §9.4's, for
  `12-font-system:03-runs-and-atlas`. Until there is kerning, a prefix's
  width gives the same answer for text from left to right.
- A mouse drag does not scroll unless an element asks to be panned, so
  selecting with a mouse inside a list is free to have; touch and pen do
  scroll (SPEC.md §11.4). A click's count is known at its release and
  not at its press, and selecting by words needs it at the press.
- In a terminal, Ctrl+C ends the application
  (`renderers/terminal/src/input.zig:81`).
- Semantics have a selection in the spec (§13.5) and not yet in the code
  (`23-accessibility:01-semantics`).
- `11-polish:06-text-editing` and `11-polish:111-field-selection` are
  about fields; `11-polish:31-rich-text-reordering` wants selection in
  rich text.

**Questions to answer.**

- **What opts in:** planned, a text by itself and an area that lets a
  selection run through the texts in it, with nothing selectable
  otherwise.
- **How many selections:** planned, one in a window, as in a browser, a
  new one clearing the last, and a field's its own.
- **What is copied:** the source text, with no breaks where it only
  wrapped, a new line between elements, and in the order they are read;
  what an element may add, such as a table's tabs.
- **What survives a change:** a selection as two ends, each an element
  and a byte. Planned: kept while the text is the same or has only grown
  at its end, cleared otherwise.
- **Rows not declared,** in a list of a million: only those seen, or the
  application asked for the text.
- **Gestures:** a press on a selectable button or link; a drag from a
  selectable text inside something draggable; a long press and handles
  on touch; scrolling at an edge.
- **Text from right to left, and mixed,** which
  `12-font-system:05-bidirectional-and-complex` must be able to answer.
- **The terminal and the web:** the terminal's own selection, a
  browser's own, and which keys copy.
- **Where it lives:** planned, the lines of an element that opted in as
  a question to the core, and everything else in `zui_widgets`, sharing
  one model of a selection with the text field.
- **What it costs** a window with no selectable text: nothing.

**Plan.**

- Read how the web, Flutter's `SelectionArea`, SwiftUI's
  `textSelection`, egui and Dear ImGui answer each, from their
  documentation, and where their users complain.
- Prototype one text and one area on the CPU renderer, on today's
  measuring.
- Write the answers into SPEC.md with the options not taken, bring the
  owner what is theirs to choose (open decision 16), and enter the items
  that build it in this group.

**Done when.**

- [ ] every question above has an answer in SPEC.md, or is open with its
  options
- [ ] the prototype copies a wrapped paragraph and a run through three
  texts correctly, and its cost is in this file
- [ ] the owner has chosen, and the building items are in the queue with
  what each waits for

**Waits for** nothing; it reads better after
`11-polish:111-field-selection`, whose model it shares.

**Spec.** §9.4, §11.4, §13.5, §19.2, §22.

**Status.** Not started.
