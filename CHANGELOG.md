# Changelog

All notable changes to this project are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Dates are the day the change was measured/merged, not release tags —
this repo tracks a living build, not versioned releases.

## 2026-12-16 (later)

### Fixed
- One campaign whose details persistently return a Twitch service
  error no longer blocks the whole inventory load: batched
  DropCampaignDetails now falls back to per-campaign requests and
  skips failures (`patches/05-campaign-details-skip.patch`).
  Previously the miner idled with the websocket stopped and no
  error logged. Unhandled exceptions in the main loop are now
  logged with a traceback instead of dying silently.

## 2026-12-16

### Verified in production
- Regional holiday stream drop (official channel, 60-minute
  requirement): claimed at 1.0x, rate gate 11/11 minutes, zero
  watchdog fires, zero send_watch timeouts, no restarts. Clean
  shutdown recorded in lifecycle.log as EXIT rc=143.

## 2026-12-11

### Fixed
- Headless GUI image loading: with `MINER_HEADLESS=1`, the image cache
  now returns a shared 1x1 placeholder instead of decoding hundreds of
  campaign/benefit images into X pixmaps. Three launches died ~1 min
  after login with X `BadAlloc` (X_CreatePixmap) under host memory
  pressure before this fix; the next launch ran clean.

### Added
- Launcher lifecycle log (`app/lifecycle.log`): boot_id + exit code on
  every start/exit, so a silent death can be attributed after the fact —
  new boot_id with no EXIT line means the VM/container was replaced
  (the cause of several silent mid-run deaths; signature in log.txt is
  a final "Websocket connection problem (sleep: 1s)" with no
  "Websocket stopped."), rc=137 same-boot means SIGKILL/OOM, rc=1 a
  process crash.

### Verified in production
- Armchair Admirals drop (official channel, 60-minute requirement as
  configured on Twitch): claimed at ~1.0x. Campaign appeared in the
  dashboard ~16 min after the advertised window start; one deliberate
  restart to load it, one host runtime restart at 55/60 relaunched
  within ~1 min with no credit loss. One websocket reconnect
  self-recovered; watchdog did not need to fire.

## 2026-12-09

### Added
- Headline image: Jolly watching Twitch drops
  (`assets/jolly-watching-twitch.webp`).

### Changed
- README and repo description trimmed to what-it-is + how-to-use;
  the investigation narrative lives in `docs/learnings.md`.

### Verified in production
- First formal run on the reviewed build: official-channel regional
  stream, 60-minute drop claimed at ~0.99x (1/60 → 60/60 in 60 min),
  plus a parallel 60-minute token drop. Parity holds on the official
  channel, not only community channels.
- Two host runtime restarts killed the miner mid-run; relaunched
  within ~1-2 min each with no material credit loss. Two early
  `send_watch` hang timeouts (egress/CDN flakiness) self-recovered;
  watchdog did not need to fire. Detection + recovery worked as
  designed; no code changes needed from this run.

## 2026-12-08

### Added
- README Quickstart: zero-to-mining steps for a new user (clone,
  apply patches, venv, settings, first login, headless launch,
  verify earning).
- SKILL.md first-time login section: how the account token is obtained
  (interactive OAuth device-code flow producing `app/cookies.jar`,
  user enters the code, game-account linking requirement). The docs
  previously assumed `cookies.jar` already existed.

### Fixed
- Launcher: malformed `settings.json` now actually aborts the launch
  (`|| exit 1` on the settings-rewrite step; previously bash carried
  on and started the miner with no proxy injected). Single-instance
  check moved above the settings rewrite, with the process pattern
  anchored so a shell merely mentioning the miner cannot false-match.
- Failed-watch sleep uses plain `asyncio.sleep` so it cannot eat a
  restart signal that landed during the failed `send_watch`.
- Restart signal no longer causes ~30s of silence: the watch loop
  clears `_watching_restart` right before `send_watch` and skips the
  cadence wait when a restart is pending. Previously a stale signal
  (set during sleep or mid-chunk-loop, with `_watch_sleep` skipped
  whenever `send_watch` itself took ≥30s) made the next `send_watch`
  return before requesting any chunks — on every drop claim and
  inventory reload.
- `stop_watching()` sets the restart signal, so channel switches and
  watchdog rotations abort in-progress chunk fetching for the old
  channel immediately.
- Watchdog progress now also counts websocket drop-progress events,
  not only the CurrentDrop GQL poll. A broken GQL query (e.g. rotated
  persisted-query hash) could otherwise rotate earning channels onto
  the 30-minute skip list.
- Single-channel watchdog re-roll actually resets something: clears
  the channel's seen-chunk set so the next fetch re-requests the full
  playlist immediately.
- Launcher refuses to start while another miner is running (instead
  of unconditionally clearing the single-instance lock) and aborts on
  a malformed `settings.json` instead of silently replacing it.
- Watchdog moved out of the watch loop into its own task sharing
  `_wd_*` progress state. It now covers stalls the loop cannot observe
  itself: idle channel selection and hung retrying requests. When the
  stalled channel is the only eligible one (single-channel ACL
  campaign), it re-rolls the session in place instead of skip-listing
  the only channel that can earn.
- `send_watch` bounded by a 75s timeout (120s initially; an e2e run
  the same evening showed recurring request hangs, and 75s cuts the
  stall cost while staying well above a normal ~30-45s cycle); the
  request layer retries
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
