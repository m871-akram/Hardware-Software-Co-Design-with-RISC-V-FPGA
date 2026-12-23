#!/bin/bash
# =============================================================================
# scripts/run_autotest.sh
# Run all RV32I instruction autotests using GHDL (no Vivado required).
# Generates SVG badges in badges/ reflecting each test result.
#
# Usage:
#   bash scripts/run_autotest.sh          # run the tests of program/sequence_tag
#                                         # and program/sequence_tag_local
#   bash scripts/run_autotest.sh add      # run single test (badges untouched)
#   TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh
#                                         # only the course's list (badges
#                                         # untouched)
#
# The cache location comes from config/directory.mk. To run two checkouts side
# by side, give each its own cache: export CEP_TMP_DIR=/some/dir/.CEPcache
# (a folder used only for that: 'make clean' deletes the build's folders in it,
# then the folder itself if nothing else is left).
# =============================================================================
set -e

GHDL=${GHDL:-ghdl}
STD="--std=08"
WD=$(pwd)/ghdl_work
PROJECT_ROOT=$(pwd)
# Ask make for the cache path so the script and the makefiles always agree
# (directory.mk picks /scratch on school machines, /tmp elsewhere).
TMP_DIR="$(make -s --no-print-directory print-TMP_DIR)"
if [ -z "$TMP_DIR" ]; then
    echo "ERROR: could not read TMP_DIR from make"
    exit 1
fi
SIM_DIR="$TMP_DIR/sim"
BADGES_DIR="$PROJECT_ROOT/badges"
RESULTS_TMP=$(mktemp "${TMPDIR:-/tmp}/autotest_results.XXXXXX")
# removed on any exit, including Ctrl-C or a kill from scripts/mutation/
trap 'rm -f "$RESULTS_TMP"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
PASSED=0
FAILED=0
TIMEOUT=0
TOTAL=0
ERRORS=""

