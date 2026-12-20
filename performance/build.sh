#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p .perf-build
cd .perf-build
if [[ ! -f src.tar.xz ]]; then
  curl -fSL https://ftp.gnu.org/gnu/emacs/emacs-31.1.tar.xz -o src.tar.xz.part
  mv src.tar.xz.part src.tar.xz
fi
echo '1da5790d9580c81932b5bf700633114468da7b3412d69faa767daebf974f4586  src.tar.xz' | sha256sum -c
if [[ ! -d scroll-build ]]; then
  mkdir scroll-build
  tar xf src.tar.xz --strip-components=1 -C scroll-build
fi
cd scroll-build
if ! patch -R -p1 --dry-run -f < "$root/performance/lines.patch" >/dev/null; then
  patch -p1 -f < "$root/performance/lines.patch"
fi
if ! patch -R -p1 --dry-run -f < "$root/performance/search.patch" >/dev/null; then
  patch -p1 -f < "$root/performance/search.patch"
fi
if ! patch -R -p1 --dry-run -f < "$root/performance/scroll.patch" >/dev/null; then
  patch -p1 -f < "$root/performance/scroll.patch"
fi
if [[ ! -f Makefile ]]; then
  ./configure --prefix="$PWD/../local" --with-pgtk --with-native-compilation \
    --with-tree-sitter --with-modules --with-harfbuzz \
    CFLAGS="-O3 -march=native -pipe -fno-plt -fstack-protector-strong"
fi
make -j"${JOBS:-12}"
cd "$root"
/usr/bin/emacs -Q --batch -l performance/compare.el >.perf-build/system.out
.perf-build/scroll-build/src/emacs -Q --batch -l performance/compare.el >.perf-build/optimized.out
cmp .perf-build/{system,optimized}.out
/usr/bin/emacs -Q --batch -l performance/search-compare.el >.perf-build/literal.ref
.perf-build/scroll-build/src/emacs -Q --batch -l performance/search-compare.el >.perf-build/literal.new
cmp .perf-build/literal.{ref,new}
cd .perf-build/scroll-build
src/emacs -Q --batch -l test/src/search-tests.el -l test/lisp/isearch-tests.el -f ert-run-tests-batch-and-exit
