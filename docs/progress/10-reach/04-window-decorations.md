## 10-reach:04-window-decorations — Window decorations

**Grounding.**

- Before `10-reach:04-window-decorations`, nothing implemented chrome
  regions. SPEC.md listed `Frame.chromeRegions()` (§6.5), and §13.4 had
  one sentence about them.
- Hit regions are not a list in the frame. Emission writes them into the
  context's `memory.results` (`core/src/emission.zig:65-66`,
  `:328-331`), so chrome is computed beside the frame instead, after
  layout, and emission is not touched. Its walk is copied per frame kind
  because any change to it moved `endFrame` by up to 5%
  (`core/src/emission.zig:56-61`).
- The pattern for data beside a frame is
  `09-seeing-the-ui:02-semantics-and-accessibility`'s: a list in
  `FrameSlot` (`core/src/context.zig:771`). Any field added to `Frame`
  moved `01-measure:03-instruction-counts-in-ci` counts.
- `appendElement` is `inline`, so an `Element` field left at its default
  costs nothing. `09-seeing-the-ui:02-semantics-and-accessibility`'s
  `semantics` field left the counts identical with the feature off.
- The Windows host:
  - runs its message loop on a thread of its own
    (`hosts/native/windows/host.zig:541`);
  - sizes the window with `AdjustWindowRectExForDpi` (`:588`);
  - handles no non-client message, and sets the application's cursor
    only over `HTCLIENT` (`:724`);
  - stores requests under its SRW lock in `zuiApply` (`:479`), for the
    window thread to apply (`:864`);
  - extends the frame over the client for Mica (`:900`), and sets dark
    mode in `reportEnvironment` (`:914`).
- `10-reach:03-services`'s `zuiMenus.setBar`
  (`hosts/native/windows/host.zig:150`) sets a native menu bar, which is
  non-client.

**Plan.** A custom title bar is asked for in `WindowOptions`. The
application marks its parts with `Element.chrome`, behind
`features.chrome_regions`. The frame lists them in a slot beside it, and
`zui_app` hands the list to the host through an optional frame call,
`zuiChromeRegions`, as it hands semantics to `zuiSemantics`. The Windows
host keeps a snapshot, answers `WM_NCHITTEST` from it, and works the
caption buttons itself.

1. **The core, `zui_app` and `zui_testing`** (core only):
   - `ChromeKind`, `ChromeRegion` (`core/src/chrome.zig`).
   - `TitleBar`, `WindowOptions.title_bar` and
     `HostCapabilities.custom_title_bar` (`core/src/host.zig`).
   - `Environment.custom_title_bar` and `.window_maximized`, with their
     changes (`core/src/input.zig`).
   - `Features.chrome_regions`, `Element.chrome`,
     `Frame.chromeRegions()`, and the list in `FrameSlot`
     (`core/src/context.zig`).
   - `zuiChromeRegions` checked as a frame call, and `custom_title_bar`
     checked against it (`core/src/contracts.zig`).
   - `zui_app.Options.title_bar`.
   - A step in the host suite.
2. **The Windows host** (`hosts/native/`, then the documents):
   - `WM_NCCALCSIZE` removes only the caption, so DWM keeps the border,
     the rounded corners and the shadow. A maximized window is inset by
     the frame's thickness.
   - `WM_NCHITTEST` answers, in this order:
     - `DefWindowProcW`'s border codes;
     - a top resize band, from `SM_CYSIZEFRAME + SM_CXPADDEDBORDER`,
       when not maximized;
     - a snapshot of the regions, from the last to the first, under the
       lock taken shared (`HTCAPTION`, `HTMINBUTTON`, `HTMAXBUTTON`,
       `HTCLOSE`, `HTTOP` … `HTBOTTOMRIGHT`, `HTCLIENT`);
     - otherwise `HTCLIENT`.
   - `WM_NCMOUSEMOVE` and `WM_NCMOUSELEAVE` become pointer moves and
     leaves at client points.
   - `WM_NCLBUTTONDOWN` and `WM_NCLBUTTONUP` on a caption button become
     a press and a release, and the host minimizes, maximizes or
     restores, or closes on the release.
   - Presses on the caption and the edges go to `DefWindowProcW`, which
     moves, resizes, maximizes on a double click and opens the system
     menu.
   - Public `minimize`, `toggleMaximized` and `close` let an application
     act on `clicked` for the keyboard and Narrator.
   - The snapshot holds 256 regions, and nothing is allocated after
     `init`.
   - Conformance tests send `WM_NCHITTEST` and the non-client mouse
     messages to hidden windows.
   - `hosts/native/examples/title_bar.zig` and `zig build title-bar`.
   - Under a custom title bar `zuiMenus.setBar` answers
     `error.Unavailable`, since a native bar would sit hidden under the
     drawn one.

**Decisions.** Made by the owner when `10-reach:04-window-decorations`
was taken:

- The host works the caption buttons, as the system's own. It also has
  public calls for an application that acts on `clicked`. Slice 2 found
  that a pointer's click would then be worked twice, by the host and by
  `clicked`, and a double maximize undoes itself, so the host ends a
  caption button's press with `pointer_cancel`: zui shows the press and
  reports no click, and `clicked` comes only from the keyboard and
  assistive technologies.
