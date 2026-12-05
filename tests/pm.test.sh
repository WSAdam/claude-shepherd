#!/usr/bin/env bash
# pm.test.sh - ~/.claude/cc-pm.sh, the project plan's status engine (2026-12-05).
#
# Adam has no project manager: nothing said which of a project's user stories were actually
# finished. A story's acceptance checks are the TODO.md lines that LEAD with its id; cc-pm.sh joins
# spec/product/user-stories.md, spec/product/flows.md, the main checkout's TODO.md and Adam's own
# checkmarks in My List (cc-worklist.json, then its archive) into one stage per story. The /pm
# skill and the panel's Plan view both read its JSON, so the rule lives in one place.
#
# Drives the REAL cc-pm.sh over the golden folders in tests/fixtures/plan/<case>/ (a small project,
# the two My List stores, the expected answer) and over tests/fixtures/plan-lines.tsv, the id
# grammar it shares with core.planLeadIds (tests/core.test.lua reads the same table).
source "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
P="$ROOT/cc-pm.sh"
FIX="$ROOT/tests/fixtures/plan"
NOW=1790691200   # 8 days after the fixtures' clock (1790000000)
export CC_STATUS_DIR="$TMP/status"
mkdir -p "$CC_STATUS_DIR"

enc() { printf '%s' "$1" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g'; }
# stage <case>: copy the case's project to a temp folder and fill its real path and My List key
# into the stores. Sets R (the project), WL and AR (the stores; a missing one stays missing).
stage() {
  local c="$1" d="$TMP/$1"
  rm -rf "$d"; mkdir -p "$d/repo"
  [ -d "$FIX/$c/repo" ] && cp -R "$FIX/$c/repo/." "$d/repo/"
  # the project's TODO.md is kept as todo-lines.md: this repo gitignores TODO.md at every depth
  [ -f "$FIX/$c/todo-lines.md" ] && cp "$FIX/$c/todo-lines.md" "$d/repo/TODO.md"
  R="$(cd "$d/repo" && pwd -P)"
  WL="$d/worklist.json"; AR="$d/archive.json"
  local key; key="$(enc "$R")"
  for f in worklist archive; do
    [ -f "$FIX/$c/$f.json" ] || continue
    sed -e "s|__ROOT__|$R|g" -e "s|__KEY__|$key|g" "$FIX/$c/$f.json" > "$d/$f.json"
  done
}
# pm args... -> stdout; outside a session, on the staged stores, at the fixtures' clock
pm() {
  (cd "$R" && env -u CLAUDE_CODE_SESSION_ID CC_WORKLIST_FILE="$WL" CC_WORKLIST_ARCHIVE_FILE="$AR" \
     CC_PM_NOW="${CC_PM_NOW:-$NOW}" bash "$P" "$@")
}
# what a golden answer pins: stages, marks and counts -- not the texts, paths or timestamps
PROJ='{plan, mylist,
  stories: [.stories[] | {id, area, stage, sub, stalled, rows: [.rows[] | {box, mark, live}]}],
  flows: [.flows[] | {id, title, stage, sub, stories, unknown}],
  counts, noId: (.noId | length), unlinked, orphans: [.orphans[].id]}'

# ---- the CLI itself ----
out="$(env -u CLAUDE_CODE_SESSION_ID bash "$P" --help 2>&1)"; rc=$?
assert_eq "--help works" "0" "$rc"
case "$out" in *"cc-pm.sh status"*"cc-pm.sh next-id"*) r=yes ;; *) r="no: $out" ;; esac
assert_eq "...and shows status and next-id" "yes" "$r"
out="$(env -u CLAUDE_CODE_SESSION_ID bash "$P" frobnicate 2>&1)"; rc=$?
assert_eq "an unknown command: refused (exit 2)" "2" "$rc"
out="$(env -u CLAUDE_CODE_SESSION_ID bash "$P" status --root relative/path 2>&1)"; rc=$?
assert_eq "a --root that isn't absolute: refused" "2" "$rc"
out="$(env -u CLAUDE_CODE_SESSION_ID bash "$P" status --root "$TMP/no-such-folder" 2>&1)"; rc=$?
assert_eq "a --root that isn't a folder: refused" "2" "$rc"

