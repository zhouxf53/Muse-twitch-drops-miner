# Skill: run TwitchDropsMiner at parity for a drops window

## Preflight
- No miner already running (`ps aux | grep "main[.]py"`); remove
  `app/lock.file` if present.
- `app/settings.json`: priority = [target game], `enable_badges_emotes`
  false unless the campaign is badge/emote type.
- **No Twitch stream open in any browser tab anywhere on the account** —
  one credited session per account; a second session steals the slot.
- Baseline: Inventory GQL read (persisted hash
  `8337eb8541b314040b0edde0c09c5c7a2783ba1960aa9edfbf3bac16d0fec404`,
  variables `{"fetchRewardCampaigns": false}`, Android client-id
  `kd1unb4b3q4t58fwlpcbzcbnm76a8fp`, token from `app/cookies.jar`).
  Record campaign state and required minutes. Never print the token.

## Launch
- Run under a hard timeout slightly beyond the window:
  `nohup timeout --signal=TERM --kill-after=15 <secs> ./run-miner-source.sh`
  (launcher injects the current proxy into settings and runs `-vvv`
  under xvfb; adapt to your environment).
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
- The 6-min watchdog rotates channels on stalls; if watching is still
  stuck >5 min (e.g. playlist-CDN outage), restart the miner.
- Drops auto-claim on completion; verify the claimed set with a final
  Inventory read before stopping.
- Cleanup: SIGTERM, verify no process remains, remove `lock.file`,
  restore settings. Report claimed set with Inventory evidence and the
  measured rate.
