# TwitchDropsMiner — parity build

Patches and learnings from debugging [DevilXD/TwitchDropsMiner](https://github.com/DevilXD/TwitchDropsMiner)
(v16-era checkout) until it credited watch time at ~1:1 parity with a real
player, unattended, in a proxied VM environment.

**Result:** ~0.98x sustained credited minutes per wall-clock minute,
replicated across 3 windows / 2 channels / 2 campaigns (server-side
Inventory GQL reads, +1 credited minute per minute, zero flat minutes).

## Who this is for

This repo is written for a **personal agent** (such as
[Muse](https://muse.ai)) to operate on its user's behalf: the agent
runs the miner unattended, verifies crediting server-side, and reports
back with evidence. Humans can use it too, but the operating contract
assumes an agent that can run shell commands, read logs, poll an API,
and follow a runbook without supervision.

**Agents: start with [SKILL.md](SKILL.md).** It is the complete
operating playbook — preflight checks, launch, the first-15-minutes
rate gate, stall recovery, cleanup, and what counts as proof of
progress. Apply the code changes below first, then follow the skill
for every drops window. The reasoning behind the configuration is in
[docs/learnings.md](docs/learnings.md); read it before changing any
timing constant, because the obvious "improvements" (removing sleeps,
bursting requests) are measured regressions.

## The three changes that matter

1. **Playlist method, not spade** (`patches/01-spade-to-playlist.patch`) —
   old checkouts send spade `minute-watched` events; Twitch accepts them
   (HTTP 204) but no longer credits them. Fetch the stream playlist and
   request chunk URLs instead (upstream master already does this).
2. **Paced partial GETs** — burst HEADs on every chunk scored 0.00x on
   some campaigns. Fetch each chunk once, ~2s apart, as a partial GET
   (`Range: bytes=0-1023`).
3. **30s playlist-fetch cadence, zero dead air** (`patches/02-*`,
   `patches/03-*`) — the stock loop's ~94s cycle (~35s watching, ~59s
   silence) plateaued at ~0.67-0.75x; a back-to-back loop collapsed to
   0.13x (playlist hammering). Enforcing a 30s minimum interval between
   playlist fetches, with persistent per-channel chunk dedup and 1.9s
   pacing, tiles chunk requests continuously across every minute bucket
   at a player-like playlist cadence. That is the parity configuration.

Plus robustness: 6-minute no-server-progress watchdog that rotates
channels, request retry backoff capped at 30s (was 180s), session
dropID logging on every binding change, and a `MINER_SKIP_CHANNELS`
channel blacklist lever in `can_watch`.

## Layout

- `src/channel.py`, `src/twitch.py` — full modified files, drop-in
  replacements for the upstream v16-era checkout
- `patches/` — the same changes as reviewable diffs (01: spade→playlist;
  02/03: solidified paced-GET build → parity + robustness)
- `docs/learnings.md` — the full A/B matrix, dead ends, and the
  per-minute-bucket scoring model that explains partial credit
- `SKILL.md` — operating playbook (preflight, launch, rate gate,
  troubleshooting)

## License

TwitchDropsMiner is GPL-3.0; these modifications are shared under the
same license (see `LICENSE`). All credit for the miner itself goes to
[DevilXD](https://github.com/DevilXD/TwitchDropsMiner).
