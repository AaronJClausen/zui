## 21-windowing:08-data-transfer — Data in and out

The clipboard and drags carry more than text, in both directions, and
files arrive as what the platform grants.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-19: Lifecycle and environment stop short of mobile.** Dialogs,
  drops and file watching speak paths, not grants
  (`core/src/services.zig:57`).

**Plan.** Formats beyond text on the clipboard; a drag that leaves the
window; a file as a grant the host gives, which is a path on a desktop
and a handle in a sandbox.

**Done when.**

- [ ] an image is copied and pasted between a zui application and
  another, on Windows, Wayland and X11
- [ ] a drag begun in a zui window drops into another application
- [ ] the same code opens a chosen file on a desktop and in a browser

**Waits for** `20-input:03-frame-requests`.

**Spec.** §7.1, §7.3, §14.

**Status.** Not started.
