#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
export GDK_BACKEND=x11 GSETTINGS_BACKEND=memory
if [[ ${DAMAGE_TEST:-0} == 1 ]]; then testfile=damage; else testfile=display; fi
for version in "$@"; do
  export DISPLAY_RESULT="$out/$version"
  : >"$DISPLAY_RESULT"
  timeout 90 xvfb-run -a -s "-screen 0 1600x1000x24" ".perf-build/$version/src/emacs" -Q -g 150x44 -l performance/$testfile.el
  echo "$version"
  cat "$DISPLAY_RESULT"
done
