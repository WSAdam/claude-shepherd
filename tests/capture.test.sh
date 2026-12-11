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
cap() { cat "$CC_MERGE_DIR/$1.captured.json" 2>/dev/null; }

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

printf '{}' > "$CC_CONFIG_FILE"
post k8 Bash "deno task test" "ok | 1 passed | 0 failed"
assert_eq "with no capture gate configured, nothing is recorded" "" "$(cap k8)"

# both removers drop it with the session (the per-key merge file rule)
( . "$ROOT/cc-lib.sh"; cc_remove k1 )
assert_eq "cc_remove drops the session's captured run" "" "$(cap k1)"
grep -q 'key .. ".captured.json"' "$ROOT/claude-dashboard.lua" && got=yes || got=no
assert_eq "...and so does FX.removeStatus" "yes" "$got"

finish
