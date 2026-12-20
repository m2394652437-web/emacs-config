#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
echo "Results in $out"
candidate=.perf-build/pgo-build
test -f "$candidate/trained"
grep -q '^CFLAGS = .* -fprofile-use=' "$candidate/src/Makefile"
for suite in compare search-compare; do
  for version in scroll-build pgo-build; do
    ".perf-build/$version/src/emacs" -Q --batch -l "performance/$suite.el" >"$out/$suite-$version"
  done
  cmp "$out/$suite-"{scroll,pgo}-build
done
(cd "$candidate" && src/emacs -Q --batch -l test/src/search-tests.el -l test/lisp/isearch-tests.el -f ert-run-tests-batch-and-exit)
"$candidate/src/emacs" -Q --batch -l early-init.el -l init.el -f my/compile-edit-functions -l tests/edit-performance-test.el -l tests/checkin-test.el -f ert-run-tests-batch-and-exit
for version in scroll-build pgo-build pgo-build scroll-build; do
  exe=".perf-build/$version/src/emacs"
  "$exe" -Q --batch -l early-init.el -l init.el -f my/compile-edit-functions -l performance/mixed.el >>"$out/$version"
  GDK_BACKEND=x11 SCROLL_RESULT="$out/gui" timeout 60 xvfb-run -a -s "-screen 0 1600x1000x24" "$exe" -Q -g 150x44 -l performance/scroll.el
  cat "$out/gui" >>"$out/$version"
done
cat "$out/"{scroll,pgo}-build
python3 performance/report.py "$out"
