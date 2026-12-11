#!/usr/bin/env bash
# run-parallel.test.sh - tests/run.sh runs its suites several at a time (2026-12-11, US-229).
# The full run was 198 suites one after another, 5-8 minutes on a 10-core Mac. Now they run
# CC_TEST_JOBS at a time, each suite's output printed whole, in the list's order, with its time;
# a suite listed with S1 runs alone, after the rest. Drives the REAL runner over a temp tests/ dir
# whose suite list is a few throwaway suites (sleepers, a failure, one that must run alone).

. "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
STUB="$TMP/tests"
mkdir -p "$STUB" "$TMP/marks"
RUN="$ROOT/tests/run.sh"
grep -q '^# ---- cc-run-suites ----$' "$RUN" && got=yes || got=no
assert_eq "run.sh marks where its suite list starts" "yes" "$got"
[ "$got" = yes ] || finish

# the runner with this list in place of the real one: everything up to the S/S1 definitions, the
# fake suites, then the scheduler from "# ---- run them ----" on
stub() { # <list file>
  { awk '/^S "/ { exit } { print }' "$RUN"
    cat "$1"
    awk 'f { print } /^# ---- run them ----$/ { f = 1; print }' "$RUN"; } > "$STUB/run.sh"
  cp "$ROOT/tests/hermetic-env.sh" "$STUB/hermetic-env.sh"
}
M="$TMP/marks"
cat > "$TMP/list" <<EOF
S "== one ==" 'touch "$M/run.one"; sleep 1; echo "-- one: 1 run, 0 failed --"; rm -f "$M/run.one"'
S "== two ==" 'touch "$M/run.two"; sleep 1; echo "-- two: 1 run, 0 failed --"; rm -f "$M/run.two"'
S "== three ==" 'touch "$M/run.three"; sleep 1; echo "FAIL - three broke"; rm -f "$M/run.three"; exit 1'
S1 "== alone ==" 'n=\$(ls "$M" | grep -c "^run\\."); echo "others running: \$n"; [ "\$n" -eq 0 ]'
S "== four ==" 'echo "-- four: 2 run, 0 failed --"'
EOF
stub "$TMP/list"

t0=$SECONDS
out="$(CC_TEST_JOBS=3 bash "$STUB/run.sh" 2>&1)"; rc=$?
el=$(( SECONDS - t0 ))
assert_eq "a failing suite fails the run" "1" "$rc"
assert_eq "three 1s suites, three at a time, finish together (${el}s, not 3+)" "yes" "$([ "$el" -le 2 ] && echo yes || echo no)"
assert_eq "each suite prints under its header, in the list's order" "== one ==|== two ==|== three ==|== alone ==|== four ==" \
  "$(printf '%s\n' "$out" | grep '^== .* ==$' | paste -sd'|' -)"
assert_eq "...whole: its own lines right under its header" "-- two: 1 run, 0 failed --" \
  "$(printf '%s\n' "$out" | awk '/^== two ==$/ { getline; print; exit }')"
assert_eq "...each with how long it took" "5" "$(printf '%s\n' "$out" | grep -c '^   ⏱ [0-9]*s$')"
assert_eq "the suite marked S1 ran with no other suite running" "others running: 0" \
  "$(printf '%s\n' "$out" | grep '^others running:')"
assert_eq "the end says some failed" "❌ SOME TESTS FAILED" "$(printf '%s\n' "$out" | grep -x '❌ SOME TESTS FAILED')"
assert_eq "...and names the suite that did" "   ❌ == three ==" "$(printf '%s\n' "$out" | grep -x '   ❌ == three ==')"
assert_eq "...and lists the slowest suites" "yes" "$(printf '%s\n' "$out" | grep -q '^⏱ 5 suites in [0-9]*s, 3 at a time' && echo yes || echo no)"

# one at a time, as before
cat > "$TMP/list" <<EOF
S "== a ==" 'sleep 1; echo "-- a: 1 run, 0 failed --"'
S "== b ==" 'sleep 1; echo "-- b: 1 run, 0 failed --"'
EOF
stub "$TMP/list"
t0=$SECONDS
out="$(CC_TEST_JOBS=1 bash "$STUB/run.sh" 2>&1)"; rc=$?
el=$(( SECONDS - t0 ))
assert_eq "CC_TEST_JOBS=1 runs them one after another (${el}s)" "yes" "$([ "$el" -ge 2 ] && echo yes || echo no)"
assert_eq "...and an all-green run says so" "0 ✅ ALL GREEN" "$rc $(printf '%s\n' "$out" | tail -n 1)"

# the real list: every suite is an S or S1 line, nothing runs outside the scheduler
assert_eq "the real run.sh runs no suite outside its list" "0" \
  "$(awk '/^# ---- cc-run-suites ----$/ { f = 1 } f && /^(bash|lua|node|HOME=)/' "$RUN" | wc -l | tr -d ' ')"
assert_eq "...and lists at least as many suites as before (198)" "yes" \
  "$([ "$(grep -cE '^S1? "' "$RUN")" -ge 198 ] && echo yes || echo no)"

finish
