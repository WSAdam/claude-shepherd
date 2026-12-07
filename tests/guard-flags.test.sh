#!/usr/bin/env bash
# guard-flags.test.sh - two guard improvements from mining round 5 (2026-12-07), the hook side.
#
# A) The fakeDone Stop guard's red-flag scan (cc_diff_red_flags, the awk port of the merge checker's
#    core.diffRedFlags) catches a LOOSENED test too: a lint/type suppression, a CI bypass, a raised
#    timeout or loosened threshold, a swallowed error in a test, a snapshot changed without its test.
#    tests/fixtures/red-flag-lines.tsv is the one table both scanners answer to (tests/guard-flags.test.lua
#    reads it for the Lua side), so the two can't drift.
# B) The open-items Stop guard (stopGuards.openItems, off by default): a turn that says the work is done
#    while TODO.md lines this session added are still "- [ ]" is sent back once per head sha, naming
#    them. "Added by this session" is read from the session's OWN writes: each Edit / Write / MultiEdit
#    of a TODO.md, and each Bash command that names one, is diffed before and after it runs (the
#    PreToolUse and PostToolUse hooks). Neither the file at the session's start nor the branch point
#    can say that: a gitignored TODO.md has no branch-point copy, a worktree entered later had no
#    start copy, and either one hands this session the lines another session added meanwhile.
# Drives the REAL cc-status.sh over throwaway dirs and repos.

. "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
export CC_STATUS_DIR="$TMP/status"
export CC_INBOX_DIR="$TMP/cc-inbox"
export CC_NOTES_DIR="$TMP/cc-notes"
export CC_GUARD_DIR="$TMP/cc-guard"
export CC_ASK_DIR="$TMP/cc-ask"
export CC_MERGE_DIR="$TMP/cc-merge"
mkdir -p "$CC_STATUS_DIR" "$CC_INBOX_DIR" "$CC_NOTES_DIR" "$CC_MERGE_DIR"
alive() { date +%s > "$CC_STATUS_DIR/.panel-alive"; }   # Shepherd's panel heartbeat, fresh
export CC_GUARD_PANEL_MAX_AGE=5
CC="$ROOT/cc-status.sh"
hook() { alive; bash "$CC" "$@"; }
US=$'\037'

# ---- A) the shared table, through the bash port ----
# kinds <diff file>: the flag kinds cc_diff_red_flags reports, comma-joined in its order, "-" for none
sh_kinds() { ( . "$ROOT/cc-lib.sh"; cc_diff_red_flags < "$1" ) 2>/dev/null | awk -F "$US" '{ printf "%s%s", (NR > 1 ? "," : ""), $1 } END { if (NR == 0) printf "-" }'; }
# row_diff <path> <removed> <added>: the one-file diff a table row stands for ("\n" splits lines)
row_diff() {   # (through ENVIRON: awk -v would turn the table's "\n" into a newline itself)
  P="$1" RM="$2" AD="$3" awk 'BEGIN {
    p = ENVIRON["P"]; r = ENVIRON["RM"]; a = ENVIRON["AD"]
    nr = (r == "") ? 0 : split(r, R, /\\n/); na = (a == "") ? 0 : split(a, A, /\\n/)
    print "diff --git a/" p " b/" p; print "--- a/" p; print "+++ b/" p
    print "@@ -1," nr " +1," na " @@"
    for (i = 1; i <= nr; i++) print "-" R[i]
    for (i = 1; i <= na; i++) print "+" A[i]
  }'
}
TSV="$ROOT/tests/fixtures/red-flag-lines.tsv"
assert_eq "tests/fixtures/red-flag-lines.tsv is there" "yes" "$([ -f "$TSV" ] && echo yes || echo no)"
rows=0
# (a tab is IFS whitespace, so `read` would merge an empty column into the next: split by awk first)
while IFS="$US" read -r want path removed added; do
  rows=$((rows + 1))
  row_diff "$path" "$removed" "$added" > "$TMP/row.diff"
  assert_eq "red-flag-lines.tsv (awk): $path  -[$removed] +[$added]" "$want" "$(sh_kinds "$TMP/row.diff")"
