#!/bin/bash
# =============================================================================
# scripts/run_unit_tests.sh
# Run every self-checking VHDL unit bench vhd/bench/unit/tb_*.vhd with GHDL.
#
# Usage:
#   bash scripts/run_unit_tests.sh            # run all unit benches
#   bash scripts/run_unit_tests.sh tb_foo     # run only the named bench(es)
#
# Bench header (first lines of each tb_<name>.vhd):
#   line 1:            -- deps: <file> <file> ...
#                      repo-relative VHDL files analyzed, in this order, into
#                      library work before the bench (the list may be empty)
#   line 2 (optional): -- libs: unisim=<file> xpm=<file>
#                      each file is analyzed into its own library
# The top-level entity is the one named like the file (tb_<name>); if there
# is none, the last entity declared in the file is used.
#
# For each bench, in a private work dir (ghdl_work/unit/<bench>/):
#   analyze with "ghdl -a --std=08 -frelaxed", elaborate, then run it with
#   --assert-level=error. A bench passes if it exits with status 0 AND
#   printed a line containing PASS (so a bench that stops early, or never
#   checks anything, cannot pass by accident).
#
# Exit status: 0 if every bench passed (or there is none), 1 otherwise.
# Environment: GHDL (default ghdl), UNIT_WORK_DIR (default ghdl_work/unit),
#   UNIT_TIMEOUT (seconds of real time per bench run, default 1200; used if
#   `timeout` exists. The slowest bench, tb_hdmi_align, needs about 3 min of
#   CPU, more on a loaded machine)
# =============================================================================

cd "$(dirname "$0")/.." || exit 1     # repository root
GHDL=${GHDL:-ghdl}
GFLAGS="--std=08 -frelaxed"
ROOT=$(pwd)
UNIT_DIR=vhd/bench/unit
WORK_ROOT=${UNIT_WORK_DIR:-$ROOT/ghdl_work/unit}
UNIT_TIMEOUT=${UNIT_TIMEOUT:-1200}
# Ctrl-C stops the whole run at once. A kill (SIGTERM) of this script takes
# effect when the bench in progress ends (at most UNIT_TIMEOUT seconds): kill
# the bench too to stop at once.
trap 'exit 130' INT
trap 'exit 143' TERM