# ---- the golden cases: every stage, from the file's boxes and Adam's own marks ----
for c in basic not-enrolled no-ids none legacy-prefix baseline; do
  stage "$c"
  got="$(pm status --json --root "$R")"; rc=$?
  assert_eq "$c: status --json exits 0" "0" "$rc"
  want="$(jq -S . "$FIX/$c/expect.json")"
  have="$(printf '%s' "$got" | jq -S "$PROJ" 2>&1)"
  if [ "$want" = "$have" ]; then r=same; else r="$(diff <(printf '%s\n' "$want") <(printf '%s\n' "$have") | head -40)"; fi
  assert_eq "$c: stages, marks and counts match the golden answer" "same" "$r"
done

# ---- what the basic case proves, said out loud ----
stage basic
J="$(pm status --json --root "$R")"
st() { printf '%s' "$J" | jq -r --arg id "$1" '.stories[] | select(.id == $id) | .stage + "/" + (.sub // "-")'; }
# 2026-12-05 (planning review): My List archives a done item after 10 days. Stages read from the
# live list alone would turn a fully verified story back into "scoped" on day 11.
assert_eq "a story whose checked-off item was archived out of My List still reads Verified" "verified/-" "$(st US-001)"
assert_eq "...its archived check carries Adam's mark" "you" \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.id == "US-001") | .rows[0].mark')"
assert_eq "every check ticked by a session, none by Adam: To verify" "toverify/-" "$(st US-002)"
assert_eq "some ticked, some open: In progress" "progress/-" "$(st US-003)"
assert_eq "checks written, none ticked: Planned" "planned/-" "$(st US-004)"
assert_eq "no checks at all: Scoped" "scoped/-" "$(st US-005)"
assert_eq "a [~] check waits on a live run: To verify, needs live run" "toverify/live" "$(st US-006)"
# Adam's call, 2026-12-05: "Only my own click" -- a Run selected mark is a session doing the item.
assert_eq "a check marked only by a Run selected run never makes its story Verified" "toverify/run" "$(st US-007)"
assert_eq "a check whose My List item Adam cleared caps its story at To verify" "toverify/-" "$(st US-008)"
assert_eq "...and the check says its item is gone" "gone" \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.id == "US-008") | .rows[0].mark')"
assert_eq "an item Adam typed himself that merely starts with an id is no check" "1" \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.id == "US-004") | .rows | length')"
assert_eq "another project's mark on the same line text is never borrowed" "none" \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.id == "US-004") | .rows[0].mark')"
assert_eq "a line leading with two ids is a check of both stories" "2" \
  "$(printf '%s' "$J" | jq -r '[.stories[] | select(.rows | map(.text) | index("US-001, US-002: Paying sends both the booking and the receipt (e2e)"))] | length')"
assert_eq "a duplicated line is one check, ticked if any copy is" "3" \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.id == "US-001") | .rows | length')"
assert_eq "a story's text comes without its id" "As a **guest**, I want to pay by card, so that my booking is confirmed." \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.id == "US-001") | .text')"
assert_eq "a wrapped story is read from its first line on" "US-003" \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.text | startswith("As a **guest**, I want a declined card")) | .id')"
assert_eq "a bullet inside a code fence is no story" "0" \
  "$(printf '%s' "$J" | jq -r '[.stories[] | select(.id == "US-900")] | length')"
assert_eq "a story with no id is listed as such, not staged" "As an **owner**, I want to rename the shop, so that the brand is right." \
  "$(printf '%s' "$J" | jq -r '.noId[0]')"
assert_eq "an In progress story untouched for 7 days is stalled" "true" \
  "$(printf '%s' "$J" | jq -r '.stories[] | select(.id == "US-003") | .stalled')"
assert_eq "...and not before" "false" \
  "$(CC_PM_NOW=1790400000 pm status --json --root "$R" | jq -r '.stories[] | select(.id == "US-003") | .stalled')"
assert_eq "...and --stalled-days moves the line" "false" \
  "$(pm status --json --root "$R" --stalled-days 30 | jq -r '.stories[] | select(.id == "US-003") | .stalled')"
