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
operating playbook — first-time login (device-code flow that produces
`app/cookies.jar`), preflight checks, launch, the first-15-minutes
rate gate, stall recovery, cleanup, and what counts as proof of
progress. Apply the code changes below first, then follow the skill
for every drops window. The reasoning behind the configuration is in
[docs/learnings.md](docs/learnings.md); read it before changing any
timing constant, because the obvious "improvements" (removing sleeps,
bursting requests) are measured regressions.

## Quickstart (zero to mining)

Assumes Linux with Python 3.10+ and `xvfb` installed. Windows/macOS:
the code changes apply the same way, but launch `main.py` directly
instead of the shell launcher, and skip Xvfb.

```bash
# 1. Get upstream and this repo side by side
git clone https://github.com/DevilXD/TwitchDropsMiner app
git clone https://github.com/zhouxf53/Muse-twitch-drops-miner parity

# 2. Apply the parity changes
cd app
git apply ../parity/patches/02-parity-cadence-channel.patch   # channel.py, vs upstream HEAD
# twitch.py: port the changes in ../parity/patches/03-parity-and-robustness-twitch.patch
# (reference diff vs the pre-parity build; src/twitch.py is the full
# modified file but predates upstream browser login — see Layout caveat)
cd ..

# 3. Python environment
python3 -m venv venv
venv/bin/pip install -r app/requirements.txt

# 4. Tell it what to mine: app/settings.json
#    {"priority": ["World of Warships"], "enable_badges_emotes": false}
#    Priority entries are game names exactly as Twitch lists them.

# 5. First-time login (one-time, interactive): run WITHOUT headless
#    mode; the miner prints a twitch.tv/activate URL + 8-letter code.
#    The account owner enters the code in a browser logged into
#    Twitch. Token is saved to app/cookies.jar. Also link the game
#    account to Twitch (Settings -> Connections) or campaigns are
#    refused. Details: SKILL.md "First-time login".
xvfb-run -a venv/bin/python app/main.py --log -vvv
#    ...enter code, wait for "login success" + websocket connect, Ctrl-C.

# 6. Mine unattended (headless; exits loudly if the token dies)
cp parity/run-miner-source.sh .   # adapt paths at the top if needed
timeout --signal=TERM --kill-after=15 7200 ./run-miner-source.sh
```

Verify it's actually earning: watch `app/log.txt` for
`Session bound to dropID:` and `Drop progress from GQL:` lines with
minutes increasing ~1 per minute. Local "active search" estimates
don't count. **Keep Twitch closed in every browser on the account
while mining** — one credited session per account; a second session
steals the slot and the miner earns ~nothing.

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

Plus robustness: a 6-minute no-server-progress watchdog running as its
own task (so it also covers stalls where the watch loop itself is idle
or hung), rotating channels with a 30-minute skip so selection cannot
immediately re-pick the stalled channel — or re-rolling the session in
place when it is the only eligible channel, as with single-channel ACL
campaigns. Also: `send_watch` bounded by a 120s timeout (the request
layer retries 5xx/connection errors forever), retry backoff capped at
30s (was 180s), session dropID logging on every binding change, a
`MINER_SKIP_CHANNELS` blacklist lever in `can_watch` (login names,
case-insensitive), and a `MINER_HEADLESS=1` guard that exits with an
`AUTH_EXPIRED` log line instead of hanging on a GUI login prompt when
the saved token dies.

## Layout

- `src/channel.py`, `src/twitch.py` — full modified files. **Base
  caveat:** `src/` derives from a pre-`_browser_login` upstream
  checkout, so `src/twitch.py` is *not* a drop-in replacement for
  current upstream HEAD (`99d12fd` at time of writing) — dropping it in
  would lose browser login. `src/channel.py` diffs cleanly against
  HEAD. For a fresh upstream clone, apply `patches/02` (channel.py,
  vs HEAD) and port the `twitch.py` changes using `patches/03` as the
  reference diff.
- `patches/` — reviewable diffs (01: spade→playlist for old checkouts;
  02: channel.py parity vs upstream HEAD; 03: twitch.py parity +
  robustness vs the pre-parity build)
- `run-miner-source.sh` — sanitized template launcher (Xvfb, optional
  proxy injection, headless auth guard); adapt paths to your layout
- `CHANGELOG.md` — dated record of fixes and robustness changes
- `docs/learnings.md` — the full A/B matrix, dead ends, and the
  per-minute-bucket scoring model that explains partial credit
- `SKILL.md` — operating playbook (preflight, launch, rate gate,
  troubleshooting)

## License

TwitchDropsMiner is MIT licensed; these modifications are shared under
the same license (see `LICENSE`). All credit for the miner itself goes
to [DevilXD](https://github.com/DevilXD/TwitchDropsMiner).
