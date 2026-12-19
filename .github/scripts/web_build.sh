#!/usr/bin/env bash
# The checked steps of the web deploy; also runs locally:  bash .github/scripts/web_build.sh versions|import|export
# Godot can print errors (a broken addon, a script that doesn't compile) and still exit 0, so the logs are checked too.
set -euo pipefail

GODOT_PIN="4.7.2.stable"
TERRAIN3D_PIN="1.1.0"
OUT="build/web"

fail() { echo "::error::$*"; exit 1; }

run_checked() {  # <log file> <godot arguments...>
  local log="$1"; shift
  local code=0
  godot "$@" 2>&1 | tee "$log" || code=$?
  [ "$code" -eq 0 ] || fail "godot $* exited with $code"
  # "ERROR" also matches "SCRIPT ERROR"; the second part is how the engine reports a missing addon library.
  # The CI image has no fontconfig and always says so; that one line is harmless.
  if grep -vF "ERROR: Unable to load fontconfig, system font support is disabled." "$log" \
      | grep -E "ERROR:|GDExtension.*(not found|fail)|Can't open dynamic library"; then
    fail "godot $* printed errors (above)"
  fi
}

case "${1:-}" in
  versions)
    v="$(godot --version | tail -1)"
    case "$v" in "$GODOT_PIN"*) ;; *) fail "Godot is $v, pinned is $GODOT_PIN" ;; esac
    grep -q "^version=\"$TERRAIN3D_PIN\"" addons/terrain_3d/plugin.cfg || fail "Terrain3D is not the pinned $TERRAIN3D_PIN"
    echo "Godot $v, Terrain3D $TERRAIN3D_PIN" ;;
  import)
    run_checked import.log --headless --import ;;
  export)
    mkdir -p "$OUT"
    run_checked export.log --headless --export-release "Web" "$OUT/index.html"
    for f in index.html index.js index.pck index.wasm index.side.wasm libterrain.web.release.wasm32.nothreads.wasm; do
      [ -s "$OUT/$f" ] || fail "$OUT/$f is missing or empty"
    done
    ls -l "$OUT" ;;
  *) echo "usage: $0 versions|import|export"; exit 2 ;;
esac
