# 25-audio: Audio

Stage 25 of SPEC.md §21, which may start any time after stage 15 and is
placed in wave 6 of the platform plan
(`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §7.14): an audio contract: an
output device that asks for buffers on its own thread, a mixer as a
module, and a backend on each platform's own audio API. Not audited,
since there is no code. It is in the plan because a framework for games
and applications needs it and nothing else here provides it.

**Done when:** a sample plays a sound in response to a click on Windows,
Linux and the web; nothing on the audio thread allocates or waits.

**Status.** Not started.

Each item's Grounding is the audit's, at `dbdf313`; the session that
takes an item confirms it, as CLAUDE.md says, and researches, plans and
slices it then.

## Items

| Item | Status |
|---|---|
| `25-audio:01-audio` Audio | not started |

---

## 25-audio:01-audio — Audio

An application plays and mixes sound through a contract of zui's, on
every host.

**Grounding** (at `dbdf313`, the audit's findings,
`PLATFORM-AUDIT-2026-11-27-dbdf313.md` §5).

- **F-32: Scope that does not exist yet.** There is no audio anywhere.
  There are no mobile hosts. macOS is set aside for want of hardware
  (`roadmap/14-macos.md`), and Metal with it. None of this was audited,
  since there is no code.

**Plan.** A contract as the others are: an output device that asks for
buffers on its own thread, and a mixer as a module on the public API. A
backend for each platform's own audio API, with none linked that is not
the system's. It is independent of everything but the charter, so it can
be planned whenever it is wanted.

**Done when.**

- [ ] the contract is in SPEC.md with its checks and its conformance
  suite
- [ ] a sample plays a sound in response to a click on Windows, Linux
  and the web
- [ ] nothing on the audio thread allocates or waits

**To settle.** How far it goes: playback and mixing first; capture,
spatial sound and streaming decoders only when an application needs
them.

**Waits for** `15-charter:01-scope-in-spec`.

**Spec.** §3.1; the audio contract is to be written by this item.

**Status.** Not started.