done < <(awk -F '\t' '$0 != "" && substr($0, 1, 1) != "#" { printf "%s\037%s\037%s\037%s\n", $1, $2, $3, $4 }' "$TSV")
assert_eq "the table holds a real number of cases" "yes" "$([ "$rows" -ge 60 ] && echo yes || echo "no: $rows")"

# the snapshot rule reads the whole diff (is its own test changed beside it?)
got="$( ( . "$ROOT/cc-lib.sh"; cc_diff_red_flags < "$ROOT/tests/fixtures/red-flags/snapshots.diff" ) 2>/dev/null \
  | awk -F "$US" '$1 == "snapshot" || $1 == "testDeleted" { print $1 " " $2 " " $3 }' | sort | paste -sd '|' -)"
assert_eq "snapshot (awk): rewritten with no change to its test, or deleted, flags; one whose test changed too, a new one and an .ambr beside its test_*.py don't" \
  "snapshot tests/__snapshots__/cart.test.js.snap 2|snapshot ui/__snapshots__/old.test.js.snap 2|testDeleted ui/__snapshots__/old.test.js.snap 2" "$got"

# a whole diff with one of each (stop-guards.test.sh holds the Lua scan to the same flags and words)
got="$( ( . "$ROOT/cc-lib.sh"; cc_diff_red_flags < "$ROOT/tests/fixtures/red-flags/loosened.diff" ) 2>/dev/null \
  | awk -F "$US" '{ print $1 " " $2 " " $3 }' | paste -sd '|' -)"
assert_eq "loosened.diff (awk): what weakens a test, by kind then path; docs and a timeout in source code say nothing" \
  "swallowed tests/cart.test.ts 1|swallowed tests/test_api.py 1|loosened .github/workflows/ci.yml 1|loosened jest.config.js 1|loosened tests/cart.test.ts 1|ciBypass .github/workflows/ci.yml 1|ciBypass scripts/ship.sh 1|suppress src/app.py 1|suppress tests/cart.test.ts 1" "$got"

# the words, as core.redFlagLine says them (stop-guards.test.sh checks every fixture diff for parity)
lines_of() { ( . "$ROOT/cc-lib.sh"; printf '%s\n' "$1" | cc_red_flag_lines ) 2>/dev/null; }
assert_eq "the guard names a suppression" "lint/type check switched off in src/app.ts: // @ts-ignore" \
  "$(lines_of "suppress${US}src/app.ts${US}1${US}// @ts-ignore${US}${US}")"
assert_eq "...a CI bypass" "CI bypass in Makefile: git push --no-verify" "$(lines_of "ciBypass${US}Makefile${US}1${US}git push --no-verify${US}${US}")"
assert_eq "...a raised timeout" "timeout raised or threshold loosened in tests/a.test.js: a(1) -> a(2)" \
  "$(lines_of "loosened${US}tests/a.test.js${US}1${US}a(1) -> a(2)${US}${US}")"
assert_eq "...a swallowed error" "error swallowed in test tests/a.test.js: } catch {}" "$(lines_of "swallowed${US}tests/a.test.js${US}1${US}} catch {}${US}${US}")"
assert_eq "...and a snapshot without its test" "snapshot changed without its test: s/__snapshots__/a.snap (2 line(s))" \
  "$(lines_of "snapshot${US}s/__snapshots__/a.snap${US}2${US}${US}${US}")"

