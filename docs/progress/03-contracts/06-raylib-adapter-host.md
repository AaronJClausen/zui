## 03-contracts:06-raylib-adapter-host — The raylib adapter host

The raylib renderer (`80981d0`) has `zui_raylib.Host`, zui's host
contract on raylib's window, with one window and no system material:

- `zuiPoll` samples raylib's state through `zui.InputSampler` and begins
  drawing; `zuiWait` presents, then sleeps in GLFW (`glfwWaitEvents`,
  `glfwWaitEventsTimeout`) until input, a wake, or the instant
  `nextFrame` names, and `.immediately` waits out the monitor's refresh
  interval. `FramePacer`'s timer tasks are gone.
- The wake sets a flag that is cleared only after a wait, and posts an
  empty GLFW event, so it is sticky and works from any thread. GLFW
  callbacks put in front of raylib's tell a wait that input arrived, so
  a spurious OS event does not end a wait early.
- `zuiApply` sets the cursor (raylib places no IME window). Escape no
  longer closes the window.
- Beyond the contract: `drawOffscreen` and `saveScreenshot`, `script`
  (input for one poll), `close`, `clear_color`, and `opened_at` and
  `first_present` for the cold start.

The renderer is now also the text contract, so
`zui_app.contextConfig(Renderer, ...)` replaced `zui_raylib.config`.
`renderers/raylib/src/conformance.zig` runs `expectHostConforms` beside
the renderer suite; its harness's `post` scripts the state
`InputSampler` reads. Both pass on Windows here and on Linux CI under
Xvfb, where the demo's screenshots, its abandoned loads and its idle
measurement (23.7 ms over 10 s, 1 frame, 0 wakes) run as before.
