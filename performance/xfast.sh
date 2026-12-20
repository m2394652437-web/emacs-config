#!/usr/bin/env bash
# Independent X11 comparison build. Keep the Wayland executable intact.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
test ! -e .perf-build/xfast-build
cp -a .perf-build/lists-build .perf-build/xfast-build
(
  cd .perf-build/xfast-build
  make distclean
  ./configure --prefix="$root/.perf-build/local-xfast" --with-x \
    --with-x-toolkit=no --with-cairo --with-native-compilation \
    --with-tree-sitter --with-modules --with-harfbuzz \
    CFLAGS="-O3 -march=native -pipe -fno-plt -fstack-protector-strong"
  make -j"${JOBS:-12}"
)
bash performance/preload.sh xfast
