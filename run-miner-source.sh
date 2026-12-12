#!/bin/bash
# run-miner-source.sh — template launcher for running TwitchDropsMiner
# from source, unattended, under Xvfb. Adapt the paths to your layout:
#   BASE/   <- this repo's parent working dir
#   BASE/app/    <- upstream TwitchDropsMiner checkout with src/ applied
#   BASE/venv/   <- Python venv with upstream requirements installed
# If your environment egresses through a proxy, export HTTPS_PROXY before
# launching; the proxy is injected into app/settings.json (never printed).
# Without a proxy env var, settings.json is left untouched.
set -u

BASE="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$BASE/app"
SETTINGS="$APP_DIR/settings.json"
PYTHON="$BASE/venv/bin/python"

if [ ! -x "$PYTHON" ]; then
  echo "ERROR: venv python not found at $PYTHON" >&2
  exit 1
fi

# Single-instance guard: a second miner session halves or zeroes
# credit, so refuse to start (and never touch settings/lock) while one runs.
if pgrep -f "^[^ ]*python[^ ]* [^ ]*main\.py --log" > /dev/null; then
  echo "ERROR: a miner (main.py) is already running; not starting another" >&2
  exit 1
fi

PROXY="${HTTPS_PROXY:-${https_proxy:-}}"
if [ -n "$PROXY" ]; then
  python3 - "$SETTINGS" "$PROXY" <<'PYEOF' || exit 1
import json, sys, os
path, proxy = sys.argv[1], sys.argv[2]
try:
    with open(path) as f:
        data = json.load(f)
except FileNotFoundError:
    data = {}
except json.JSONDecodeError:
    sys.exit("ERROR: settings.json is malformed; refusing to overwrite it")
data["proxy"] = {"__type": "URL", "data": proxy}
with open(path, "w") as f:
    json.dump(data, f, indent=2)
os.chmod(path, 0o600)
PYEOF
  echo "proxy injected into app/settings.json (value redacted), perms 600"
fi

# Clear any stale single-instance lock left by a killed run.
rm -f "$APP_DIR/lock.file"

cd "$APP_DIR"

# Lifecycle log: distinguish VM/container teardown from OOM/crash after a
# silent death. A new boot_id with no prior EXIT line = VM was replaced;
# same boot_id + rc=137 = SIGKILL/OOM; rc=1 = process crash; rc=143 =
# SIGTERM. (Silent mid-run deaths on a cloud VM traced to VM restarts:
# the log ends right after "Websocket connection problem (sleep: 1s)"
# because the network namespace drops a beat before SIGKILL.)
DIAG_LOG="$APP_DIR/lifecycle.log"
log_event() {
  printf '%s boot_id=%s pid=%s %s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo unknown)" \
    "$$" "$1" >> "$DIAG_LOG"
}
trap 'log_event "SIGNAL=SIGTERM"' TERM
trap 'log_event "SIGNAL=SIGINT"' INT
log_event "START mem_avail=$(awk '/MemAvailable/{print $2}' /proc/meminfo)kB"

# MINER_HEADLESS=1: exit(3) with an AUTH_EXPIRED log line instead of
# hanging on a GUI login prompt when the saved token is rejected.
# -vvv = CALL logging (drop progress / watch events); the default level
# leaves log.txt nearly empty. Extra args are passed through.
MINER_HEADLESS=1 xvfb-run -a "$PYTHON" "$APP_DIR/main.py" --log -vvv "$@"
RC=$?
log_event "EXIT rc=$RC mem_avail=$(awk '/MemAvailable/{print $2}' /proc/meminfo)kB"
exit "$RC"