- Under a custom title bar `zuiMenus.setBar` is `error.Unavailable`
  (recorded in `10-reach:03-services` too).
- The channel is an optional frame call, `zuiChromeRegions`, not a field
  of `HostRequests`.
- A title bar's `.client` regions are derived from its interactive,
  disabled and scrolling descendants.
- The Windows host makes the top resize band itself.
- The title bar's state is reported in `Environment`.
- `zui_app.start` refuses `.custom` without the feature.
- A person checks it on a new `hosts/native/examples/title_bar.zig`.

**Done when:**

- A core test lists declared chrome with its bounds and its `.client`
  regions.
- `zui_app` hands the host each frame's list.
- `zui_host`'s tests get `HTCAPTION`, `HTMAXBUTTON`, `HTMINBUTTON`,
  `HTCLOSE`, `HTCLIENT` and the edges from `WM_NCHITTEST`, and the host
  suite passes on a custom window.
- A person drags, double-clicks, snaps with Win+arrows, sees snap
  layouts over the maximize button, and resizes from every edge on
  `zig build title-bar`, with Mica and dark mode showing.
- With the feature off, `01-measure:03-instruction-counts-in-ci` counts
  are unchanged.

**Spec.** §6.5, §7.2, §10.1, §13.4, §16.3, §19.5.

**Status.** Slice 1, the core, is done:

- `Element.chrome` declares a `ChromeKind`, ignored without
  `features.chrome_regions`.
- `Frame.chromeRegions()` lists the declared chrome in tree order, with
  each element's laid-out bounds and id. Each title bar is followed by a
  `.client` region for each interactive, disabled or scrolling element
  inside it that declares no chrome, in one walk that visits each
  element once from the first chrome element on.
- The list lives in `FrameSlot` beside the semantic list. It holds
  `max_elements` regions, since each element adds at most one, so no
  limit was added.
- `zuiChromeRegions(window, regions)` is a host frame call, checked as
  `zuiSemantics` is. A host whose capabilities set `custom_title_bar`
  without it is a compile error.
- `zui_app` hands the list to the host after `zuiSemantics`, on the UI
  thread and before the frame is submitted, so a render thread never
  races it. `Options.title_bar = .custom` without the feature fails
  `start`.
- The host suite hands a host that declares the call two regions from a
  buffer it then overwrites.
- `01-measure:03-instruction-counts-in-ci`, measured by CI's counts job
  on `6b6ce6f` against its parent `e2ba59b`: every scenario's
  declaration and `endFrame` per frame is identical to the instruction
  (4096 boxes declare 436,605 and `endFrame` 1,264,648; 1000 warm texts'
  `endFrame` 654,147).

Slice 2, the Windows host (`0e3e704`), is done:

- A window opened with `title_bar = .custom` drops its caption in
  `WM_NCCALCSIZE` and keeps the system's frame on the other three sides,
  so DWM draws its border, rounded corners and shadow. Maximized, its
  client top is inset by the frame's thickness. It is sized so its
  client area is still the size asked for.
- `WM_NCHITTEST` answers the system's borders, then a top resize band
  (`SM_CYSIZEFRAME + SM_CXPADDEDBORDER`), then a snapshot of the
  regions, the last on top. The snapshot is one `ChromeSnapshot` field
  with its own SRW lock, holding up to 256 regions in pixels, ready for
  `10-reach:05-many-windows` to move into each window's state.
- Non-client moves and leaves over the caption buttons reach zui at
  their client points. A press and its release on the same button work
  it through `WM_SYSCOMMAND`, and the release arrives as
  `pointer_cancel`. `Host.minimize`, `Host.toggleMaximized` and
  `Host.close` serve the keyboard and Narrator.
- The first report includes `custom_title_bar`, and `WM_SIZE` reports
  `window_maximized`. `zuiMenus.setBar` is `error.Unavailable` under a
  custom title bar.
- The host suite passes on a custom window. New tests send
  `WM_NCHITTEST` at the title bar, a search field inside it, each
  caption button, a grip, the top band and the three borders at a scale
  of 2, from a buffer overwritten after the call. They also send
  non-client moves, leaves, presses and releases, and check that a
  native window keeps the system's answers.
- `zig build title-bar -- --check` hit-tests each part as `zui_app` laid
  it out in a hidden window, and exits 0.

Checked by the owner on 2026-11-23, at `ebef8a6` on Windows 11, after
`zig build title-bar -- --check` passed there: `zig build title-bar` in
`hosts/native/`, with and without `--no-system-material`, in light and
dark mode:

- Dragging the title bar moves the window, double-clicking it maximizes
  and restores it, and right-clicking it opens the system menu.
- Win+Up, Win+Down, Win+Left and Win+Right snap the window, and so does
  dragging it to a screen edge.
- Hovering the maximize button shows snap layouts.
- Resizing works from all four edges and four corners, the top included.
- The caption buttons show hover and press, and minimize,
  maximize/restore and close each work once.
- Maximized, the title bar is not cut off at the top.
- Mica, dark mode, and the DWM border and shadow show.
- Moving the window to a monitor at another scale keeps the parts where
  they are drawn.

Each held, so `10-reach:04-window-decorations` is done.
