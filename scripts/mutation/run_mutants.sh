#!/bin/bash
# Mutation testing: grade the tests, not the design. A mutant is the design with one
# small, realistic bug injected (table: mutate.py). The test suite runs on each one,
# in its own copy of the repository. If a test fails, the mutant is KILLED; if all
# pass, it SURVIVED: no test checks what it changes. A survivor asks for a new test,
# unless no program can observe the change. Score = killed / (killed + survived).
#
# The suite is the autotests or, for logic their bench does not contain, unit
# benches. NOT_APPLIED: the VHDL has changed, update the mutant's regex.
#
# Exit status: 0 every mutant killed, 1 at least one survived, 2 setup problem
# (ORIG fails, NOT_APPLIED, BUILD_ERROR, usage).

usage() {
    cat <<'EOF'
usage: bash scripts/mutation/run_mutants.sh [-j N] [-k] [-n] [ID ...]
  (no ID)  every mutant of scripts/mutation/mutate.py
  ID ...   only these mutants
  -j N     run N mutants at a time (default 1)
  -k       keep the work directory (copies, logs) and print its path
  -n       skip the baseline: by default ORIG, the unmodified design, runs first and
           must pass, because a test that fails on it would kill every mutant
List of mutants: python3 scripts/mutation/mutate.py --table
EOF
}

cd "$(dirname "$0")/../.." || exit 2
ROOT=$(pwd)
MUT="$ROOT/scripts/mutation/mutate.py"

JOBS=1
KEEP=0
RUN_ORIG=1
while getopts "j:knh" opt; do
    case $opt in
        j) JOBS=$OPTARG ;;
        k) KEEP=1 ;;
        n) RUN_ORIG=0 ;;
        h) usage; exit 0 ;;
        *) usage; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
if ! [ "$JOBS" -ge 1 ] 2> /dev/null; then
    echo "error: -j needs a positive number" >&2
    exit 2
fi

for tool in python3 rsync "${GHDL:-ghdl}" make; do
    if ! command -v "$tool" > /dev/null; then
        echo "error: '$tool' not found (needed to run the mutants)" >&2
        exit 2
    fi
done

ALL_IDS=$(python3 "$MUT" --list) || exit 2
MUTANTS=""
for id in ${*:-$ALL_IDS}; do
    case " $MUTANTS " in *" $id "*) continue ;; esac     # listed twice
    if [ "$id" = ORIG ]; then
        RUN_ORIG=1
    elif [[ $'\n'$ALL_IDS$'\n' == *$'\n'"$id"$'\n'* ]]; then
        MUTANTS="$MUTANTS $id"
    else
        echo "error: unknown mutant '$id' (list: python3 scripts/mutation/mutate.py --table)" >&2
        exit 2
    fi
done
# ORIG must pass the suites of the chosen mutants; all of them if it runs alone
ALL_SUITES=""
for id in ${MUTANTS:-$ALL_IDS}; do
    for w in $(python3 "$MUT" --suite "$id"); do
        case " $ALL_SUITES " in *" $w "*) ;; *) ALL_SUITES="$ALL_SUITES $w" ;; esac
    done
done

WORK=$(mktemp -d "${TMPDIR:-/tmp}/cep_mutants.XXXXXX") || exit 2
cleanup() {
    if [ "$KEEP" -eq 1 ]; then
        echo "Work directory kept: $WORK"
    else
        # a killed job may still be writing: try twice
        rm -rf "$WORK" 2> /dev/null || { sleep 2; rm -rf "$WORK"; }
    fi
}
descendants() {          # every process below pid $1
    local c
    for c in $(pgrep -P "$1"); do
        echo "$c"
        descendants "$c"
    done
}
on_signal() {            # stop the running jobs; the EXIT trap cleans up
    local p pids=""
    trap - INT TERM
    echo
    echo "Interrupted: stopping the running mutants..."
    for p in $(jobs -p); do pids="$pids $p $(descendants "$p")"; done
    [ -n "$pids" ] && kill $pids 2> /dev/null
    wait 2> /dev/null        # (no "Terminated" notice for each job)
    exit 2
}
trap cleanup EXIT
trap on_signal INT TERM

EXCLUDES=(--exclude=.git --exclude=/.venv --exclude=/ghdl_work --exclude=/.CEPcache --exclude=/sim
          --exclude=/tb_autotest --exclude=/tb_video_dump --exclude=/test08
          --exclude='e~*' --exclude='*.o' --exclude='*.cf' --exclude='*.vcd'
          --exclude='*.ghw')

