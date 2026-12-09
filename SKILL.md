# Skill: run TwitchDropsMiner at parity for a drops window

## First-time login (getting the account token)
The miner authenticates with a device token saved in `app/cookies.jar`.
There is no token until someone logs in once, interactively:

1. Run the miner once **without** `MINER_HEADLESS=1` (a display or
   Xvfb both work). With no saved token it starts the OAuth device
   flow and prints an activation URL
   (`https://www.twitch.tv/activate?device-code=...`) plus an 8-letter
   user code.
2. **The user** opens that URL in a browser logged into their Twitch
   account and enters the code. An agent cannot complete this step
   alone and must not ask for the user's Twitch password — the device
   code is the whole credential exchange. The code expires in ~30 min;
   if it lapses, restart the miner for a fresh one.
3. On success the token is written to `app/cookies.jar`. Treat that
   file as a password: never print, commit, or share it. The token is
   bound to the Android client-id
   (`kd1unb4b3q4t58fwlpcbzcbnm76a8fp`); pairing it with the web
   client-id fails auth.
4. Drops also require the game account to be linked to Twitch
   (Twitch Settings → Connections, or the game's account page). The
   miner refuses unlinked campaigns. Linking is a one-time user action
   in the browser, same as the device code.

After that, all runs are headless (`MINER_HEADLESS=1` in the launcher).
If the token later dies, the miner exits with `AUTH_EXPIRED`; repeat
step 1-2 to refresh `cookies.jar`.

## Preflight
- No miner already running (`ps aux | grep "main[.]py"`); remove
  `app/lock.file` if present.
- `app/settings.json`: priority = [target game], `enable_badges_emotes`
  false unless the campaign is badge/emote type.
- **No Twitch stream open in any browser tab anywhere on the account** —
  one credited session per account; a second session steals the slot.
- Baseline: Inventory GQL read. Read the persisted-query hash
  dynamically from the checkout's `constants.py`
  (`GQL_OPERATIONS["Inventory"]`) — never hardcode it, Twitch rotates
  persisted queries. Variables `{"fetchRewardCampaigns": false}`,
  Android client-id `kd1unb4b3q4t58fwlpcbzcbnm76a8fp`, token from
  `app/cookies.jar`. Record campaign state and required minutes.
  Never print the token.

## Launch
- Run under a hard timeout slightly beyond the window:
  `nohup timeout --signal=TERM --kill-after=15 <secs> ./run-miner-source.sh`
  (`run-miner-source.sh` ships in this repo as a template: Xvfb,
  optional proxy injection from `$HTTPS_PROXY`, `MINER_HEADLESS=1`,
  `-vvv` logging. Adapt its paths to your layout first.)
- If the miner exits immediately with an `AUTH_EXPIRED` log line, the
  saved token is dead: stop and ask the user to re-login interactively.
  Do not retry-loop it.
- Within ~3 min verify in `app/log.txt`: login success, websockets
  connected, and a `Session bound to dropID:` line naming the expected
  channel. Login hang (~1 in 5 launches): kill and relaunch, ≤3 tries.

## Rate gate (first 10-15 min of accrual)
- Per-minute Inventory reads; rate = credited Δ ÷ wall-clock Δ.
- ≥0.9: continue. 0.6-0.8: continue, flag the projected shortfall.
  <0.5 or 0: restart once and re-measure; still ~0 → stop and fall
  back to manual watching rather than silently burning the window.
- Confirm the session-bound campaign is the target campaign; if bound
  elsewhere with no target progress after 15 min, restart (optionally
  `MINER_SKIP_CHANNELS=<login>`) to re-roll channel selection.
- Progress = `Drop progress from GQL:` lines + Inventory minutes only.
  Local "active search" estimates do not count.

## During / after
- The 6-min watchdog (its own task) rotates channels on stalls and
  skips the stalled channel for 30 min, or re-rolls the session in
  place if it is the only eligible channel. `MINER_SKIP_CHANNELS`
  takes login names (case-insensitive), not display names.
- Drops auto-claim on completion; verify the claimed set with a final
  Inventory read before stopping.
- Cleanup: SIGTERM, verify no process remains, remove `lock.file`,
  restore settings. Report claimed set with Inventory evidence and the
  measured rate.