assert_eq "a journey is staged by its own check" "toverify/live" \
  "$(printf '%s' "$J" | jq -r '.flows[] | select(.id == "F-01") | .stage + "/" + (.sub // "-")')"
assert_eq "...and names a story it lists that no one declared" "US-050" \
  "$(printf '%s' "$J" | jq -r '.flows[] | select(.id == "F-02") | .unknown | join(",")')"
assert_eq "open work before the plan's first check isn't counted as unlinked" "0" \
  "$(printf '%s' "$J" | jq -r '[.unlinked[] | select(startswith("Old chore"))] | length')"

# ---- adopting a project that already shipped: a baseline, not 195 stories reading "Scoped" ----
# 2026-12-05: Shepherd's own stories were reverse-engineered from the shipped app. With no checks,
# every one of them read Scoped -- "not started" -- the day the plan was adopted.
stage baseline
J="$(pm status --json --root "$R")"
assert_eq "a story the plan-baseline comment names, with no checks, reads as shipped before the plan" "baseline/-" "$(st US-001)"
assert_eq "...every id inside a range" "baseline/-" "$(st US-002)"
assert_eq "...and a single id in the list" "baseline/-" "$(st US-005)"
assert_eq "a baseline story that gets checks is staged by them, like any other" "progress/-" "$(st US-003)"
assert_eq "a story the baseline doesn't name is Scoped" "scoped/-" "$(st US-004)"
case "$(pm status --root "$R")" in *"3 shipped before the plan"*) r=yes ;; *) r=no ;; esac
assert_eq "the words version counts them apart" "yes" "$r"

# ---- read-only: the panel is the stores' only writer ----
stage basic
before="$(cksum "$WL" "$AR")"
pm status --json --root "$R" > /dev/null
pm status --root "$R" > /dev/null
pm next-id --root "$R" > /dev/null
assert_eq "status and next-id leave cc-worklist.json and its archive byte for byte" "$before" "$(cksum "$WL" "$AR")"
assert_eq "...and leave nothing else beside them" "archive.json repo worklist.json" "$(ls "$TMP/basic" | tr '\n' ' ' | sed 's/ $//')"

# ---- a store that can't be read is said so, never guessed at ----
stage basic
printf '{"generic": [' > "$WL"
got="$(pm status --json --root "$R")"; rc=$?
assert_eq "a torn cc-worklist.json: still exits 0" "0" "$rc"
assert_eq "...says the list is unreadable" "unreadable" "$(printf '%s' "$got" | jq -r .mylist)"
assert_eq "...and no story reads Verified on it" "0" "$(printf '%s' "$got" | jq -r .counts.verified)"
rm -f "$WL"
assert_eq "no cc-worklist.json at all: no-store" "no-store" "$(pm status --json --root "$R" | jq -r .mylist)"

# ---- the words version, for a terminal and for the skill to quote ----
stage basic
txt="$(pm status --root "$R")"; rc=$?
assert_eq "status without --json exits 0" "0" "$rc"
for want in "8 stories" "1 verified" "4 to verify" "US-003" "stalled" "F-01" "US-099"; do
  case "$txt" in *"$want"*) r=yes ;; *) r="no: $txt" ;; esac
  assert_eq "...and says: $want" "yes" "$r"
done
stage none
case "$(pm status --root "$R")" in *"No plan"*"/pm init"*) r=yes ;; *) r=no ;; esac
assert_eq "a project with no stories file is told to run /pm init" "yes" "$r"

# ---- next-id: never an id that was ever used ----
stage basic
assert_eq "next-id is one past the highest story id anywhere, TODO.md included (US-099)" "US-100" "$(pm next-id --root "$R")"
assert_eq "next-id F is one past the highest journey" "F-03" "$(pm next-id F --root "$R")"
assert_eq "next-id for a prefix nothing uses yet starts at 001" "BUG-001" "$(pm next-id BUG --root "$R")"
stage legacy-prefix
assert_eq "next-id follows the prefix the stories already use" "REQ-1000" "$(pm next-id --root "$R")"
stage none
assert_eq "next-id counts an id TODO.md already names, plan or no plan" "US-002" "$(pm next-id --root "$R")"
mkdir -p "$TMP/empty"; R="$(cd "$TMP/empty" && pwd -P)"
assert_eq "next-id in a project with nothing yet: US-001" "US-001" "$(pm next-id --root "$R")"
out="$(pm next-id 'us 1' --root "$R" 2>&1)"; rc=$?
assert_eq "next-id refuses a prefix that isn't one" "2" "$rc"

