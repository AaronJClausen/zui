## 11-polish:91-static-maps — A map drawn from geographic data

A map component that draws a region from geographic data, at a center
and a zoom, with markers, lines and areas an application adds, and the
attribution its data needs.

**Grounding** (at `cf2c24dc`, from the owner's review of the tour on
2026-12-14).

- The tour's harbour map (`apps/tour/src/screens/harbour_map.zig`) is
  drawn by the tour itself from its simulated port, not geography.
- Maps draw coastlines, roads and areas: paths,
  `17-draw:12-reference-paths` and `17-draw:13-gpu-paths`, and their
  views `17-draw:14-views-on-paths`.
- Where the data comes from is open decision 5 in
  `docs/roadmap/decisions.md`.

**Plan.**

- A module or a part of `zui_widgets_views`, as the decision places it:
  a projection (Web Mercator first), tiles or features fetched through a
  source (SPEC.md §14) the application provides, cached in memory fixed
  at `init`, and drawn as paths and images.
- Markers, lines and areas the application declares, each with an id,
  hit and semantics.
- Attribution drawn as the data's licence requires.
- A sample, and the tour's harbour map placed on it if the owner wants.

**Done when.**

- [ ] a test draws a region from fixed data into the CPU reference,
  matching its approved image
- [ ] nothing is allocated after `init`, a tile that does not fit is
  dropped and counted in `Diagnostics`
- [ ] a sample shows a map with markers and attribution

**Waits for** `17-draw:14-views-on-paths`, and open decision 5.

**Spec.** §14, §19.2; a section of its own when the decision places it.

**Status.** Not started; waits on open decision 5.
