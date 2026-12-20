#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
base=$root/.perf-build/${1:-lists}-build
# Copied temacs still reads loadup.el from the original build tree.
lisp=$(awk '/^#define PATH_DUMPLOADSEARCH / {gsub(/"/,"",$3); print $3; exit}' "$base/src/epaths.h")
test -f "$lisp/loadup.el"
work=$(mktemp -d "$root/.perf-build/preload.XXXXXXXX")
cp -a "$base/." "$work/"
(
  cd "$work/src"
  ln -sT "$root/performance/preload.el" "$lisp/site-init.el"
  trap 'unlink "$lisp/site-init.el"' EXIT
  LC_ALL=C ./temacs -batch -l loadup --temacs=pdump --bin-dest not-set --eln-dest not-set
)
"$base/src/emacs" --dump-file="$work/src/emacs.pdmp" -Q --batch \
  --eval "(unless (and (featurep 'vc-git) (featurep 'hideshow)) (kill-emacs 1))"
mv "$work/src/emacs.pdmp" "$base/src/preload.pdmp"
# Only remove the temporary copy created above.
rm -rf -- "${work:?}"
