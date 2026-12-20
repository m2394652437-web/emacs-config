#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export GDK_BACKEND=x11
unset WAYLAND_DISPLAY GDK_RENDERING
out=$(mktemp -d)
echo "Screenshots in $out"
for backend in default image; do
  if [[ $backend == image ]]; then export GDK_RENDERING=image; fi
  for build in "${1:-search-build}" "${2:-scroll-build}"; do
    CAPTURE_PREFIX="$out/$backend-$build" timeout 30 xvfb-run -a -s "-screen 0 1600x1000x24" \
      ".perf-build/$build/src/emacs" -Q -g 150x44 -l performance/scroll-check.el
  done
  # A blank capture can otherwise masquerade as a successful match.
  status=0
  compare -metric AE "$out/$backend-${1:-search-build}-"{1,17}.png null: || status=$?
  [[ $status == 1 ]]
  for n in 1 17 -8 3 -13; do
    compare -metric AE "$out/$backend-${1:-search-build}-$n.png" "$out/$backend-${2:-scroll-build}-$n.png" null:
  done
done
