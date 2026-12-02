## 06-text-and-layout:13-image-tint-and-corners — The backends draw images' tint and corner radius

**Grounding.** Since
`06-text-and-layout:09-dividers-and-decorated-images` the `image`
command carries `tint` and `corner_radius`, but the raylib renderer
draws an image with its handle and bounds alone
(`renderers/raylib/src/root.zig:541`,
`drawTexture(image.handle, bounds)`), and so does the sokol renderer
(`renderers/sokol/src/renderer.zig:185`); the terminal renderer has no
images. The renderer suite's reference scene declares an untinted,
square image.

**Plan.** Each backend multiplies the tint into the image and rounds its
corners; the renderer suite's reference scene declares a tinted image
with a corner radius and checks a pixel inside it and one in a corner.

**Done when:** the raylib and sokol renderers pass the extended renderer
suite in CI.

**Spec.** §10.1, §13.1, §16.2.

**Status.** Done. The renderer suite's reference scene declares its
image with a tint, `0xffff80`, and corners rounded by 12 units, and
checks the pixel at its center for the image's color times the tint,
`0x00ff80`, and the pixels just inside its top-left and bottom-right
corners for the background behind it. A renderer that draws the image
untinted, or that replaces its pixels with the tint, is a whole channel
off at the center; one that draws it square fills the corners.
`zui_testing`'s own software renderer multiplies the tint and tests each
pixel against the rounded corners, and a flawed copy of it that draws
images untinted and square fails with
`drew #00ffff at (32, 112) in the reference scene, where a tinted image of one color should be #00ff80`.

The sokol renderer sets the tint as the vertex color, which sokol_gl
multiplies into each texel, and draws a rounded image as a fan of
textured triangles from its center over the outline its rounded
rectangles already trace, each corner with its own radius. raylib
multiplies a texture by a tint too, but cannot round one, so the raylib
renderer draws a rounded image the same way through rlgl, wound
counter-clockwise on screen as raylib's culling wants, with each
corner's own radius, though its rectangles round all four corners by the
largest. A square image is drawn as before, one quad, with the tint.

Neither renderer's code changes beyond drawing images, and the terminal
renderer, which has no images, does not change. The raylib renderer's
renderer and host suites and the sokol renderer's renderer suite pass on
Windows, and the raylib renderer's old drawing fails the extended suite
with the message above; CI runs the suites on Linux under `xvfb-run`.
The core is unchanged, so its instruction counts and times are too.