# through the real Stop hook: a raised timeout is sent back like a .skip
gg() { git -C "$1" -c user.email=t@example.invalid -c user.name=t "${@:2}"; }
DONE_MSG="Done -- make lint and make test are green, everything committed."
# stop_in <sid> <cwd> <last message> [extra fields, a JSON object]
stop_in() {
  local x="${4:-}"; [ -n "$x" ] || x='{}'
  jq -nc --arg s "$1" --arg c "$2" --arg m "$3" --argjson x "$x" \
    '{session_id:$s, cwd:$c, transcript_path:"/nonexistent", hook_event_name:"Stop", stop_hook_active:false,
      permission_mode:"default", last_assistant_message:$m} + $x'
}
ev() { local cfg="$1"; shift; printf '%s' "$2" | CC_CONFIG_FILE="$cfg" CLAUDE_CODE_ENTRYPOINT=claude-vscode hook "$1" 2>/dev/null; }
reason() { printf '%s' "$1" | jq -r 'select(.decision == "block") | .reason' 2>/dev/null; }
has() { case "$1" in *"$2"*) echo yes ;; *) echo "no: $1" ;; esac; }
mentions() { case "$1" in *"$2"*) echo yes ;; *) echo no ;; esac; }
FON="$TMP/fakedone-on.json"; printf '{"stopGuards":{"fakeDone":true}}' > "$FON"
R1="$TMP/repo1"
git init -q -b main "$R1"
mkdir -p "$R1/tests"
printf '.claude/worktrees/\nTODO.md\n' > "$R1/.gitignore"
printf 'jest.setTimeout(5000);\ntest("adds", () => {});\n' > "$R1/tests/cart.test.js"
gg "$R1" add -A; gg "$R1" commit -qm init
git -C "$R1" worktree add -q "$R1/.claude/worktrees/l1" -b feat/l1
W1="$(git -C "$R1/.claude/worktrees/l1" rev-parse --show-toplevel)"
printf 'jest.setTimeout(60000);\ntest("adds", () => {});\n' > "$W1/tests/cart.test.js"
gg "$W1" commit -qam "give the test more time"
got="$(ev "$FON" stop "$(stop_in l1 "$W1" "$DONE_MSG")")"
r="$(reason "$got")"
assert_eq "fakeDone: a turn that claims done over a raised test timeout is sent back" "yes" \
  "$(has "$r" "- timeout raised or threshold loosened in tests/cart.test.js: jest.setTimeout(5000); -> jest.setTimeout(60000);")"
assert_eq "...and the reason says a loosened test isn't done either" "yes" "$(has "$r" "A test switched off, focused, deleted or loosened")"

# ---- B) the open-items Stop guard, stopGuards.openItems ----
OON="$TMP/openitems-on.json"; printf '{"stopGuards":{"openItems":true}}' > "$OON"
OFF="$TMP/all-off.json"; printf '{}' > "$OFF"
OPEN_HEAD="[shepherd] You said the work is done, but TODO.md lines you added this session are still open:"
R2="$TMP/repo2"
git init -q -b main "$R2"
printf 'TODO.md\n.claude/worktrees/\n' > "$R2/.gitignore"
printf 'base\n' > "$R2/app.txt"
gg "$R2" add -A; gg "$R2" commit -qm init
printf '# Plan\n- [ ] An old open item, not this session'"'"'s\n- [x] An old finished item\n' > "$R2/TODO.md"
# tool <event> <sid> <cwd> <id> <tool> <input JSON>: a PreToolUse / PostToolUse hook call
tool() {
  jq -nc --arg s "$2" --arg c "$3" --arg id "$4" --arg t "$5" --argjson i "$6" \
    '{session_id:$s, cwd:$c, hook_event_name:"x", tool_use_id:$id, tool_name:$t, tool_input:$i, permission_mode:"default"}' \
    | CC_CONFIG_FILE="${CFG:-$OON}" CLAUDE_CODE_ENTRYPOINT=claude-vscode hook "$1" >/dev/null 2>&1
}
# edit_todo <sid> <cwd> <id> <file> <old> <new>: an Edit of a TODO.md, made between its two hooks
edit_todo() {
  local input
  input="$(jq -nc --arg f "$4" --arg o "$5" --arg n "$6" '{file_path:$f, old_string:$o, new_string:$n}')"
  tool pretooluse "$1" "$2" "$3" Edit "$input"
  F="$4" O="$5" N="$6" lua -e 'local f = io.open(os.getenv("F"), "rb"); local s = f and f:read("a") or ""; if f then f:close() end
    local o, n = os.getenv("O"), os.getenv("N")
    local i, j = s:find(o, 1, true)
    if o == "" then s = s .. n elseif i then s = s:sub(1, i - 1) .. n .. s:sub(j + 1) end
    f = io.open(os.getenv("F"), "wb"); f:write(s); f:close()'
  tool posttooluse "$1" "$2" "$3" Edit "$input"
}
prompt() { jq -nc --arg s "$1" --arg c "$2" '{session_id:$s, cwd:$c, prompt:"go on"}' | CC_CONFIG_FILE="$OON" hook userpromptsubmit >/dev/null 2>&1; }

