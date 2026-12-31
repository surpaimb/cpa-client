#!/bin/bash
set -euo pipefail
arch="$1"
out="build/hermes-$arch"
mkdir -p "$out"
opts=(-target "$arch-apple-macos12.0" -O2 -DYAML_DECLARE_STATIC -Ithird_party/libyaml -Inative)
for unit in api parser reader scanner; do
  xcrun clang "${opts[@]}" -DHAVE_CONFIG_H=1 -c "third_party/libyaml/$unit.c" -o "$out/$unit.o"
done
xcrun clang++ "${opts[@]}" -std=c++17 -c native/hermes.cpp -o "$out/hermes.o"
xcrun clang++ "${opts[@]}" -std=c++17 -Wno-deprecated-literal-operator -c native/providers.cpp -o "$out/providers.o"
xcrun libtool -static -o "build/hermes-$arch.a" "$out"/*.o
