#!/usr/bin/env bash
# capture.test.sh - a unit's own test run, captured by Shepherd's hook (2026-12-11, US-230).
# A merge gate with `capture` instead of `command` runs nothing: when the unit's session runs that
# command itself and it succeeds, cc-status.sh's PostToolUse records what Shepherd needs to count it
# as that commit's gate pass (core.capturedGate) in cc-merge/<key>.captured.json. Drives the REAL
# cc-status.sh in a throwaway git repo.

. "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
export CC_STATUS_DIR="$TMP/status" CC_MERGE_DIR="$TMP/cc-merge" CC_CONFIG_FILE="$TMP/cc-config.json"
mkdir -p "$CC_STATUS_DIR"
REPO="$TMP/repo"
git init -q -b main "$REPO"
printf 'x\n' > "$REPO/a.txt"
git -C "$REPO" add -A && git -C "$REPO" -c user.email=t@example.invalid -c user.name=t commit -qm init
HEAD_SHA="$(git -C "$REPO" rev-parse HEAD)"
TOP="$(git -C "$REPO" rev-parse --show-toplevel)"
printf '{"merge":{"gates":[{"match":{"project":"*repo*"},"capture":"deno task test"},{"match":{"project":"*other*"},"command":"make test"}]}}' > "$CC_CONFIG_FILE"
CS="$ROOT/cc-status.sh"
# post <key> <tool> <command> <stdout> [cwd]: a successful tool call's PostToolUse, as Claude Code sends it
post() {
  jq -nc --arg s "$1" --arg t "$2" --arg c "$3" --arg o "$4" --arg cwd "${5:-$REPO}" \
    '{session_id:$s, cwd:$cwd, hook_event_name:"PostToolUse", tool_name:$t, tool_use_id:"tu1",
      tool_input:{command:$c}, tool_response:{stdout:$o, stderr:"", interrupted:false, isImage:false}}' \
    | CLAUDE_CODE_ENTRYPOINT=claude-vscode bash "$CS" posttooluse >/dev/null 2>&1
}
# rec <key>: the whole record; cap <key>: its newest run (2026-12-14: the record keeps the last runs)
rec() { cat "$CC_MERGE_DIR/$1.captured.json" 2>/dev/null; }
cap() { rec "$1" | jq -c '.runs[-1] // empty' 2>/dev/null; }

post k1 Bash "deno task test > /tmp/t.txt 2>&1; tail -1 /tmp/t.txt" "ok | 12 passed (1 step) | 0 failed (3s)"
assert_eq "a successful run of the capture command is recorded" "yes" "$([ -n "$(cap k1)" ] && echo yes || echo no)"
assert_eq "...with the command as run" "deno task test > /tmp/t.txt 2>&1; tail -1 /tmp/t.txt" "$(cap k1 | jq -r .command)"
assert_eq "...the checkout it ran in" "$TOP" "$(cap k1 | jq -r .top)"
assert_eq "...its commit" "$HEAD_SHA" "$(cap k1 | jq -r .head)"
assert_eq "...nothing uncommitted" "true" "$(cap k1 | jq -r .clean)"
assert_eq "...and its output" "yes" "$(cap k1 | jq -r .output | grep -q '^ok | 12 passed' && echo yes || echo no)"

printf 'y\n' >> "$REPO/a.txt"
post k2 Bash "deno task test" "ok | 12 passed | 0 failed"
assert_eq "a run with uncommitted changes is recorded as not clean" "false" "$(cap k2 | jq -r .clean)"
git -C "$REPO" checkout -q -- a.txt

post k3 Bash "deno task check" "Checked 300 files"
assert_eq "a command no capture gate names is not recorded" "" "$(cap k3)"
post k4 Read "deno task test" "ok | 1 passed | 0 failed"
assert_eq "...nor another tool's call" "" "$(cap k4)"
post k5 Bash "make test" "-- a: 1 run, 0 failed --"
assert_eq "...nor a gate's own command (Shepherd runs those)" "" "$(cap k5)"
mkdir -p "$TMP/notgit"
post k6 Bash "deno task test" "ok | 1 passed | 0 failed" "$TMP/notgit"
assert_eq "...nor a run outside any git checkout" "" "$(cap k6)"

big="$(head -c 9000 /dev/zero | tr '\0' 'x')
ok | 99 passed | 0 failed"
post k7 Bash "deno task test" "$big"
assert_eq "a long output keeps its last 4000 characters, the summary included" "4000 yes" \
  "$(cap k7 | jq -r '.output | length') $(cap k7 | jq -r .output | grep -q 'ok | 99 passed' && echo yes || echo no)"

# ---- a mention is no run, and a run keeps the code it tested (2026-12-14) ----
# 2026-12-14: a Chargeback Sentinel unit's `cc-merge.sh request --tests "deno task test: 8291 passed"`
# was recorded over its real run, so the batch grant waited for Adam's click anyway.
post m1 Bash "deno task test 2>&1 | tail -3" "ok | 12 passed | 0 failed"
post m1 Bash "~/.claude/cc-merge.sh request --worktree $REPO --tests \"deno task test: 12 passed\"" "waiting for Adam"
assert_eq "a later command that mentions the capture doesn't replace the run" \
  "deno task test 2>&1 | tail -3" "$(rec m1 | jq -r '.runs[0].command')"
