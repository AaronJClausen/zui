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