# the Edit restates the old open line as its anchor: only the lines it ADDED are this session's
edit_todo o1 "$R2" toolu_01 "$R2/TODO.md" "- [x] An old finished item
" "- [x] An old finished item
- [ ] Open items: the guard names a line this session added
- [ ] Open items: and a second one
"
got="$(ev "$OON" stop "$(stop_in o1 "$R2" "$DONE_MSG")")"
r="$(reason "$got")"
assert_eq "open items: a turn that claims done while TODO.md lines it added are open is sent back" "$OPEN_HEAD" "$(printf '%s\n' "$r" | head -1)"
assert_eq "...naming each open line it added" "yes" "$(has "$r" "- [ ] Open items: the guard names a line this session added")"
assert_eq "...both of them" "yes" "$(has "$r" "- [ ] Open items: and a second one")"
assert_eq "...never a line that was already open" "no" "$(mentions "$r" "An old open item")"
assert_eq "...naming the file" "yes" "$(has "$r" "$R2/TODO.md")"
assert_eq "...and saying what to do" "yes" "$(has "$r" "If a line is meant to stay open, say why in one line and carry on.")"
assert_eq "...printed once, as one JSON object" "1" "$(printf '%s\n' "$got" | grep -c .)"
assert_json "...and the session stays working" "$CC_STATUS_DIR/o1.json" '.status' "working"
assert_eq "...its once-marker holds the head sha" "$(git -C "$R2" rev-parse HEAD)" "$(cat "$CC_GUARD_DIR/o1.openItems" 2>/dev/null)"
got="$(ev "$OON" stop "$(stop_in o1 "$R2" "$DONE_MSG" '{"stop_hook_active":true}')")"
assert_eq "never while stop_hook_active (the stop that ends the sent-back turn)" "" "$got"
prompt o1 "$R2"
got="$(ev "$OON" stop "$(stop_in o1 "$R2" "$DONE_MSG")")"
assert_eq "once per head sha: the same commit isn't sent back again, even in a new turn" "" "$got"
got="$(ev "$OON" stop "$(stop_in o1 "$R2" "Wrote the failing test; next I write the guard.")")"
assert_eq "a turn that doesn't claim done isn't checked" "" "$got"

# a new commit: checked again; a line flipped to [x] or [~] is no longer open
edit_todo o1 "$R2" toolu_02 "$R2/TODO.md" "- [ ] Open items: the guard names a line this session added" \
  "- [x] Open items: the guard names a line this session added"
printf 'more\n' >> "$R2/app.txt"; gg "$R2" commit -qam "more"
got="$(ev "$OON" stop "$(stop_in o1 "$R2" "$DONE_MSG")")"
r="$(reason "$got")"
assert_eq "a new commit claimed done is checked again: the line still open is named" "yes" "$(has "$r" "- [ ] Open items: and a second one")"
assert_eq "...and the one flipped to [x] isn't" "no" "$(mentions "$r" "names a line this session added")"
edit_todo o1 "$R2" toolu_03 "$R2/TODO.md" "- [ ] Open items: and a second one" "- [~] Open items: and a second one"
printf 'more\n' >> "$R2/app.txt"; gg "$R2" commit -qam "more again"
got="$(ev "$OON" stop "$(stop_in o1 "$R2" "$DONE_MSG")")"
assert_eq "a line flipped to [~] (only a live run can check it) isn't open: nothing to send back" "" "$got"

