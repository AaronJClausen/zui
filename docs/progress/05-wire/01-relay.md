## 05-wire:01-relay — Relay

**Plan.** `relayTo(listener)`: each applied record, with deliveries from
`zuiDelivery`, without allocating when no listener is attached, in a
`relay` trace zone. **Done when:** a test relays a session into a buffer
and gets back exactly the records applied. **Spec.** §6.8.

`ui.relayTo(listener)` takes a `?Ui.Relay`, `zui.Relay(Ui.FrameRecord)`:
a context pointer and a function, as `Waker` is. At the end of
`beginFrame`, after the sources swap and inside the new `relay` zone,
the listener gets the record as applied: its parameters, the events zui
kept (the first `max_events_per_frame`), and the deliveries, which a
live frame fills from each source's `zuiDelivery` into
`relayed_deliveries` in the context's reservation, and a replayed one
passes through. `relayTo(null)` detaches it.

`core/src/tests/relay.zig` relays a four-frame session (a click with
typed text, a published value, six events where four are kept) into a
recorder, checks each record against what was applied, then feeds the
recorded records with their deliveries to a fresh context and gets the
same commands, typed text and clicks frame by frame, and the same
deliveries relayed again. A context without sources relays records
without deliveries; the tracer test sees the `relay` zone only with a
listener; `zig build check` relays a source's delivery on every target.

`zig build counts` against `1e16727`, in a local Docker container:
declaration +2 instructions in every scenario (+3 with ten idle
`zui_async` sources), `endFrame` unchanged; ten idle sources still cost
what they did over none. The reservation grows by `Deliveries`' size,
and not at all without sources. `bench --check-targets` misses only the
declaration budget, as before
(`06-text-and-layout:05-box-tree-declaration-budget`).

Decided here:

- **What is relayed** is the record as applied: the events zui kept, so
  a replay of it applies exactly those, and a text event whole, since
  zui cuts it the same way again.
- **Where the relayed deliveries live:** in the reservation, as SPEC.md
  §5 lists "the relay buffer", since a `Delivery` can hold a stream's
  whole capacity and does not belong on the stack.
