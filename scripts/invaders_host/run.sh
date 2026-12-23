#!/bin/bash
# =============================================================================
# scripts/invaders_host/run.sh -- run Space Invaders' game logic on the host
#
# Builds program/invaders/invaders.c with the host C compiler, with the
# peripherals replaced by plain variables (cep_platform.h in this folder) and
# mtime stuck at its maximum, so every timer wait returns at once. harness.c
# watches every restart of the game and counts game overs and wins. A WIN
# screen while aliens are still alive is a bug (BUGBUSTER.md, Bug 25). No
# RISC-V toolchain, GHDL or board needed: only cc (gcc or clang).
#
# Usage: bash scripts/invaders_host/run.sh [invaders.c] [fire|nofire]
#   default: the repository's program/invaders/invaders.c, fire button held
#   e.g. the code before the fix:
#     git show 7f5f6ea:program/invaders/invaders.c > /tmp/invaders_old.c
#     bash scripts/invaders_host/run.sh /tmp/invaders_old.c
# Exit status: 0 = no WIN screen with aliens alive in 200,000 loop iterations,
#              1 = at least one, 2 = build error or harness out of date.
# =============================================================================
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
# Drop the RISC-V entry point "void _start(void) { ... }": it is RISC-V
# assembly, which the host cannot build, and the harness calls main directly.
# (Since the Bug 5 fix it is also left out by -DLIBFEMTO; older code has it.)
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
