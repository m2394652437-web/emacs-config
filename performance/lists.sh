#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -f .perf-build/text-build/trained
test ! -e .perf-build/lists-build
cp -a .perf-build/text-build .perf-build/lists-build
cd .perf-build/lists-build/src
# GCC encodes the absolute build directory in each profile name.
sed -i 's|/text-build/profiles|/lists-build/profiles|g' Makefile
for file in ../profiles/*text-build*.gcda; do
  mv "$file" "${file//text-build/lists-build}"
done
patch -p2 < ../../../performance/lists.patch
mv ../profiles/*#fns.gcda ../original-fns.gcda
touch fns.c doc.c
make -j10 fns.o CFLAGS="-O3 -march=native -pipe -fno-plt -fstack-protector-strong -fprofile-generate=$PWD/../profiles"
make -j10 LDFLAGS=-fprofile-generate
cd ../../..
exe=.perf-build/lists-build/src/emacs
"$exe" -Q --batch -l early-init.el -l init.el -l performance/mixed.el
"$exe" -Q --batch -l performance/train-search.el
cd .perf-build/lists-build/src
test -s ../profiles/*#fns.gcda
touch fns.c doc.c
make -j10
