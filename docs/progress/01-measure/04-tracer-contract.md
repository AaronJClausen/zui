## 01-measure:04-tracer-contract — The tracer contract

`Features.Tracer`: a zone per layout pass, per emission step and per
`beginFrame` step, through `zuiBegin` and `zuiEnd`, and nothing analyzed
when it is `void`; `zui.TraceZone` and five compile-error tests; a
recording tracer in `core/src/tests/support.zig`, and a test that one
frame produces every zone, each nested in `begin_frame` or `end_frame`;
`zui_tracy`, with Tracy as a lazy dependency linked by
`-Dzui-tracy=true`, tested with Tracy's client on all three systems (in
a MinGW build Tracy's callstacks are off: with them the process exits
with code 9 after Tracy shuts down); the profiling guide, in README.md's
*Profiling*.

`zig build counts` without a tracer was identical to the instruction in
every scenario, against `994a631`, in a local Docker container.

The trace of the demo was captured headlessly: the raylib renderer's
demo built with `-Dzui-tracy=true` and run with `TRACY_NO_EXIT=1`, Tracy
0.14.1's `tracy-capture` saving the trace and `tracy-csvexport` listing
its zones. In the thumbnail grid's 36 frames, each of the 14 zones other
than `sort_layers` appears 36 times; in the documents view, whose
tooltip floats, `sort_layers` appears in the 2 frames that showed it.
Every zone of `zui.TraceZone` appears.
