#!/bin/bash
# =============================================================================
# scripts/mutation/run_mutants.sh -- mutation testing: how good are the tests?
#
# Mutation testing grades the TESTS, not the design. A "mutant" is the design
# with ONE small, realistic bug injected: ADD computes SUB, a condition is
# dropped, a compare is off by one... The whole test suite runs on each mutant.
# If at least one test fails, the mutant is KILLED: the tests notice that bug.
# If every test still passes, it SURVIVED: the suite cannot tell this buggy
# design from the real one, so some behaviour is never checked (unless the
# change is "equivalent", i.e. no program can observe it). Score = killed /
# (killed + survived). Each survivor asks for a new test that fails on it.
# The mutants, with the exact edit each one makes, are listed in
# scripts/mutation/mutate.py (python3 scripts/mutation/mutate.py --table).
#
# Usage:
#   bash scripts/mutation/run_mutants.sh [-j N] [-k] [-n] [ID ...]
#     (no ID)  ORIG, then every mutant of the table
#     ID ...   ORIG, then only these mutants (ORIG = the unmodified design)
#     -j N     run N mutants at a time (default 1); one run = one full suite
#     -k       keep the work directory (copies, logs) and print its path
#     -n       no baseline: skip ORIG (faster, but see below)
#   ORIG must pass every test: it runs first, alone, and the campaign stops if
#   it fails. Without that baseline a test that fails on the real design would
#   "kill" every mutant, so -n is only for re-running mutants right after a
#   campaign that checked ORIG.
#   Each mutant runs in its own temporary copy of the repository with its own
#   CEP_TMP_DIR: runs never share files and your checkout is never modified.
#   Its suite is the autotest suite (scripts/run_autotest.sh) or, for logic the
#   autotest bench does not contain, unit benches (scripts/run_unit_tests.sh).
#
# Output: one line per mutant, as each one finishes, then the score:
#   M01   KILLED      add(FAILED) sub(FAILED) ... | ADD computes SUB
#   M99   SURVIVED    all 79 tests pass           | <what the mutant changes>
#   M98   NOT_APPLIED <why>   (the code moved: update the regex in mutate.py)
#   M97   BUILD_ERROR <why>   (the mutant, or a test program, does not build)
# Exit status: 0 = every mutant killed, 1 = at least one survived,
#              2 = setup problem (ORIG fails, NOT_APPLIED, BUILD_ERROR, usage).
# Needs bash (3.2 is fine), python3, rsync and the normal GHDL/RISC-V flow.
# =============================================================================

usage() {
    cat <<'EOF_USAGE'
usage: bash scripts/mutation/run_mutants.sh [-j N] [-k] [-n] [ID ...]
  (no ID)  ORIG, then every mutant of scripts/mutation/mutate.py
  ID ...   ORIG, then only these mutants (ORIG = the unmodified design)
  -j N     run N mutants at a time (default 1)
  -k       keep the work directory (copies, logs) and print its path
  -n       skip the ORIG baseline (a failing design would kill every mutant)
List of mutants: python3 scripts/mutation/mutate.py --table
EOF_USAGE
}

cd "$(dirname "$0")/../.." || exit 2         # repository root
ROOT=$(pwd)
MUT="$ROOT/scripts/mutation/mutate.py"

JOBS=1
KEEP=0
NO_ORIG=0
while getopts "j:knh" opt; do
    case $opt in
        j) JOBS=$OPTARG ;;
        k) KEEP=1 ;;
        n) NO_ORIG=1 ;;
        h) usage; exit 0 ;;
        *) usage; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
case "$JOBS" in
    ''|*[!0-9]*) echo "error: -j needs a positive number" >&2; exit 2 ;;
esac
JOBS=$((10#$JOBS))
if [ "$JOBS" -lt 1 ]; then echo "error: -j needs a positive number" >&2; exit 2; fi

for tool in python3 rsync "${GHDL:-ghdl}" make; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "error: '$tool' not found (needed to run the mutants)" >&2
        exit 2
    fi
done

# ── Mutant list ─────────────────────────────────────────────────────────────
if [ $# -eq 0 ]; then
    IDS="$(python3 "$MUT" --list)" || exit 2     # ORIG is added below unless -n
else
    IDS="$*"
fi
RUN_ORIG=0
MUTANTS=""
ALL_SUITES=""
for id in $IDS; do
    if [ "$id" = ORIG ]; then
        RUN_ORIG=1
        continue
    fi
    case " $MUTANTS " in *" $id "*) continue ;; esac     # listed twice
    if ! s=$(python3 "$MUT" --suite "$id"); then
        echo "error: unknown mutant '$id' (list: python3 scripts/mutation/mutate.py --table)" >&2
        exit 2
    fi
    MUTANTS="$MUTANTS $id"
    for w in $s; do
        case " $ALL_SUITES " in *" $w "*) ;; *) ALL_SUITES="$ALL_SUITES $w" ;; esac
    done
