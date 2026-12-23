#!/bin/bash
# Run the self-checking VHDL unit benches, vhd/bench/unit/tb_*.vhd, with GHDL.
#
#   bash scripts/run_unit_tests.sh               every bench
#   bash scripts/run_unit_tests.sh tb_IP_PLIC    only the named one(s)
#
# A bench says in its first two lines what to analyze before it:
#   -- deps: <file> ...          into library work, in this order (may be empty)
#   -- libs: <lib>=<file> ...    each file into its own library (optional line)
# Its top entity has the name of the file. It passes if it exits with status 0
# and prints a line containing PASS: a bench that stops early, or never checks
# anything, cannot pass by accident. Logs: ghdl_work/unit/<bench>/<bench>.log
#
# UNIT_TIMEOUT: seconds per bench, enforced if `timeout` exists (default 1200; the
# slowest, tb_hdmi_align, takes about 1 minute).

cd "$(dirname "$0")/.." || exit 1
GHDL=${GHDL:-ghdl}
UNIT_DIR=vhd/bench/unit
UNIT_TIMEOUT=${UNIT_TIMEOUT:-1200}
# stop the whole run, not only the current bench
trap 'exit 130' INT
trap 'exit 143' TERM

if [ -t 1 ]; then GREEN=$'\033[32m'; RED=$'\033[31m'; RST=$'\033[0m'; else GREEN=; RED=; RST=; fi

if ! command -v "$GHDL" > /dev/null; then
    echo "ERROR: ghdl not found. README.md, \"Run it\", says how to install it"
    exit 1
fi
TIMEOUT_CMD=
if command -v timeout > /dev/null; then
    # --foreground: stay in the terminal's process group, so that Ctrl-C reaches the bench
    TIMEOUT_CMD="timeout --foreground $UNIT_TIMEOUT"
fi

BENCHES=("$UNIT_DIR"/tb_*.vhd)
if [ $# -gt 0 ]; then
    BENCHES=()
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
fi

echo "=== Running ${#BENCHES[@]} unit bench(es) with $("$GHDL" --version | head -1) ==="
echo

PASSED=0
FAILED=0
FAILURES=""

# fail <reason>: count and print the failure of the current $bench
fail() {
    FAILED=$((FAILED + 1))
    printf "  %-32s %sFAIL%s  %s\n" "$bench" "$RED" "$RST" "$1"
    FAILURES="$FAILURES  $bench: $1 (log: $LOG)\n"
}

# run GHDL with its command line and output in the bench's log
logged_ghdl() { echo "\$ ghdl $*" >> "$LOG"; "$GHDL" "$@" >> "$LOG" 2>&1; }

for f in "${BENCHES[@]}"; do
    bench=$(basename "$f" .vhd)
    WD="$PWD/ghdl_work/unit/$bench"
    LOG="$WD/$bench.log"
    rm -rf "$WD"
    mkdir -p "$WD/work"
    : > "$LOG"

    if ! head -1 "$f" | grep -qE '^-- *deps:'; then
        fail "line 1 is not '-- deps: ...'"
        continue
    fi
    FLAGS="--std=08 -frelaxed --work=work --workdir=$WD/work"
    for spec in $(sed -nE '2s/^-- *libs://p' "$f"); do
        lib=${spec%%=*}
        mkdir -p "$WD/$lib"
        if ! logged_ghdl -a --std=08 -frelaxed --work="$lib" --workdir="$WD/$lib" "${spec#*=}"; then
            fail "library analysis failed"
            continue 2
        fi
        FLAGS="$FLAGS -P$WD/$lib"
    done
    for src in $(sed -nE '1s/^-- *deps://p' "$f") "$f"; do
        if ! logged_ghdl -a $FLAGS "$src"; then
            fail "analysis failed"
            continue 2
        fi
    done

    # GCC/LLVM backends write the executable, named in lower case, and e~*.o in
    # the current directory; mcode writes nothing.
    top=$(tr '[:upper:]' '[:lower:]' <<< "$bench")
    if ! (cd "$WD" && logged_ghdl -e $FLAGS "$top"); then
        fail "elaboration failed"
        continue
    fi
    if [ -x "$WD/$top" ]; then
        $TIMEOUT_CMD "$WD/$top" --assert-level=error > "$WD/run.out" 2>&1
    else
        $TIMEOUT_CMD "$GHDL" -r $FLAGS "$top" --assert-level=error > "$WD/run.out" 2>&1
    fi
    status=$?
    cat "$WD/run.out" >> "$LOG"

    if [ -n "$TIMEOUT_CMD" ] && [ $status -eq 124 ]; then
        fail "timeout after ${UNIT_TIMEOUT}s"
    elif [ $status -ne 0 ]; then
        fail "simulation exit status $status"
    elif ! grep -q PASS "$WD/run.out"; then
        fail "exit 0 but no PASS line printed"
    else
        PASSED=$((PASSED + 1))
        printf "  %-32s %sPASS%s\n" "$bench" "$GREEN" "$RST"
    fi
done

echo
printf "  Unit benches: %d   %sPassed: %d%s   %sFailed: %d%s\n" \
    ${#BENCHES[@]} "$GREEN" $PASSED "$RST" "$RED" $FAILED "$RST"
if [ $FAILED -ne 0 ]; then
    echo
    echo "Failures:"
    printf "%b" "$FAILURES"
    exit 1
fi
