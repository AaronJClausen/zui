## 16-defects:56-validation-log-race — The Vulkan validation log is safe from a producer's thread

With validation and sharing both on, the validation layer may call the
messenger on a producer's thread while the backend reads the log.

**Grounding** (at `e280ab86`, from the comment audit of `draw/` and
`gpu/`: read in the code, not reproduced).

- `onValidationMessage` (`gpu/vulkan/src/vulkan.zig:504`) writes the
  `ValidationLog` (`:168`) with no lock.
- `moveValidationLogIntoMessage` (`:1927`) reads and clears it on the
  backend's thread (`:1027`, `:1365`, `:1912`, `:1922`).
- With `StartOptions.sharing`, a producer submits on the same `VkDevice`
  from its own thread, on a second queue or on the backend's behind
  `queue_guard` (`:630`-`:666`, `:906`-`:907`). Vulkan lets a debug
  messenger's callback run on any thread that makes a call.
- No test starts the backend with validation and sharing together, and
  the validation layer is not installed on the owner's Linux machine.

**Plan.** First confirm it: a test that starts with validation and
sharing, has a producer make a call the layer reports, and runs under
`-Dzui-sanitize-thread=true` (with `-Dtarget=x86_64-linux-gnu` on
Omarchy). If ThreadSanitizer reports the race, or the callback's thread
is shown to differ, guard the log, by `queue_guard` or an atomic append,
without a wait on the backend's frame path.

**Done when.**

- [ ] the test shows on which thread the callback runs
- [ ] ThreadSanitizer reports no race on the log with validation and
  sharing on

**Waits for** nothing; the test needs the Khronos validation layer.

**Spec.** §16.8.

**Status.** Done: a test in `gpu/vulkan/src/vulkan.zig` shows the
validation layer calling the messenger on the thread that made the call
it reports, a producer's included; under ThreadSanitizer, on lavapipe
since a start on NVIDIA fails a check in the sanitizer's interceptors,
the old log had 3 races between the callback and
`moveValidationLogIntoMessage`. The log is now behind a spin lock held
only to add or read a message, with no wait on the frame path, and the
test passes under ThreadSanitizer 5 runs in 5 beside the producer
conformance test. The backend's own modules are now instrumented by
`-Dzui-sanitize-thread`, which left them out before.
