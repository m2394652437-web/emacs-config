#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -f .perf-build/text-build/trained
test ! -e .perf-build/dispatch-build
cp -a .perf-build/text-build .perf-build/dispatch-build
cd .perf-build/dispatch-build/src
# GCC encodes the absolute build directory in each profile name.
sed -i 's|/text-build/profiles|/dispatch-build/profiles|g' Makefile
for file in ../profiles/*text-build*.gcda; do
  mv "$file" "${file//text-build/dispatch-build}"
done
# Preserve the threaded interpreter's individual indirect branches.
echo 'bytecode.o: CFLAGS = -O3 -march=native -pipe -fno-plt -fstack-protector-strong -fno-crossjumping -fno-gcse --param=max-goto-duplication-insns=100' >> Makefile
touch bytecode.c doc.c
make -j10
