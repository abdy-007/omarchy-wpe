#!/usr/bin/env bash
# Backend tests for hide/unhide/remove/unremove, run against a fake Steam
# library in a throwaway HOME. Never touches the real state or renderers.
#   bash tests/wpe-hide.test.sh
set -uo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
wpe="$here/wpe.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp/home"
export XDG_STATE_HOME="$tmp/state"
export XDG_CONFIG_HOME="$tmp/config"
state="$XDG_STATE_HOME/omarchy-wpe"

steam="$HOME/.local/share/Steam/steamapps"
bundled="$steam/common/wallpaper_engine/projects/defaultprojects"
workshop="$steam/workshop/content/431960"
mkdir -p "$bundled/beach" "$bundled/dino" "$workshop/111"
echo '{"title":"Beach","type":"video","file":"b.mp4"}' >"$bundled/beach/project.json"
echo '{"title":"Dino Run","type":"video","file":"d.mp4"}' >"$bundled/dino/project.json"
echo '{"title":"Night Rain","type":"video","file":"n.mp4"}' >"$workshop/111/project.json"
touch "$bundled/beach/b.mp4" "$bundled/dino/d.mp4" "$workshop/111/n.mp4"

pass=0 fail=0
check() { # check <name> <expected> <actual>
  if [[ $2 == "$3" ]]; then
    pass=$((pass + 1)); printf 'ok   %s\n' "$1"
  else
    fail=$((fail + 1)); printf 'FAIL %s\n     expected: %s\n     actual:   %s\n' "$1" "$2" "$3"
  fi
}
titles() { "$wpe" list | jq -r --argjson h "$1" '[.wallpapers[] | select(.hidden == $h) | .title] | join(",")'; }

check "fresh list: nothing hidden"            "Beach,Dino Run,Night Rain" "$(titles false)"
check "fresh list: hidden flag is a boolean"  "boolean" "$("$wpe" list | jq -r '.wallpapers[0].hidden | type')"

"$wpe" hide "$bundled/beach"
check "hide: leaves the main view"            "Dino Run,Night Rain" "$(titles false)"
check "hide: shows in hidden view"            "Beach" "$(titles true)"
check "hide: stored in hidden.json"           "[\"$bundled/beach\"]" "$(jq -c . "$state/hidden.json")"

"$wpe" hide "$bundled/beach/"
check "hide twice / trailing slash: no dupe"  "1" "$(jq length "$state/hidden.json")"

"$wpe" unhide "$bundled/beach"
check "unhide: back in main view"             "Beach,Dino Run,Night Rain" "$(titles false)"
check "unhide: hidden view empty"             "" "$(titles true)"

"$wpe" hide "$bundled/dino"
"$wpe" remove "$bundled/dino"
check "remove: gone from both views"          "Beach,Night Rain|" "$(titles false)|$(titles true)"
check "remove: also drops it from hidden"     "[]" "$(jq -c . "$state/hidden.json")"
check "remove: Steam files left on disk"      "yes" "$([[ -f $bundled/dino/project.json && -f $bundled/dino/d.mp4 ]] && echo yes)"

"$wpe" remove "$workshop/111"
check "remove workshop item"                  "Beach" "$(titles false)"
"$wpe" unremove "$workshop/111"
check "unremove one"                          "Beach,Night Rain" "$(titles false)"
"$wpe" unremove --all
check "unremove --all"                        "Beach,Dino Run,Night Rain" "$(titles false)"

"$wpe" hide "$tmp/nope" 2>/dev/null
check "hide rejects a non-project"            "1" "$?"
"$wpe" remove "" 2>/dev/null
check "remove rejects an empty dir"           "1" "$?"
"$wpe" unhide 2>/dev/null
check "unhide needs an argument"              "1" "$?"

echo 'not json' >"$state/hidden.json"
check "malformed hidden.json is ignored"      "Beach,Dino Run,Night Rain" "$(titles false)"
"$wpe" hide "$bundled/beach"
check "and is replaced on the next hide"      "[\"$bundled/beach\"]" "$(jq -c . "$state/hidden.json")"

# A PATH with every tool wpe.sh uses except linux-wallpaperengine.
nobin="$tmp/bin"
mkdir -p "$nobin"
for tool in bash jq mktemp mv rm mkdir cat flock stat xargs head sort realpath sed basename tr dirname; do
  ln -s "$(command -v "$tool")" "$nobin/$tool"
done
PATH="$nobin" "$wpe" unhide "$bundled/beach"
check "hide commands work without the renderer" "0" "$?"
PATH="$nobin" "$wpe" apply "$bundled/beach" 2>/dev/null
check "(apply still needs it)"                  "1" "$?"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))
