# Chasing parity: how a watch loop's dead air cost us 30% of credited time

*TL;DR — Our Twitch drops miner credited only ~0.7 minutes for every
minute watched. The cause was not the network, the IP, or the client
fingerprint: it was 59 seconds of silence in every 94-second watch
cycle. Enforcing a 30-second playlist-fetch cadence with zero dead air
took crediting to ~0.98x — parity with a real player — replicated
across three windows, two channels, and two campaigns.*

## Background

[TwitchDropsMiner](https://github.com/DevilXD/TwitchDropsMiner)
automates earning Twitch drops by simulating watch sessions. We run it
unattended in a proxied VM. Two failures brought us here:

1. **Zero credit.** An older checkout sent spade `minute-watched`
   events. Twitch accepted them (HTTP 204) but no longer credited
   them — a silent failure. Upstream master had already moved to the
   playlist method (fetch the stream playlist, request chunk URLs);
   porting that restored crediting.
2. **Partial credit.** With the playlist method, sustained crediting
   plateaued at ~0.67-0.75x across every target we tried. That plateau
   is the subject of this post.

## Measurement discipline

Every rate in this post is server-side: Inventory GraphQL
`currentMinutesWatched` delta divided by wall-clock minutes, over
windows of at least 10-15 minutes. Two traps made this necessary:

- **Short windows lie.** Twitch batch-settles credited minutes with
  real lag — we observed a +7-minute jump while the miner was stopped.
  Sub-7-minute readings both over- and under-state the rate, and
  several early "breakthroughs" and "regressions" were settlement
  artifacts.
- **Local progress is not progress.** The miner's own progress display
  includes estimated ("active search") minutes. Only server-reported
  minutes count.

## Hypotheses we eliminated

We ran single-variable A/B arms against the plateau. Each row is a
measured result, not an opinion:

| Variable | Values tested | Best rate |
|---|---|---|
| Watch method | spade-only / playlist burst HEAD / paced partial GET / full GET | 0 / 0-0.75 / 0.67 / 0.54 |
| Send interval | 20s / 30s / 59s cycles | 0 / ~0.67 / 0.67-0.75 |
| Continuity | ~94s cycle / ~61s cycle / back-to-back, zero silence | 0.67 / 0.75 / **0.13** |
| Dual signal | playlist + spade together | 0.67 (no gain) |
| UA / app-version sync to upstream | synced | no gain |
| Code version | diffed vs upstream HEAD | functionally identical |

Two results deserve emphasis. First, **burst HEADs scored exactly
0.00x on one campaign** while scoring 0.75x on another; pacing chunk
requests ~2s apart as partial GETs (`Range: bytes=0-1023`) fixed the
zero case. Signal *shape* clearly mattered. Second, **eliminating
silence entirely made things dramatically worse**: a back-to-back loop
with cross-cycle chunk dedup collapsed to 0.13x. That killed our
leading theory — that the stock loop's dead air was the whole story —
or so it seemed.

At that point the tempting conclusion was environmental: datacenter
egress, proxy fingerprint, something about the VM. We almost shipped
that conclusion. It does not survive contact with the data: a fixed
environmental penalty cannot produce 0 / 0.13 / 0.42 / 0.54 / 0.67 /
0.75 on the *same* egress depending on configuration. Partial,
config-dependent credit has a different signature.

## The model that fits: per-minute-bucket scoring

Twitch appears to judge watch time in per-minute buckets. Each bucket's
signals pass or fail a "looks like a real viewer" check; only passing
buckets credit. A miner's signals sit near the threshold, so each
bucket passes with some probability that depends on signal shape:

- **Dead air fails buckets.** The stock loop's `send_watch()` takes
  ~35s (paced chunk fetches), and the loop then sleeps 20s plus the
  remainder of a 59s interval *on top* — a ~94s cycle with ~59s of
  total network silence. Roughly a third of minute buckets fall in
  silence. That is the 0.67x plateau, arithmetically.
- **Playlist hammering fails buckets.** The back-to-back loop fetched
  the media playlist every ~2-6s (only 1-3 new chunks per fetch) —
  an order of magnitude faster than any real player. 0.13x.
- **The untested middle ground passes ~always.** One playlist fetch
  per 30s, chunks deduplicated across cycles and paced at 1.9s, tiles
  chunk requests continuously across every bucket at a player-like
  playlist cadence.

## The fix and the results

The parity configuration is three lines of policy: a 30-second minimum
interval between playlist fetches, persistent per-channel chunk dedup
(pruned to the current playlist each cycle), and 1.9s pacing on unseen
chunks. `CurrentDrop` polling runs in-loop on a 60s check after
`send_watch`, feeding session-binding logs and the watchdog; a slow GQL
call delays the next fetch, which the 30s floor absorbs.

Measured results, server-side, per-minute reads:

- Window 1: **+16 credited / 16.3 min = 0.98x**, +1 every minute
- Window 2 (continuous continuation): **+15 / 15.2 min = 0.98x**
- Window 3 (different channel, different bound campaign):
  **+15 / 15.2 min = 0.98x**

Zero flat minutes in the first two windows. That is parity.

## Robustness findings along the way

- **One credited session per account.** A second Twitch session — even
  an idle browser tab that earns nothing itself — can halve or zero
  the miner's rate. Keep Twitch closed everywhere else while mining.
- **Only the session-bound campaign may accrue** on some channels,
  while on others all same-game campaigns accrue simultaneously. Log
  the bound dropID (`DropCurrentSessionContext`) on every change so
  you know which campaign is actually earning.
- **Channel death can stall selection.** When the watched channel goes
  offline and the switch logic finds no candidate, the state machine
  idles until a channel event or the hourly reload — we measured a
  10+ minute idle. A watchdog task outside the watch loop, rotating
  channels after 6 minutes without server progress, covers this and
  the other stalls the loop cannot observe itself (hung retrying
  request, repeated watch failures). When the stalled channel is the
  only eligible one, it re-rolls the session in place instead of
  skip-listing it.
- **Retry backoff is a watching bug.** The request layer's exponential
  backoff capped at 180s froze watching through a playlist-CDN outage.
  Cap it at 30s.
- **Login flake:** roughly 1 in 5 launches hangs on the first
  login-check request. Check the log early; relaunch.
- **Playlist-length assumption:** the 30s floor matches the common
  ~15-chunk × 2s ≈ 30s playlist. A low-latency channel with a much
  shorter playlist (e.g. 6 chunks ≈ 12s) would reintroduce dead air
  under a hardcoded 30s floor; if parity ever regresses on a specific
  channel, check its playlist length first.
- **Partial GETs:** `Range: bytes=0-1023` saves large bandwidth and
  credits fine today. If Twitch ever rejects Range requests on `.ts`
  segments, re-test full GETs inside the clean 30s loop — the earlier
  full-GET arm was confounded by the 94s cycle.
- **Cadence floor, not guarantee:** the real playlist interval is
  max(30s, new chunks × (1.9s + round-trip)). Behind a slow proxy it
  runs above 30s; that direction is safe (no hammering), it just
  thins chunk coverage per bucket.
- **Chunk dedup resets hourly:** channel cleanup replaces Channel
  objects, dropping `_seen_chunks`; the first cycle after each reload
  re-fetches the full playlist once, paced as usual. Harmless.
- The saved device token is bound to the Android client-id; pairing it
  with the web client-id fails auth. The miner also refuses unlinked
  campaigns, and badge/emote campaigns need `enable_badges_emotes`.

## Lessons

1. **Partial credit is a scoring function, not a block.** When a system
   credits a config-dependent fraction, look for the per-unit
   validation your signals are borderline-failing — not for a binary
   gate you are supposedly tripping.
2. **Elimination is only as good as your variable list.** "Everything
   else is ruled out, so it must be the environment" was wrong twice:
   the variable list missed playlist-fetch cadence, and the
   environment theory couldn't explain the variance in our own data.
3. **Verify the arm before interpreting it.** Before concluding the
   continuous loop failed, we confirmed the loop genuinely ran
   back-to-back (the channel holder is non-consuming) — otherwise we
   would have "learned" from a broken experiment.
4. **Measure at the source of truth, over windows longer than the
   settlement lag.** Every false dawn in this investigation came from
   a short window or a local estimate.
