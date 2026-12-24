## 17-draw:23-sampling-materials — Materials that read what lies beneath

Grain covers text, and glass bends what is behind it.

**Grounding** (at `8044e91d`; open decision 7, settled on 2026-12-24
(`17-draw:19-layers-and-shading`)). A material draws in place of its
element's background and samples nothing. A finish pass that samples
what lies beneath took 0.11 ms at 2560×1600 on the RTX 2060 SUPER,
without the copy it reads.

**Plan.** A material may sample what lies beneath it, or a layer its
element names, and may draw above its element's children. Each ends a
batch and reads a copy, never its own target. Overlay blending is such a
material. The audit lists text under a material as not measured.

**Done when.**

- [ ] a glass card and grain over text are drawn by the reference and
  every backend, within the material tolerance
- [ ] the copy's cost is measured, and a frame without such a material
  pays nothing

**Waits for** `17-draw:21-layers`, `18-gpu:14-application-shaders`.

**Spec.** §9.1, §13.6, §16.8, §18.8.

**Status.** Not started.
