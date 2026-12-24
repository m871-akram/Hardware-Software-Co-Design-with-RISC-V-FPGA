#!/bin/bash
# Build the autotests and run them on the CPU with GHDL (no Vivado needed).
#
#   bash scripts/run_autotest.sh        the tests of both tag lists, then redraw badges/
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

# badge <file> <label> <text> <colour>: draw badges/<file>.svg
badge() {
    # wider letters on the left, where the names are in capitals
    local left=$((${#2} * 8 + 10)) right=$((${#3} * 7 + 10))
    local width=$((left + right)) x1=$((left / 2)) x2=$((left + right / 2))
    cat > "badges/$1.svg" << SVG
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="$width" height="20">
  <linearGradient id="s" x2="0" y2="100%">
    <stop offset="0" stop-color="#bbb" stop-opacity=".1"/>
    <stop offset="1" stop-opacity=".1"/>
  </linearGradient>
  <clipPath id="r"><rect width="$width" height="20" rx="3" fill="#fff"/></clipPath>
  <g clip-path="url(#r)">
    <rect width="$left" height="20" fill="#555"/>
    <rect x="$left" width="$right" height="20" fill="$4"/>
    <rect width="$width" height="20" fill="url(#s)"/>
  </g>
  <g fill="#fff" text-anchor="middle" font-family="DejaVu Sans,Verdana,Geneva,sans-serif" font-size="11">
    <text x="$x1" y="15" fill="#010101" fill-opacity=".3">$2</text>
    <text x="$x1" y="14">$2</text>
    <text x="$x2" y="15" fill="#010101" fill-opacity=".3">$3</text>
    <text x="$x2" y="14">$3</text>
  </g>
</svg>
SVG
}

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
VERDICTS=()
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
    VERDICTS+=("$verdict")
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

# Drawn at the end of a full run only, for the tests whose badge the README shows
if [ -z "$1$TAG_LISTS" ]; then
    mkdir -p badges
    for i in "${!TESTS[@]}"; do
        name=$(tr '[:lower:]' '[:upper:]' <<< "${TESTS[i]}")
        grep -q "(badges/$name.svg)" README.md || continue
        case ${VERDICTS[i]} in
            PASSED)  badge "$name" "$name" passing "#4c1" ;;
            TIMEOUT) badge "$name" "$name" timeout "#e09820" ;;
            *)       badge "$name" "$name" failing "#e05d44" ;;
        esac
    done
    badge timestamp tested "$(date "+%Y-%m-%d %H:%M")" "#007ec6"
fi
[ $PASSED -eq ${#TESTS[@]} ]
