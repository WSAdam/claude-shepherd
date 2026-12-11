#!/usr/bin/env bash
# run-cache.test.sh - a full run that passed on this exact code counts again (2026-12-11, US-228).
# One unit ran the same full suite up to six times on the same code: before asking to merge, in
# Shepherd's gate, after the rebase, on main after the fast-forward, in the post-merge gate, in
# make deploy (and make setup). tests/run.sh now records a green run against the code it ran on
# (the commit's tree, nothing uncommitted) in the repo's shared git dir, and a later run on that
# same code says so and runs nothing -- in any worktree of the repo. Drives the REAL runner in a
# throwaway git repo whose suite list is two tiny suites that count how often they run.

. "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
REPO="$TMP/repo"
mkdir -p "$REPO/tests"
RAN="$TMP/ran"; : > "$RAN"
RUN="$ROOT/tests/run.sh"
# the runner with a two-suite list: each appends a line to $RAN when it runs; FAILME makes one fail
cat > "$TMP/list" <<EOF
S "== one ==" 'echo one >> "$RAN"; echo "-- one: 3 run, 0 failed --"'
S "== two ==" 'echo two >> "$RAN"; [ -z "\$FAILME" ] || { echo "FAIL - two"; exit 1; }; echo "-- two: 4 run, 0 failed --"'
EOF
{ awk '/^S "/ { exit } { print }' "$RUN"; cat "$TMP/list"; awk 'f { print } /^# ---- run them ----$/ { f = 1; print }' "$RUN"; } > "$REPO/tests/run.sh"
cp "$ROOT/tests/hermetic-env.sh" "$REPO/tests/"
printf '.run.lock/\n' > "$REPO/tests/.gitignore"
printf 'x\n' > "$REPO/a.txt"
git init -q -b main "$REPO"
git -C "$REPO" add -A && git -C "$REPO" -c user.email=t@example.invalid -c user.name=t commit -qm init
runs() { wc -l < "$RAN" | tr -d ' '; }
go() { (cd "$1" && env ${2:+$2} bash tests/run.sh 2>&1); }

out="$(go "$REPO")"
assert_eq "a first run on this code runs the suites" "2" "$(runs)"
assert_eq "...and is green" "✅ ALL GREEN" "$(printf '%s\n' "$out" | tail -n 1)"

: > "$RAN"
out="$(go "$REPO")"
assert_eq "the same code again: nothing runs" "0" "$(runs)"
assert_eq "...it says it already passed on this exact code" "yes" \
  "$(printf '%s\n' "$out" | grep -q 'already passed on this exact code' && echo yes || echo no)"
assert_eq "...with that run's check count, for whoever reads the totals" "-- the full run on this exact code: 7 run, 0 failed --" \
  "$(printf '%s\n' "$out" | grep '^-- the full run on this exact code')"
assert_eq "...and still ends green" "✅ ALL GREEN" "$(printf '%s\n' "$out" | tail -n 1)"

: > "$RAN"
go "$REPO" FORCE=1 > /dev/null
assert_eq "FORCE=1 runs everything anyway" "2" "$(runs)"
: > "$RAN"
go "$REPO" CC_SUITE_FRESH=1 > /dev/null
assert_eq "so does Shepherd's pre-merge gate (CC_SUITE_FRESH=1): its run is its own" "2" "$(runs)"

: > "$RAN"
printf 'y\n' >> "$REPO/a.txt"
go "$REPO" > /dev/null
assert_eq "an uncommitted change: the suites run" "2" "$(runs)"
git -C "$REPO" checkout -q -- a.txt

: > "$RAN"
printf 'new\n' > "$REPO/b.txt"
go "$REPO" > /dev/null
assert_eq "a new untracked file: the suites run" "2" "$(runs)"
rm -f "$REPO/b.txt"

# a unit's worktree: its green run counts on main once main fast-forwards to that commit
git -C "$REPO" worktree add -q -b feat/u "$TMP/wt" 2>/dev/null
printf 'unit\n' >> "$TMP/wt/a.txt"
git -C "$TMP/wt" -c user.email=t@example.invalid -c user.name=t commit -qam unit
: > "$RAN"
go "$TMP/wt" > /dev/null
assert_eq "the unit's worktree runs its new commit" "2" "$(runs)"
git -C "$REPO" merge -q --ff-only feat/u
: > "$RAN"
out="$(go "$REPO")"
assert_eq "main after the fast-forward: the same code already passed, nothing runs" "0" "$(runs)"

# a red run is never remembered
printf 'red\n' >> "$TMP/wt/a.txt"
git -C "$TMP/wt" -c user.email=t@example.invalid -c user.name=t commit -qam red
go "$TMP/wt" FAILME=1 > /dev/null
: > "$RAN"
go "$TMP/wt" FAILME=1 > /dev/null
assert_eq "a red run is not remembered: the next run on that code runs again" "2" "$(runs)"

# file mode (the red-first proof) always runs what it was given, and remembers nothing
assert_eq "the real run.sh keeps the remembered passes out of the repo's files (they live in its git dir)" "yes" \
  "$(grep -q 'git-common-dir' "$RUN" && echo yes || echo no)"

finish
