#!/usr/bin/env bash
# Tests how wpe.sh starts the renderer: which binary, from which folder and
# with which GPU environment (WPE_BIN, WPE_GPU). A stub renderer records what
# it was given, so no real wallpaper is ever started.
#   bash tests/wpe-launch.test.sh
set -uo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
wpe="$here/wpe.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp/home"
export XDG_STATE_HOME="$tmp/state"
export XDG_CONFIG_HOME="$tmp/config"
export RECORD="$tmp/record"
mkdir -p "$HOME" "$XDG_CONFIG_HOME/omarchy-wpe" "$XDG_STATE_HOME/omarchy-wpe/run" "$tmp/bin" "$tmp/build/output"

stub='#!/usr/bin/env bash
{
  echo "cwd=$PWD"
  echo "offload=${__NV_PRIME_RENDER_OFFLOAD:-}"
  echo "glx=${__GLX_VENDOR_LIBRARY_NAME:-}"
  echo "egl=${__EGL_VENDOR_LIBRARY_FILENAMES:-}"
  echo "args=$*"
} >"$RECORD.tmp" && mv "$RECORD.tmp" "$RECORD"'
printf '%s\n' "$stub" >"$tmp/bin/linux-wallpaperengine"
printf '%s\n' "$stub" >"$tmp/build/output/linux-wallpaperengine"
chmod +x "$tmp/bin/linux-wallpaperengine" "$tmp/build/output/linux-wallpaperengine"

pass=0 fail=0
check() { # check <name> <expected> <actual>
  if [[ $2 == "$3" ]]; then
    pass=$((pass + 1)); printf 'ok   %s\n' "$1"
  else
    fail=$((fail + 1)); printf 'FAIL %s\n     expected: %s\n     actual:   %s\n' "$1" "$2" "$3"
  fi
}

# launch <config>: loads wpe.sh with that config, starts DP-1 and waits for the stub's record
launch() {
  printf '%s\n' "$1" >"$XDG_CONFIG_HOME/omarchy-wpe/config"
  rm -f "$RECORD"
  (
    # shellcheck source=/dev/null
    source <(sed '/^if ! command -v "\$WPE_BIN"/,$d' "$wpe")
    PATH="$tmp/bin:$PATH"
    ASSETS=""
    build_args DP-1 /wallpapers/111
    start_screen DP-1 "signature"
  )
  for _ in {1..50}; do
    [[ -f $RECORD ]] && return 0
    sleep 0.1
  done
  return 1
}
field() { sed -n "s/^$1=//p" "$RECORD"; }

launch ""
check "default: renderer from PATH starts"          "0" "$?"
check "default: no NVIDIA offload"                 "" "$(field offload)"
check "default: wallpaper and monitor are passed"   "yes" "$([[ $(field args) == "--screen-root DP-1 --bg /wallpapers/111 "* ]] && echo yes)"

launch "WPE_GPU=nvidia"
check "nvidia: PRIME render offload is set"         "1" "$(field offload)"
check "nvidia: GLX uses the NVIDIA vendor library"  "nvidia" "$(field glx)"
egl=""
for vendor in /usr/share/glvnd/egl_vendor.d/10_nvidia.json /etc/glvnd/egl_vendor.d/10_nvidia.json; do
  [[ -f $vendor ]] && egl=$vendor && break
done
check "nvidia: EGL vendor file when installed"      "$egl" "$(field egl)"

launch "WPE_BIN=$tmp/build/output/linux-wallpaperengine"
check "WPE_BIN path: runs that build"               "yes" "$([[ -f $RECORD ]] && echo yes)"
check "WPE_BIN path: starts from its folder"        "$tmp/build/output" "$(field cwd)"

launch "WPE_BIN=$tmp/build/output/linux-wallpaperengine
WPE_GPU=nvidia"
check "WPE_BIN + nvidia: both apply"                "$tmp/build/output|1" "$(field cwd)|$(field offload)"

# Changing either setting must restart the renderer, so both are part of the signature.
signature() {
  printf '%s\n' "$1" >"$XDG_CONFIG_HOME/omarchy-wpe/config"
  (
    # shellcheck source=/dev/null
    source <(sed '/^if ! command -v "\$WPE_BIN"/,$d' "$wpe")
    ASSETS=""
    build_args DP-1 /wallpapers/111
    printf '%q ' "${RENDER_ENV[@]}" "$WPE_BIN" "${ARGS[@]}"
  )
}
check "signature changes with WPE_GPU"              "yes" "$([[ $(signature "") != "$(signature "WPE_GPU=nvidia")" ]] && echo yes)"
check "signature changes with WPE_BIN"              "yes" "$([[ $(signature "") != "$(signature "WPE_BIN=/x/linux-wallpaperengine")" ]] && echo yes)"
check "launch code builds the same signature"       "1" "$(grep -cF "signature=\$(printf '%q ' \"\${RENDER_ENV[@]}\" \"\$WPE_BIN\" \"\${ARGS[@]}\")" "$wpe")"

# A missing WPE_BIN is reported instead of failing later.
printf 'WPE_BIN=%s\n' "$tmp/nope/linux-wallpaperengine" >"$XDG_CONFIG_HOME/omarchy-wpe/config"
out=$("$wpe" restore 2>&1)
check "missing WPE_BIN is reported"                 "1|omarchy-wpe: $tmp/nope/linux-wallpaperengine is not installed" "$?|$out"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))
