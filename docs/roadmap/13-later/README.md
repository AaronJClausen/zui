# 13-later: Later

Only with a measured win or a demonstrated need. None of it is in the
queue.

## Items

| Item | Status |
|---|---|
| `13-later:01-simd-candidates` SIMD candidates | not planned |
| `13-later:02-dedicated-benchmark-machine` A dedicated benchmark machine | not planned |
| `13-later:03-remote-inspector` The inspector over the wire | not planned |
| `13-later:04-bounded-strings` Limits proved from the strings an application can make | not planned |
| `13-later:05-repeated-configs` Layouts and decorations copied once a frame | not planned |

Ideas without an item yet:

- **Docking and tear-off panels,** once `10-reach:05-many-windows` has
  more than one window.
- **A grid layout,** if wrap is not enough.
- **Layout islands** (SPEC.md §8.5), with a benchmark above roughly 10k
  elements.
- **Static subtrees:** pre-recorded element records copied in with one
  `@memcpy` and laid out normally.

## Not taken from Clay

Deliberate, and each a reason to choose zui:

- a global current context;
- `void*` payloads and callbacks in the hot path;
- 32-bit ids;
- limits set at run time. zui's are comptime so that `required_bytes` is
  exact and `initBuffer` works with a static buffer.
