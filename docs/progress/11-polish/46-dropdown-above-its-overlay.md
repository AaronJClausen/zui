## 11-polish:46-dropdown-above-its-overlay — A dropdown's list above the overlay it opens in

A bug the owner found: a dropdown opened inside a popover or menu draws
its list under the triggers of the dropdowns declared after it.

**Grounding** (at `bc12c78`). The tour's preferences menu is a popover
(`apps/tour/src/tour.zig:327`) holding three dropdowns one after another
(`apps/tour/src/preferences_menu.zig:32`, `:36`, `:44`). A popover
floats its panel at `look.layer + 1`
(`core/zui_widgets/zui_widgets.zig`, `popover`), `popup_layer + 1`,
since `lifted` gives every floating part `popup_layer`
(`const popup_layer = 100`). A dropdown's `declarePopup` floats its
backdrop at `list.layer`, 100, and its list at `list.layer + 1`, 101:
the list ties with the panel it opened in, so the triggers declared
after it in that panel paint over it, and the backdrop lies under the
panel, so a click on another trigger reaches the trigger rather than
closing the list. A layer is a fixed number, not one above the element
the overlay opens from.

The dialog's close button (`dialogClose`) mirrors its own position under
right-to-left layout, as the avatar's presence dot did until
`11-polish:30-feedback-and-media` found the core already flips a
floating element's anchors, so the button is likely mirrored twice and
lands back on the left; the owner asked for it to be fixed with this.

**Plan.** An overlay that opens from inside another floats above it: its
backdrop and its surface take layers above the layer of the floating
element its anchor is in, whether by a widget-level rule in
`zui_widgets` or by a floating option of the core (one relative to the
enclosing layer), chosen by what the tests show, and SPEC.md changed if
the core gains it. Every overlay that can open inside another (dropdown,
menu, popover, tooltip) follows the same rule. The dialog's close button
takes its place once, through the core's flip, in both directions.

**Done when.** A `zui_testing.Driver` test opens a dropdown inside a
popover above a second dropdown and finds the list's commands painted
after the second trigger's, and a click on the second trigger closes the
list; the tour's preferences menu shows it on raylib (a screenshot); the
dialog's close button sits at the trailing corner in both directions,
tested; the test card's snapshots, approved again only if a layer number
changed, and `counts` within 2%.

**Waits for** nothing.

**Spec.** §8.4, §19.2.

**Status.** Done, in one commit, in `zui_widgets` alone, since the
public API was enough: the core's `z` stays the frame's. A menu, a
context menu, a popover and a dialog make their surface's layer the
enclosing overlay's (a `ui.state` slot under a fixed id) from their
opening until their `end`, which restores the one before, so the handles
`Menu`, `Popover` and `Dialog` carry it. A dropdown's list, a menu, a
popover, a tooltip, a dialog and a slider's bubble declared inside take
the layers above it where their skin's are not already higher
(`overlayLayer`), their backdrop or scrim with them, so the list paints
after the triggers declared after it and a click on one of them reaches
the backdrop and closes the list without opening the other, as a click
outside does. The parts floating within a control, a toggle's thumb, a
slider's ticks, the tabs' indicator, a spinner's arc, a skeleton's
highlight and an avatar's presence dot, count their layer from the
enclosing surface's (`inEnclosingLayer`): a toggle's thumb in a popover
painted in layer 1, beneath the panel at 101, as the tour's "Keep open"
switch did. An overlay at the page keeps its skin's layers, so the test
card's snapshots are unchanged. The dialog's close button anchors at its
top right with its offset inward and lets the core's mirroring place it,
as the avatar's dot does: it had been mirrored twice and sat at the left
in both directions. Tested in `core/zui_widgets/overlays_tests.zig` with
`zui_testing.Driver`, each failing before the fix: the dropdown in a
popover above a second one, the list painted after the second trigger
and closed by a click on it; a menu, a context menu, a popover, a
tooltip, a dialog and a slider's bubble inside a popover each above its
panel, and each but the tooltip and the bubble closed by a click on a
trigger beneath; the controls' floating parts in a popover never beneath
it; the close button at the right left to right and at the left right to
left. The tour is unchanged; a throwaway Driver test on the tour itself
found the density dropdown's list painted after the color vision trigger
and closed by a click on it. The raylib tour cannot open its preferences
menu from the command line, so no screenshot shows it. `counts` was not
run, since `core/src/` is unchanged. A scroll area's `layer` option is
still the application's to set inside an overlay, as the tour's
preferences menu sets it.