# ── SVG badge generator ────────────────────────────────────────────────────
generate_badge() {
    local label="$1"   # e.g. "ADD"
    local status="$2"  # "passing" | "failing" | "timeout"
    local outfile="$3"

    local color
    case "$status" in
        passing) color="#4c1" ;;
        failing) color="#e05d44" ;;
        timeout) color="#e09820" ;;
        *)       color="#9f9f9f" ;;
    esac

    local lw=$(( ${#label} * 7 + 10 ))
    local rw=$(( ${#status} * 7 + 10 ))
    local tw=$(( lw + rw ))
    local lm=$(( lw / 2 ))
    local rm=$(( lw + rw / 2 ))

    mkdir -p "$(dirname "$outfile")"
    cat > "$outfile" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${tw}" height="20">
  <linearGradient id="s" x2="0" y2="100%">
    <stop offset="0" stop-color="#bbb" stop-opacity=".1"/>
    <stop offset="1" stop-opacity=".1"/>
  </linearGradient>
  <clipPath id="r"><rect width="${tw}" height="20" rx="3" fill="#fff"/></clipPath>
  <g clip-path="url(#r)">
    <rect width="${lw}" height="20" fill="#555"/>
    <rect x="${lw}" width="${rw}" height="20" fill="${color}"/>
    <rect width="${tw}" height="20" fill="url(#s)"/>
  </g>
  <g fill="#fff" text-anchor="middle" font-family="DejaVu Sans,Verdana,Geneva,sans-serif" font-size="11">
    <text x="${lm}" y="15" fill="#010101" fill-opacity=".3">${label}</text>
    <text x="${lm}" y="14">${label}</text>
    <text x="${rm}" y="15" fill="#010101" fill-opacity=".3">${status}</text>
    <text x="${rm}" y="14">${status}</text>
  </g>
</svg>
SVG
}

generate_timestamp_badge() {
    local ts
    ts=$(date "+%Y-%m-%d %H:%M")
    local label="tested"
    local lw=$(( ${#label} * 7 + 10 ))
    local rw=$(( ${#ts} * 7 + 10 ))
    local tw=$(( lw + rw ))
    local lm=$(( lw / 2 ))
    local rm=$(( lw + rw / 2 ))

    mkdir -p "$BADGES_DIR"
    cat > "$BADGES_DIR/timestamp.svg" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${tw}" height="20">
  <linearGradient id="s" x2="0" y2="100%">
    <stop offset="0" stop-color="#bbb" stop-opacity=".1"/>
    <stop offset="1" stop-opacity=".1"/>
  </linearGradient>
  <clipPath id="r"><rect width="${tw}" height="20" rx="3" fill="#fff"/></clipPath>
  <g clip-path="url(#r)">
    <rect width="${lw}" height="20" fill="#555"/>
    <rect x="${lw}" width="${rw}" height="20" fill="#007ec6"/>
    <rect width="${tw}" height="20" fill="url(#s)"/>
  </g>
  <g fill="#fff" text-anchor="middle" font-family="DejaVu Sans,Verdana,Geneva,sans-serif" font-size="11">
    <text x="${lm}" y="15" fill="#010101" fill-opacity=".3">${label}</text>
    <text x="${lm}" y="14">${label}</text>
    <text x="${rm}" y="15" fill="#010101" fill-opacity=".3">${ts}</text>
    <text x="${rm}" y="14">${ts}</text>
  </g>
</svg>
SVG
}

# ── Step 0: Verify prerequisites ──────────────────────────────────────────
if ! command -v "$GHDL" &>/dev/null; then
    echo "ERROR: ghdl not found. Install with: brew install ghdl"
    exit 1
fi

# ── Step 1: Compile VHDL design (once) ────────────────────────────────────
echo "=== Compiling VHDL design ==="
mkdir -p "$WD/unisim" "$WD/xpm" "$WD/work"

"$GHDL" -a $STD --work=unisim --workdir="$WD/unisim" vhd/sim/unisim_mock.vhd
"$GHDL" -a $STD --work=xpm    --workdir="$WD/xpm"    vhd/sim/xpm_mock.vhd

WFLAGS="$STD --work=work --workdir=$WD/work -P$WD/unisim -P$WD/xpm"

"$GHDL" -a $WFLAGS vhd/PKG.vhd
"$GHDL" -a $WFLAGS vhd/bench/txt_util.vhd
"$GHDL" -a $WFLAGS vhd/CPU_PO.vhd
"$GHDL" -a $WFLAGS vhd/CPU_CSR.vhd
"$GHDL" -a $WFLAGS vhd/CPU_CND.vhd
"$GHDL" -a $WFLAGS vhd/CPU_PC.vhd
"$GHDL" -a $WFLAGS vhd/CPU.vhd
"$GHDL" -a $WFLAGS vhd/RAM32.vhd
"$GHDL" -a $WFLAGS vhd/IP_ITPush.vhd
"$GHDL" -a $WFLAGS vhd/IP_PLIC.vhd
"$GHDL" -a $WFLAGS vhd/IP_CLINT.vhd
"$GHDL" -a $WFLAGS vhd/PROC_bus.vhd
"$GHDL" -a $WFLAGS vhd/bench/tb_autotest.vhd

# GCC/LLVM backends write an executable ./tb_autotest; the mcode backend
# (common on Linux x86) writes none and runs the design with "ghdl -r".
rm -f "$PROJECT_ROOT/tb_autotest"
"$GHDL" -e $STD --work=work --workdir="$WD/work" \
    -P"$WD/unisim" -P"$WD/xpm" tb_autotest
if [ -x "$PROJECT_ROOT/tb_autotest" ]; then
    RUN_TB=("$PROJECT_ROOT/tb_autotest")
else
    RUN_TB=("$GHDL" -r $STD --work=work --workdir="$WD/work" \
            -P"$WD/unisim" -P"$WD/xpm" tb_autotest)
fi

echo ""

# ── Step 2: Build test list ───────────────────────────────────────────────
# TESTS array: "badge_name:filename" pairs
TESTS=()

if [ -n "$1" ]; then
    f="program/autotest/$1.s"
    raw_tag=""
    if [ -f "$f" ]; then
        raw_tag=$(grep -i '^\s*#.*TAG\s*=\s*' "$f" 2>/dev/null | head -1 | sed 's/.*=\s*//' | tr -d '[:space:]')
    fi
    badge=$(echo "${raw_tag:-$1}" | tr '[:lower:]' '[:upper:]')
    TESTS=("${badge}:$1")
else
    # Read the TAG line of every test once: "tag filename" per line.
    TAGMAP=""
    for f in program/autotest/*.s; do
        file_tag=$(grep -i -m1 '^\s*#.*TAG\s*=\s*' "$f" 2>/dev/null \
            | sed 's/.*=\s*//' | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
        TAGMAP="$TAGMAP$file_tag $(basename "$f" .s)
"
    done
    # program/sequence_tag: the list the course's validation tool reads.
    # program/sequence_tag_local: tests of this repo's own changes (see its header).
    for list in ${TAG_LISTS:-program/sequence_tag program/sequence_tag_local}; do
        if [ ! -f "$list" ]; then
            echo "ERROR: tag list '$list' not found" >&2
            exit 2
        fi
        while IFS= read -r tag; do
            tag=$(echo "$tag" | sed 's/#.*//;s/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -z "$tag" ] && continue
            tag_lower=$(echo "$tag" | tr '[:upper:]' '[:lower:]')
            tag_upper=$(echo "$tag" | tr '[:lower:]' '[:upper:]')
            n=0
            while read -r file_tag fname; do
                if [ -n "$fname" ] && [ "$file_tag" = "$tag_lower" ]; then
                    TESTS+=("${tag_upper}:${fname}")
                    n=$((n + 1))
                fi
            done <<< "$TAGMAP"
            # a typo in a list or in a TAG line must not drop a test silently
            if [ "$n" -eq 0 ]; then
                echo "ERROR: $list lists '$tag', but no program/autotest/*.s has the TAG $tag_lower" >&2
                exit 2
            fi
        done < "$list"
    done
fi

# A missing toolchain would turn every test into a bare COMPILE ERROR (make's
# output is hidden below): check it once and show make's explanation instead.
if ! make -s --no-print-directory -f config/compile_RISCV.mk check_toolchain; then
    exit 1
fi

echo "=== Running ${#TESTS[@]} tests ==="
echo ""

# ── Step 3: Run each test ─────────────────────────────────────────────────
for entry in "${TESTS[@]}"; do
    badge_name="${entry%%:*}"
    test="${entry##*:}"
    TOTAL=$((TOTAL + 1))

    if ! make -s compile PROG="$test" > /dev/null 2>&1; then
        printf "  %-25s \033[31mCOMPILE ERROR\033[0m\n" "$test"
        FAILED=$((FAILED + 1))
        ERRORS="$ERRORS  $test: COMPILE ERROR\n"
        echo "$badge_name failing" >> "$RESULTS_TMP"
        continue
    fi

    max_cycle=$(cat "$SIM_DIR/test_default.setup" 2>/dev/null | head -1)
    [ -z "$max_cycle" ] && max_cycle=100
    sim_time=$(( max_cycle * 20 ))
    [ "$sim_time" -lt 10000 ] && sim_time=10000

    rm -f "$SIM_DIR/test_default.res" "$SIM_DIR/test_default.test"
    cd "$SIM_DIR"
    "${RUN_TB[@]}" --max-stack-alloc=512 --ieee-asserts=disable \
        --stop-time="${sim_time}ns" > /dev/null 2>&1 || true
    cd "$PROJECT_ROOT"

    if [ -f "$SIM_DIR/test_default.res" ]; then
        result=$(cat "$SIM_DIR/test_default.res" | tr -d '[:space:]')
    else
        result="TIMEOUT"
    fi

    case "$result" in
        PASSED)
            PASSED=$((PASSED + 1))
            printf "  %-25s \033[32mPASSED\033[0m\n" "$test"
            echo "$badge_name passing" >> "$RESULTS_TMP"
            ;;
        TIMEOUT)
            TIMEOUT=$((TIMEOUT + 1))
            printf "  %-25s \033[33mTIMEOUT\033[0m\n" "$test"
            ERRORS="$ERRORS  $test: TIMEOUT\n"
            echo "$badge_name timeout" >> "$RESULTS_TMP"
            ;;
        *)
            FAILED=$((FAILED + 1))
            printf "  %-25s \033[31mFAILED\033[0m\n" "$test"
            ERRORS="$ERRORS  $test: FAILED\n"
            echo "$badge_name failing" >> "$RESULTS_TMP"
            ;;
    esac

    mkdir -p "$SIM_DIR/$test"
    cp -f "$SIM_DIR/test_default.res" "$SIM_DIR/$test/" 2>/dev/null || true
    cp -f "$SIM_DIR/test_default.test" "$SIM_DIR/$test/" 2>/dev/null || true
done

# ── Step 4: Summary ──────────────────────────────────────────────────────
echo ""
echo "==========================================="
printf "  Total: %d   " "$TOTAL"
printf "\033[32mPassed: %d\033[0m   " "$PASSED"
printf "\033[31mFailed: %d\033[0m   " "$FAILED"
printf "\033[33mTimeout: %d\033[0m\n" "$TIMEOUT"
echo "==========================================="

if [ -n "$ERRORS" ]; then
    echo ""
    echo "Failures:"
    echo -e "$ERRORS"
fi

# ── Step 5: Generate SVG badges (full runs only) ─────────────────────────
# A single-test run or a TAG_LISTS run must not rewrite the committed badges:
# they describe the whole suite, both lists. An empty TAG_LISTS is a full run.
# Only results that were really simulated get a badge.
if [ -z "$1" ] && [ -z "$TAG_LISTS" ]; then
    echo ""
    echo "=== Generating badges ==="
    mkdir -p "$BADGES_DIR"

    while IFS=' ' read -r badge_name status; do
        generate_badge "$badge_name" "$status" "$BADGES_DIR/${badge_name}.svg"
    done < "$RESULTS_TMP"

    generate_timestamp_badge
    echo "  Badges written to badges/"
fi

rm -f "$RESULTS_TMP"

[ "$FAILED" -eq 0 ] && [ "$TIMEOUT" -eq 0 ]
