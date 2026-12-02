## 05-wire:06-wire-payload-types — The wire's renderer declares its context's payload types

**Plan.** `zui_wire.Renderer(Ui)` declares `Ui`'s `ImageHandle`,
`CustomData`, `MaterialHandle` and `FontId`. **Done when:**
`zui.checkRenderer` accepts `zui_wire.Renderer` of the tests'
every-command context, and `zui_app.contextConfig` of it gives back that
context's payload types.

The renderer declared `zui_commands` from `Ui` but none of its payload
types, so for a `Ui` with `.material` among its commands
`zui.checkRenderer` failed ("… .zui_commands includes .material but …
.MaterialHandle is void"), and `zui_app.contextConfig` of it lost a
`Ui`'s images, custom payloads and materials. It now takes each from
`Ui.RenderCommand`: the image's and the material's handle types, the
`custom` payload's type when there is one, and `Ui.FontId`. The plan
said to declare each only when it is not `void`, but Zig cannot declare
conditionally, and a `void` declaration is what `checkRenderer` and
`contextConfig` already take for an absent one. A test checks the
renderer of the every-command context and that `zui.Context` of
`contextConfig` of it is that context again; it fails to compile without
the change with the message above.

The native hosts' `remote` example, `zui.checkRenderer` of
`zui_wire.Renderer(tour.kit.Ui)`, failed the same way against the tour
of `5242889`, which has a Materials screen; with this commit it compiles
(`zig build check -Dtarget=x86_64-windows`), and needs no change of its
own. Nothing on a hot path changed. The sokol renderer (`374702f`) and
the native hosts (`b10af14`) build on this commit, and the hosts' check
for x86_64 and aarch64 Windows compiles the `remote` example.