# a Bash command that appends to TODO.md is this session's writing too
printf 'more\n' >> "$R2/app.txt"; gg "$R2" commit -qam "third"
BCMD="printf '%s\n' '- [ ] Open items: a line appended from the shell' >> TODO.md"
BIN="$(jq -nc --arg c "$BCMD" '{command:$c}')"
tool pretooluse o1 "$R2" toolu_04 Bash "$BIN"
printf '%s\n' '- [ ] Open items: a line appended from the shell' >> "$R2/TODO.md"
tool posttooluse o1 "$R2" toolu_04 Bash "$BIN"
# ...while a line someone else appends (no tool call of this session) is not
printf '%s\n' '- [ ] Open items: a line another session appended' >> "$R2/TODO.md"
got="$(ev "$OON" stop "$(stop_in o1 "$R2" "$DONE_MSG")")"
r="$(reason "$got")"
assert_eq "a line appended by a Bash command naming TODO.md is the session's own" "yes" "$(has "$r" "- [ ] Open items: a line appended from the shell")"
assert_eq "...a line another session appended meanwhile isn't" "no" "$(mentions "$r" "another session appended")"

# a failed tool call still closes its before-snapshot (PostToolUseFailure fires instead)
tool pretooluse o1 "$R2" toolu_05 Bash "$(jq -nc '{command:"cat TODO.md | grep nothing"}')"
assert_eq "a Bash command naming TODO.md leaves a before-snapshot" "yes" "$([ -f "$CC_GUARD_DIR/o1.todo-pre.toolu_05" ] && echo yes || echo no)"
tool posttoolusefailure o1 "$R2" toolu_05 Bash "$(jq -nc '{command:"cat TODO.md | grep nothing"}')"
assert_absent "...and PostToolUseFailure removes it" "$CC_GUARD_DIR/o1.todo-pre.toolu_05"

# a tool call that doesn't touch a TODO.md leaves nothing behind
tool pretooluse o1 "$R2" toolu_06 Edit "$(jq -nc --arg f "$R2/app.txt" '{file_path:$f, old_string:"a", new_string:"b"}')"
assert_absent "an Edit of another file takes no snapshot" "$CC_GUARD_DIR/o1.todo-pre.toolu_06"
# an id that isn't a plain token never names a file
mkdir -p "$CC_GUARD_DIR/o1.todo-pre.x"
tool pretooluse o1 "$R2" "x/../evil" Bash "$(jq -nc '{command:"echo - [ ] x >> TODO.md"}')"
assert_eq "a tool_use_id with a slash is refused: no snapshot is taken for it" "0" "$(find "$CC_GUARD_DIR" -name '*evil*' | grep -c .)"
rmdir "$CC_GUARD_DIR/o1.todo-pre.x"

# off by default: nothing recorded and nothing sent back
CFG="$OFF" edit_todo o2 "$R2" toolu_07 "$R2/TODO.md" "" "- [ ] Open items: written while the switch is off
"
assert_absent "with stopGuards.openItems off nothing is recorded" "$CC_GUARD_DIR/o2.todo-added"
got="$(ev "$OFF" stop "$(stop_in o2 "$R2" "$DONE_MSG")")"
assert_eq "...and nothing is sent back" "" "$got"
# Shepherd's own runs record nothing
CC_SHEPHERD_INTERNAL=1 edit_todo o3 "$R2" toolu_08 "$R2/TODO.md" "" "- [ ] Open items: written by Shepherd's own run
"
assert_absent "Shepherd's own runs record nothing" "$CC_GUARD_DIR/o3.todo-added"

# a unit's worktree: the session started in the main checkout and wrote its worktree's new TODO.md
git -C "$R2" worktree add -q "$R2/.claude/worktrees/u1" -b feat/u1
W2="$(git -C "$R2/.claude/worktrees/u1" rev-parse --show-toplevel)"
printf 'unit\n' >> "$W2/app.txt"; gg "$W2" commit -qam "unit work"
WIN="$(jq -nc --arg f "$W2/TODO.md" '{file_path:$f, content:"- [ ] Open items: the unit'"'"'s own line\n"}')"
tool pretooluse o4 "$R2" toolu_09 Write "$WIN"
printf '%s\n' "- [ ] Open items: the unit's own line" > "$W2/TODO.md"
tool posttooluse o4 "$W2" toolu_09 Write "$WIN"
got="$(ev "$OON" stop "$(stop_in o4 "$W2" "$DONE_MSG")")"
assert_eq "a worktree's TODO.md the session created: its open lines are the session's" "yes" \
  "$(has "$(reason "$got")" "- [ ] Open items: the unit's own line")"

