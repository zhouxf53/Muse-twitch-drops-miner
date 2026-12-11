# Muse-twitch-drops-miner

![Jolly watching Twitch drops](assets/jolly-watching-twitch.webp)

A Twitch drops miner that credits watch time at full rate (~1 credited
minute per minute watched), built for a **personal agent** (such as
[Muse](https://muse.ai)) to run unattended on its user's behalf.
Based on [DevilXD/TwitchDropsMiner](https://github.com/DevilXD/TwitchDropsMiner),
with the watch loop retimed and hardened for unattended operation:
stall watchdog, bounded requests, fail-fast auth, single-instance guard.

**Agents: start with [SKILL.md](SKILL.md)** — the operating playbook
(first-time login, preflight, launch, rate gate, stall recovery).

## Quickstart

Assumes Linux with Python 3.10+ and `xvfb`. Windows/macOS: apply the
same code changes, launch `main.py` directly, skip Xvfb.

```bash
# 1. Get upstream and this repo side by side
git clone https://github.com/DevilXD/TwitchDropsMiner app
git clone https://github.com/zhouxf53/Muse-twitch-drops-miner parity

# 2. Apply the changes
cd app
git apply ../parity/patches/02-parity-cadence-channel.patch   # channel.py, vs upstream HEAD
# twitch.py: port ../parity/patches/03-parity-and-robustness-twitch.patch
# (src/twitch.py is the full modified file, but predates upstream
# browser login — port the patch instead of copying it over HEAD)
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

Verify it's earning: `app/log.txt` shows `Session bound to dropID:` and
`Drop progress from GQL:` lines with minutes increasing ~1 per minute.
**Keep Twitch closed in every browser on the account while mining** —
one credited session per account; a second session steals the slot.

## Layout

- `SKILL.md` — operating playbook for agents
- `patches/` — the changes as diffs (01: spade→playlist for old
  checkouts; 02: channel.py vs upstream HEAD; 03: twitch.py;
  04: cache.py headless image placeholder)
- `src/` — full modified `channel.py` / `twitch.py`
- `run-miner-source.sh` — template launcher (Xvfb, optional proxy
  injection, headless auth guard)
- `CHANGELOG.md` — dated record of changes
- `docs/learnings.md` — why the watch loop is timed the way it is;
  read before changing any timing constant

## License

MIT, same as upstream (see `LICENSE`). All credit for the miner itself
goes to [DevilXD](https://github.com/DevilXD/TwitchDropsMiner).
