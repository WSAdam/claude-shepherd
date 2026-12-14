#!/usr/bin/env bash
# speed.test.sh - cc-speed.sh: how fast batch work lands, before and after a date (2026-12-14, US-231).
# Adam asked how to tell whether the speed work (parallel suite, same-code reuse, capture gates)
# actually made units land faster. cc-speed.sh reads only what Shepherd already records: batch unit
# events (cc-fleet/<id>.events.jsonl) and the ledger's waits and merge answers. Drives the REAL script
# over the literal records in __fixtures__/speed, with the clock and the time zone pinned.

. "$(dirname "$0")/lib.sh"

FIX="$(cd "$(dirname "$0")" && pwd)/__fixtures__/speed"
export CC_FLEET_DIR="$FIX/cc-fleet" CC_LEDGER_DIR="$FIX/cc-ledger" CC_SPEED_NOW=1797854400 TZ=UTC
SP="$ROOT/cc-speed.sh"
[ -f "$SP" ] || { assert_eq "cc-speed.sh exists" "yes" "no"; finish; }

J="$(bash "$SP" --split 2026-12-14 --json 2>/dev/null)"
q() { printf '%s' "$J" | jq -c "$1" 2>/dev/null; }
A='.projects[] | select(.project == "Proj A")'
TIMES='{units, open, buildMin, mergeWaitMin, totalMin}'   # a variable: bash brace-expanded it inline

assert_eq "the periods: the 28 days before the split, then the split to now" \
  '{"before":{"from":1794787200,"to":1797206400,"days":28},"after":{"from":1797206400,"to":1797854400,"days":7.5}}' \
  "$(q '.periods')"
assert_eq "one row per project, a worktree session's records under its repo" '["Other","Proj A"]' "$(q '[.projects[].project]')"

# ---- batch units ----
assert_eq "before: 3 units; build = tab to first merge request; merge wait counted from the request that merged (after a Not yet); tab to merged" \
  '{"units":3,"open":0,"buildMin":50,"mergeWaitMin":{"median":20,"p75":60},"totalMin":80}' \
  "$(q "$A | .before | $TIMES")"
assert_eq "after: a unit still building counts as open and stays out of the times" \
  '{"units":3,"open":1,"buildMin":40,"mergeWaitMin":{"median":1,"p75":2},"totalMin":42}' \
  "$(q "$A | .after | $TIMES")"
assert_eq "another project's units stay in its own row" '{"units":1,"buildMin":10,"totalMin":20}' \
  "$(q '.projects[] | select(.project == "Other") | .before | {units, buildMin, totalMin}')"

# ---- who let the merges through ----
assert_eq "before the ledger recorded merge answers: not recorded (null), never 0" "null" "$(q "$A | .before.merged")"
assert_eq "after: one on the grant, one by Adam's click" '{"grant":1,"click":1}' "$(q "$A | .after.merged")"

# ---- waits on Adam ----
assert_eq "waits by kind; a worktree session's under its repo; a wait from before the window left out" \
  '{"question":{"n":1,"seconds":600},"approval":{"n":1,"seconds":300},"merge":{"n":1,"seconds":1200},"batch":{"n":0,"seconds":0}}' \
  "$(q "$A | .before.waits")"
assert_eq "...and per day of the period" "0.02" "$(q "$A | .before.waitHoursPerDay")"
assert_eq "after: the merge click's wait and a question" '{"n":1,"seconds":60} {"n":1,"seconds":120}' \
  "$(q "$A | .after.waits.merge") $(q "$A | .after.waits.question")"

# ---- the text Adam reads ----
T="$(bash "$SP" --split 2026-12-14 2>/dev/null)"
has() { printf '%s' "$T" | grep -qF -- "$1" && echo yes || echo no; }
assert_eq "the text names the periods" "yes" "$(has '2026-11-16 → 2026-12-13 (28 days)')"
assert_eq "...each project" "yes yes" "$(has 'Proj A') $(has 'Other')"
assert_eq "...says not recorded where the ledger didn't keep merge answers" "yes" "$(has 'not recorded')"
assert_eq "...and the grant / click split where it did" "yes" "$(has '1 / 1')"
assert_eq "...with the medians in minutes" "yes" "$(has '50 min')"

# ---- options ----
assert_eq "--project keeps the projects its pattern matches" '["Proj A"]' \
  "$(bash "$SP" --split 2026-12-14 --project 'Proj*' --json 2>/dev/null | jq -c '[.projects[].project]')"
bash "$SP" --split yesterday >/dev/null 2>&1; rc=$?
assert_eq "a split that isn't a date is refused (exit 2)" "2" "$rc"
E="$(mktemp_dir)"
assert_eq "nothing recorded: it says so" "yes" \
  "$(CC_FLEET_DIR="$E/f" CC_LEDGER_DIR="$E/l" bash "$SP" --split 2026-12-14 2>/dev/null | grep -qF 'Nothing recorded' && echo yes || echo no)"
rm -rf "$E"