assert_eq "...both are kept, oldest first" "2" "$(rec m1 | jq -r '.runs | length')"
for n in 1 2 3 4 5 6 7 8 9; do post m2 Bash "deno task test # $n" "ok | $n passed | 0 failed"; done
assert_eq "the last 8 are kept" "8 deno task test # 2" "$(rec m2 | jq -r '.runs | length') $(rec m2 | jq -r '.runs[0].command')"

# 2026-12-14: a unit runs its suite, then commits -- its run had uncommitted changes and never counted
printf 'z\n' >> "$REPO/a.txt"; printf 'new\n' > "$REPO/b.txt"
post t1 Bash "deno task test" "ok | 12 passed | 0 failed"
assert_eq "a run with uncommitted changes leaves the session's staging as it was" \
  "$(printf ' M a.txt\n?? b.txt')" "$(git -C "$REPO" status --porcelain)"
git -C "$REPO" add -A && git -C "$REPO" -c user.email=t@example.invalid -c user.name=t commit -qm two
assert_eq "...and records the code it tested: the commit made of those changes holds the same" \
  "$(git -C "$REPO" rev-parse 'HEAD^{tree}')" "$(cap t1 | jq -r .tree)"
post t2 Bash "deno task test" "ok | 12 passed | 0 failed"
assert_eq "a run on a clean tree records its commit's code" "$(git -C "$REPO" rev-parse 'HEAD^{tree}')" "$(cap t2 | jq -r .tree)"

# ---- an output past Claude Code's cut (2026-12-14) ----
# 2026-12-14: a Chargeback Sentinel unit ran `deno task test 2>&1 > log; ...; grep passed log` -- Deno's
# progress lines (stderr) made the result 53.5KB, Claude Code kept the first 30,000 characters in stdout
# and saved the whole of it to a file (persistedOutputPath). The capture read the cut stdout's tail:
# "Check ..." lines, no summary, so the merge waited for Adam's click.
FAKEHOME="$TMP/home"; PERSIST="$FAKEHOME/.claude/projects/-r-CBS/s1/tool-results/b1.txt"
mkdir -p "$(dirname "$PERSIST")" "$TMP/elsewhere"
checks="$(for i in $(seq 1 700); do printf 'Check lib/module-%04d.test.ts\n' "$i"; done)"
printf '%s\nexit 0\nok | 8379 passed (12 steps) | 0 failed (2 ignored) (3m41s)\n' "$checks" > "$PERSIST"
cut30="$(printf '%s' "$checks" | head -c 30000)"
# post_cut <key> <persisted path>: a successful run whose stdout Claude Code cut, the whole of it saved
post_cut() {
  jq -nc --arg s "$1" --arg o "$cut30" --arg p "$2" --arg cwd "$REPO" \
    '{session_id:$s, cwd:$cwd, hook_event_name:"PostToolUse", tool_name:"Bash", tool_use_id:"tu1",
      tool_input:{command:"deno task test 2>&1 > /tmp/full.log; echo \"exit $?\"; grep passed /tmp/full.log"},
      tool_response:{stdout:$o, stderr:"", interrupted:false, isImage:false, persistedOutputPath:$p, persistedOutputSize:54798}}' \
    | HOME="$FAKEHOME" CLAUDE_CODE_ENTRYPOINT=claude-vscode bash "$CS" posttooluse >/dev/null 2>&1
}
post_cut p1 "$PERSIST"
assert_eq "a run past Claude Code's cut: its summary is read from the full output it saved" "yes" \
  "$(cap p1 | jq -r .output | grep -q '^ok | 8379 passed' && echo yes || echo no)"
cp "$PERSIST" "$TMP/elsewhere/b1.txt"
post_cut p2 "$TMP/elsewhere/b1.txt"
assert_eq "...but only from Claude Code's own tool-results folder, never a path elsewhere" "no" \
  "$(cap p2 | jq -r .output | grep -q '8379 passed' && echo yes || echo no)"
post_cut p3 "$FAKEHOME/.claude/projects/-r-CBS/s1/tool-results/gone.txt"
assert_eq "...and a saved file that's gone leaves the cut output, still recorded" "yes" \
  "$(cap p3 | jq -r .output | grep -q '^Check lib/module-' && echo yes || echo no)"

printf '{}' > "$CC_CONFIG_FILE"
post k8 Bash "deno task test" "ok | 1 passed | 0 failed"
assert_eq "with no capture gate configured, nothing is recorded" "" "$(cap k8)"

# both removers drop it with the session (the per-key merge file rule)
( . "$ROOT/cc-lib.sh"; cc_remove k1 )
assert_eq "cc_remove drops the session's captured run" "" "$(cap k1)"
grep -q 'key .. ".captured.json"' "$ROOT/claude-dashboard.lua" && got=yes || got=no
assert_eq "...and so does FX.removeStatus" "yes" "$got"

finish
