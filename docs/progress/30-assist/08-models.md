## 30-assist:08-models — The model contract

An application supplies the model its actions use, from any provider.

**Grounding** (at `46e0842`). Outside data reaches a frame only through
sources (SPEC.md §14), so a model's answer arrives as one.

**Plan.** The contract, checked as every contract is (SPEC.md §16.1),
each message pinned by a compile-error case; a recording model that
answers from a file; the conversation and its tools from the grant.

**Done when.**

- [x] the recording model passes the contract's conformance suite, and a
  model answering out of its tools is refused

**Waits for** `30-assist:01-assist-in-spec`.

**Spec.** §19.15.9, §14, §16.1.

**Status.** Done. `core/zui_assist/`, the `zui_assist` module, naming
only `zui` (and `zui_testing` in its tests), tested in shard 1 of the
unit tests, 26 tests: the vocabulary of §19.15.9 and
`conversation.hash()`, the first 32 bits of SHA-256 over an encoding
SPEC.md §19.15.9 now states, changing with each part it covers and not
with the turn; `Answers(answer_bytes)`, the source a model's
`AnswerSink` publishes into, which passes
`zui_testing.expectSourceConforms` over 1,000 pieces and keeps a text
past `answer_bytes` up to what fits, cut between characters, ending the
turn `.cut_short` and reporting the refusal; `ToolCallChecker`, the
check of a tool call, with a JSON Schema validator for `type`,
`properties`, `required`, `additionalProperties`, `items` and `enum`,
which refuses every call of a schema using any other keyword;
`DraftBudget`, counting `max_model_turns` and `max_refused_calls` for
the runner of an action; `RecordingModel`, which takes its recording's
bytes at `init` and fails, as the spec words it, on a recording made for
another conversation, and whose `writeTurn` writes the lines it reads;
and `testing.expectModelConforms`, which `RecordingModel` passes from
`core/zui_assist/testdata/conformance.jsonl` and fails with
`AnsweredOutsideTools` on a recording that calls a tool outside the
conversation. `zui.checkModel` in `core/src/contracts.zig` checks the
contract, and nine compile-error cases pin its messages and the ranges
of `answer_bytes`, `max_model_turns` and `max_refused_calls`
(`core/tests/compile_errors/assist_*.zig`). `zig build check` compiles
`core/zui_assist/instantiate.zig`, so CI's check for
`wasm32-freestanding` covers the module. Recording a real model with
`ZUI_ASSIST_RECORD` set waits for `30-assist:09-actions`, whose runner
is what runs a model.
