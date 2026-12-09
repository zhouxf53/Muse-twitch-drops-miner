# Changelog

All notable changes to this project are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Dates are the day the change was measured/merged, not release tags —
this repo tracks a living build, not versioned releases.

## 2026-12-08

### Fixed
- Watchdog moved out of the watch loop into its own task sharing
  `_wd_*` progress state. It now covers stalls the loop cannot observe
  itself: idle channel selection and hung retrying requests. When the
  stalled channel is the only eligible one (single-channel ACL
  campaign), it re-rolls the session in place instead of skip-listing
  the only channel that can earn.
- `send_watch` bounded by a 120s timeout; the request layer retries
  5xx/connection errors forever, so a playlist-CDN outage could hang
  the loop indefinitely.
- Local `bump_minutes` fallback re-gated on websocket silence
  (`minute_almost_done()`), as upstream. Ungated, it double-counted
  local progress on top of websocket updates.
- Chunk loop returns early when `restart_watching()` fires (drop claim
  or channel switch no longer waits out ~28s of chunk pacing).
- Watchdog rotation records a 30-minute TTL skip checked in
  `can_watch`, so channel selection cannot immediately re-pick the
  stalled channel.
- Watchdog baseline resets on drop transition; previously it
  false-fired 6 minutes into every new drop (15/15 → 1/30).
- Watch loop uses interruptible `_watch_sleep` instead of raw
  `asyncio.sleep`.
- `MINER_SKIP_CHANNELS` matching is case-insensitive (login names).
- Chunks are marked seen only after a successful fetch.
- README license corrected to MIT (upstream is MIT, not GPL-3.0).

### Added
- `MINER_HEADLESS=1` guard: exits with an `AUTH_EXPIRED` log line
  instead of hanging on a GUI login prompt when the saved token dies.
- `run-miner-source.sh` sanitized template launcher (Xvfb, optional
  proxy injection, headless guard).
- README "Who this is for" section: written for a personal agent to
  operate; agents start with `SKILL.md`.
- Base-commit caveat in README: `src/twitch.py` predates upstream
  `_browser_login` and is not a drop-in for current upstream HEAD;
  `patches/02` applies against HEAD, `patches/03` is the reference
  diff for porting.
- Learnings caveats: low-latency playlists vs the 30s floor, Range-GET
  fragility, cadence floor vs slow-proxy round-trips, hourly chunk
  dedup reset.

### Changed
- `SKILL.md` reads the Inventory GQL persisted-query hash dynamically
  from `constants.py` instead of hardcoding it.

## 2026-12-08 — initial parity build

### Added
- Parity configuration, A/B-proven at ~0.98x credited minutes per
  wall-clock minute (3 windows, 2 channels, 2 campaigns, server-side
  reads): 30s minimum playlist-fetch interval, persistent per-channel
  chunk dedup, 1.9s-paced partial GETs (`Range: bytes=0-1023`).
  Replaces the stock ~94s cycle whose dead air plateaued at ~0.67x;
  a back-to-back loop collapsed to 0.13x (playlist hammering).
- Spade→playlist port for old checkouts (spade `minute-watched`
  events are accepted but no longer credited).
- Robustness: 6-minute no-server-progress watchdog, retry backoff
  capped at 30s (was 180s), session dropID logging on binding change,
  `MINER_SKIP_CHANNELS` blacklist lever.
- `docs/learnings.md` (A/B matrix, per-minute-bucket scoring model),
  `SKILL.md` operating playbook, patches, MIT license.
