#!/usr/bin/env bash
# review-delta.test.sh - cc-merge.sh's side of line notes on the merge review (2026-12-07, mining
# round 5 #8). Adam's line notes go back to the unit as ONE Not yet note: his typed note, then a
# `path:line -- note` line each (core.reviewHoldNote, up to core.MERGE_HOLD_NOTE_CHARS = 4000). The
# script used to read only the first 500 bytes of the note, which would cut the notes off.
# Side-effect-free: a throwaway repo, status and merge dirs under a temp dir.
source "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
export CC_STATUS_DIR="$TMP/status" CC_MERGE_DIR="$TMP/merge" CC_MERGE_POLL=0.1
mkdir -p "$CC_STATUS_DIR"
M="$ROOT/cc-merge.sh"
MD="$CC_MERGE_DIR"

REPO="$TMP/repo"
g() { git -C "$1" -c user.email=t@example.invalid -c user.name=t "${@:2}"; }
git init -q -b main "$REPO"
printf '.claude/worktrees/\n' > "$REPO/.gitignore"
printf 'base\n' > "$REPO/app.txt"
g "$REPO" add -A && g "$REPO" commit -qm init
git -C "$REPO" worktree add -q "$REPO/.claude/worktrees/notes" -b feat/notes
WT="$(cd "$REPO/.claude/worktrees/notes" && pwd -P)"
printf 'unit\n' > "$WT/unit.txt"
g "$WT" add -A && g "$WT" commit -qm "unit change"
date +%s > "$CC_STATUS_DIR/.panel-alive"

# ---- a Not yet carrying line notes arrives whole (2026-12-07) ----
(cd "$WT" && CLAUDE_CODE_SESSION_ID=ln1 CLAUDE_PID=4242 bash "$M" request --summary "Notes" --tests "make test: green" \
   > "$TMP/out.ln1" 2>&1; echo $? > "$TMP/rc.ln1") & bg=$!
wait_for "$MD/ln1.json"
NOTE="Nearly there."
for i in $(seq 1 12); do
  NOTE="$NOTE
src/module-$i.lua:$((i * 10)) -- this branch never closes the handle it opens, and the caller retries forever on error $i"
done
[ "${#NOTE}" -gt 1000 ] && long=yes || long=no
assert_eq "the fixture's note is well past the old 500-byte read" "yes" "$long"
jq -n --arg n "$(jq -r .nonce "$MD/ln1.json")" --arg note "$NOTE" '{nonce:$n, verdict:"hold", note:$note}' > "$MD/ln1.decision.tmp"
mv "$MD/ln1.decision.tmp" "$MD/ln1.decision"
wait $bg
assert_eq "Not yet: exit 3" "3" "$(cat "$TMP/rc.ln1")"
grep -q "^NOT YET: Nearly there.$" "$TMP/out.ln1" && got=yes || got=no
assert_eq "...the typed note leads, on the NOT YET line" "yes" "$got"
grep -q "^src/module-12.lua:120 -- this branch never closes the handle it opens, and the caller retries forever on error 12$" "$TMP/out.ln1" && got=yes || got=no
assert_eq "...and every line note reaches the session, the last one whole" "yes" "$got"
assert_eq "...one line per note" "12" "$(grep -c -- '^src/module-[0-9]*\.lua:[0-9]* -- ' "$TMP/out.ln1")"

finish
