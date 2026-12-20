#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

EMACS_INC="${EMACS_INC:-/home/mm/.emacs.d/.perf-build/lists-build/src}"
if [[ ! -f "$EMACS_INC/emacs-module.h" ]]; then
  EMACS_INC="/usr/include"
fi

echo "[1/2] Compiling Rust parser core (zero deps, -O3 -C target-cpu=native)..."
rustc --crate-type=staticlib \
      --edition=2021 \
      -O \
      -C opt-level=3 \
      -C target-cpu=native \
      -C panic=abort \
      parser.rs \
      -o liborg_parser_core.a

echo "[2/2] Compiling C ABI bridge and linking org_parser.so..."
gcc -shared -fPIC -O3 -march=native -Wall -Wextra \
    -I"$EMACS_INC" \
    shim.c liborg_parser_core.a \
    -o org_parser.so

echo "Built: $(pwd)/org_parser.so ($(stat -c%s org_parser.so) bytes)"