# run_suite <dir> <suite words> <log prefix>: run the suites in the copy <dir>
# and leave one result per test/bench in <log prefix>.res, as lines
# "<name> PASS|KILL|BUILD <status>".
run_suite() {
    local dir=$1 suites=$2 log=$3 benches="" w esc=$'\033'
    : > "$log.res"
    for w in $suites; do
        if [ "$w" = autotest ]; then
            (cd "$dir/repo" && CEP_TMP_DIR="$dir/cache/.CEPcache" \
                bash scripts/run_autotest.sh) > "$log.autotest.log" 2>&1
            sed "s/${esc}\[[0-9;]*m//g" "$log.autotest.log" | awk '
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
        (cd "$dir/repo" && bash scripts/run_unit_tests.sh $benches) > "$log.unit.log" 2>&1
        awk '
            $2 == "PASS" { print $1, "PASS", "PASS" }
            $2 == "FAIL" && /(analysis|elaboration) failed/ { print $1, "BUILD", "BUILD_FAILED" }
            $2 == "FAIL" && !/(analysis|elaboration) failed/ { print $1, "KILL", "FAIL" }
        ' "$log.unit.log" >> "$log.res"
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
    npass=$(grep -c ' PASS ' "$d/run.res")
    nkill=$(grep -c ' KILL ' "$d/run.res")
    nbuild=$(grep -c ' BUILD ' "$d/run.res")
    if [ "$nkill" -gt 0 ]; then
        detail=$(awk '$2 == "KILL" { n++; if (n <= 4) printf "%s(%s) ", $1, $3 }
                      END { if (n > 4) printf "(+%d more)", n - 4 }' "$d/run.res" | sed 's/ *$//')
        if [ "$id" = ORIG ]; then status=FAILED; else status=KILLED; fi
    elif [ "$nbuild" -gt 0 ]; then
        status=BUILD_ERROR
        detail=$(awk '$2 == "BUILD" { printf "%s(%s) ", $1, $3 }' "$d/run.res" | sed 's/ *$//')
    elif [ "$npass" -eq 0 ]; then
        status=BUILD_ERROR
        detail="no test result for: $suites (see the log with -k)"
    else
        if [ "$id" = ORIG ]; then status=OK; else status=SURVIVED; fi
        detail="all $npass tests pass"
    fi
    printf '%-5s %-11s %s | %s (%ss)\n' "$id" "$status" "$detail" "$desc" $((t1 - t0)) > "$d.line"
    echo "$status" > "$d.status"
    [ "$KEEP" -eq 1 ] || rm -rf "$d"
    cat "$d.line"
}

n_mut=$(wc -w <<< "$MUTANTS" | tr -d ' ')
echo "=== Mutation testing: $n_mut mutant(s)$( [ $RUN_ORIG -eq 1 ] && echo ' + ORIG'), $JOBS at a time ==="
echo "    suites:$ALL_SUITES"
echo

if [ $RUN_ORIG -eq 1 ]; then
    run_one ORIG &          # in the background, so that Ctrl-C can stop it
    wait $!
    if [ "$(cat "$WORK/ORIG.status" 2> /dev/null)" != OK ]; then
        echo
        echo "ORIG (the unmodified design) does not pass its own tests: every mutant"
        echo "would look killed. Fix the design or the tests first; nothing else was run."
        exit 2
    fi
fi

for id in $MUTANTS; do
    while [ "$(jobs -pr | wc -l)" -ge "$JOBS" ]; do
        sleep 1
    done
    run_one "$id" &
done
wait

killed=0; survived=0; problems=0
SURV_LIST=""; PROB_LIST=""
for id in $MUTANTS; do
    st=$(cat "$WORK/$id.status" 2> /dev/null || echo BUILD_ERROR)
    case $st in
        KILLED)   killed=$((killed + 1)) ;;
        SURVIVED) survived=$((survived + 1)); SURV_LIST="$SURV_LIST $id" ;;
        *)        problems=$((problems + 1)); PROB_LIST="$PROB_LIST $id($st)" ;;
    esac
done
scored=$((killed + survived))
echo
if [ "$scored" -gt 0 ]; then
    echo "  Mutation score: $killed / $scored killed ($(awk "BEGIN { printf \"%.1f\", 100 * $killed / $scored }")%)"
else
    echo "  Mutation score: no mutant was run to completion"
fi
[ -n "$SURV_LIST" ] && echo "  Survived:$SURV_LIST"
[ -n "$PROB_LIST" ] && echo "  Not scored:$PROB_LIST"

if [ "$problems" -gt 0 ]; then exit 2; fi
if [ "$survived" -gt 0 ]; then exit 1; fi
exit 0
