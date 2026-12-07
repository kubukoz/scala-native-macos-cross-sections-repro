#!/usr/bin/env bash
# Builds repro.scala for aarch64-linux with Scala Native 0.5.12 and 0.5.13,
# once on this macOS host and once on a Linux host (Docker), then shows each
# binary's static sections and runs it under linux/arm64 Docker.
#
# Needs: macOS, scala-cli, zig 0.16 (or ZIG=/path/to/zig), Docker, objdump (Xcode CLT).
set -euo pipefail
cd "$(dirname "$0")"
versions=(0.5.12 0.5.13)
runs=${RUNS:-3}
mkdir -p out

echo "### Building on this macOS host"
./zig-wrappers.sh "$PWD/out/zigcc-mac"
for v in "${versions[@]}"; do
  LLVM_BIN="$PWD/out/zigcc-mac" scala-cli --power package repro.scala --native \
    --native-version "$v" -o "out/mac-host-$v" -f --server=false >"out/mac-host-$v.log" 2>&1 \
    || { echo "build failed, see out/mac-host-$v.log"; exit 1; }
done

echo "### Building on a Linux host (Docker), same toolchain"
docker build -q --platform linux/arm64 -t sn-section-repro-linux -f Dockerfile.linux-host . >/dev/null
for v in "${versions[@]}"; do
  docker run --rm --platform linux/arm64 -v "$PWD:/src" sn-section-repro-linux sh -c \
    "./zig-wrappers.sh /tmp/zigcc && LLVM_BIN=/tmp/zigcc scala-cli --power package repro.scala --native \
       --native-version $v -o out/linux-host-$v -f --server=false >out/linux-host-$v.log 2>&1" \
    || { echo "build failed, see out/linux-host-$v.log"; exit 1; }
done

for host in mac-host linux-host; do
  for v in "${versions[@]}"; do
    bin="out/$host-$v"
    echo
    echo "### $bin"
    echo "static sections (name, size):"
    objdump -h "$bin" | awk '/sn_|__DATA/ {print "  " $2, $3}'
    for i in $(seq 1 "$runs"); do
      result=$(docker run --rm --platform linux/arm64 -v "$PWD/out:/out" debian:trixie "/$bin" 2>&1 \
        | grep -E '^(OK|CORRUPTED)|Fatal Error|Unhandled signal' | head -1) || true
      echo "  run $i: ${result:-no output}"
    done
  done
done
