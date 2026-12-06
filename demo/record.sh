#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "${SOURCE:-$(dirname "$0")/..}" && pwd)"
OUT="${1:-$(cd "$(dirname "$0")/.." && pwd)/.demo}"
NAME="${NAME:-demo}"
COLS="${COLS:-140}"
ROWS="${ROWS:-34}"
INFO_COLS="${INFO_COLS:-44}"

missing=
for tool in asciinema agg ffmpeg tmux git python3 thurbox thurbox-cli fleet; do
  command -v "$tool" >/dev/null || missing="$missing $tool"
done
[ -n "$missing" ] && { echo "missing:$missing" >&2; exit 2; }
FLEET="$(command -v fleet)"

ROOT="$(mktemp -d "${TMPDIR:-/tmp}/info-panel-demo.XXXXXX")"
export HOME="$ROOT/home" XDG_CONFIG_HOME="$ROOT/config" XDG_DATA_HOME="$ROOT/data"
export XDG_STATE_HOME="$ROOT/state" XDG_CACHE_HOME="$ROOT/cache"
export TMUX_TMPDIR="$ROOT/tmux" THURBOX_SOCKET="info-panel-demo"
unset THURBOX_CONFIG_DIR THURBOX_DATA_DIR THURBOX_UI_DIR FLEET_CONFIG TMUX
unset THURBOX_SESSION THURBOX_SESSION_ID THURBOX_SOCKET_FOR
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$TMUX_TMPDIR"
TM=(tmux -L info-panel-demo-rec)
cleanup() {
  kill "$(jobs -p)" >/dev/null 2>&1 || true
  "${TM[@]}" kill-server >/dev/null 2>&1 || true
  tmux -L "$THURBOX_SOCKET" kill-server >/dev/null 2>&1 || true
  rm -rf "$ROOT"
}
trap cleanup EXIT INT TERM

WORK="$HOME/work/api-server"
mkdir -p "$WORK/src"
printf 'pub fn add(a: i64, b: i64) -> i64 {\n    a + b\n}\n' >"$WORK/src/lib.rs"
git -C "$WORK" init -q -b main
git -C "$WORK" -c user.email=demo@example.invalid -c user.name=demo add -A
git -C "$WORK" -c user.email=demo@example.invalid -c user.name=demo commit -q -m init
git -C "$WORK" checkout -q -b feat/rate-limit
printf 'pub fn limit(burst: u32) -> u32 {\n    burst.min(64)\n}\n' >>"$WORK/src/lib.rs"
sed -i 's/a + b/a.wrapping_add(b)/' "$WORK/src/lib.rs"
printf 'notes\n' >"$WORK/NOTES.md"

FLEET_DIR="$ROOT/fleet"
mkdir -p "$FLEET_DIR"
cat >"$FLEET_DIR/fleet.toml" <<'TOML'
version = 1
[data]
dir = "data"
[runtime]
kind = "fake"
dir = "fake-host"
TOML
task() {
  printf '{"apiVersion":"fleet/v1alpha1","kind":"Task","metadata":{"name":"%s"},"spec":{"harness":"sh","host":"local","brief":"%s","workspace":["file://%s"],"dispatch":true}}' \
    "$1" "$2" "$WORK"
}
printf '[%s,%s,%s]' \
  "$(task rate-limit 'Add a rate limiter.')" \
  "$(task auth-refactor 'Refactor the auth module.')" \
  "$(task docs-sweep 'Sweep the docs.')" >"$FLEET_DIR/tasks.json"
fleet_() { "$FLEET" --config "$FLEET_DIR/fleet.toml" "$@" >/dev/null; }
fleet_ apply -f "$FLEET_DIR/tasks.json"
fleet_ reconcile --max-passes 10
signal() {
  local file
  file="$(python3 - "$FLEET_DIR/fake-host/state.json" "$1" <<'PY'
import json, sys
state = json.load(open(sys.argv[1]))
for key, session in state["sessions"].items():
    if key.startswith(sys.argv[2] + "."):
        print(session["env"]["FLEET_SIGNAL_FILE"])
PY
)"
  FLEET_SIGNAL_FILE="$file" FLEET_HARNESS=sh "$FLEET" --config "$FLEET_DIR/fleet.toml" signal "$2" </dev/null
}
signal rate-limit working
signal auth-refactor blocked
signal docs-sweep idle
fleet_ reconcile --max-passes 10
FLEET_CONFIG="$FLEET_DIR/fleet.toml" "$FLEET" up >"$ROOT/fleet-up.log" 2>&1 &

