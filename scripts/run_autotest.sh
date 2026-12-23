#!/bin/bash
# Build the autotests and run them on the CPU with GHDL (no Vivado needed).
#
#   bash scripts/run_autotest.sh        the tests of both tag lists
#   bash scripts/run_autotest.sh add    one test
#   TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh
#                                       only the course's list
#
# To run two checkouts side by side, give each its own cache:
#   export CEP_TMP_DIR=/some/dir/.CEPcache
set -e

GHDL=${GHDL:-ghdl}
ROOT=$(pwd)
WD=$ROOT/ghdl_work
# from make, so that the script reads the cache that the makefiles write
SIM_DIR=$(make -s --no-print-directory print-SIM_DIR)

if ! command -v "$GHDL" > /dev/null; then
    echo "ERROR: ghdl not found. README.md, \"Run it\", says how to install it"
    exit 1
fi

echo "=== Compiling VHDL design ==="
mkdir -p "$WD/unisim" "$WD/xpm" "$WD/work"
"$GHDL" -a --std=08 --work=unisim --workdir="$WD/unisim" vhd/sim/unisim_mock.vhd
"$GHDL" -a --std=08 --work=xpm --workdir="$WD/xpm" vhd/sim/xpm_mock.vhd
FLAGS="--std=08 --work=work --workdir=$WD/work -P$WD/unisim -P$WD/xpm"
for f in PKG bench/txt_util CPU_PO CPU_CSR CPU_CND CPU_PC CPU RAM32 \
         IP_ITPush IP_PLIC IP_CLINT PROC_bus bench/tb_autotest; do
    "$GHDL" -a $FLAGS "vhd/$f.vhd"
done

# GCC/LLVM backends write an executable ./tb_autotest; the mcode backend
# (common on Linux x86) writes none and runs the design with "ghdl -r".
rm -f tb_autotest
"$GHDL" -e $FLAGS tb_autotest
if [ -x tb_autotest ]; then
    RUN_TB=("$ROOT/tb_autotest")
else
    RUN_TB=("$GHDL" -r $FLAGS tb_autotest)
fi

TESTS=("$1")
if [ -z "$1" ]; then
    TESTS=()
    # "<tag> <file>" for every test
    tags=$(for f in program/autotest/*.s; do
        tag=$(grep -i -m1 '^\s*#.*TAG\s*=\s*' "$f" | sed 's/.*=\s*//' | tr -d '[:space:]')
        echo "$tag $(basename "$f" .s)"
    done)
    # the list the course's grader reads, then the tests of this repo's own choices
    for list in ${TAG_LISTS:-program/sequence_tag program/sequence_tag_local}; do
        if [ ! -f "$list" ]; then
            echo "ERROR: tag list '$list' not found" >&2
            exit 2
        fi
        for tag in $(sed 's/#.*//' "$list"); do
            files=$(awk -v tag="$tag" 'tolower($1) == tolower(tag) { print $2 }' <<< "$tags")
            # a typo in a list or in a TAG line must not drop a test silently
            if [ -z "$files" ]; then
                echo "ERROR: $list lists '$tag', but no program/autotest/*.s has that TAG" >&2
                exit 2
            fi
            TESTS+=($files)
        done
    done
fi

# A missing toolchain would turn every test into a bare COMPILE ERROR (make's
# output is hidden below): check it once and show make's explanation instead.
make -s --no-print-directory -f config/compile_RISCV.mk check_toolchain || exit 1

echo
echo "=== Running ${#TESTS[@]} tests ==="
echo

PASSED=0
FAILED=0
TIMEOUT=0
FAILURES=""
for test in "${TESTS[@]}"; do
    if make -s compile PROG="$test" > /dev/null 2>&1; then
        # the bench stops itself after max_cycle cycles of 10 ns: allow twice that
        max_cycle=$(head -1 "$SIM_DIR/test_default.setup")
        sim_time=$((max_cycle * 20))
        [ "$sim_time" -lt 10000 ] && sim_time=10000
        rm -f "$SIM_DIR"/test_default.{res,test}
        (cd "$SIM_DIR" && "${RUN_TB[@]}" --max-stack-alloc=512 --ieee-asserts=disable \
            --stop-time="${sim_time}ns" > /dev/null 2>&1) || true
        verdict=TIMEOUT
        if [ -f "$SIM_DIR/test_default.res" ]; then
            verdict=$(cat "$SIM_DIR/test_default.res")
            [ "$verdict" = PASSED ] || [ "$verdict" = TIMEOUT ] || verdict=FAILED
        fi
        cp -f "$SIM_DIR"/test_default.{res,test} "$SIM_DIR/$test/" 2> /dev/null || true
    else
        verdict="COMPILE ERROR"
    fi

    case $verdict in
        PASSED)  PASSED=$((PASSED + 1));   colour=32 ;;
        TIMEOUT) TIMEOUT=$((TIMEOUT + 1)); colour=33 ;;
        *)       FAILED=$((FAILED + 1));   colour=31 ;;
    esac
    printf "  %-25s \033[%sm%s\033[0m\n" "$test" "$colour" "$verdict"
    [ "$verdict" = PASSED ] || FAILURES+="  $test: $verdict"$'\n'
done

echo
printf "  Total: %d   \033[32mPassed: %d\033[0m   \033[31mFailed: %d\033[0m   \033[33mTimeout: %d\033[0m\n" \
    ${#TESTS[@]} $PASSED $FAILED $TIMEOUT
if [ -n "$FAILURES" ]; then
    echo
    echo "Failures:"
    echo "$FAILURES"
fi
[ $PASSED -eq ${#TESTS[@]} ]