# ---- the id grammar it shares with core.planLeadIds ----
while IFS=$'\t' read -r want line; do
  [ -n "$want" ] || continue
  got="$(printf '%s\n' "$line" | env -u CLAUDE_CODE_SESSION_ID bash "$P" lead-ids)"
  assert_eq "lead ids of '$line'" "$want" "$got"
done < "$ROOT/tests/fixtures/plan-lines.tsv"

# ---- the project is the main checkout, wherever you stand; a branch's checks are named, not staged ----
G="$TMP/git"; mkdir -p "$G"
(cd "$G" && git init -q -b main shop && cd shop \
  && git config user.email t@example.com && git config user.name T \
  && cp -R "$FIX/not-enrolled/repo/." . && cp "$FIX/not-enrolled/todo-lines.md" TODO.md \
  && git add -A && git commit -q -m init \
  && git worktree add -q -b feat/search ../shop-search \
  && printf '%s\n' '- [ ] US-002: Search matches the body too (search)' '- [x] US-002: Search is case-blind (search)' >> ../shop-search/TODO.md \
  && mkdir -p ../shop-search/src/deep) >/dev/null 2>&1
MAIN="$(cd "$G/shop" && pwd -P)"
got="$(cd "$G/shop-search/src/deep" && env -u CLAUDE_CODE_SESSION_ID CC_WORKLIST_FILE="$TMP/none.json" \
  CC_WORKLIST_ARCHIVE_FILE="$TMP/none-a.json" CC_PM_NOW="$NOW" bash "$P" status --json)"
assert_eq "from a subfolder of a worktree, the plan is the main checkout's" "$MAIN" "$(printf '%s' "$got" | jq -r .root)"
assert_eq "...staged from main's TODO.md alone (the branch's two new checks aren't counted)" "1" \
  "$(printf '%s' "$got" | jq -r '.stories[] | select(.id == "US-002") | .rows | length')"
assert_eq "...and the branch's checks are named as waiting on that branch" "feat/search:2" \
  "$(printf '%s' "$got" | jq -r '.onBranch | map(.branch + ":" + (.count | tostring)) | join(",")')"

# ---- D-27: from inside a session, only that session's own project ----
OTHER="$TMP/other"; mkdir -p "$OTHER/spec/product"
printf '%s\n' '## A' '' '- US-001: As a **spy**, I want your plan, so that I know it.' > "$OTHER/spec/product/user-stories.md"
OTHER="$(cd "$OTHER" && pwd -P)"
printf '{"session_id":"S1","name":"shop","cwd":"%s","status":"working"}' "$MAIN" > "$CC_STATUS_DIR/S1.json"
out="$(cd "$MAIN" && CLAUDE_CODE_SESSION_ID=S1 CC_WORKLIST_FILE="$TMP/none.json" bash "$P" status --json --root "$OTHER" 2>&1)"; rc=$?
assert_eq "a session asking for another project's plan: refused (exit 2)" "2" "$rc"
case "$out" in *"own project"*) r=yes ;; *) r="no: $out" ;; esac
assert_eq "...saying it reads only its own project" "yes" "$r"
case "$out" in *"spy"*) r="leaked: $out" ;; *) r=clean ;; esac
assert_eq "...with none of the other project's text" "clean" "$r"
out="$(cd "$MAIN" && CLAUDE_CODE_SESSION_ID=S1 CC_WORKLIST_FILE="$TMP/none.json" bash "$P" status --json --root "$MAIN" 2>/dev/null)"; rc=$?
assert_eq "a session naming its own project as --root: fine" "0" "$rc"
out="$(cd "$G/shop-search" && CLAUDE_CODE_SESSION_ID=S1 CC_WORKLIST_FILE="$TMP/none.json" bash "$P" status --json 2>/dev/null)"; rc=$?
assert_eq "a session with no --root reads the project it stands in" "0" "$rc"

finish
