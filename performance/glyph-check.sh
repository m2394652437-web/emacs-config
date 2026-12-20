#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
export GDK_BACKEND=x11 GSETTINGS_BACKEND=memory
base=${1:-pgo-build}
next=${2:-glyph-build}
for version in "$base" "$next"; do
  GLYPH_RESULT="$out/$version" timeout 30 xvfb-run -a ".perf-build/$version/src/emacs" -Q -l performance/glyph-check.el
  test -s "$out/$version"
done
cmp "$out/$base" "$out/$next"
performance/check-scroll.sh "$base" "$next"