# many open lines: a few listed, the rest counted
for i in 01 02 03 04 05 06 07 08 09 10 11; do
  edit_todo o5 "$R2" "toolu_m$i" "$R2/TODO.md" "" "- [ ] Open items: many $i
"
done
r="$(reason "$(ev "$OON" stop "$(stop_in o5 "$R2" "$DONE_MSG")")")"
assert_eq "many open lines: at most 8 are listed" "8" "$(printf '%s\n' "$r" | grep -c '^- \[ \] Open items: many')"
assert_eq "...and the rest are counted" "yes" "$(has "$r" "- ...and 3 more")"

# precedence: question > fakeDone > openItems > unfinished
AON="$TMP/all-on.json"
printf '{"stopGuards":{"question":true,"fakeDone":true,"openItems":true,"unfinished":true}}' > "$AON"
git -C "$R2" worktree add -q "$R2/.claude/worktrees/u2" -b feat/u2
W3="$(git -C "$R2/.claude/worktrees/u2" rev-parse --show-toplevel)"
mkdir -p "$W3/tests"; printf 'it.only("x", fn);\n' > "$W3/tests/a.test.js"
gg "$W3" add -A; gg "$W3" commit -qm "focus"
CFG="$AON" edit_todo p1 "$W3" toolu_p1 "$W3/TODO.md" "" "- [ ] Open items: precedence
"
got="$(ev "$AON" stop "$(stop_in p1 "$W3" "$DONE_MSG")")"
assert_eq "the fake-completion check goes before the open-items check" "yes" "$(has "$(reason "$got")" "look unfinished")"
prompt p1 "$W3"
got="$(ev "$AON" stop "$(stop_in p1 "$W3" "$DONE_MSG")")"
assert_eq "...then the open-items check" "$OPEN_HEAD" "$(reason "$got" | head -1)"
prompt p1 "$W3"
got="$(ev "$AON" stop "$(stop_in p1 "$W3" "$DONE_MSG")")"
assert_eq "...then the unfinished-unit reminder" "yes" "$(has "$(reason "$got")" "nobody has asked Shepherd to merge it")"

# the ledger, and SessionEnd
LED="$TMP/ledger"
printf '{"ledger":{"enabled":true},"stopGuards":{"openItems":true}}' > "$TMP/ledger-on.json"
CFG="$TMP/ledger-on.json" edit_todo l1 "$R2" toolu_l1 "$R2/TODO.md" "" "- [ ] Open items: for the ledger
"
printf '%s' "$(stop_in l1 "$R2" "$DONE_MSG")" | CC_CONFIG_FILE="$TMP/ledger-on.json" CC_LEDGER_DIR="$LED" hook stop >/dev/null 2>&1
assert_eq "the ledger records the send-back as stop_guard, guard openItems, with the count and the first line" \
  "l1 openItems 1 open line: - [ ] Open items: for the ledger" \
  "$(cat "$LED"/*.jsonl 2>/dev/null | jq -r 'select(.type == "stop_guard") | "\(.key) \(.guard) \(.detail)"')"
tool pretooluse o1 "$R2" toolu_left Bash "$(jq -nc '{command:"cat TODO.md"}')"
jq -nc --arg c "$R2" '{session_id:"o1", cwd:$c}' | hook sessionend >/dev/null 2>&1
assert_absent "SessionEnd removes the session's record of its TODO lines" "$CC_GUARD_DIR/o1.todo-added"
assert_absent "...its once-marker" "$CC_GUARD_DIR/o1.openItems"
assert_absent "...and a before-snapshot left by a tool call that never finished" "$CC_GUARD_DIR/o1.todo-pre.toolu_left"

# the config: off unless switched on, listed with the other guards
assert_eq "CC_STOP_GUARDS runs question, fakeDone, openItems, unfinished in that order" "question fakeDone openItems unfinished" \
  "$( . "$ROOT/cc-lib.sh"; printf '%s' "$CC_STOP_GUARDS")"
assert_eq "defaults/cc-config.json doesn't switch it on" "false" "$(jq -r '.stopGuards.openItems // false' "$ROOT/defaults/cc-config.json")"

finish
