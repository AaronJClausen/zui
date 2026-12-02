## 02-frame-record:09-letter-spacing — Letter spacing, through a measurement key

`TextStyle.letter_spacing`, and
`MeasureKey { font, size, letter_spacing }` passed to `zuiMeasure` and
used as both the cache key and the hash seed, with size and spacing
multiplied by zoom. Text commands carry the spacing in their style. Both
`FixedMetricsText` contracts (the core's test one and `zui_testing`'s)
now add the spacing after every byte, as SPEC.md §9.4 asks of every
contract, so golden tests lay out spaced text: it widens every character
including the last, wraps sooner, is aligned by its spaced width, and
lays out identically at zooms of 0.5, 1 and 2. Nothing on a hot path
changed, so there is nothing to measure. Drawing the spacing belongs to
the renderers, which `02-frame-record:13-backends-on-stage-2-api` did.