TB="$ROOT/tb"
python3 "$REPO/scripts/interface.py" "$TB" >/dev/null
UI="$TB/ui"
sed -i "s/slot = \"info\", len = 44/slot = \"info\", len = $INFO_COLS/" "$UI/layout.lua"
if [ -n "${MODELINE:-}" ]; then
  mkdir -p "$UI/thurbox-modeline"
  cp -r "$MODELINE/." "$UI/thurbox-modeline/"
  printf '[[mod]]\nsrc = "git+file://%s"\nfile = "thurbox-modeline/plugins/88_modeline.lua"\n' \
    "$MODELINE" >>"$UI/mods.toml"
fi
python3 - "$UI/thurbox-info-panel/info_panel.lua" "$REPO/tests/fixtures/several.txt" <<'MOCK'
import re, sys, time
pane, fixture = sys.argv[1:]
recorded = open(fixture).read()
taken = int(re.search(r"^@@at (\d+)$", recorded, re.M).group(1))
shift = int(time.time()) - taken
answer = re.sub(r"^@@at \d+$", f"@@at {taken + shift}", recorded, flags=re.M)
answer = re.sub(r'"reset_at":(\d+)', lambda m: f'"reset_at":{int(m.group(1)) + shift}', answer)
from datetime import datetime, timedelta
def later(m):
    stamp = datetime.fromisoformat(m.group(2).replace("Z", "+00:00")) + timedelta(seconds=shift)
    return f'"{m.group(1)}":"{stamp.strftime("%Y-%m-%dT%H:%M:%SZ")}"'
answer = re.sub(r'"(resets_at|resetTime|quota_reset_date_utc)":"([^"]+)"', later, answer)
source = open(pane).read()
source = "local run = function() end\n" + source.replace(
    "local answer = (thurbox.runs or {}).quota",
    "local answer = {state='done', status=0, stdout=[=[" + answer + "]=]}")
open(pane, "w").write(source)
MOCK
printf '[features]\nversion_check = false\nauto_update = false\nnotifications = false\n' >"$TB/config/settings.toml"
printf '{"theme": "%s"}\n' "${THEME:-doom}" >"$TB/config/interface.json"

cat >"$ROOT/run.sh" <<RUN
export TERM=xterm-256color COLORTERM=truecolor SHELL=/bin/sh PS1='\$ '
export FLEET_CONFIG="$FLEET_DIR/fleet.toml"
export THURBOX_UI_DIR="$UI" THURBOX_CONFIG_DIR="$TB/config" THURBOX_DATA_DIR="$TB/data"
export PATH="$(dirname "$FLEET"):\$PATH"
cd "$HOME"
exec thurbox
RUN
chmod +x "$ROOT/run.sh"

CAST="$ROOT/$NAME.cast"
"${TM[@]}" new-session -d -x "$COLS" -y "$ROWS" \
  "asciinema rec --overwrite --quiet --cols $COLS --rows $ROWS --command '$ROOT/run.sh' '$CAST'"

screen() { "${TM[@]}" capture-pane -p -t 0; }
k() { "${TM[@]}" send-keys -t 0 "$1"; sleep "${2:-0.8}"; }
wait_for() {
  for _ in $(seq 100); do
    screen | grep -Eq -- "$1" && return 0
    sleep 0.2
  done
  echo "never saw '$1'" >&2
  screen >&2
  exit 1
}

mkdir -p "$OUT"
wait_for 'rate-limit'
k C-h 2.5
k j 2.5
k j 2.5
screen >"$OUT/$NAME.txt"
k k 2.5
k F2 1.5
k F2 2.5
k C-q 2
for _ in $(seq 20); do [ -s "$CAST" ] && break; sleep 1; done

python3 - "$CAST" <<'TRIM'
import json, sys
path = sys.argv[1]
lines = open(path).read().splitlines()
for i, line in enumerate(lines[1:], start=1):
    if "\x1b[?1049l" in json.loads(line)[2]:
        open(path, "w").write("\n".join(lines[:i]) + "\n")
        break
TRIM

python3 - "$CAST" "$(id -un)" "$(uname -n)" "$REPO" "$ROOT" <<'PRIVATE'
import json, sys
path, *needles = sys.argv[1:]
text = "".join(json.loads(line)[2] for line in open(path).read().splitlines()[1:])
found = [n for n in needles if n and n in text]
if found:
    sys.exit(f"the recording contains {found!r}; not rendering it")
PRIVATE

agg --font-size 16 --idle-time-limit 3 --last-frame-duration 3 "$CAST" "$OUT/$NAME.gif"
ffmpeg -loglevel error -y -i "$OUT/$NAME.gif" -movflags faststart -pix_fmt yuv420p \
  -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2" "$OUT/$NAME.mp4"
ls -lh "$OUT"
