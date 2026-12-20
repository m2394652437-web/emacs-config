#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
build=$root/.perf-build/${PGO_BUILD:-pgo-build}
if [[ ! -d $build ]]; then
  if [[ ! -x .perf-build/scroll-build/src/emacs ]]; then performance/build.sh; fi
  cp -a .perf-build/scroll-build "$build"
  if [[ ${GLYPH_CACHE:-0} == 1 ]]; then patch -d "$build" -p1 <performance/glyph.patch; fi
  if [[ ${BMP_CACHE:-0} == 1 ]]; then patch -d "$build" -p1 <performance/bmp.patch; fi
  if [[ ${DAMAGE:-0} == 1 ]]; then patch -d "$build" -p1 <performance/damage.patch; fi
  if [[ ${TEXT_SIMD:-0} == 1 ]]; then patch -d "$build" -p1 <performance/text.patch; fi
  cd "$build"
  ./config.status --recheck
  ./config.status
fi
cd "$build"
stage() {
  sed -i "s|^CFLAGS = .*|CFLAGS = -O3 -march=native -pipe -fno-plt -fstack-protector-strong -flto=10 $1|" src/Makefile
  touch src/*.c
  make -j12
}
if [[ ! -f trained ]]; then
  stage "-fprofile-generate=$build/profiles -fprofile-update=single"
  cd "$root"
  "$build/src/emacs" -Q --batch -l early-init.el -l init.el -f my/compile-edit-functions -l performance/mixed.el
  "$build/src/emacs" -Q --batch -l performance/train-search.el
  GDK_BACKEND=x11 SCROLL_RESULT="$build/train.txt" timeout 90 xvfb-run -a -s "-screen 0 1600x1000x24" "$build/src/emacs" -Q -g 150x44 -l performance/scroll.el
  cd "$build"
  test "$(find profiles -name '*.gcda' | wc -l)" -gt 80
  touch trained
fi
stage "-fprofile-use=$build/profiles -fprofile-correction"
