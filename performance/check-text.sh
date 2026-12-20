#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
echo "Results in $out"
candidate=.perf-build/text-build
test -f "$candidate/trained"
grep -q '^CFLAGS = .* -fprofile-use=' "$candidate/src/Makefile"
for suite in text-compare compare search-compare; do
  for version in damage-build text-build; do
    ".perf-build/$version/src/emacs" -Q --batch -l "performance/$suite.el" >"$out/$suite-$version"
  done
  cmp "$out/$suite-"{damage,text}-build
  wc -l "$out/$suite-text-build"
done
(cd "$candidate" && src/emacs -Q --batch -l test/src/marker-tests.el -l test/src/coding-tests.el -l test/src/search-tests.el -l test/lisp/isearch-tests.el -f ert-run-tests-batch-and-exit)
"$candidate/src/emacs" -Q --batch -l early-init.el -l init.el -f my/compile-edit-functions -l tests/edit-performance-test.el -l tests/checkin-test.el -f ert-run-tests-batch-and-exit
for version in damage-build text-build text-build damage-build; do
  echo "$version"
  ".perf-build/$version/src/emacs" -Q --batch -l performance/text-bench.el
done
