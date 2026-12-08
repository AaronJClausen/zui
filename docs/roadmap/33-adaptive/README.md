# 33-adaptive: Adaptive applications

Stage 33 of SPEC.md §21, added at the owner's request of 2026-12-07,
after a brainstorm: an application declares what it has, its
destinations and panes, and zui arranges it well on a phone, a tablet, a
foldable, a desktop window of any shape, a handheld and a TV, behaving
on each as its users expect and never moving what they are using.

**Done when:** every screen of the tour, declared once with no size or
device named in its code, passes every profile of the device lab; a
desktop window narrowed to 400 units still behaves as a desktop
application; flipping through fifty items by pointer or touch never
moves the list; and by D-pad, every direction's opposite goes back.

**Status.** Not started.

## Items

| Item | Status |
|---|---|
| `33-adaptive:01-adaptive-in-spec` Adaptive applications, in the spec | not started |
| `33-adaptive:02-device-facts` Device facts and the idiom | not started |
| `33-adaptive:03-steady-place` The place of interaction holds still | not started |
| `33-adaptive:04-kept-panes` Hidden panes keep their state and know their room | not started |
| `33-adaptive:05-shell` The shell | not started |
| `33-adaptive:06-device-lab` The device lab | not started |
| `33-adaptive:07-quality-bar` The quality bar: two screens rebuilt | not started |
| `33-adaptive:08-adaptive-components` Components that adapt | not started |
| `33-adaptive:09-steady-route` Focus by direction, and the controller idiom | not started |
| `33-adaptive:10-page-strategies` Documents, canvases and dashboards | not started |
| `33-adaptive:11-short-windows` Short windows and glance views | not started |
| `33-adaptive:12-wide-windows` Ultrawide windows | not started |
| `33-adaptive:13-open-beside` Open beside | not started |
| `33-adaptive:14-folds` Folds and postures | not started |
| `33-adaptive:15-tour-everywhere` The tour on every device | not started |

`33-adaptive:07-quality-bar` decides whether the stage goes on.
Fullscreen, asked for with it, is `21-windowing:10-fullscreen`.

What an adaptation answers to:

| Question | Values | Decides |
|---|---|---|
| **Idiom:** how should it behave? | `desktop`, `touch`, `controller` | what navigation, menus, dialogs and back do |
| **Strategy:** what kind of page is it? | `browse`, `document`, `canvas`, `dashboard`, or the application's own | what is protected, what gives way first, what uses more room |
| **Space:** how much room is there? | width and height, less insets, the on-screen keyboard and a hinge | which of the idiom's arrangements is shown |
| **Input:** what is used now? | touch, pointer, directions, keyboard | hints, hover, the focus ring, and what opens next |
| **Distance:** how far away is it? | `hand`, `desk`, `room` | type, spacing and how focus is shown |

The rules every item keeps:

- **Space never changes behaviour.** It chooses among the arrangements
  the idiom has. A phone has to be the whole application; a narrow
  desktop window sits beside other work, with the same mouse and
  keyboard.
- **The idiom changes only on a deliberate event:** a keyboard detached,
  a dock, a console's mode, the user's choice. Never a resize, a zoom or
  a tap. A build names the idioms it includes; with one, the choice is
  made at comptime.
- **The device is a guess that sets defaults.** It may be `unknown`, and
  no layout is chosen by it.
- **Who wins:** the user's choice, then the application's strategy, then
  the idiom, then space.
- **The steady place, by touch and pointer.** When an interaction, or
  content arriving by itself, changes the page, what was pressed, its
  siblings and whatever is used to flip through them stay where they
  are; the rest may move. The layout anticipates what may open. It
  limits which arrangements the rule above may choose from. Exempt are a
  window's own change, the on-screen keyboard included; a phone
  replacing the whole page, whose back restores it exactly; and actions
  meant to move things, such as a drag or a sort.
- **The steady route, by direction.** On a D-pad the screen may move,
  and the route may not: a direction's opposite goes back.
- **Designed arrangements, chosen predictably.** A small set, chosen by
  least sizes and priorities, steady at a boundary, and able to say why.
- **Nothing is lost.** Resizing, rotating, folding and going back keep
  scroll offsets, selection, focus and drafts.
- **A second page only by the user's action.** Only supporting content
  appears by itself.
- **Pay only for what is declared.** An idiom, distance or strategy left
  out generates no code.

How the pieces divide:

- **The core** holds the facts in the record, the steady place's
  correction in layout, focus by direction and the state of hidden
  panes.
- **`zui_adaptive`,** a module on the public API in
  `core/zui_adaptive/`, holds the shell, the strategies and their
  arrangements.
- **The components** read the idiom and the room they are given, and
  import nothing of the shell.
- **The device lab** is profiles and checks in `zui_testing`, shown by
  `apps/review/`.

Considered and not taken: a layout chosen by device type, since a device
can be several things and the permutations of device, input, aspect
ratio, rotation and window state run past a thousand; breakpoints that
turn a narrow desktop window into a phone; and a solver that scores
free-form layouts, whose results are hard to predict, explain and design
for. Consoles need licensed SDKs, so a gaming device means a handheld PC
or a gamepad for now (`docs/roadmap/decisions.md`, *Made*).
