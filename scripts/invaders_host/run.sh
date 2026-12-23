#!/bin/bash
# Play Space Invaders' game logic on the host (no RISC-V toolchain, GHDL or board):
# program/invaders/invaders.c, with the peripherals replaced by plain variables
# (cep_platform.h here). A WIN screen while aliens are still alive is a bug
# (BUGBUSTER.md, Bug 25).
#
# Usage: bash scripts/invaders_host/run.sh [invaders.c] [fire|nofire]
#   default: program/invaders/invaders.c, fire button held
# Exit status: 0 = no such WIN screen in 200,000 loop iterations, 1 = at least
#              one, 2 = build error or harness out of date
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
SRC=${1:-$ROOT/program/invaders/invaders.c}
MODE=${2:-fire}
CC=${CC:-cc}
if [ ! -f "$SRC" ]; then
    echo "error: $SRC not found" >&2
    exit 2
fi
OUT=$(mktemp -d "${TMPDIR:-/tmp}/invaders_host.XXXXXX") || exit 2
trap 'rm -rf "$OUT"' EXIT
# invaders.c before the Bug 5 fix defines _start (RISC-V assembly) even with
# -DLIBFEMTO: drop it, so that old versions build too
awk '/^void _start\(void\)/ { skip = 1 }
     skip { if ($0 ~ /^}/) skip = 0; next }
     { print }' "$SRC" > "$OUT/invaders.c"
cp "$ROOT/program/invaders/invaders.h" "$HERE/cep_platform.h" "$OUT/"
# Only invaders.c is instrumented; main() becomes game_main(), called by harness.c
"$CC" -O1 -w -DENV_SIM=1 -DLIBFEMTO=1 -Dmain=game_main -finstrument-functions \
    -I"$OUT" -c "$OUT/invaders.c" -o "$OUT/game.o" || exit 2
"$CC" -O1 -I"$OUT" -c "$HERE/harness.c" -o "$OUT/harness.o" || exit 2
"$CC" -o "$OUT/game" "$OUT/game.o" "$OUT/harness.o" || exit 2
"$OUT/game" "$MODE"
