## 16-defects:55-bsd-loader-libc — The Vulkan and OpenGL backends build on the BSDs

Both backends open their loader on the BSDs but link libc only on Linux,
and `std.DynLib` needs libc there.

**Grounding** (at `e280ab86`, from the comment audit of `draw/` and
`gpu/`: read in the code, not reproduced).

- `loader_library_name` names `libvulkan.so.1` on Linux, FreeBSD,
  NetBSD, OpenBSD and DragonFly (`gpu/vulkan/src/vulkan.zig:48`), and
  `Library` is `std.DynLib` wherever that name is set (`:54`).
- `gpu/gl/src/egl.zig:46` names `libEGL.so.1` on the same five systems.
- Both packages link libc only on Linux (`gpu/vulkan/build.zig:59`,
  `gpu/gl/build.zig:58`). Off Linux, `std.DynLib` opens a library
  through libc's `dlopen`.
- No CI target builds either backend for a BSD.

**Plan.** First confirm it: `zig build check -Dtarget=x86_64-freebsd` in
`gpu/vulkan/` and `gpu/gl/`. If it fails for want of libc, link libc on
every system `loader_library_name` and EGL's library name cover, from
one condition each build shares with its code, so the two cannot drift;
if it passes, say why in the item and close it.

**Done when.**

- [ ] `zig build check -Dtarget=x86_64-freebsd` passes in both packages,
  or the item says why it already did
- [ ] the condition that links libc and the one that names the loader
  cover the same systems

**Waits for** nothing.

**Spec.** §16.8.

**Status.** Done: `opensWithDlopen` in each package's
`src/dynamic_loader.zig` decides both the library's name and
`link_libc`, so libc is linked on Linux, FreeBSD, NetBSD, OpenBSD and
DragonFly, where it was linked on Linux alone.
`zig build check -Dtarget=x86_64-freebsd` passed in both packages before
and after, since `check` does not link: the defect showed only at link
time, which was not exercised.
