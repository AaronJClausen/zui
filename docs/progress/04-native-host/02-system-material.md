## 04-native-host:02-system-material — The desktop showing through the window

`zui.SystemMaterial` (`none`, `window`, `transient`) in
`WindowOptions.material`, passed by `zui_app.Options.material`, and
`Environment.system_material`, the host's answer on this machine, an
environment change like every other (`50430d8`). The Windows host
(`a958595`) declares `system_material`: it asks DWM for the backdrop
(`DWMWA_SYSTEMBACKDROP_TYPE`, Mica or Acrylic), extends the frame over
the client area and paints it black, which is transparent there, and
reports `system_material` (the backdrop taken and transparency effects
on) and `reduced_transparency`, again when the settings change.
`Host.system_material_unavailable` makes it behave as Windows 10, which
refuses the attribute.

The renderer clears to transparent and must keep its alpha. Windows
ignores the alpha of an OpenGL window and of a Direct3D swapchain made
for a window: over Acrylic's #545454, an opaque #2d2d2d card showed
#818181, the backdrop added under every pixel. So the sokol renderer
(`6d49d41`) now draws into a `win32` window with D3D11, its default
backend, through a swapchain DirectComposition composes into the window
with premultiplied alpha, and its sokol_gl pipeline writes alpha, which
sokol_gl does not by default. sokol's built-in bitmap text writes 0
between a glyph's strokes, which let the backdrop through each glyph's
cell over a card, so when the surface composes alpha every rectangle and
border is drawn again into the alpha channel after the text, with MAX
blending.

`zig build material` in `hosts/native/` declares a root without a
background while `system_material` is true and with the theme's
otherwise. Read back from the screen on the reference machine (Windows
11): Mica shows #202020 where nothing is drawn (black without it),
Acrylic #545454, and a #2d2d2d card at 69% alpha blends over each as
drawn (#292929, #393939); with the material forced unavailable, the
root's own #202020 and the same card. The tour draws through the same
D3D11 path and idles at 0.0 ms of CPU over 10 s in three runs of four
(62.5 ms, 2 frames, in the fourth), ReleaseSafe.

Decided here:

- **Whether the material shows is an environment setting,** not a status
  a host call returns, so it is in the record, replays, and the
  application reads it where it reads the theme.
- **A native window's renderer composes with alpha** through
  DirectComposition on Windows; the sokol renderer's OpenGL path stays
  for `-Dgl=true` and its renderer suite, and does not show the
  material.

What remains, and where it went:

- **Windows 10 was not seen:** the fallback there is the path forced by
  `system_material_unavailable`, where the attribute's refusal is the
  only difference; this machine is Windows 11.
- **A light theme and a second monitor** were not seen either; the
  machine is in dark mode.