case "$WORK_ROOT" in /*) ;; *) WORK_ROOT="$ROOT/$WORK_ROOT" ;; esac

if [ -t 1 ]; then GREEN=$'\033[32m'; RED=$'\033[31m'; RST=$'\033[0m'; else GREEN=; RED=; RST=; fi

if ! command -v "$GHDL" >/dev/null 2>&1; then
    echo "ERROR: ghdl not found. Install with: brew install ghdl"
    exit 1
fi
TIMEOUT_CMD=
if command -v timeout >/dev/null 2>&1; then
    # --foreground keeps the bench in the terminal's process group, so that
    # Ctrl-C reaches it (plain timeout moves it to a group of its own)
    if timeout --foreground 1 true 2>/dev/null; then
        TIMEOUT_CMD="timeout --foreground $UNIT_TIMEOUT"
    else
        TIMEOUT_CMD="timeout $UNIT_TIMEOUT"
    fi
fi

# ── Bench list ─────────────────────────────────────────────────────────────
BENCHES=()
if [ $# -gt 0 ]; then
    for name in "$@"; do
        name=$(basename "$name" .vhd)
        f="$UNIT_DIR/$name.vhd"
        [ -f "$f" ] || f="$UNIT_DIR/tb_$name.vhd"
        if [ ! -f "$f" ]; then
            echo "ERROR: no unit bench '$name' in $UNIT_DIR/"
            exit 1
        fi
        BENCHES+=("$f")
    done
else
    for f in "$UNIT_DIR"/tb_*.vhd; do
        [ -f "$f" ] && BENCHES+=("$f")
    done
fi

if [ ${#BENCHES[@]} -eq 0 ]; then
    echo "No unit benches found ($UNIT_DIR/tb_*.vhd): nothing to run."
    exit 0
fi

echo "=== Running ${#BENCHES[@]} unit bench(es) with $("$GHDL" --version | head -1) ==="
echo ""

PASSED=0
FAILED=0
SUMMARY=""

# record <bench> <PASS|FAIL> <reason>
record() {
    if [ "$2" = PASS ]; then
        PASSED=$((PASSED + 1))
        printf "  %-32s %sPASS%s\n" "$1" "$GREEN" "$RST"
    else
        FAILED=$((FAILED + 1))
        printf "  %-32s %sFAIL%s  %s\n" "$1" "$RED" "$RST" "$3"
        SUMMARY="$SUMMARY  $1: $3 (log: $4)\n"
    fi
}

# ── Run each bench ─────────────────────────────────────────────────────────
for f in "${BENCHES[@]}"; do
    bench=$(basename "$f" .vhd)
    WD="$WORK_ROOT/$bench"
    LOG="$WD/$bench.log"
    rm -rf "$WD"
    mkdir -p "$WD/work"
    : > "$LOG"

    # Header: line 1 must declare the deps, line 2 may declare libraries
    line1=$(sed -n 1p "$f" | tr -d '\r')
    line2=$(sed -n 2p "$f" | tr -d '\r')
    if ! echo "$line1" | grep -q -E '^--[[:space:]]*deps:'; then
        echo "line 1 of $f must be: -- deps: <file> ..." >> "$LOG"
        record "$bench" FAIL "line 1 is not '-- deps: ...'" "$LOG"
        continue
    fi
    deps=$(echo "$line1" | sed -E 's/^--[[:space:]]*deps:[[:space:]]*//')
    libs=
    if echo "$line2" | grep -q -E '^--[[:space:]]*libs:'; then
        libs=$(echo "$line2" | sed -E 's/^--[[:space:]]*libs:[[:space:]]*//')
    fi

    # Libraries (e.g. the unisim/xpm mocks), each in its own directory
    PFLAGS=
    step_ok=1
    for spec in $libs; do
        lib=${spec%%=*}
        src=${spec#*=}
        if [ -z "$lib" ] || [ "$lib" = "$spec" ] || [ -z "$src" ]; then
            echo "bad '-- libs:' entry '$spec' (expected name=file)" >> "$LOG"
            step_ok=0; break
        fi
        mkdir -p "$WD/$lib"
        echo "\$ ghdl -a $GFLAGS --work=$lib $src" >> "$LOG"
        if ! "$GHDL" -a $GFLAGS --work="$lib" --workdir="$WD/$lib" "$src" >> "$LOG" 2>&1; then
            step_ok=0; break
        fi
        PFLAGS="$PFLAGS -P$WD/$lib"
    done
    if [ $step_ok -eq 0 ]; then
        record "$bench" FAIL "library analysis failed" "$LOG"
        continue
    fi

    # Dependencies, then the bench itself, into library work
    WFLAGS="$GFLAGS --work=work --workdir=$WD/work $PFLAGS"
    for src in $deps "$f"; do
        echo "\$ ghdl -a $GFLAGS $src" >> "$LOG"
        if ! "$GHDL" -a $WFLAGS "$src" >> "$LOG" 2>&1; then
            step_ok=0; break
        fi
    done
    if [ $step_ok -eq 0 ]; then
        record "$bench" FAIL "analysis failed" "$LOG"
        continue
    fi

    # Top-level entity: the one named like the file, else the last one declared
    entities=$(awk 'tolower($1) == "entity" && tolower($3) == "is" { print tolower($2) }' "$f")
    top=$(echo "$bench" | tr '[:upper:]' '[:lower:]')
    if ! echo "$entities" | grep -q -x "$top"; then
        top=$(echo "$entities" | tail -1)
    fi
    if [ -z "$top" ]; then
        echo "no entity declared in $f" >> "$LOG"
        record "$bench" FAIL "no entity found" "$LOG"
        continue
    fi

    # Elaborate inside the private dir: GCC/LLVM backends write the
    # executable (and e~*.o) to the current directory, mcode writes nothing.
    echo "\$ ghdl -e $GFLAGS $top" >> "$LOG"
    if ! (cd "$WD" && "$GHDL" -e $WFLAGS "$top") >> "$LOG" 2>&1; then
        record "$bench" FAIL "elaboration failed" "$LOG"
        continue
    fi

    # Run from the repository root, so a bench may read repo-relative files
    echo "\$ run $top --assert-level=error" >> "$LOG"
    if [ -x "$WD/$top" ]; then
        $TIMEOUT_CMD "$WD/$top" --assert-level=error > "$WD/run.out" 2>&1
    else
        $TIMEOUT_CMD "$GHDL" -r $WFLAGS "$top" --assert-level=error > "$WD/run.out" 2>&1
    fi
    status=$?
    cat "$WD/run.out" >> "$LOG"

    if [ -n "$TIMEOUT_CMD" ] && [ $status -eq 124 ]; then
        record "$bench" FAIL "timeout after ${UNIT_TIMEOUT}s" "$LOG"
    elif [ $status -ne 0 ]; then
        record "$bench" FAIL "simulation exit status $status" "$LOG"
    elif ! grep -q 'PASS' "$WD/run.out"; then
        record "$bench" FAIL "exit 0 but no PASS line printed" "$LOG"
    else
        record "$bench" PASS "" "$LOG"
    fi
done

# ── Summary ────────────────────────────────────────────────────────────────
echo ""
echo "==========================================="
printf "  Unit benches: %d   %sPassed: %d%s   %sFailed: %d%s\n" \
    $((PASSED + FAILED)) "$GREEN" "$PASSED" "$RST" "$RED" "$FAILED" "$RST"
echo "==========================================="
if [ $FAILED -ne 0 ]; then
    echo ""
    echo "Failures:"
    printf "%b" "$SUMMARY"
    exit 1
fi
exit 0
