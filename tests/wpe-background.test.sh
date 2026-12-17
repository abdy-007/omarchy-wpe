#!/usr/bin/env bash
# Tests that Omarchy's animated background (owe) is paused only while
# wallpapers cover every monitor. owe, hyprctl and the renderer are stubs, so
# neither the real background nor a real wallpaper is ever touched.
#   bash tests/wpe-background.test.sh
set -uo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
wpe="$here/wpe.sh"
tmp=$(mktemp -d)

export HOME="$tmp/home" XDG_STATE_HOME="$tmp/state" XDG_CONFIG_HOME="$tmp/config" XDG_RUNTIME_DIR="$tmp/runtime"
export STUB="$tmp/stub"
run="$XDG_STATE_HOME/omarchy-wpe/run"
config="$XDG_CONFIG_HOME/omarchy-wpe/config"
mkdir -p "$HOME" "$XDG_CONFIG_HOME/omarchy-wpe" "$XDG_RUNTIME_DIR" "$STUB" "$tmp/bin"
export PATH="$tmp/bin:$PATH"

cleanup() {
  local pid
  for pid in $(cat "$run"/*.pid 2>/dev/null); do kill "$pid" 2>/dev/null; done
  rm -rf "$tmp"
}
trap cleanup EXIT

cat >"$tmp/bin/owe" <<'S'
#!/usr/bin/env bash
[[ -e $STUB/owe-down ]] && exit 1
case $1 in
status) printf '{"status":"ok","manual_pause":%s}\n' "$(cat "$STUB/manual")" ;;
pause) echo true >"$STUB/manual"; echo pause >>"$STUB/calls" ;;
resume) echo false >"$STUB/manual"; echo resume >>"$STUB/calls" ;;
esac
S
cat >"$tmp/bin/hyprctl" <<'S'
#!/usr/bin/env bash
case $1 in
monitors) cat "$STUB/monitors" ;;
layers) echo '{}' ;;
esac
S
# wpe.sh recognises renderers by their comm, which is the script's name only
# with a direct shebang (through env it would be "bash").
cat >"$tmp/bin/linux-wallpaperengine" <<'S'
#!/bin/bash
[[ $* == *crash* ]] && exit 1
while :; do sleep 0.2; done
S
# wpe.sh must not see (or kill) the user's real renderers.
printf '#!/usr/bin/env bash\nexit 1\n' >"$tmp/bin/pgrep"
chmod +x "$tmp/bin/"*

for name in good crash; do
  mkdir -p "$tmp/$name"
  printf '{"title":"%s","type":"video","file":"a.mp4"}\n' "$name" >"$tmp/$name/project.json"
done

one='[{"name":"DP-1"}]'
two='[{"name":"DP-1"},{"name":"DP-2"}]'
echo "$one" >"$STUB/monitors"
echo false >"$STUB/manual"

pass=0 fail=0
check() { # check <name> <expected> <actual>
  if [[ $2 == "$3" ]]; then
    pass=$((pass + 1)); printf 'ok   %s\n' "$1"
  else
    fail=$((fail + 1)); printf 'FAIL %s\n     expected: %s\n     actual:   %s\n' "$1" "$2" "$3"
  fi
}
manual() { cat "$STUB/manual"; }
calls() { [[ -e $STUB/calls ]] && tr '\n' ' ' <"$STUB/calls"; rm -f "$STUB/calls"; }
w() { "$wpe" "$@" >/dev/null 2>&1; }

w apply "$tmp/good"
check "apply pauses the background"              "0|pause " "$?|$(calls)"
w restack; w restore
check "repeat runs don't touch it again"         "" "$(calls)"
w disable
check "disable resumes it"                       "resume " "$(calls)"
w enable
check "enable pauses it"                         "pause " "$(calls)"

echo false >"$STUB/manual"
w restack
check "paused again after owe restarts"          "pause " "$(calls)"

echo "$two" >"$STUB/monitors"
w restack
check "a monitor without wallpaper resumes it"   "resume " "$(calls)"
w apply "$tmp/good" DP-2
check "covering both monitors pauses it"         "pause " "$(calls)"
w stop DP-2
check "clearing one monitor resumes it"          "resume " "$(calls)"
echo "$one" >"$STUB/monitors"
w stop
calls >/dev/null

echo true >"$STUB/manual"
w apply "$tmp/good"
w stop
check "the user's own pause is left alone"       "true|" "$(manual)|$(calls)"
echo false >"$STUB/manual"

w apply "$tmp/crash"
check "failed apply keeps its exit code"         "1" "$?"
check "failed apply leaves the background on"    "false" "$(manual)"
calls >/dev/null

printf '{"DP-1":"%s"}\n' "$tmp/crash" >"$XDG_STATE_HOME/omarchy-wpe/screens.json"
w restore
check "a crashing restore leaves it on"          "false|" "$(manual)|$(calls)"

echo 'WPE_PAUSE_BACKGROUND=0' >"$config"
w apply "$tmp/good"
check "WPE_PAUSE_BACKGROUND=0 leaves it on"      "false|" "$(manual)|$(calls)"
: >"$config"

touch "$STUB/owe-down"
w restack
check "works when owe isn't running"             "0" "$?"
rm "$STUB/owe-down"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))