# ---- only the projects with batch units, after a total over every project (2026-12-14) ----
# 2026-12-14: the first live run listed 15 projects, most with a wait or two and no batch work, and
# the batch projects drowned in them
assert_eq "by default a project with no batch units (Quiet) isn't listed" '["Other","Proj A"]' "$(q '[.projects[].project]')"
assert_eq "...--all lists it" '["Other","Proj A","Quiet"]' \
  "$(bash "$SP" --split 2026-12-14 --all --json 2>/dev/null | jq -c '[.projects[].project]')"
assert_eq "...and its waits still count in the All projects total" \
  '{"question":{"n":2,"seconds":1500},"approval":{"n":2,"seconds":3900},"merge":{"n":1,"seconds":1200},"batch":{"n":0,"seconds":0}}' \
  "$(q '.all.before.waits')"
assert_eq "...with merges on the grant / by click summed too" '{"grant":1,"click":1}' "$(q '.all.after.merged')"
assert_eq "...and the text leads with it" "All projects" \
  "$(bash "$SP" --split 2026-12-14 2>/dev/null | grep -m1 -oE '^(All projects|Other|Proj A)')"

# ---- week by week, for the Speed tab (2026-12-14, US-232) ----
# The clock is Monday 2026-12-21 12:00 UTC: the current week is half a day old.
W="$(bash "$SP" --weeks 4 --json 2>/dev/null)"
w() { printf '%s' "$W" | jq -c "$1" 2>/dev/null; }
WA='.projects[] | select(.project == "Proj A")'
assert_eq "--weeks 4: the last four weeks, Monday to Monday, oldest first" \
  '["2026-11-30","2026-12-07","2026-12-14","2026-12-21"]' "$(w '.order')"
assert_eq "...the current one runs to now" '{"from":1797811200,"to":1797854400,"days":0.5}' "$(w '.periods["2026-12-21"]')"
assert_eq "...each unit in the week its tab opened" '[3,0,3,0]' "$(w "[$WA | .[\"2026-11-30\"].units, .[\"2026-12-07\"].units, .[\"2026-12-14\"].units, .[\"2026-12-21\"].units]")"
assert_eq "...with that week's times" '{"units":3,"open":1,"buildMin":40,"mergeWaitMin":{"median":1,"p75":2},"totalMin":42}' \
  "$(w "$WA | .[\"2026-12-14\"] | $TIMES")"
assert_eq "...merges on the grant only in a week the ledger kept them, null before" '[null,{"grant":1,"click":1}]' \
  "$(w "[$WA | .[\"2026-11-30\"].merged, .[\"2026-12-14\"].merged]")"
assert_eq "...and the all-projects total per week" "4" "$(w '.all["2026-11-30"].units')"
assert_eq "each project carries its folder, for the tab's link to its Time view" '"/r/Proj A"' "$(w "$WA | .root")"
assert_eq "the split report says which mode it is" '"split"' "$(q '.mode')"
assert_eq "...and the weekly one" '"weeks"' "$(w '.mode')"
assert_eq "the weekly text heads each column with its week" "yes" \
  "$(bash "$SP" --weeks 4 2>/dev/null | grep -qE 'All projects +11-30 +12-07 +12-14 +12-21' && echo yes || echo no)"
# 2026-12-14: a batch's files are pruned a week after it stops; a unit that landed left its times in
# the ledger (unit_timing), so its week still counts it -- and a live batch's unit isn't counted twice
assert_eq "a unit from a pruned batch counts in its week, from the ledger" '{"units":1,"totalMin":60}' \
  "$(bash "$SP" --weeks 7 --json 2>/dev/null | jq -c '.projects[] | select(.project == "Proj A") | .["2026-11-09"] | {units, totalMin}')"
assert_eq "...and a unit still in its batch's files isn't counted again from the ledger" "3" "$(q "$A | .before.units")"
bash "$SP" --weeks 40 >/dev/null 2>&1; rc=$?
assert_eq "--weeks past 26 is refused (exit 2)" "2" "$rc"
bash "$SP" --weeks 4 --split 2026-12-14 >/dev/null 2>&1; rc=$?
assert_eq "...and so is --weeks with --split" "2" "$rc"

# ---- a session started in a repo's subfolder counts under the repo (2026-12-14) ----
# 2026-12-14: the live run listed `backend`, `frontend` and `cypress` -- sessions started in a repo's
# subfolder -- as projects of their own
R="$(mktemp_dir)"
git init -q -b main "$R/My Repo" && mkdir -p "$R/My Repo/backend" "$R/fleet" "$R/ledger"
printf '{"type":"waited","source":"question","seconds":60,"ts":1797768000,"cwd":"%s","name":"backend"}\n' "$R/My Repo/backend" \
  > "$R/ledger/2026-12-20.jsonl"
assert_eq "a subfolder session's wait counts under its repo" '["My Repo"]' \
  "$(CC_FLEET_DIR="$R/fleet" CC_LEDGER_DIR="$R/ledger" bash "$SP" --split 2026-12-14 --all --json 2>/dev/null | jq -c '[.projects[].project]')"
rm -rf "$R"

finish
