#!/usr/bin/env bash
# pm-states.test.sh - a story that waits, is dropped or is parked; milestones; the To verify walk
# (cc-pm.sh, mining round 5, 2026-12-07).
#
# A plan's stories were all-or-nothing: every story counted toward the chip and every count, and
# /pm next could recommend one whose groundwork wasn't verified yet. A trailing note in the story's
# line now says otherwise -- _(after US-012)_, _(dropped 2026-12-07: why)_, _(parked: when ...)_ --
# and cc-pm.sh, the one place the stage rule lives, reads it. It also reads the spec's milestone
# table (for /pm close) and lists the To verify lane with its marks (for /pm verify --walk).
#
# Drives the REAL cc-pm.sh over tests/fixtures/plan/states/ (the pm.test.sh stage() pattern).
source "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
P="$ROOT/cc-pm.sh"
FIX="$ROOT/tests/fixtures/plan"
NOW=1790691200   # 8 days after the fixture's clock (1790000000)
export CC_STATUS_DIR="$TMP/status"
mkdir -p "$CC_STATUS_DIR"

enc() { printf '%s' "$1" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g'; }
stage() {
  local c="$1" d="$TMP/$1"
  rm -rf "$d"; mkdir -p "$d/repo"
  cp -R "$FIX/$c/repo/." "$d/repo/"
  cp "$FIX/$c/todo-lines.md" "$d/repo/TODO.md"
  R="$(cd "$d/repo" && pwd -P)"
  WL="$d/worklist.json"; AR="$d/archive.json"
  sed -e "s|__ROOT__|$R|g" -e "s|__KEY__|$(enc "$R")|g" "$FIX/$c/worklist.json" > "$WL"
}
pm() {
  (cd "$R" && env -u CLAUDE_CODE_SESSION_ID CC_WORKLIST_FILE="$WL" CC_WORKLIST_ARCHIVE_FILE="$AR" \
     CC_PM_NOW="$NOW" bash "$P" "$@")
}

stage states
J="$(pm status --json --root "$R")"; rc=$?
assert_eq "status --json on a plan with waiting, dropped and parked stories exits 0" "0" "$rc"
q() { printf '%s' "$J" | jq -r "$1"; }
# one story as id=stage/state/waitingOn
st() { printf '%s' "$J" | jq -r --arg id "$1" '.stories[] | select(.id == $id) | .stage + "/" + .state + "/" + (.waitingOn | join(","))'; }

# ---- story states (2026-12-07) ----
assert_eq "the answer keeps its version (new fields only)" "1" "$(q .v)"
assert_eq "a story with no state note is active" "verified/active/" "$(st US-001)"
assert_eq "a story after a Verified story is active, not waiting" "planned/active/" "$(st US-002)"
assert_eq "a story after one that isn't Verified reads waiting, its derived stage unchanged" "scoped/waiting/US-002,US-999" "$(st US-003)"
assert_eq "...and names the id it waits on that no story declares" "US-999" \
  "$(q '.stories[] | select(.id == "US-003") | .afterUnknown | join(",")')"
assert_eq "...which is reported at the top as drift" "US-003>US-999" \
  "$(q '[.afterUnknown[] | .story + ">" + .id] | join(",")')"
assert_eq "a story can wait on a journey: it waits until the journey is Verified" "planned/waiting/F-01" "$(st US-008)"
assert_eq "a story after a story that shipped before the plan is not waiting" "scoped/active/" "$(st US-012)"
assert_eq "a story after one that is itself waiting waits too" "progress/waiting/US-007" "$(st US-011)"
assert_eq "a dropped story reads dropped" "dropped" "$(q '.stories[] | select(.id == "US-004") | .state')"
assert_eq "...with its date" "2026-12-07" "$(q '.stories[] | select(.id == "US-004") | .stateDate')"
assert_eq "...and why, parentheses and all" "nobody asked for it (see spec)" "$(q '.stories[] | select(.id == "US-004") | .stateNote')"
assert_eq "a drop with no date still drops" "dropped/null/replaced by US-008" \
  "$(q '.stories[] | select(.id == "US-009") | .state + "/" + (.stateDate | tostring) + "/" + .stateNote')"
assert_eq "a parked story reads parked, with its when" "parked/when a payment provider supports it" \
  "$(q '.stories[] | select(.id == "US-005") | .state + "/" + .stateNote')"
assert_eq "...and a date if it has one" "2026-12-01" "$(q '.stories[] | select(.id == "US-010") | .stateDate')"
assert_eq "an edge-state note that merely starts with dropped or after is no state" "active/" \
  "$(q '.stories[] | select(.id == "US-006") | .state + "/" + (.after | join(","))')"

# ---- out of the counts and the drift ----
assert_eq "dropped and parked stories leave every stage count" \
  "stories=10 baseline=1 scoped=4 planned=2 progress=2 toverify=0 verified=1" \
  "$(q '.counts | "stories=\(.stories) baseline=\(.baseline) scoped=\(.scoped) planned=\(.planned) progress=\(.progress) toverify=\(.toverify) verified=\(.verified)"')"
assert_eq "...and are counted apart, with the waiting ones" "waiting=3 parked=2 dropped=2" \
  "$(q '.counts | "waiting=\(.waiting) parked=\(.parked) dropped=\(.dropped)"')"
assert_eq "an old In progress story that is dropped, parked or waiting is not stalled; an active one is" "US-013" \
  "$(q '[.stories[] | select(.stalled) | .id] | join(",")')"
assert_eq "...and only it counts as stalled" "1" "$(q .counts.stalled)"
assert_eq "checks of only dropped or parked stories leave the check counts (a shared line stays)" "8/3" \
  "$(q '"\(.counts.checks)/\(.counts.toClick)"')"
assert_eq "a dropped story's checks name no unknown id" "0" "$(q '.orphans | length')"

# ---- milestones, from the spec's table (for /pm close) ----
assert_eq "the spec's milestone rows are read, in order, a fenced one skipped" "M0,M1,M2" "$(q '[.milestones[].id] | join(",")')"
assert_eq "...a bold id too, with its title from the next cell" "Receipts and refunds" "$(q '.milestones[1].title')"
assert_eq "...its stories and its journeys apart" "US-002,US-007,US-011,US-004|F-01" \
  "$(q '.milestones[1] | (.stories | join(",")) + "|" + (.flows | join(","))')"
assert_eq "...the stories short of Verified (a dropped one isn't)" "US-002,US-007,US-011" "$(q '.milestones[1].short | join(",")')"
assert_eq "...none when every story is Verified or shipped before the plan" "" "$(q '.milestones[0].short | join(",")')"
assert_eq "...and the ids no story declares" "US-777" "$(q '.milestones[2].unknown | join(",")')"

# ---- the To verify lane, with marks (for /pm verify --walk) ----
assert_eq "toVerify lists every ticked line you haven't checked off, in TODO.md order, a dropped story's left out" \
  "US-010: A crypto ledger lists each payment (ledger)|US-011: A partial refund refunds only that amount (refunds)|US-013: The staff list shows today's shifts (staff)|F-01: Walk guest books and pays end to end on staging (needs live run)|Fix the flaky clock test (tests)" \
  "$(q '[.toVerify[].text] | join("|")')"
assert_eq "...each with its box, its live flag and the ids it leads with" "~/true/F-01" \
  "$(q '.toVerify[3] | .box + "/" + (.live | tostring) + "/" + (.ids | join(","))')"

# ---- the words version ----
txt="$(pm status --root "$R")"
for want in "10 stories" "3 waiting" "2 parked" "2 dropped" "waiting on US-002, US-999" \
            "Parked" "US-005" "when a payment provider supports it" "Dropped" "nobody asked for it (see spec)" \
            "US-003 waits on US-999, which no story declares" "M1" "Receipts and refunds" "short: US-002, US-007, US-011"; do
  case "$txt" in *"$want"*) r=yes ;; *) r="no: $txt" ;; esac
  assert_eq "status in words says: $want" "yes" "$r"
done
area="$(printf '%s\n' "$txt" | awk '/^Checkout$/ { on = 1; next } /^$/ { on = 0 } on')"
case "$area" in *US-004*|*US-005*) r="listed: $area" ;; *) r=no ;; esac
assert_eq "...and leaves dropped and parked stories out of their area's list" "no" "$r"

# ---- a plan with none of it reads as before ----
stage basic
J="$(pm status --json --root "$R")"
assert_eq "a plan with no state notes: every story active" "active" "$(q '[.stories[].state] | unique | join(",")')"
assert_eq "...and nothing waiting, parked or dropped" "0/0/0" "$(q '"\(.counts.waiting)/\(.counts.parked)/\(.counts.dropped)"')"
assert_eq "...and no spec.md: no milestones" "0" "$(q '.milestones | length')"

finish