done
# The baseline always runs, unless -n: KILLED only means something if the
# unmodified design passes the same suites.
if [ "$NO_ORIG" -eq 0 ]; then
    RUN_ORIG=1
fi
# ORIG alone checks every suite of the table; otherwise the suites in use
if [ -z "$ALL_SUITES" ]; then
    for id in $(python3 "$MUT" --list); do
        for w in $(python3 "$MUT" --suite "$id"); do
            case " $ALL_SUITES " in *" $w "*) ;; *) ALL_SUITES="$ALL_SUITES $w" ;; esac
        done
    done
fi

# ── Work directory, removed on exit (unless -k) ─────────────────────────────
WORK=$(mktemp -d "${TMPDIR:-/tmp}/cep_mutants.XXXXXX") || exit 2
cleanup() {
    if [ "$KEEP" -eq 1 ]; then
        echo "Work directory kept: $WORK"
    else
        rm -rf "$WORK" 2>/dev/null || { sleep 2; rm -rf "$WORK"; }
    fi
}
descendants() {          # every process below pid $1 (pgrep: macOS and Linux)
    local c
    for c in $(pgrep -P "$1" 2>/dev/null); do
        echo "$c"
        descendants "$c"
    done
}
on_signal() {            # Ctrl-C / kill: stop the jobs, then the EXIT trap cleans up
    local p pids=""
    trap - INT TERM
    echo ""
    echo "Interrupted: stopping the running mutants..."
    for p in $(jobs -p); do pids="$pids $p $(descendants "$p")"; done
    # shellcheck disable=SC2086
    [ -n "$pids" ] && kill $pids 2>/dev/null
    wait 2>/dev/null        # (no "Terminated" notice for each job)
    exit 2
}
trap cleanup EXIT
trap on_signal INT TERM

ESC=$(printf '\033')
EXCLUDES=(--exclude=.git --exclude=/ghdl_work --exclude=/.CEPcache --exclude=/sim
          --exclude=/tb_autotest --exclude=/tb_video_dump --exclude=/test08
          --exclude='e~*' --exclude='*.o' --exclude='*.cf' --exclude='*.vcd'
          --exclude='*.ghw')

# run_suite <dir> <suite words> <log prefix>: run the suites in the copy <dir>
# and leave one result per test/bench in <log prefix>.res, as lines
# "<name> PASS|KILL|BUILD <status>".
run_suite() {
    local dir=$1 suites=$2 log=$3 benches="" w child
    : > "$log.res"
    for w in $suites; do
        if [ "$w" = autotest ]; then
            # own TMPDIR: the runner's temporary files stay inside this copy
            mkdir -p "$dir/tmp"
            (cd "$dir/repo" && CEP_TMP_DIR="$dir/cache/.CEPcache" TMPDIR="$dir/tmp" \
                bash scripts/run_autotest.sh) > "$log.autotest.log" 2>&1 &
            child=$!
            wait "$child"
            sed "s/${ESC}\[[0-9;]*m//g" "$log.autotest.log" | awk '
                $1 ~ /:$/ { next }                    # the "Failures:" list
                $2 == "PASSED"                 { print $1, "PASS", $2 }
                $2 == "FAILED" || $2 == "TIMEOUT" { print $1, "KILL", $2 }
                $2 == "COMPILE" && $3 == "ERROR" { print $1, "BUILD", "COMPILE_ERROR" }
            ' >> "$log.res"
        else
            benches="$benches $w"
        fi
    done
    if [ -n "$benches" ]; then
        # own UNIT_WORK_DIR too: one exported by the user would be shared
        # shellcheck disable=SC2086
        (cd "$dir/repo" && UNIT_WORK_DIR="$dir/repo/ghdl_work/unit" \
            bash scripts/run_unit_tests.sh $benches) > "$log.unit.log" 2>&1 &
        child=$!
        wait "$child"
        sed "s/${ESC}\[[0-9;]*m//g" "$log.unit.log" | awk '
            $2 == "PASS" { print $1, "PASS", "PASS" }
            $2 == "FAIL" && /(analysis|elaboration) failed/ { print $1, "BUILD", "BUILD_FAILED" }
            $2 == "FAIL" && !/(analysis|elaboration) failed/ { print $1, "KILL", "FAIL" }
        ' >> "$log.res"
    fi
}

