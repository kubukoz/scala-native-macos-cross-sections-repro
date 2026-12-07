#!/bin/sh
# Writes clang/clang++ wrappers around `zig cc` into $1, targeting aarch64-linux.
# -fno-sanitize=undefined: zig enables UBSan by default; unrelated to this issue.
# -fno-exceptions -funwind-tables: zig has no libgcc, so 0.5.13's GC otherwise fails
#   to link with `undefined symbol: __gcc_personality_v0` (scala-native#5465).
#   Not the cause here: the Linux-host build uses the same flags and works.
set -eu
dir=$1; zig=${ZIG:-zig}
mkdir -p "$dir"
printf '#!/bin/sh\nexec %s cc -target aarch64-linux-gnu.2.40 -fno-sanitize=undefined "$@" -fno-exceptions -funwind-tables\n' "$zig" > "$dir/clang"
printf '#!/bin/sh\nexec %s c++ -target aarch64-linux-gnu.2.40 -fno-sanitize=undefined "$@"\n' "$zig" > "$dir/clang++"
chmod +x "$dir/clang" "$dir/clang++"