# run_one <id>: copy, mutate, run, classify; writes $WORK/<id>.line and
# $WORK/<id>.status (OK, FAILED, KILLED, SURVIVED, NOT_APPLIED, BUILD_ERROR)
run_one() {
    local id=$1 d="$WORK/$1" desc suites status detail t0 t1 npass nkill nbuild
    mkdir -p "$d"
    t0=$(date +%s)
    rsync -a "${EXCLUDES[@]}" "$ROOT/" "$d/repo/"
    if [ "$id" = ORIG ]; then
        desc="unmodified design"
        suites=$ALL_SUITES
    else
        suites=$(python3 "$MUT" --suite "$id")
        if ! desc=$(python3 "$MUT" "$id" "$d/repo" 2>&1); then
            printf '%-5s %-11s %s\n' "$id" NOT_APPLIED "$desc" > "$d.line"
            echo NOT_APPLIED > "$d.status"
            [ "$KEEP" -eq 1 ] || rm -rf "$d"
            cat "$d.line"
            return
        fi
    fi
    run_suite "$d" "$suites" "$d/run"
    t1=$(date +%s)
    npass=$(awk '$2 == "PASS"' "$d/run.res" | wc -l | tr -d ' ')
    nkill=$(awk '$2 == "KILL"' "$d/run.res" | wc -l | tr -d ' ')
    nbuild=$(awk '$2 == "BUILD"' "$d/run.res" | wc -l | tr -d ' ')
    if [ "$nkill" -gt 0 ]; then
        detail=$(awk '$2 == "KILL" { n++; if (n <= 4) printf "%s(%s) ", $1, $3 }
                      END { if (n > 4) printf "(+%d more)", n - 4 }' "$d/run.res" | sed 's/ *$//')
        if [ "$id" = ORIG ]; then status=FAILED; else status=KILLED; fi
    elif [ "$nbuild" -gt 0 ] || [ "$npass" -eq 0 ]; then
        status=BUILD_ERROR
        detail="no test result for: $suites (see the log with -k)"
        [ "$nbuild" -gt 0 ] && detail=$(awk '$2 == "BUILD" { printf "%s(%s) ", $1, $3 }' "$d/run.res" | sed 's/ *$//')
    else
        if [ "$id" = ORIG ]; then status=OK; else status=SURVIVED; fi
        detail="all $npass tests pass"
    fi
    printf '%-5s %-11s %s | %s (%ss)\n' "$id" "$status" "$detail" "$desc" $((t1 - t0)) > "$d.line"
    echo "$status" > "$d.status"
    [ "$KEEP" -eq 1 ] || rm -rf "$d"
    cat "$d.line"
}

# ── Run ─────────────────────────────────────────────────────────────────────
n_mut=$(echo $MUTANTS | wc -w | tr -d ' ')
echo "=== Mutation testing: $n_mut mutant(s)$( [ $RUN_ORIG -eq 1 ] && echo ' + ORIG'), $JOBS at a time ==="
echo "    suites:$ALL_SUITES"
echo ""

if [ $RUN_ORIG -eq 1 ]; then
    run_one ORIG &          # in the background, so that Ctrl-C can stop it
    wait $!
    if [ "$(cat "$WORK/ORIG.status" 2>/dev/null)" != OK ]; then
        echo ""
        echo "ORIG (the unmodified design) does not pass its own tests: every mutant"
        echo "would look killed. Fix the design or the tests first; nothing else was run."
        exit 2
    fi
fi

for id in $MUTANTS; do
    while [ "$(jobs -pr | wc -l | tr -d ' ')" -ge "$JOBS" ]; do
        sleep 1
    done
    run_one "$id" &
done
wait

# ── Score ───────────────────────────────────────────────────────────────────
killed=0; survived=0; problems=0
SURV_LIST=""; PROB_LIST=""
for id in $MUTANTS; do
    st=$(cat "$WORK/$id.status" 2>/dev/null || echo BUILD_ERROR)
    case $st in
        KILLED)   killed=$((killed + 1)) ;;
        SURVIVED) survived=$((survived + 1)); SURV_LIST="$SURV_LIST $id" ;;
        *)        problems=$((problems + 1)); PROB_LIST="$PROB_LIST $id($st)" ;;
    esac
done
scored=$((killed + survived))
echo ""
echo "==========================================="
if [ "$scored" -gt 0 ]; then
    echo "  Mutation score: $killed / $scored killed ($(awk "BEGIN { printf \"%.1f\", 100 * $killed / $scored }")%)"
else
    echo "  Mutation score: no mutant was run to completion"
fi
[ -n "$SURV_LIST" ] && echo "  Survived:$SURV_LIST"
[ -n "$PROB_LIST" ] && echo "  Not scored:$PROB_LIST"
echo "==========================================="

if [ "$problems" -gt 0 ]; then exit 2; fi
if [ "$survived" -gt 0 ]; then exit 1; fi
exit 0
