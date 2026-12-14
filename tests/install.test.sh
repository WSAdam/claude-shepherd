#!/usr/bin/env bash
# install.test.sh - exercise install.sh against a temp HOME-like layout: files
# copied, hooks merged (with a backup) preserving the user's own hooks, the
# init.lua dofile added, and a re-run is a no-op. CC_INSTALL_NO_APP=1 keeps it
# hermetic (no Shepherd.app built into ~/Applications).

. "$(dirname "$0")/lib.sh"

# Keep every install.sh call below hermetic and fast: without this the new pre-flight
# gate would re-enter `make test` -> run.sh -> this file -> install.sh, unbounded.
# The gate's own tests near the end clear it per-call to exercise the real thing.
export CC_INSTALL_SKIP_TESTS=1
# ...and never hand the companion extension to the real VS Code (bridge-build.test.sh
# covers packaging + install against a fake CLI).
export CC_INSTALL_NO_BRIDGE=1

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT

exists() {
  TESTS_RUN=$((TESTS_RUN + 1))
  if [ -e "$2" ]; then echo "ok   - $1"
  else TESTS_FAIL=$((TESTS_FAIL + 1)); echo "FAIL - $1 (missing $2)"; fi
}

# --- fresh install (no prior settings.json) ---
CDIR="$TMP/claude"; HSDIR="$TMP/hs"
CC_INSTALL_CLAUDE_DIR="$CDIR" CC_INSTALL_HS_DIR="$HSDIR" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1

exists "copies cc-lib.sh -> claude dir"     "$CDIR/cc-lib.sh"
exists "copies cc-approve.sh -> claude dir" "$CDIR/cc-approve.sh"
exists "copies cc-core.lua -> claude dir"   "$CDIR/cc-core.lua"
exists "copies dashboard -> hs dir"         "$HSDIR/claude-dashboard.lua"
exists "writes settings.json"               "$CDIR/settings.json"
assert_json "settings has our Stop hook" "$CDIR/settings.json" \
  '.hooks.Stop[0].hooks[0].command | contains("cc-status.sh")' "true"
# 2026-09-28: a turn that ends on an API error fires StopFailure instead of Stop -- unwired, the
# tile stayed "working" for good.
assert_json "a turn that ends on an API error reaches cc-status.sh (StopFailure)" "$CDIR/settings.json" \
  '.hooks.StopFailure[0].hooks[0].command | endswith("cc-status.sh\" stopfailure")' "true"
# 2026-10-02: a failed tool fires PostToolUseFailure instead of PostToolUse -- unwired, the failed tool
# stayed "in flight" for good and automated sends to the session were refused ("tool").
assert_json "a failed tool reaches cc-status.sh (PostToolUseFailure)" "$CDIR/settings.json" \
  '[.hooks.PostToolUseFailure[].hooks[].command | select(endswith("cc-status.sh\" posttoolusefailure"))] | length' "1"
# ...and an install from before it gains it on make setup, once, and a re-run changes nothing.
jq 'del(.hooks.PostToolUseFailure)' "$CDIR/settings.json" > "$CDIR/settings.json.old" && mv "$CDIR/settings.json.old" "$CDIR/settings.json"
CC_INSTALL_CLAUDE_DIR="$CDIR" CC_INSTALL_HS_DIR="$HSDIR" CC_INSTALL_NO_APP=1 bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "an older install gains the PostToolUseFailure hook on make setup" "$CDIR/settings.json" \
  '[.hooks.PostToolUseFailure[].hooks[].command | select(endswith("cc-status.sh\" posttoolusefailure"))] | length' "1"
ptf_once="$(cat "$CDIR/settings.json")"
CC_INSTALL_CLAUDE_DIR="$CDIR" CC_INSTALL_HS_DIR="$HSDIR" CC_INSTALL_NO_APP=1 bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "...and a re-run leaves settings.json as it was" "$ptf_once" "$(cat "$CDIR/settings.json")"
# The status update MUST be the FIRST command in the approval hooks, so the tile flips
# to "Needs you" immediately -- not blocked behind a slower popup / desktop notification /
# network push (which is exactly what left a session showing "Working" at a live prompt).
assert_json "PermissionRequest runs cc-status FIRST" "$CDIR/settings.json" \
  '.hooks.PermissionRequest[0].hooks[0].command | contains("cc-status.sh")' "true"
assert_json "Notification runs cc-status FIRST" "$CDIR/settings.json" \
  '.hooks.Notification[0].hooks[0].command | contains("cc-status.sh")' "true"
# The cc-approve.sh entry MUST carry a timeout above the gate's 120s poll, or
# Claude Code kills the hook at its 60s default mid-wait (panel clicks in the
# 60-120s window would then dead-end on a decision file nothing consumes).
assert_json "cc-approve.sh hook carries a 130s timeout" "$CDIR/settings.json" \
  '.hooks.PreToolUse[0].hooks[] | select(.command | contains("cc-approve.sh")) | .timeout' "130"
# cc-ask.sh holds a question for Shepherd for up to 3600s (2026-09-11): its own group, so it
# runs for AskUserQuestion only, with a timeout above that wait.
assert_json "cc-ask.sh runs for AskUserQuestion only" "$CDIR/settings.json" \
  '[.hooks.PreToolUse[] | select(.hooks[].command | contains("cc-ask.sh")) | .matcher] | join(",")' "AskUserQuestion"
assert_json "cc-ask.sh carries a 3630s timeout" "$CDIR/settings.json" \
  '.hooks.PreToolUse[].hooks[] | select(.command | contains("cc-ask.sh")) | .timeout' "3630"
exists "copies cc-ask.sh -> claude dir" "$CDIR/cc-ask.sh"
# 2026-09-28: one worktree, one agent -- the EnterWorktree guard runs in its own group, for that
# tool only, like cc-ask.sh.
assert_json "cc-worktree-guard.sh runs for EnterWorktree only" "$CDIR/settings.json" \
  '[.hooks.PreToolUse[] | select(.hooks[].command | contains("cc-worktree-guard.sh")) | .matcher] | join(",")' "EnterWorktree"
exists "copies cc-worktree-guard.sh -> claude dir" "$CDIR/cc-worktree-guard.sh"
# 2026-11-19: Claude Code's own prompts answered from the card -- cc-native.sh waits beside the tab's
# dialog for up to 3600s, in the PermissionRequest group Shepherd already owns, after cc-status.sh.
assert_json "cc-native.sh runs on PermissionRequest" "$CDIR/settings.json" \
  '[.hooks.PermissionRequest[].hooks[].command | select(contains("cc-native.sh"))] | length' "1"
assert_json "cc-native.sh carries a 3630s timeout" "$CDIR/settings.json" \
  '.hooks.PermissionRequest[].hooks[] | select(.command | contains("cc-native.sh")) | .timeout' "3630"
assert_json "...in the one PermissionRequest group, cc-status.sh still first" "$CDIR/settings.json" \
  '[(.hooks.PermissionRequest | length), (.hooks.PermissionRequest[0].hooks[0].command | contains("cc-status.sh"))] | map(tostring) | join(",")' "1,true"
exists "copies cc-native.sh -> claude dir" "$CDIR/cc-native.sh"
# ...and an install from before it gains it on make setup, once, and a re-run changes nothing.
jq '.hooks.PermissionRequest[0].hooks |= map(select(.command | contains("cc-native.sh") | not))' "$CDIR/settings.json" \
  > "$CDIR/settings.json.old" && mv "$CDIR/settings.json.old" "$CDIR/settings.json"
CC_INSTALL_CLAUDE_DIR="$CDIR" CC_INSTALL_HS_DIR="$HSDIR" CC_INSTALL_NO_APP=1 bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "an older install gains cc-native.sh on make setup, in its PermissionRequest group" "$CDIR/settings.json" \
  '[(.hooks.PermissionRequest | length), ([.hooks.PermissionRequest[0].hooks[] | select(.command | contains("cc-native.sh")) | .timeout] | join(","))] | map(tostring) | join(",")' "1,3630"
nat_once="$(cat "$CDIR/settings.json")"
CC_INSTALL_CLAUDE_DIR="$CDIR" CC_INSTALL_HS_DIR="$HSDIR" CC_INSTALL_NO_APP=1 bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "...and a re-run leaves settings.json as it was" "$nat_once" "$(cat "$CDIR/settings.json")"
# 2026-11-19: REQUIREMENT CHANGE -- resume at the limit reset was removed (Adam: "prune features I
# have no use for"): cc-resume.sh is no longer copied or wired, and every error still reaches cc-status.sh
assert_json "cc-resume.sh isn't wired any more" "$CDIR/settings.json" \
  '[.hooks.StopFailure[].hooks[] | select(.command | contains("cc-resume.sh"))] | length' "0"
assert_json "...and every error still reaches cc-status.sh first" "$CDIR/settings.json" \
  '.hooks.StopFailure[0].hooks[0].command | endswith("cc-status.sh\" stopfailure")' "true"
assert_eq "cc-resume.sh isn't copied any more" "gone" "$([ -e "$CDIR/cc-resume.sh" ] && echo there || echo gone)"
# ...and an install from before keeps neither its wiring nor its script: make setup strips them
RC="$TMP/retired-claude"; mkdir -p "$RC"; printf '#!/bin/bash\n' > "$RC/cc-resume.sh"
cat > "$RC/settings.json" <<'JSON'
{ "hooks": { "StopFailure": [
    { "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" stopfailure" } ] },
    { "matcher": "rate_limit", "hooks": [
      { "type": "command", "command": "bash \"$HOME/.claude/cc-resume.sh\"", "async": true, "asyncRewake": true, "timeout": 691200 } ] },
    { "matcher": "rate_limit", "hooks": [ { "type": "command", "command": "echo my own" } ] } ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$RC" CC_INSTALL_HS_DIR="$TMP/retired-hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "make setup unwires a retired hook (cc-resume.sh)" "$RC/settings.json" \
  '[.hooks.StopFailure[].hooks[] | select(.command | contains("cc-resume.sh"))] | length' "0"
assert_json "...drops the group it leaves empty, and keeps the user's own" "$RC/settings.json" \
  '[.hooks.StopFailure[] | .hooks | map(.command) | join(",")] | join("|")' 'bash "$HOME/.claude/cc-status.sh" stopfailure|echo my own'
assert_eq "...and deletes its leftover script" "gone" "$([ -e "$RC/cc-resume.sh" ] && echo there || echo gone)"
# 2026-11-19: REQUIREMENT CHANGE -- cc-send.sh was removed: it is no longer copied, or wired
assert_eq "cc-send.sh isn't copied any more" "gone" "$([ -e "$CDIR/cc-send.sh" ] && echo there || echo gone)"
# 2026-09-29: cc-ticket.sh -- cross-repo tickets (a command, not a hook)
exists "copies cc-ticket.sh -> claude dir" "$CDIR/cc-ticket.sh"
assert_eq "...and wires it to no hook" "0" "$(grep -c 'cc-ticket.sh' "$CDIR/settings.json")"
# 2026-09-29: auto-compact with notes -- every compaction (auto or /compact) reaches cc-status.sh
# precompact, which tells the summary the session's notes come back afterwards.
assert_json "a compaction reaches cc-status.sh (PreCompact, every trigger)" "$CDIR/settings.json" \
  '[.hooks.PreCompact[] | select((.matcher // "") == "") | .hooks[] | select(.command | endswith("cc-status.sh\" precompact"))] | length' "1"
assert_json "...once" "$CDIR/settings.json" \
  '[.hooks.PreCompact[].hooks[] | select(.command | contains("cc-status.sh"))] | length' "1"
exists "creates init.lua" "$HSDIR/init.lua"
assert_eq "init.lua has the dofile" "1" "$(grep -c 'claude-dashboard.lua' "$HSDIR/init.lua")"

# --- re-run is a no-op ---
before="$(cat "$CDIR/settings.json")"
CC_INSTALL_CLAUDE_DIR="$CDIR" CC_INSTALL_HS_DIR="$HSDIR" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "re-run: dofile not duplicated" "1" "$(grep -c 'claude-dashboard.lua' "$HSDIR/init.lua")"
assert_eq "re-run: settings unchanged" "$before" "$(cat "$CDIR/settings.json")"

# --- merge into an existing settings.json carrying the user's own hook ---
CDIR2="$TMP/claude2"; HSDIR2="$TMP/hs2"; mkdir -p "$CDIR2"
cat > "$CDIR2/settings.json" <<'JSON'
{ "model": "opus", "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR2" CC_INSTALL_HS_DIR="$HSDIR2" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "merge preserves user key"      "$CDIR2/settings.json" '.model' "opus"
assert_json "merge keeps user's Stop hook"  "$CDIR2/settings.json" '.hooks.Stop[0].hooks[0].command' "echo mine"
assert_json "merge appends our Stop hook"   "$CDIR2/settings.json" \
  '[.hooks.Stop[].hooks[].command] | any(contains("cc-status.sh"))' "true"
exists "merge made a backup" "$(ls "$CDIR2"/settings.json.bak.* 2>/dev/null | head -1)"

# --- F-005: a user's OWN cc-prefixed hook (cc-notify.sh) on a wired event must NOT
# suppress wiring ours. Regression-tests install.sh's jq mirror of OUR_HOOK_SCRIPTS,
# which the core.test.lua mergeHooks cases can't reach. ---
CDIR3="$TMP/claude3"; HSDIR3="$TMP/hs3"; mkdir -p "$CDIR3"
cat > "$CDIR3/settings.json" <<'JSON'
{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "bash $HOME/.claude/cc-notify.sh" } ] } ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR3" CC_INSTALL_HS_DIR="$HSDIR3" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "F-005: user's cc-notify.sh keeps its Stop hook" "$CDIR3/settings.json" \
  '[.hooks.Stop[].hooks[].command] | any(contains("cc-notify.sh"))' "true"
assert_json "F-005: ours still appended past the user's cc-* hook" "$CDIR3/settings.json" \
  '[.hooks.Stop[].hooks[].command] | any(contains("cc-status.sh"))' "true"
assert_json "F-005: Stop now has 2 groups (user + ours)" "$CDIR3/settings.json" \
  '.hooks.Stop | length' "2"
before3="$(cat "$CDIR3/settings.json")"
CC_INSTALL_CLAUDE_DIR="$CDIR3" CC_INSTALL_HS_DIR="$HSDIR3" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "F-005: re-run with ours present is a no-op" "$before3" "$(cat "$CDIR3/settings.json")"

# F-005 false positive (DOCUMENTED + accepted): the match is an UNANCHORED substring, so
# a user hook whose basename ENDS in cc-status.sh (my-cc-status.sh) is mistaken for ours
# and SUPPRESSES wiring for that event. Pin today's behavior -- if the regex is ever
# anchored, this assertion flips, forcing a doc update (see OUR_HOOK_SCRIPTS in cc-core.lua).
CDIR4="$TMP/claude4"; HSDIR4="$TMP/hs4"; mkdir -p "$CDIR4"
cat > "$CDIR4/settings.json" <<'JSON'
{ "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": "bash $HOME/.claude/my-cc-status.sh" } ] } ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR4" CC_INSTALL_HS_DIR="$HSDIR4" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "F-005 fp: my-cc-status.sh suppresses ours (Stop stays 1 group)" "$CDIR4/settings.json" \
  '.hooks.Stop | length' "1"
assert_json "F-005 fp: the user's my-cc-status.sh hook is intact" "$CDIR4/settings.json" \
  '.hooks.Stop[0].hooks[0].command | contains("my-cc-status.sh")' "true"
# Directly pin "ours was NOT wired" (catches ours sneaking in as a 2nd hook inside the
# existing group, which the group-count assert above would miss). Use the leading-slash
# form: our command is `bash "$HOME/.claude/cc-status.sh" ...` (contains "/cc-status.sh"),
# while the user's ".../my-cc-status.sh" does NOT -- so a bare contains("cc-status.sh")
# would be a tautology here.
assert_json "F-005 fp: ours (/cc-status.sh) was NOT wired" "$CDIR4/settings.json" \
  '[.hooks.Stop[].hooks[].command | select(contains("/cc-status.sh"))] | length' "0"

# --- timeout migration: an EXISTING install whose cc-approve.sh entry predates the
# timeout field gets it patched in place (the append-if-missing merge alone would
# skip PreToolUse because our scripts are already wired). ---
CDIR5="$TMP/claude5"; HSDIR5="$TMP/hs5"; mkdir -p "$CDIR5"
cat > "$CDIR5/settings.json" <<'JSON'
{ "hooks": { "PreToolUse": [ { "matcher": "", "hooks": [
  { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" pretooluse" },
  { "type": "command", "command": "bash \"$HOME/.claude/cc-approve.sh\"" } ] } ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR5" CC_INSTALL_HS_DIR="$HSDIR5" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "migration: existing cc-approve.sh entry gains timeout 130" "$CDIR5/settings.json" \
  '.hooks.PreToolUse[0].hooks[1].timeout' "130"
# 2026-09-11 requirement change: the migration now also adds cc-ask.sh's own group, so
# PreToolUse holds 2 groups; the matcher-"" group itself is still never duplicated.
assert_json "migration: PreToolUse group not duplicated" "$CDIR5/settings.json" \
  '[.hooks.PreToolUse[] | select(.matcher == "")] | length' "1"
assert_json "migration: an older install gains cc-ask.sh in its own AskUserQuestion group" "$CDIR5/settings.json" \
  '[.hooks.PreToolUse[] | select(.matcher == "AskUserQuestion") | .hooks[].command | contains("cc-ask.sh")] | length' "1"
assert_json "migration: ...and never in the every-tool group" "$CDIR5/settings.json" \
  '[.hooks.PreToolUse[] | select(.matcher == "") | .hooks[].command | select(contains("cc-ask.sh"))] | length' "0"
# 2026-09-28: ...and cc-worktree-guard.sh's own EnterWorktree group, the same way.
assert_json "migration: an older install gains the worktree guard in its own EnterWorktree group" "$CDIR5/settings.json" \
  '[.hooks.PreToolUse[] | select(.matcher == "EnterWorktree") | .hooks[].command | contains("cc-worktree-guard.sh")] | length' "1"
assert_json "migration: ...the guard never lands in the every-tool group" "$CDIR5/settings.json" \
  '[.hooks.PreToolUse[] | select(.matcher == "") | .hooks[].command | select(contains("cc-worktree-guard.sh"))] | length' "0"
assert_json "migration: cc-status.sh entry untouched (no timeout)" "$CDIR5/settings.json" \
  '.hooks.PreToolUse[0].hooks[0] | has("timeout")' "false"
before5="$(cat "$CDIR5/settings.json")"
CC_INSTALL_CLAUDE_DIR="$CDIR5" CC_INSTALL_HS_DIR="$HSDIR5" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "migration: re-run is a no-op" "$before5" "$(cat "$CDIR5/settings.json")"

# 2026-09-28: every install since 2026-09-11 already has cc-ask.sh's own group -- the special case
# that added it once skipped the WHOLE step when it was there, so a later per-tool group (the
# worktree guard) would never have reached an existing install.
CDIR5b="$TMP/claude5b"; HSDIR5b="$TMP/hs5b"; mkdir -p "$CDIR5b"
cat > "$CDIR5b/settings.json" <<'JSON'
{ "hooks": { "PreToolUse": [
  { "matcher": "", "hooks": [
    { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" pretooluse" },
    { "type": "command", "command": "bash \"$HOME/.claude/cc-approve.sh\"", "timeout": 130 } ] },
  { "matcher": "AskUserQuestion", "hooks": [
    { "type": "command", "command": "bash \"$HOME/.claude/cc-ask.sh\"", "timeout": 3630 } ] } ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR5b" CC_INSTALL_HS_DIR="$HSDIR5b" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "upgrade: an install that has the question hook gains the worktree guard's group" "$CDIR5b/settings.json" \
  '[.hooks.PreToolUse[] | select(.matcher == "EnterWorktree")] | length' "1"
assert_json "upgrade: ...and the question hook's group isn't added twice" "$CDIR5b/settings.json" \
  '[.hooks.PreToolUse[] | select(.matcher == "AskUserQuestion")] | length' "1"

# --- the migration pass visits EVERY hooks event, so it must be SHAPE-PRESERVING
# for events the installer doesn't own: a foreign event carrying a stray
# non-object element + a foreign object entry, and an object-valued (hand-edited)
# event group, must round-trip untouched. The old pass silently DROPPED the
# stray element and reshaped object-valued groups into arrays. ---
# 2026-09-29 requirement change: this fixture's foreign event was PreCompact until Shepherd began
# wiring its own PreCompact hook (auto-compact, unit 16); PostCompact is still foreign, and the
# owned-event case is pinned just below.
CDIR7="$TMP/claude7"; HSDIR7="$TMP/hs7"; mkdir -p "$CDIR7"
cat > "$CDIR7/settings.json" <<'JSON'
{ "hooks": {
    "PostCompact": [ { "hooks": [ { "type": "command", "command": "echo hi" } ] },
                    "stray-note",
                    { "matcher": "x", "note": "foreign object, no hooks array" } ],
    "SubagentStop": { "matcher": "", "hooks": [ { "type": "command", "command": "echo obj" } ] }
} }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR7" CC_INSTALL_HS_DIR="$HSDIR7" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "shape: PostCompact keeps all 3 elements" "$CDIR7/settings.json" \
  '.hooks.PostCompact | length' "3"
assert_json "shape: stray non-object element survives" "$CDIR7/settings.json" \
  '.hooks.PostCompact[1]' "stray-note"
assert_json "shape: foreign object entry untouched" "$CDIR7/settings.json" \
  '.hooks.PostCompact[2].note' "foreign object, no hooks array"
assert_json "shape: object-valued event group stays an object" "$CDIR7/settings.json" \
  '.hooks.SubagentStop | type' "object"
assert_json "shape: object-valued group content intact" "$CDIR7/settings.json" \
  '.hooks.SubagentStop.hooks[0].command' "echo obj"
# ...while the normal merge still wired our hooks alongside the foreign events
assert_json "shape: our hooks still merged next to foreign events" "$CDIR7/settings.json" \
  '[.hooks.PreToolUse[].hooks[]?.command? // empty] | any(test("cc-approve\\.sh"))' "true"
# 2026-09-29: an event Shepherd now owns (PreCompact) that already holds the user's own group and
# a stray element keeps both, in place, and gains ours after them.
CDIR7b="$TMP/claude7b"; HSDIR7b="$TMP/hs7b"; mkdir -p "$CDIR7b"
cat > "$CDIR7b/settings.json" <<'JSON'
{ "hooks": { "PreCompact": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] }, "stray-note" ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR7b" CC_INSTALL_HS_DIR="$HSDIR7b" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "shape: the user's own PreCompact hook stays first" "$CDIR7b/settings.json" \
  '.hooks.PreCompact[0].hooks[0].command' "echo mine"
assert_json "shape: ...their stray element too" "$CDIR7b/settings.json" '.hooks.PreCompact[1]' "stray-note"
assert_json "shape: ...and ours is added after them" "$CDIR7b/settings.json" \
  '[.hooks.PreCompact[2:][] | .hooks[]?.command? // empty] | any(endswith("cc-status.sh\" precompact"))' "true"

# --- appending to a pre-existing init.lua WITHOUT a trailing newline must not glue
# the dofile onto the user's last line (invalid Lua that breaks their whole config). ---
CDIR6="$TMP/claude6"; HSDIR6="$TMP/hs6"; mkdir -p "$HSDIR6"
printf 'local x = 1' > "$HSDIR6/init.lua"   # no trailing \n
CC_INSTALL_CLAUDE_DIR="$CDIR6" CC_INSTALL_HS_DIR="$HSDIR6" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "newline-less init.lua: user's line intact" "local x = 1" "$(head -n 1 "$HSDIR6/init.lua")"
assert_eq "newline-less init.lua: dofile on its OWN line" "1" \
  "$(grep -Fxc 'dofile(os.getenv("HOME") .. "/.hammerspoon/claude-dashboard.lua")' "$HSDIR6/init.lua")"

# --- #19: an event group that already carries SOME of our scripts must still gain
# a newly-shipped sibling hook. Installs from the dc92a23/e4efe32 era wired
# Stop/Notification/PermissionRequest with only cc-status.sh (cc-popup.sh did not
# exist yet); the old merge skipped the whole template group whenever ANY of our
# scripts was present, leaving cc-popup unwired forever. The upgrade must append
# just the missing entries into the group we already own (matcher preserved),
# stay idempotent, and never duplicate what's already wired. ---
CDIR8="$TMP/claude8"; HSDIR8="$TMP/hs8"; mkdir -p "$CDIR8"
cat > "$CDIR8/settings.json" <<'JSON'
{ "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" stop" } ] } ],
    "Notification": [ { "matcher": "", "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" notification" } ] } ],
    "PermissionRequest": [ { "matcher": "", "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" permissionrequest" } ] } ],
    "PreToolUse": [ { "matcher": "", "hooks": [
      { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" pretooluse" },
      { "type": "command", "command": "bash \"$HOME/.claude/cc-approve.sh\"", "timeout": 130 } ] } ]
} }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR8" CC_INSTALL_HS_DIR="$HSDIR8" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "#19: old-era install gains the 3 cc-popup wirings" "3" \
  "$(grep -c 'cc-popup' "$CDIR8/settings.json")"
assert_json "#19: Stop gains cc-popup" "$CDIR8/settings.json" \
  '[.hooks.Stop[].hooks[].command] | any(contains("cc-popup.sh"))' "true"
assert_json "#19: Notification gains cc-popup" "$CDIR8/settings.json" \
  '[.hooks.Notification[].hooks[].command] | any(contains("cc-popup.sh"))' "true"
assert_json "#19: PermissionRequest gains cc-popup" "$CDIR8/settings.json" \
  '[.hooks.PermissionRequest[].hooks[].command] | any(contains("cc-popup.sh"))' "true"
# appended INTO the group we own, not as a duplicate group
assert_json "#19: Stop stays one group" "$CDIR8/settings.json" '.hooks.Stop | length' "1"
assert_json "#19: PermissionRequest stays one group" "$CDIR8/settings.json" \
  '.hooks.PermissionRequest | length' "1"
assert_json "#19: the owned group's matcher is preserved" "$CDIR8/settings.json" \
  '.hooks.PermissionRequest[0].matcher' ""
# the already-wired entries were not duplicated
assert_json "#19: cc-status not duplicated in Stop" "$CDIR8/settings.json" \
  '[.hooks.Stop[].hooks[].command | select(contains("cc-status.sh"))] | length' "1"
assert_json "#19: PreToolUse (fully wired) untouched" "$CDIR8/settings.json" \
  '.hooks.PreToolUse[0].hooks | length' "2"
# events absent from the old install are still added wholesale
assert_json "#19: missing events still merged (SessionStart)" "$CDIR8/settings.json" \
  '[.hooks.SessionStart[].hooks[].command] | any(contains("cc-status.sh"))' "true"
before8="$(cat "$CDIR8/settings.json")"
CC_INSTALL_CLAUDE_DIR="$CDIR8" CC_INSTALL_HS_DIR="$HSDIR8" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "#19: re-run is a no-op (no duplicate popup entries)" "$before8" "$(cat "$CDIR8/settings.json")"
# a user's own group on the same event is untouched; ours receives the append
CDIR9="$TMP/claude9"; HSDIR9="$TMP/hs9"; mkdir -p "$CDIR9"
cat > "$CDIR9/settings.json" <<'JSON'
{ "hooks": { "Stop": [
    { "hooks": [ { "type": "command", "command": "echo mine" } ] },
    { "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" stop" } ] }
] } }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR9" CC_INSTALL_HS_DIR="$HSDIR9" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "#19: user's own group untouched by the per-entry upgrade" "$CDIR9/settings.json" \
  '.hooks.Stop[0].hooks | length' "1"
assert_json "#19: cc-popup lands in OUR group, not the user's" "$CDIR9/settings.json" \
  '[.hooks.Stop[1].hooks[].command] | any(contains("cc-popup.sh"))' "true"

# --- 2026-11-19 (mining round 4, muster): a cc-popup.sh entry wired before its approval /
# complete argument existed stayed as it was on every make setup -- the merge matches hooks by
# script name, so it read as wired -- and the popup hook never learned which event fired it.
# An entry of ours that is exactly the template's command minus its trailing arguments is
# upgraded to the template's; any other command a user wrote is left alone. ---
CDIR10="$TMP/claude10"; HSDIR10="$TMP/hs10"; mkdir -p "$CDIR10"
cat > "$CDIR10/settings.json" <<'JSON'
{ "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" stop" },
                           { "type": "command", "command": "bash \"$HOME/.claude/cc-popup.sh\" \"${CLAUDE_PROJECT_DIR:-$PWD}\"" } ] },
              { "hooks": [ { "type": "command", "command": "echo mine" } ] } ],
    "Notification": [ { "matcher": "", "hooks": [
      { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" notification" },
      { "type": "command", "command": "bash \"$HOME/.claude/cc-popup.sh\" \"${CLAUDE_PROJECT_DIR:-$PWD}\"" } ] } ],
    "PermissionRequest": [ { "matcher": "", "hooks": [
      { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" permissionrequest" },
      { "type": "command", "command": "bash \"$HOME/.claude/cc-popup.sh\" \"${CLAUDE_PROJECT_DIR:-$PWD}\"" } ] } ]
} }
JSON
CC_INSTALL_CLAUDE_DIR="$CDIR10" CC_INSTALL_HS_DIR="$HSDIR10" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
POP='bash "$HOME/.claude/cc-popup.sh" "${CLAUDE_PROJECT_DIR:-$PWD}"'
assert_json "old cc-popup.sh entry gains its argument on make setup: Stop's says complete" "$CDIR10/settings.json" \
  '[.hooks.Stop[].hooks[].command | select(contains("cc-popup.sh"))] | join("|")' "$POP complete"
assert_json "...Notification's says approval" "$CDIR10/settings.json" \
  '[.hooks.Notification[].hooks[].command | select(contains("cc-popup.sh"))] | join("|")' "$POP approval"
assert_json "...and PermissionRequest's says approval" "$CDIR10/settings.json" \
  '[.hooks.PermissionRequest[].hooks[].command | select(contains("cc-popup.sh"))] | join("|")' "$POP approval"
assert_json "...a user's own Stop hook is untouched" "$CDIR10/settings.json" '.hooks.Stop[1].hooks[0].command' "echo mine"
assert_json "...and cc-status.sh's own entries keep their argument" "$CDIR10/settings.json" \
  '[.hooks.Stop[].hooks[].command | select(contains("cc-status.sh"))] | join("|")' 'bash "$HOME/.claude/cc-status.sh" stop'
before10="$(cat "$CDIR10/settings.json")"
CC_INSTALL_CLAUDE_DIR="$CDIR10" CC_INSTALL_HS_DIR="$HSDIR10" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "...and a re-run changes nothing" "$before10" "$(cat "$CDIR10/settings.json")"

# --- #21: installs must replace files by same-dir rename (new inode), never an
# in-place cp/redirect truncate -- a hook process mid-execution (a cc-approve.sh
# waiter blocked in its 120s poll) keeps reading its old inode instead of garbled
# new bytes. Pin: the destination inode CHANGES across a re-install, content is
# intact, exec bits survive, and no dot-temps are left behind. ---
ino_of() { ls -i "$1" 2>/dev/null | awk '{print $1}'; }
ino_app_before="$(ino_of "$CDIR/cc-approve.sh")"
ino_dash_before="$(ino_of "$HSDIR/claude-dashboard.lua")"
CC_INSTALL_CLAUDE_DIR="$CDIR" CC_INSTALL_HS_DIR="$HSDIR" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "#21: hook script re-installed onto a NEW inode (rename, not truncate)" "changed" \
  "$([ -n "$ino_app_before" ] && [ "$(ino_of "$CDIR/cc-approve.sh")" != "$ino_app_before" ] && echo changed)"
assert_eq "#21: dashboard re-installed onto a NEW inode" "changed" \
  "$([ -n "$ino_dash_before" ] && [ "$(ino_of "$HSDIR/claude-dashboard.lua")" != "$ino_dash_before" ] && echo changed)"
assert_eq "#21: re-installed script content intact" "same" \
  "$(cmp -s "$ROOT/cc-approve.sh" "$CDIR/cc-approve.sh" && echo same)"
assert_eq "#21: exec bit preserved across the rename install" "exec" \
  "$([ -x "$CDIR/cc-approve.sh" ] && echo exec)"
assert_eq "#21: no dot-temp files left in the claude dir" "0" \
  "$(find "$CDIR" -name '.*.tmp.*' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "#21: no dot-temp files left in the hs dir" "0" \
  "$(find "$HSDIR" -name '.*.tmp.*' 2>/dev/null | wc -l | tr -d ' ')"
# the settings.json rewrite (CDIR8 went through a real merge) is temp+rename too:
# no .settings.json.tmp.* scratch left behind, and the merged file is valid JSON
assert_eq "#21: no settings.json temp left after a real merge" "0" \
  "$(find "$CDIR8" -name '.settings.json.tmp.*' 2>/dev/null | wc -l | tr -d ' ')"
assert_eq "#21: merged settings.json is valid JSON" "0" \
  "$(jq -e . "$CDIR8/settings.json" >/dev/null 2>&1; echo $?)"

# --- tooling check (`install.sh --tools-only`, powers `make doctor`): reports status,
# is NON-INTERACTIVE without a tty (never blocks tests/`make setup`), offers (prints) the
# brew command for a missing optional accelerator, and NEVER hard-fails. Simulate
# "brew present, fd missing" with a controlled PATH: the real jq plus STUB rg/brew executables
# (the check only asks `command -v`; 2026-09-15: symlinking the host's rg/brew made this
# suite, and so `make setup`, fail on a machine without them). No fd. ---
TOOLDIR="$TMP/tools"; mkdir -p "$TOOLDIR"
ln -sf "$(command -v jq)" "$TOOLDIR/jq"
for b in rg brew; do printf '#!/bin/sh\nexit 0\n' > "$TOOLDIR/$b"; chmod +x "$TOOLDIR/$b"; done
# fd, lua and node intentionally absent: sysbin_without scrubs them out of the system
# dirs by name, so "missing" holds on Linux too (apt puts lua/node in /usr/bin).
TOUT="$TMP/tools.out"
NOTOOLS="$(sysbin_without "$TMP/sysbin-notools" fd lua luac node nodejs)"
PATH="$TOOLDIR:$NOTOOLS" bash "$ROOT/install.sh" --tools-only </dev/null >"$TOUT" 2>&1
assert_eq "tools-only: exits 0 (a missing optional never hard-fails)" "0" "$?"
assert_eq "tools-only: prints the tooling header" "1" "$(grep -Fc 'Tooling check' "$TOUT")"
assert_eq "tools-only: jq reported present with its path" "1" "$(grep -Fc "$TOOLDIR/jq" "$TOUT")"
assert_eq "tools-only: rg reported present with its path" "1" "$(grep -Fc "$TOOLDIR/rg" "$TOUT")"
assert_eq "tools-only: fd reported missing (degrades to find)" "1" "$(grep -Fc 'degrades to find' "$TOUT")"
assert_eq "tools-only: non-interactive -> prints 'brew install fd' (no prompt, no hang)" "1" "$(grep -Fc 'brew install fd' "$TOUT")"
assert_eq "tools-only: did NOT run the prompt text" "0" "$(grep -Fc 'install fd now with Homebrew' "$TOUT")"
# --tools-only exits before any copy/merge: a temp claude dir must NOT be created
assert_eq "tools-only: touches no config (early exit before copy)" "0" \
  "$([ -e "$TMP/tools-claude" ] && echo 1 || echo 0)"

# tools-only also reports lua and Hammerspoon.app. lua present (real PATH) vs absent
# (the controlled TOOLDIR above has no lua), and the app probe is a directory check
# redirected via CC_INSTALL_HAMMERSPOON_APP.
# 2026-09-15 requirement change: node is reported the same way, so each tool's line is
# counted on its own name rather than by the shared wording.
assert_eq "tools-only: lua reported missing when absent from PATH" "1" \
  "$(grep -Ec 'lua +MISSING \(required to run the tests\)' "$TOUT")"
assert_eq "tools-only: node reported missing when absent from PATH" "1" \
  "$(grep -Ec 'node +MISSING \(required to run the tests\)' "$TOUT")"
FAKEHS="$TMP/Hammerspoon.app"; mkdir -p "$FAKEHS"
HSOUT="$TMP/hs-present.out"
CC_INSTALL_HAMMERSPOON_APP="$FAKEHS" bash "$ROOT/install.sh" --tools-only </dev/null >"$HSOUT" 2>&1
assert_eq "tools-only: Hammerspoon.app reported present with its path" "1" "$(grep -Fc "$FAKEHS" "$HSOUT")"
HSOUT2="$TMP/hs-absent.out"
CC_INSTALL_HAMMERSPOON_APP="$TMP/nope.app" bash "$ROOT/install.sh" --tools-only </dev/null >"$HSOUT2" 2>&1
assert_eq "tools-only: Hammerspoon.app reported missing when absent" "1" \
  "$(grep -Fc 'Hammerspoon.app MISSING' "$HSOUT2")"
assert_eq "tools-only: still exits 0 with Hammerspoon missing (never hard-fails)" "0" "$?"

# --- pre-flight test gate: aborts BEFORE settings.json/init.lua when the suite is red,
# proceeds when green, and is bypassable. A fake `make` on a PATH-double stands in for
# the real suite (and touches a sentinel, so we can prove it was/wasn't invoked). ---
MAKEDIR="$TMP/fakemake"; mkdir -p "$MAKEDIR"
SENTINEL="$TMP/make-ran"
for b in lua node jq cp mv mkdir chmod date grep tail printf basename find; do
  src="$(command -v "$b" 2>/dev/null)"; [ -n "$src" ] && ln -sf "$src" "$MAKEDIR/$b"
done
write_fake_make() {  # $1 = exit code
  cat > "$MAKEDIR/make" <<EOF
#!/usr/bin/env bash
touch "$SENTINEL"
exit $1
EOF
  chmod +x "$MAKEDIR/make"
}

# gate aborts on a failing suite
write_fake_make 1; rm -f "$SENTINEL"
GCDIR="$TMP/gate-fail-claude"; GHDIR="$TMP/gate-fail-hs"
CC_INSTALL_SKIP_TESTS= CC_INSTALL_CLAUDE_DIR="$GCDIR" CC_INSTALL_HS_DIR="$GHDIR" CC_INSTALL_NO_APP=1 \
  PATH="$MAKEDIR:/usr/bin:/bin" bash "$ROOT/install.sh" >"$TMP/gate-fail.out" 2>&1
assert_eq "gate: a red suite exits nonzero" "1" "$?"
assert_eq "gate: prints the abort message" "1" "$(grep -Fc 'pre-flight tests failed' "$TMP/gate-fail.out")"
# 2026-09-17 live: a coworker's install ended "SOME TESTS FAILED" with the failing test scrolled
# thousands of lines up, so nobody could say what broke. The abort names the failures and the log.
cat > "$MAKEDIR/make" <<EOF
#!/usr/bin/env bash
touch "$SENTINEL"
echo "ok   - fine one"; echo "FAIL - alpha broke"
for i in \$(seq 1 300); do echo "ok   - filler \$i"; done
echo "FAIL - beta broke"; echo "❌ SOME TESTS FAILED"
exit 1
EOF
chmod +x "$MAKEDIR/make"; ln -sf "$(command -v seq)" "$MAKEDIR/seq"; ln -sf "$(command -v tee)" "$MAKEDIR/tee"
CC_INSTALL_SKIP_TESTS= CC_INSTALL_CLAUDE_DIR="$TMP/gate-list-claude" CC_INSTALL_HS_DIR="$TMP/gate-list-hs" CC_INSTALL_NO_APP=1 \
  CC_INSTALL_TEST_LOG="$TMP/gate-list.log" PATH="$MAKEDIR:/usr/bin:/bin" bash "$ROOT/install.sh" >"$TMP/gate-list.out" 2>&1
tail_after_abort="$(sed -n '/pre-flight tests failed/,$p' "$TMP/gate-list.out")"
assert_eq "gate: the abort lists each failing test after the message" "2" \
  "$(printf '%s\n' "$tail_after_abort" | grep -cE '^ *FAIL - (alpha|beta) broke')"
assert_eq "gate: ...and says where the full test log is" "1" \
  "$(printf '%s\n' "$tail_after_abort" | grep -Fc "$TMP/gate-list.log")"
assert_eq "gate: ...which holds the whole run" "1" "$(grep -c 'filler 300' "$TMP/gate-list.log" 2>/dev/null || true)"
# 2026-09-17: in a real run grep called the log "Binary file ... matches" and listed nothing
cat > "$MAKEDIR/make" <<EOF
#!/usr/bin/env bash
printf 'ok   - a\\0b\\n'; echo "FAIL - gamma broke"; exit 1
EOF
chmod +x "$MAKEDIR/make"
CC_INSTALL_SKIP_TESTS= CC_INSTALL_CLAUDE_DIR="$TMP/gate-bin-claude" CC_INSTALL_HS_DIR="$TMP/gate-bin-hs" CC_INSTALL_NO_APP=1 \
  CC_INSTALL_TEST_LOG="$TMP/gate-bin.log" PATH="$MAKEDIR:/usr/bin:/bin" bash "$ROOT/install.sh" >"$TMP/gate-bin.out" 2>&1
assert_eq "gate: a log grep would call binary still lists the failing test" "1" \
  "$(sed -n '/pre-flight tests failed/,$p' "$TMP/gate-bin.out" | grep -ac 'FAIL - gamma broke')"
write_fake_make 1
# 2026-09-15 requirement change: the copy ran BEFORE the gate, so a red suite still put the
# untested hook scripts where the already-wired hooks run them. A red suite now copies nothing.
assert_eq "gate: a red suite copies no hook scripts into the claude dir" "0" \
  "$([ -e "$GCDIR/cc-lib.sh" ] && echo 1 || echo 0)"
assert_eq "gate: a red suite copies no dashboard into the hammerspoon dir" "0" \
  "$([ -e "$GHDIR/claude-dashboard.lua" ] && echo 1 || echo 0)"
assert_eq "gate: settings.json NOT written" "0" "$([ -e "$GCDIR/settings.json" ] && echo 1 || echo 0)"
assert_eq "gate: init.lua dofile NOT added" "0" "$([ -e "$GHDIR/init.lua" ] && echo 1 || echo 0)"

# gate proceeds on a green suite
write_fake_make 0; rm -f "$SENTINEL"
GCDIR2="$TMP/gate-ok-claude"; GHDIR2="$TMP/gate-ok-hs"
CC_INSTALL_SKIP_TESTS= CC_INSTALL_CLAUDE_DIR="$GCDIR2" CC_INSTALL_HS_DIR="$GHDIR2" CC_INSTALL_NO_APP=1 \
  PATH="$MAKEDIR:/usr/bin:/bin" bash "$ROOT/install.sh" >"$TMP/gate-ok.out" 2>&1
assert_eq "gate: a green suite writes settings.json" "1" \
  "$([ -e "$GCDIR2/settings.json" ] && echo 1 || echo 0)"
assert_eq "gate: a green suite adds the init.lua dofile" "1" \
  "$(grep -Fc 'claude-dashboard.lua' "$GHDIR2/init.lua" 2>/dev/null || echo 0)"
assert_eq "gate: prints the pass message" "1" "$(grep -Fc 'pre-flight tests passed' "$TMP/gate-ok.out")"

# --skip-tests bypasses the gate entirely — `make` is never even invoked (sentinel absent)
write_fake_make 1; rm -f "$SENTINEL"
GCDIR3="$TMP/gate-skip-claude"; GHDIR3="$TMP/gate-skip-hs"
CC_INSTALL_SKIP_TESTS= CC_INSTALL_CLAUDE_DIR="$GCDIR3" CC_INSTALL_HS_DIR="$GHDIR3" CC_INSTALL_NO_APP=1 \
  PATH="$MAKEDIR:/usr/bin:/bin" bash "$ROOT/install.sh" --skip-tests >"$TMP/gate-skip.out" 2>&1
assert_eq "gate: --skip-tests installs despite a red suite" "1" \
  "$([ -e "$GCDIR3/settings.json" ] && echo 1 || echo 0)"
assert_eq "gate: --skip-tests never invokes make at all" "0" \
  "$([ -e "$SENTINEL" ] && echo 1 || echo 0)"
assert_eq "gate: --skip-tests prints the skip notice" "1" \
  "$(grep -Fc 'pre-flight tests skipped' "$TMP/gate-skip.out")"

# CC_INSTALL_SKIP_TESTS=1 is the env-var spelling of the same bypass
rm -f "$SENTINEL"
GCDIR4="$TMP/gate-env-claude"; GHDIR4="$TMP/gate-env-hs"
CC_INSTALL_SKIP_TESTS=1 CC_INSTALL_CLAUDE_DIR="$GCDIR4" CC_INSTALL_HS_DIR="$GHDIR4" CC_INSTALL_NO_APP=1 \
  PATH="$MAKEDIR:/usr/bin:/bin" bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "gate: CC_INSTALL_SKIP_TESTS=1 bypasses too" "1" \
  "$([ -e "$GCDIR4/settings.json" ] && echo 1 || echo 0)"
assert_eq "gate: env bypass never invokes make either" "0" \
  "$([ -e "$SENTINEL" ] && echo 1 || echo 0)"

# a missing `lua` aborts cleanly (cannot verify => do not touch config). Like the fd
# case above, lua is scrubbed out of the system dirs by name rather than assumed absent
# -- apt ships /usr/bin/lua and /usr/bin/luac on Linux.
NOLUA="$TMP/nolua"; mkdir -p "$NOLUA"
for b in jq node; do src="$(command -v "$b" 2>/dev/null)"; [ -n "$src" ] && ln -sf "$src" "$NOLUA/$b"; done
# The fake `make`, never the real one: the gate must abort on the missing lua BEFORE it
# reaches `make test`, and the sentinel proves it. 2026-09-17: with the real make here and
# lua reachable (Linux), install.sh ran the suite -- from inside the suite -- and recursed.
write_fake_make 0; rm -f "$SENTINEL"
ln -sf "$MAKEDIR/make" "$NOLUA/make"
NOLUASYS="$(sysbin_without "$TMP/sysbin-nolua" lua luac)"
GCDIR5="$TMP/gate-nolua-claude"; GHDIR5="$TMP/gate-nolua-hs"
CC_INSTALL_SKIP_TESTS= CC_INSTALL_CLAUDE_DIR="$GCDIR5" CC_INSTALL_HS_DIR="$GHDIR5" CC_INSTALL_NO_APP=1 \
  PATH="$NOLUA:$NOLUASYS" bash "$ROOT/install.sh" >"$TMP/gate-nolua.out" 2>&1
assert_eq "gate: missing lua exits nonzero" "1" "$?"
assert_eq "gate: missing lua prints 'cannot verify'" "1" \
  "$(grep -Fc 'cannot verify: lua not found' "$TMP/gate-nolua.out")"
assert_eq "gate: missing lua writes no settings.json" "0" \
  "$([ -e "$GCDIR5/settings.json" ] && echo 1 || echo 0)"
assert_eq "gate: missing lua aborts before make is ever invoked" "0" \
  "$([ -e "$SENTINEL" ] && echo 1 || echo 0)"

# ---- make install swaps scripts in with a rename (2026-09-11) ----
# `make install` used plain `cp`, which rewrites a script IN PLACE: bash reads a script lazily
# from its open fd, so a hook running at that moment (a gate waiter, a waiting merge request)
# resumed at its byte offset inside the NEW file. A rename leaves the running copy intact.
MCDIR="$TMP/make-claude"; MHDIR="$TMP/make-hs"; mkdir -p "$MCDIR" "$MHDIR"
printf 'old\n' > "$MCDIR/cc-approve.sh"; printf 'old\n' > "$MCDIR/cc-merge.sh"
# 2026-09-19: the Lua pair was still going in with a plain `cp` -- an in-place truncate of a
# 1MB file that Hammerspoon's pathwatcher can reload mid-write, loading half a chunk. The rule
# the target states for the hooks applies to these two as well; install.sh already did it.
printf 'old\n' > "$MHDIR/claude-dashboard.lua"; printf 'old\n' > "$MHDIR/cc-core.lua"
ino_of_mk() { ls -i "$1" 2>/dev/null | awk '{print $1}'; }
mk_dash_ino="$(ino_of_mk "$MHDIR/claude-dashboard.lua")"
mk_core_ino="$(ino_of_mk "$MHDIR/cc-core.lua")"
exec 7< "$MCDIR/cc-approve.sh"       # a "running hook" holding the old file open
make -C "$ROOT" --no-print-directory install HS_DIR="$MHDIR" CLAUDE_DIR="$MCDIR" NO_TAB_BRIDGE=1 >/dev/null 2>&1
assert_eq "make install: exit 0" "0" "$?"
assert_eq "make install: a script already running keeps reading its own copy" "old" "$(cat <&7)"
exec 7<&-
cmp -s "$ROOT/cc-approve.sh" "$MCDIR/cc-approve.sh" && got=new || got=stale
assert_eq "make install: ...while the new copy is in place" "new" "$got"
cmp -s "$ROOT/cc-merge.sh" "$MCDIR/cc-merge.sh" && [ -x "$MCDIR/cc-merge.sh" ] && got=yes || got=no
assert_eq "make install: ships cc-merge.sh, executable" "yes" "$got"
ls -a "$MCDIR" | grep -q '\.tmp\.' && got=leftovers || got=clean
assert_eq "make install: leaves no temp files behind" "clean" "$got"
exists "install.sh: ships cc-merge.sh too" "$CDIR/cc-merge.sh"
exists "install.sh: ships cc-fleet.sh too" "$CDIR/cc-fleet.sh"
exists "install.sh: ships cc-commits.sh too" "$CDIR/cc-commits.sh"
[ -x "$MCDIR/cc-commits.sh" ] && cmp -s "$ROOT/cc-commits.sh" "$MCDIR/cc-commits.sh" && got=yes || got=no
assert_eq "make install: ships cc-commits.sh, executable" "yes" "$got"
[ -x "$MCDIR/cc-ask.sh" ] && cmp -s "$ROOT/cc-ask.sh" "$MCDIR/cc-ask.sh" && got=yes || got=no
assert_eq "make install: ships cc-ask.sh, executable" "yes" "$got"
[ -x "$MCDIR/cc-worktree-guard.sh" ] && cmp -s "$ROOT/cc-worktree-guard.sh" "$MCDIR/cc-worktree-guard.sh" && got=yes || got=no
assert_eq "make install: ships cc-worktree-guard.sh, executable" "yes" "$got"
assert_eq "make install: the dashboard lands on a NEW inode too (rename, not truncate)" "changed" \
  "$([ -n "$mk_dash_ino" ] && [ "$(ino_of_mk "$MHDIR/claude-dashboard.lua")" != "$mk_dash_ino" ] && echo changed)"
assert_eq "make install: ...and so does cc-core.lua" "changed" \
  "$([ -n "$mk_core_ino" ] && [ "$(ino_of_mk "$MHDIR/cc-core.lua")" != "$mk_core_ino" ] && echo changed)"
cmp -s "$ROOT/claude-dashboard.lua" "$MHDIR/claude-dashboard.lua" && got=new || got=stale
assert_eq "make install: ...with the new dashboard really in place" "new" "$got"
ls -a "$MHDIR" | grep -q '\.tmp\.' && got=leftovers || got=clean
assert_eq "make install: leaves no temp files in the hammerspoon dir" "clean" "$got"

# ---- make reload never blocks a deploy (2026-09-11) ----
# The reload drops Hammerspoon's IPC port; an `hs -c` caught mid-reply then waited forever
# (a deploy sat 10 minutes on it). The recipe waits ~10s at most, then stops the client.
FAKEBIN="$TMP/fakehs"; mkdir -p "$FAKEBIN"
# `exec`, deliberately, and the capture below is a file rather than "$(...)". Together they
# cost the suite ~15 minutes of pure dead wait per run until 2026-09-17. Without `exec` the
# recipe's kill reaches the wrapper shell and orphans `sleep 300` onto init; a command
# substitution then stays open until EVERY descendant closes the write end, so the reader sat
# out the whole 300s that make had finished with after 10. install-hermetic re-runs this suite
# twice, so that happened three times per `make test`: 16m32s -> 1m15s in an ubuntu container,
# 8m36s -> 2m07s on macOS. It also surfaced as this test intermittently going red at 336s and
# 613s, which is how it was found.
printf '#!/bin/sh\nexec sleep 300\n' > "$FAKEBIN/hs"; chmod +x "$FAKEBIN/hs"
start=$(date +%s)
PATH="$FAKEBIN:$PATH" make -C "$ROOT" --no-print-directory reload >"$TMP/reload.out" 2>&1
took=$(( $(date +%s) - start ))
out="$(cat "$TMP/reload.out")"
# Two assertions, and both earn their place. The message is the deterministic one: the
# recipe can only print it after the wait loop gives up and kills the client. The wall
# clock stays at 15s against a ~10s budget -- it is what would catch the cap itself
# regressing (a cap that fired at 45s would print the same message and satisfy any looser
# bound). It was briefly raised to 60s while this test was going red at 336s under load;
# that turned out to be the capture pipe and the orphaned sleep above, not a tight bound,
# so the bound goes back. If it ever flakes at 15s again, that is a finding to report --
# not a number to raise.
case "$out" in *"hung after sending and was stopped"*) got=stopped ;; *) got="$out" ;; esac
assert_eq "make reload: a hung hs CLI is stopped, not waited on" "stopped" "$got"
[ "$took" -le 15 ] && got=returned || got="blocked ${took}s"
assert_eq "make reload: a hung hs CLI can't block it" "returned" "$got"
case "$out" in *"hung"*) got=says ;; *) got=silent ;; esac
assert_eq "make reload: ...and it says the CLI hung" "says" "$got"
pgrep -f "$FAKEBIN/hs" >/dev/null && got=left || got=stopped
assert_eq "make reload: ...the hung client is stopped" "stopped" "$got"
printf '#!/bin/sh\nexit 0\n' > "$FAKEBIN/hs"
out="$(PATH="$FAKEBIN:$PATH" make -C "$ROOT" --no-print-directory reload 2>&1)"
case "$out" in *"Hammerspoon reloading (config re-read)"*) got=ok ;; *) got="$out" ;; esac
assert_eq "make reload: a normal reload still reports success" "ok" "$got"
printf '#!/bin/sh\nexit 1\n' > "$FAKEBIN/hs"
out="$(PATH="$FAKEBIN:$PATH" make -C "$ROOT" --no-print-directory reload 2>&1)"
case "$out" in *"not available"*) got=warns ;; *) got="$out" ;; esac
assert_eq "make reload: a failing hs CLI still warns" "warns" "$got"

# ---- installer bugs from the 2026-09-15 review ----
F="$TMP/fx"; mkdir -p "$F"

# 2026-09-15: run.sh calls `node` for ~10 suites, but neither the tooling check nor the gate named
# it, so a machine without node got "pre-flight tests failed" and a wall of "command not found".
# (Once the gate checks node, the gate tests above need node in their PATH double too.)
NONODE="$F/nojs-bin"; mkdir -p "$NONODE"
for b in lua jq; do src="$(command -v "$b" 2>/dev/null)"; [ -n "$src" ] && ln -sf "$src" "$NONODE/$b"; done
# node scrubbed out of the system dirs by name -- apt puts /usr/bin/node on Linux, so a
# literal "/usr/bin:/bin" tail handed this test the very tool it is proving absent.
NONODESYS="$(sysbin_without "$F/sysbin-nonode" node nodejs)"
PATH="$NONODE:$NONODESYS" bash "$ROOT/install.sh" --tools-only </dev/null >"$F/nojs-tools.out" 2>&1
assert_eq "tooling check names node when it's missing (the test gate needs it)" "named" \
  "$(grep -q 'node' "$F/nojs-tools.out" && echo named || echo silent)"
printf '#!/usr/bin/env bash\ntouch "%s"\nexit 0\n' "$F/nojs-make-ran" > "$NONODE/make"; chmod +x "$NONODE/make"
CC_INSTALL_SKIP_TESTS= CC_INSTALL_CLAUDE_DIR="$F/nojs-claude" CC_INSTALL_HS_DIR="$F/nojs-hs" CC_INSTALL_NO_APP=1 \
  PATH="$NONODE:$NONODESYS" bash "$ROOT/install.sh" </dev/null >"$F/nojs-gate.out" 2>&1
rc=$?
assert_eq "gate: a missing node stops the install and says so, before the suite runs" "stopped" \
  "$([ "$rc" -ne 0 ] && grep -q 'node' "$F/nojs-gate.out" && [ ! -e "$F/nojs-make-ran" ] && echo stopped || echo ran)"

# 2026-09-15: the merge wrote a temp file and renamed it over settings.json, so a symlinked
# (dotfiles-managed) settings.json became a plain file and the dotfiles copy never got the hooks.
LC="$F/link-claude"; mkdir -p "$LC" "$F/dotfiles"
echo '{"model":"opus"}' > "$F/dotfiles/settings.json"
ln -s "$F/dotfiles/settings.json" "$LC/settings.json"
CC_INSTALL_CLAUDE_DIR="$LC" CC_INSTALL_HS_DIR="$F/link-hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "a symlinked settings.json stays a symlink after the hook merge" "link" \
  "$([ -L "$LC/settings.json" ] && echo link || echo file)"
assert_json "...and the file it points to gains the hooks" "$F/dotfiles/settings.json" \
  '[.hooks.Stop[]?.hooks[]?.command] | any(contains("cc-status.sh"))' "true"

# 2026-09-15: install_file's cp failure was never checked (no set -e), so a checkout missing
# cc-ask.sh printed "copied" and "install complete", exit 0, with the hook wired to a missing file.
PR="$F/partial-repo"; mkdir -p "$PR"
# 2026-09-28: the checkout copy carries SHIPPED too, so the install stops on cc-ask.sh itself.
cp "$ROOT"/install.sh "$ROOT"/settings-hooks.json "$ROOT"/SHIPPED "$ROOT"/cc-*.sh "$ROOT"/cc-core.lua "$ROOT"/cc-scrub.js "$ROOT"/claude-dashboard.lua "$ROOT"/CHANGELOG.md "$PR/"
rm "$PR/cc-ask.sh"
CC_INSTALL_CLAUDE_DIR="$F/partial-claude" CC_INSTALL_HS_DIR="$F/partial-hs" CC_INSTALL_NO_APP=1 \
  bash "$PR/install.sh" </dev/null >"$F/partial.out" 2>&1
rc=$?
assert_eq "a checkout missing a hook script fails the install (nonzero exit)" "fail" \
  "$([ "$rc" -ne 0 ] && echo fail || echo ok)"
assert_eq "...and never prints install complete" "0" "$(grep -c 'install complete' "$F/partial.out")"
assert_eq "...and names the missing script" "1" "$(grep -c 'cc-ask.sh is missing' "$F/partial.out")"
# ...and a checkout without the list itself stops the same way, before anything is copied.
rm "$PR/SHIPPED"; cp "$ROOT/cc-ask.sh" "$PR/"
CC_INSTALL_CLAUDE_DIR="$F/noship-claude" CC_INSTALL_HS_DIR="$F/noship-hs" CC_INSTALL_NO_APP=1 \
  bash "$PR/install.sh" </dev/null >"$F/noship.out" 2>&1
rc=$?
assert_eq "a checkout without SHIPPED fails the install, saying so, having copied nothing" "stopped" \
  "$([ "$rc" -ne 0 ] && grep -q 'SHIPPED is missing' "$F/noship.out" && [ ! -e "$F/noship-claude/cc-lib.sh" ] && echo stopped || echo ran)"

# 2026-09-15: the no-op check compared jq's re-serialisation with the raw file, so a fully wired
# settings.json in any other layout (4-space indent) was rewritten and backed up on every run.
IC="$F/indent-claude"; mkdir -p "$IC"
jq --indent 4 . "$CDIR/settings.json" > "$IC/settings.json"
before_i="$(cat "$IC/settings.json")"
CC_INSTALL_CLAUDE_DIR="$IC" CC_INSTALL_HS_DIR="$F/indent-hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "a fully wired settings.json in another layout is left byte-for-byte alone" "$before_i" "$(cat "$IC/settings.json")"
assert_eq "...and no backup is made" "0" "$(ls "$IC" | grep -c '\.bak\.')"

# 2026-09-15: an object-valued Stop group made jq's `+` fail, and the installer reported the
# valid JSON as "couldn't parse", pointing the user at the wrong problem.
OC="$F/obj-claude"; mkdir -p "$OC"
echo '{"hooks":{"Stop":{"hooks":[{"type":"command","command":"echo mine"}]}}}' > "$OC/settings.json"
CC_INSTALL_CLAUDE_DIR="$OC" CC_INSTALL_HS_DIR="$F/obj-hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >"$F/obj.out" 2>&1
assert_eq "valid JSON with an object-valued Stop group is never reported as unparseable" "0" \
  "$(grep -c "couldn't parse" "$F/obj.out")"
assert_json "...and the user's object-valued Stop group is left intact" "$OC/settings.json" \
  '.hooks.Stop.hooks[0].command' "echo mine"

# 2026-09-15: patch_approve only added a timeout when none was set, so an existing cc-approve.sh
# entry at 60s kept it, and Claude Code killed the 120s approval wait halfway.
TC="$F/t60-claude"; mkdir -p "$TC"
cat > "$TC/settings.json" <<'JSON'
{ "hooks": { "PreToolUse": [ { "matcher": "", "hooks": [
  { "type": "command", "command": "bash \"$HOME/.claude/cc-status.sh\" pretooluse" },
  { "type": "command", "command": "bash \"$HOME/.claude/cc-approve.sh\"", "timeout": 60 } ] } ] } }
JSON
CC_INSTALL_CLAUDE_DIR="$TC" CC_INSTALL_HS_DIR="$F/t60-hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "an existing cc-approve.sh timeout under 130s is raised to 130" "$TC/settings.json" \
  '.hooks.PreToolUse[0].hooks[1].timeout' "130"

# 2026-09-15: the dofile check was a bare grep for "claude-dashboard.lua", so a commented-out
# line counted as installed and a re-install never re-added the dashboard.
CH="$F/comment-hs"; mkdir -p "$CH"
printf -- '-- dofile(os.getenv("HOME") .. "/.hammerspoon/claude-dashboard.lua")\n' > "$CH/init.lua"
CC_INSTALL_CLAUDE_DIR="$F/comment-claude" CC_INSTALL_HS_DIR="$CH" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "a commented-out dashboard line doesn't count: install adds a live dofile" "1" \
  "$(grep -Fxc 'dofile(os.getenv("HOME") .. "/.hammerspoon/claude-dashboard.lua")' "$CH/init.lua")"

# 2026-09-15: add-to-dock.sh built the tile's file:// URL from the raw path, so an app under a
# path with a space (a HOME like "/Users/Jane Doe") got an unencoded URL the Dock can't resolve.
# defaults/killall/xattr are doubles: the real Dock is never touched.
DB="$F/dock-bin"; mkdir -p "$DB"
cat > "$DB/defaults" <<EOF
#!/bin/sh
[ "\$1" = write ] && echo "\$*" >> "$F/defaults.calls"
exit 0
EOF
printf '#!/bin/sh\nexit 0\n' > "$DB/killall"; printf '#!/bin/sh\nexit 0\n' > "$DB/xattr"
chmod +x "$DB/defaults" "$DB/killall" "$DB/xattr"
SPACED="$F/Jane Doe/Applications/Shepherd.app"; mkdir -p "$SPACED"
PATH="$DB:/usr/bin:/bin" bash "$ROOT/app/add-to-dock.sh" "$SPACED" >/dev/null 2>&1
assert_eq "add-to-dock: a path with a space is percent-encoded in the Dock tile's URL" "encoded" \
  "$(grep -q 'Jane%20Doe' "$F/defaults.calls" 2>/dev/null && echo encoded || echo raw)"

# 2026-09-15: step 1 ran `chmod +x "$CLAUDE_DIR"/cc-*.sh`, a glob over the whole dir, so a user's
# own cc-prefixed script in ~/.claude had its mode changed by an install that never shipped it.
MC="$F/mode-claude"; mkdir -p "$MC"
printf '#!/bin/sh\necho mine\n' > "$MC/cc-mine.sh"; chmod 644 "$MC/cc-mine.sh"
CC_INSTALL_CLAUDE_DIR="$MC" CC_INSTALL_HS_DIR="$F/mode-hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "a user's own cc-*.sh in the claude dir keeps its mode (install chmods only what it ships)" "644" \
  "$(stat -c '%a' "$MC/cc-mine.sh" 2>/dev/null || stat -f '%Lp' "$MC/cc-mine.sh")"

# ---- a fresh install gets Adam's working setup (2026-09-17) ----
# Handing Shepherd to a coworker: a fresh install should behave like Adam's machine -- his Shepherd
# settings, the Claude Code settings the worktree flow relies on, and the methodology his sessions
# follow -- without overwriting anything the user already set.
DF="$F/defaults"; mkdir -p "$DF"
count() { grep -cE "$1" "$2" 2>/dev/null || true; }   # grep -c already prints 0 on no match
CC_INSTALL_CLAUDE_DIR="$DF/claude" CC_INSTALL_HS_DIR="$DF/hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
# 2026-09-17: this compared two missing files as "same" when defaults/cc-config.json wasn't in the clone
assert_eq "fresh install: Shepherd settings are Adam's defaults" "same" \
  "$([ -s "$DF/claude/cc-config.json" ] && cmp -s <(jq -S . "$ROOT/defaults/cc-config.json") <(jq -S . "$DF/claude/cc-config.json") && echo same || echo different)"
assert_json "fresh install: ...which really launch sessions (spawn.live)" "$DF/claude/cc-config.json" '.spawn.live' "true"
assert_json "fresh install: worktrees branch from HEAD" "$DF/claude/settings.json" '.worktree.baseRef' "head"
assert_json "fresh install: Remote Control on at startup" "$DF/claude/settings.json" '.remoteControlAtStartup' "true"
assert_json "fresh install: push notifications on" "$DF/claude/settings.json" '.agentPushNotifEnabled' "true"
assert_json "fresh install: effort high" "$DF/claude/settings.json" '.effortLevel' "high"
assert_json "fresh install: the hooks are still wired" "$DF/claude/settings.json" \
  '[.hooks.Stop[].hooks[].command | contains("cc-status.sh")] | any' "true"
assert_eq "fresh install: CLAUDE.md gets the methodology in one marked block" "1" \
  "$(count 'shepherd-methodology:start' "$DF/claude/CLAUDE.md")"
assert_eq "fresh install: ...with the worktree flow and the test-first rules" "2" \
  "$(count '^## (Parallel Worktree Workflow|Test-First & Regression Fixtures)$' "$DF/claude/CLAUDE.md")"
# 2026-09-17: the secrets rules were prose in Adam's own CLAUDE.md only -- the shipped methodology
# carries them too, alongside the permissions.deny rules that now enforce them.
assert_eq "fresh install: ...and the secrets rules the deny list enforces" "1" \
  "$(count '^## Secrets & Environment Files$' "$DF/claude/CLAUDE.md")"
md_before="$(cat "$DF/claude/CLAUDE.md" 2>/dev/null)"
CC_INSTALL_CLAUDE_DIR="$DF/claude" CC_INSTALL_HS_DIR="$DF/hs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "re-run: the methodology block is not duplicated" "$md_before" "$(cat "$DF/claude/CLAUDE.md" 2>/dev/null)"

# the user's own choices win
UC="$DF/user"; mkdir -p "$UC"
printf '{"appearance":{"theme":"light"},"ledger":{"enabled":false}}\n' > "$UC/cc-config.json"
printf '{"effortLevel":"low","worktree":{"baseRef":"fresh"},"agentPushNotifEnabled":false}\n' > "$UC/settings.json"
printf '# my rules\n\nBe brief.\n' > "$UC/CLAUDE.md"
CC_INSTALL_CLAUDE_DIR="$UC" CC_INSTALL_HS_DIR="$DF/uhs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_json "existing Shepherd settings are never overwritten" "$UC/cc-config.json" '.appearance.theme' "light"
assert_json "a user's own effort level is kept" "$UC/settings.json" '.effortLevel' "low"
assert_json "a user's own worktree base is kept" "$UC/settings.json" '.worktree.baseRef' "fresh"
assert_json "a user's own false is kept (push notifications off)" "$UC/settings.json" '.agentPushNotifEnabled' "false"
assert_json "...while a setting they never made is added" "$UC/settings.json" '.remoteControlAtStartup' "true"
assert_eq "the user's own CLAUDE.md text is kept above the block" "# my rules" "$(head -n 1 "$UC/CLAUDE.md")"
assert_eq "...and the block is appended" "1" "$(count 'shepherd-methodology:end' "$UC/CLAUDE.md")"

# ---- upgrading: a Shepherd setting you never made is filled in (2026-09-19) ----
# An existing cc-config.json used to be skipped whole, so a machine that installed Shepherd
# before a feature shipped never saw its shipped default -- and three of them contradict the
# in-code fallback (spawn.editor vscode/terminal, spawn.live true/false, ledger.enabled
# true/false). A coworker who pulls a newer Shepherd would keep launching sessions into a
# terminal that never really starts. Same rule as the Claude Code settings above: fill only
# where they have no value of their own.
assert_json "upgrade: a Shepherd setting you never made is filled in (spawn.live)" \
  "$UC/cc-config.json" '.spawn.live' "true"
assert_json "upgrade: ...and the editor new sessions open in" "$UC/cc-config.json" '.spawn.editor' "vscode"
assert_json "upgrade: your own false is kept, never refilled (ledger stays off)" \
  "$UC/cc-config.json" '.ledger.enabled' "false"
# A whole section arrives -- and this one's leaves are all `false`, which pins the jq quirk
# that started this: paths(scalars) treats a false value as falsy and skips it, so every
# off-by-default setting we ship would have been left out of an upgraded config.
assert_json "upgrade: a whole section you never had arrives (notifications)" \
  "$UC/cc-config.json" '.notifications | type' "object"
assert_json "upgrade: ...including a default that ships as false" \
  "$UC/cc-config.json" '.notifications.banner.onDone' "false"
cfg_before="$(jq -S . "$UC/cc-config.json")"
CC_INSTALL_CLAUDE_DIR="$UC" CC_INSTALL_HS_DIR="$DF/uhs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "upgrade: a second run changes nothing" "$cfg_before" "$(jq -S . "$UC/cc-config.json")"
# A hand-edited config that isn't valid JSON is left exactly as it is -- never rewritten,
# never backed up over -- so the user can fix their typo.
BC="$DF/badcfg"; mkdir -p "$BC"
printf '{"appearance": {"theme": "light",}\n' > "$BC/cc-config.json"
CC_INSTALL_CLAUDE_DIR="$BC" CC_INSTALL_HS_DIR="$DF/bhs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "upgrade: a cc-config.json that isn't valid JSON is left untouched" \
  '{"appearance": {"theme": "light",}' "$(cat "$BC/cc-config.json")"

# an older block is replaced, text around it untouched
OB="$DF/old"; mkdir -p "$OB"
printf 'top\n<!-- shepherd-methodology:start -->\nstale rules\n<!-- shepherd-methodology:end -->\nbottom\n' > "$OB/CLAUDE.md"
CC_INSTALL_CLAUDE_DIR="$OB" CC_INSTALL_HS_DIR="$DF/ohs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "re-install replaces an older methodology block" "0" "$(grep -c 'stale rules' "$OB/CLAUDE.md")"
assert_eq "...keeping the text before it" "top" "$(head -n 1 "$OB/CLAUDE.md")"
assert_eq "...and after it" "bottom" "$(tail -n 1 "$OB/CLAUDE.md")"
assert_eq "...with the current methodology inside" "1" "$(grep -c '^## Parallel Worktree Workflow$' "$OB/CLAUDE.md")"

# someone who already keeps this methodology by hand (Adam) doesn't get a second copy
HB="$DF/hand"; mkdir -p "$HB"
printf '# Global\n\n## Parallel Worktree Workflow\n\nmine\n' > "$HB/CLAUDE.md"
CC_INSTALL_CLAUDE_DIR="$HB" CC_INSTALL_HS_DIR="$DF/hhs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "a CLAUDE.md that already has the worktree workflow gets no block" "0" \
  "$(grep -c 'shepherd-methodology:start' "$HB/CLAUDE.md")"

# ---- the shipped defaults deny the secrets paths (2026-09-17) ----
# The methodology states the secrets rules in prose only; nothing enforced them. The shipped
# defaults now carry a permissions.deny list. Step 3b's `paths(scalars)` walk is POSITIONAL for
# arrays, so a user with a deny list of their own would have kept theirs at index 0 and never got
# ours (and a shorter list would have been interleaved by index) -- deny merges as a union.
DENY_RULES=('Bash(git add -f:*)' 'Bash(git add --force:*)'
            'Write(**/.env.example)' 'Write(**/.env.sample)' 'Write(**/.env.template)')
deny_count() { # <settings.json> <rule> -> how many times the rule appears in permissions.deny
  jq -r --arg r "$2" '[.permissions.deny[]? | select(. == $r)] | length' "$1" 2>/dev/null
}
PD="$F/deny"; mkdir -p "$PD"
CC_INSTALL_CLAUDE_DIR="$PD/fresh" CC_INSTALL_HS_DIR="$PD/fhs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
for rule in "${DENY_RULES[@]}"; do
  assert_eq "fresh install denies $rule" "1" "$(deny_count "$PD/fresh/settings.json" "$rule")"
done

# a re-install must not append a second copy of anything
CC_INSTALL_CLAUDE_DIR="$PD/fresh" CC_INSTALL_HS_DIR="$PD/fhs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
for rule in "${DENY_RULES[@]}"; do
  assert_eq "re-run adds no duplicate of $rule" "1" "$(deny_count "$PD/fresh/settings.json" "$rule")"
done
assert_json "re-run leaves the deny list exactly the rules we ship" "$PD/fresh/settings.json" \
  '.permissions.deny | length' "${#DENY_RULES[@]}"

# a user who already keeps a deny list of their own
UD="$PD/user"; mkdir -p "$UD"
printf '%s\n' '{"permissions":{"deny":["Read(./secrets/**)","Bash(curl:*)"],"allow":["Bash(ls:*)"]},"effortLevel":"low"}' \
  > "$UD/settings.json"
CC_INSTALL_CLAUDE_DIR="$UD" CC_INSTALL_HS_DIR="$PD/uhs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "a user's own deny entries all survive the merge" "1 1" \
  "$(deny_count "$UD/settings.json" 'Read(./secrets/**)') $(deny_count "$UD/settings.json" 'Bash(curl:*)')"
for rule in "${DENY_RULES[@]}"; do
  assert_eq "...and they gain $rule" "1" "$(deny_count "$UD/settings.json" "$rule")"
done
assert_json "...their own entries keep their place at the front" "$UD/settings.json" \
  '.permissions.deny[0]' "Read(./secrets/**)"
assert_json "...their allow list is untouched" "$UD/settings.json" \
  '.permissions.allow | join(",")' "Bash(ls:*)"
assert_json "...and their other settings still win" "$UD/settings.json" '.effortLevel' "low"
assert_json "...while a setting they never made is still added" "$UD/settings.json" '.worktree.baseRef' "head"

# a user who already denies one of ours keeps one copy, not two
OD="$PD/overlap"; mkdir -p "$OD"
printf '%s\n' '{"permissions":{"deny":["Write(**/.env.sample)"]}}' > "$OD/settings.json"
CC_INSTALL_CLAUDE_DIR="$OD" CC_INSTALL_HS_DIR="$PD/ohs" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
assert_eq "a rule the user already denies is not added twice" "1" \
  "$(deny_count "$OD/settings.json" 'Write(**/.env.sample)')"
assert_json "...and the rest are added alongside it" "$OD/settings.json" \
  '.permissions.deny | length' "${#DENY_RULES[@]}"

# ---- upgrading: `make install` is not the upgrade command (2026-09-19) ----
# The only "after a change" command the README carried was `make install`, which copies files
# and nothing else. A release that ADDS a hook (as the held-question hook did) would land on
# disk and never run, because nothing rewrote settings.json. These pin the difference the
# README's Upgrading section now spells out, so the docs can't drift from it silently.
MI="$TMP/makeinstall"; mkdir -p "$MI/claude" "$MI/hs"
make -C "$ROOT" install CLAUDE_DIR="$MI/claude" HS_DIR="$MI/hs" NO_TAB_BRIDGE=1 >/dev/null 2>&1
exists "make install copies the hook scripts" "$MI/claude/cc-ask.sh"
assert_eq "make install alone wires NO hooks (it never writes settings.json)" "absent" \
  "$([ -e "$MI/claude/settings.json" ] && echo present || echo absent)"
assert_eq "...nor the default settings" "absent" \
  "$([ -e "$MI/claude/cc-config.json" ] && echo present || echo absent)"
assert_eq "...nor the methodology block" "absent" \
  "$([ -e "$MI/claude/CLAUDE.md" ] && echo present || echo absent)"
# ---- a ZIP download still installs (2026-09-19) ----
# The README's first install step offers "GitHub -> Code -> Download ZIP, then unzip", and
# install.sh gates on the full suite before it touches anything. But worktree-hygiene.test.sh
# asserts against the real checkout's git INDEX (`git ls-files`), which outside a repo exits
# 128 with empty output -- every "is tracked, so a clone can install" assertion read 0, the
# suite went red, and the double-click installer aborted on a copy that was perfectly fine.
# The index assertions are about what a CLONE ships, so outside a repo there is nothing to
# assert: they skip, loudly, and the rest of the suite still runs.
ZIPDIR="$TMP/zipcopy"; mkdir -p "$ZIPDIR"
(cd "$ROOT" && tar --exclude=.git --exclude=node_modules -cf - . 2>/dev/null) | (cd "$ZIPDIR" && tar -xf - 2>/dev/null)
assert_eq "(fixture: the unzipped copy has no .git)" "none" \
  "$([ -e "$ZIPDIR/.git" ] && echo present || echo none)"
exists "(fixture: ...but it does have the suite)" "$ZIPDIR/tests/worktree-hygiene.test.sh"
zip_out="$(cd "$ZIPDIR" && bash tests/worktree-hygiene.test.sh 2>&1)"; zip_rc=$?
assert_eq "the hygiene suite passes in a copy with no .git (a ZIP download)" "0" "$zip_rc"
assert_eq "...and says why it skipped the git-index checks" "yes" \
  "$(printf '%s' "$zip_out" | grep -qi 'skip' && echo yes || echo no)"
# ...while in a real checkout it still asserts them for real.
repo_out="$(cd "$ROOT" && bash tests/worktree-hygiene.test.sh 2>&1)"
assert_eq "...but in a real checkout it still checks the index" "yes" \
  "$(printf '%s' "$repo_out" | grep -q 'is tracked, so a clone can install' && echo yes || echo no)"

# 2026-09-28: requirement moved, not loosened -- the README became a short front page and the
# Upgrading section moved to docs/install.md. The same three checks follow it there, and the
# README's one-line Upgrade note is held to the same rule.
docs_up="$(sed -n '/^## Upgrading/,/^## Uninstall/p' "$ROOT/docs/install.md")"
assert_eq "docs/install.md has an Upgrading section" "yes" \
  "$([ -n "$docs_up" ] && echo yes || echo no)"
assert_eq "...telling you to run make setup" "yes" \
  "$(printf '%s' "$docs_up" | grep -q 'make setup' && echo yes || echo no)"
assert_eq "...and warning that make install is not enough" "yes" \
  "$(printf '%s' "$docs_up" | grep -q 'make install' && echo yes || echo no)"
readme_up="$(grep '^\*\*Upgrade\*\*' "$ROOT/README.md")"
assert_eq "the README's Upgrade line says make setup, not make install" "yes" \
  "$(printf '%s' "$readme_up" | grep -q 'make setup' && printf '%s' "$readme_up" | grep -q 'not `make install`' && echo yes || echo no)"

# ---- a release that adds a hook reaches an existing install (2026-09-28) ----
# install.sh's per-entry upgrade knew only cc-(status|approve|popup).sh, and only PreToolUse's
# per-tool groups were migrated, so a new script on an event Shepherd already owns -- or a new
# matcher group on any other event -- never reached a machine installed before it. newhook_repo
# (tests/lib.sh) is that next release: one more shipped hook, in the Stop group Shepherd owns and
# in a StopFailure group of its own.
NH="$(newhook_repo "$TMP/newhook-repo")"
NC="$TMP/newhook-claude"; NHS="$TMP/newhook-hs"; mkdir -p "$NC"
cat > "$NC/settings.json" <<'JSON'
{ "model": "opus", "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "echo mine" } ] } ],
    "PreCompact": [ { "hooks": [ { "type": "command", "command": "echo compacting" } ] } ] } }
JSON
# today's release first: the machine as it stands before the new hook ships
CC_INSTALL_CLAUDE_DIR="$NC" CC_INSTALL_HS_DIR="$NHS" CC_INSTALL_NO_APP=1 \
  bash "$ROOT/install.sh" >/dev/null 2>&1
stop_groups="$(jq '.hooks.Stop | length' "$NC/settings.json")"
CC_INSTALL_CLAUDE_DIR="$NC" CC_INSTALL_HS_DIR="$NHS" CC_INSTALL_NO_APP=1 \
  bash "$NH/install.sh" >/dev/null 2>&1
assert_json "make setup on an existing install adds a new hook script on an event Shepherd already uses (Stop)" \
  "$NC/settings.json" '[.hooks.Stop[].hooks[].command | select(contains("cc-newhook.sh"))] | length' "1"
assert_json "...into the Stop group Shepherd already owns" "$NC/settings.json" \
  '[.hooks.Stop[] | select(any(.hooks[]; .command | contains("cc-status.sh"))) | .hooks[].command | select(contains("cc-newhook.sh"))] | length' "1"
assert_json "...so Stop gains no group" "$NC/settings.json" '.hooks.Stop | length' "$stop_groups"
assert_json "...and the user's own Stop group is untouched" "$NC/settings.json" \
  '.hooks.Stop[0].hooks | map(.command) | join(",")' "echo mine"
assert_json "make setup on an existing install adds a new matcher group on StopFailure" "$NC/settings.json" \
  '[.hooks.StopFailure[] | select(.matcher == "rate_limit") | .hooks[].command | select(contains("cc-newhook.sh"))] | length' "1"
assert_json "...never inside the every-error StopFailure group" "$NC/settings.json" \
  '[.hooks.StopFailure[] | select((.matcher // "") == "") | .hooks[].command | select(contains("cc-newhook.sh"))] | length' "0"
assert_json "...which keeps its cc-status.sh hook" "$NC/settings.json" \
  '[.hooks.StopFailure[] | select((.matcher // "") == "") | .hooks[].command | select(contains("cc-status.sh"))] | length' "1"
assert_json "the user's own hook on an event Shepherd doesn't use survives the upgrade" "$NC/settings.json" \
  '.hooks.PreCompact[0].hooks[0].command' "echo compacting"
[ -x "$NC/cc-newhook.sh" ] && cmp -s "$NH/cc-newhook.sh" "$NC/cc-newhook.sh" && got=yes || got=no
assert_eq "install.sh copies a script added to SHIPPED, executable" "yes" "$got"
upgraded="$(cat "$NC/settings.json")"; baks="$(ls "$NC" | grep -c '\.bak\.')"
CC_INSTALL_CLAUDE_DIR="$NC" CC_INSTALL_HS_DIR="$NHS" CC_INSTALL_NO_APP=1 \
  bash "$NH/install.sh" >/dev/null 2>&1
assert_eq "a re-run after the upgrade leaves settings.json byte-identical" "$upgraded" "$(cat "$NC/settings.json")"
assert_eq "...and makes no backup" "$baks" "$(ls "$NC" | grep -c '\.bak\.')"
NMC="$TMP/newhook-make-claude"; NMH="$TMP/newhook-make-hs"; mkdir -p "$NMC" "$NMH"
make -C "$NH" --no-print-directory install CLAUDE_DIR="$NMC" HS_DIR="$NMH" NO_TAB_BRIDGE=1 >/dev/null 2>&1
[ -x "$NMC/cc-newhook.sh" ] && got=yes || got=no
assert_eq "make install ships a script added to SHIPPED, executable" "yes" "$got"

# ---- shipping a skill (2026-12-05) ----
# The repo shipped no skills, and couldn't: SHIPPED's files are copied by basename into ~/.claude,
# so skills/pm/SKILL.md could only have landed as ~/.claude/SKILL.md. A file tagged `skill` now
# goes to the same path under ~/.claude, by both installers, and a same-named skill that isn't
# Shepherd's (no shepherd-skill marker in its SKILL.md, or a symlinked folder) is never written into.
skill_tagged() { awk '$1 ~ /^[A-Za-z0-9]/ { for (i = 2; i <= NF; i++) if ($i == "skill") { print $1; next } }' "$1/SHIPPED" | LC_ALL=C sort; }
skills_in() { (cd "$1" 2>/dev/null && [ -d skills ] && find skills -type f | LC_ALL=C sort); }
NS="$(newskill_repo "$TMP/newskill-repo")"
SC="$TMP/skill-claude"; SHS="$TMP/skill-hs"
CC_INSTALL_CLAUDE_DIR="$SC" CC_INSTALL_HS_DIR="$SHS" CC_INSTALL_NO_APP=1 bash "$NS/install.sh" >"$TMP/skill.out" 2>&1
assert_eq "install.sh with a skill in SHIPPED: exit 0" "0" "$?"
assert_eq "install.sh copies exactly the files SHIPPED tags skill, to the same path under ~/.claude" \
  "$(skill_tagged "$NS")" "$(skills_in "$SC")"
cmp -s "$NS/skills/demo/SKILL.md" "$SC/skills/demo/SKILL.md" \
  && cmp -s "$NS/skills/demo/references/a.md" "$SC/skills/demo/references/a.md" && got=same || got=differ
assert_eq "...byte for byte" "same" "$got"
assert_eq "...never as a loose file in ~/.claude" "absent" \
  "$({ [ -e "$SC/SKILL.md" ] || [ -e "$SC/a.md" ]; } && echo present || echo absent)"
assert_eq "...leaving no temp files behind" "" "$(find "$SC/skills" -name '.*' -type f)"
before="$(cd "$SC" && find skills -type f -exec cksum {} + | LC_ALL=C sort)"
CC_INSTALL_CLAUDE_DIR="$SC" CC_INSTALL_HS_DIR="$SHS" CC_INSTALL_NO_APP=1 bash "$NS/install.sh" >/dev/null 2>&1
assert_eq "a re-run changes no skill file" "$before" "$(cd "$SC" && find skills -type f -exec cksum {} + | LC_ALL=C sort)"
SMC="$TMP/skill-make-claude"; SMH="$TMP/skill-make-hs"; mkdir -p "$SMC" "$SMH"
make -C "$NS" --no-print-directory install CLAUDE_DIR="$SMC" HS_DIR="$SMH" NO_TAB_BRIDGE=1 >"$TMP/skill-make.out" 2>&1
assert_eq "make install with a skill in SHIPPED: exit 0" "0" "$?"
assert_eq "make install copies the same skill files" "$(skill_tagged "$NS")" "$(skills_in "$SMC")"
assert_eq "...and wires nothing (it still never writes settings.json)" "absent" \
  "$([ -e "$SMC/settings.json" ] && echo present || echo absent)"
# someone else's skill of the same name
FC="$TMP/foreign-claude"; mkdir -p "$FC/skills/demo"
printf '%s\n' '---' 'name: demo' '---' 'my own demo skill' > "$FC/skills/demo/SKILL.md"
theirs="$(cksum < "$FC/skills/demo/SKILL.md")"
CC_INSTALL_CLAUDE_DIR="$FC" CC_INSTALL_HS_DIR="$TMP/foreign-hs" CC_INSTALL_NO_APP=1 bash "$NS/install.sh" >"$TMP/foreign.out" 2>&1
assert_eq "a same-named skill that isn't Shepherd's: the install still completes" "0" "$?"
assert_eq "...their SKILL.md is left byte for byte" "$theirs" "$(cksum < "$FC/skills/demo/SKILL.md")"
assert_eq "...and gains no file of ours" "skills/demo/SKILL.md" "$(cd "$FC" && find skills/demo -type f | LC_ALL=C sort)"
assert_eq "...and the install says it left that skill alone" "1" "$(grep -c "isn't Shepherd's" "$TMP/foreign.out")"
exists "...while everything else is installed" "$FC/cc-lib.sh"
make -C "$NS" --no-print-directory install CLAUDE_DIR="$FC" HS_DIR="$TMP/foreign-hs" NO_TAB_BRIDGE=1 >/dev/null 2>&1
assert_eq "make install leaves that skill alone too" "$theirs" "$(cksum < "$FC/skills/demo/SKILL.md")"
# a skill folder that is a symlink (a skill kept in someone's own repo) is never written through,
# even when the SKILL.md behind it carries the marker
LC="$TMP/link-claude"; mkdir -p "$LC/skills" "$TMP/elsewhere"
cp "$NS/skills/demo/SKILL.md" "$TMP/elsewhere/SKILL.md"
ln -s "$TMP/elsewhere" "$LC/skills/demo"
CC_INSTALL_CLAUDE_DIR="$LC" CC_INSTALL_HS_DIR="$TMP/link-hs" CC_INSTALL_NO_APP=1 bash "$NS/install.sh" >/dev/null 2>&1
assert_eq "a symlinked skill folder is never written through" "SKILL.md" "$(ls "$TMP/elsewhere" | tr '\n' ' ' | sed 's/ $//')"
# the checkout itself: a listed skill file that is missing, a SKILL.md with no marker, a path outside skills/<name>/
NS2="$(newskill_repo "$TMP/newskill-missing")"; rm "$NS2/skills/demo/references/a.md"
CC_INSTALL_CLAUDE_DIR="$TMP/skill-missing-claude" CC_INSTALL_HS_DIR="$TMP/skill-missing-hs" CC_INSTALL_NO_APP=1 \
  bash "$NS2/install.sh" >"$TMP/skill-missing.out" 2>&1
rc=$?
assert_eq "a checkout missing a listed skill file fails the install, naming it, having copied nothing" "stopped" \
  "$([ "$rc" -ne 0 ] && grep -q 'skills/demo/references/a.md is missing' "$TMP/skill-missing.out" && [ ! -e "$TMP/skill-missing-claude/cc-lib.sh" ] && echo stopped || echo ran)"
NS3="$(newskill_repo "$TMP/newskill-nomark")"
printf '%s\n' '---' 'name: demo' '---' 'no marker here' > "$NS3/skills/demo/SKILL.md"
CC_INSTALL_CLAUDE_DIR="$TMP/skill-nomark-claude" CC_INSTALL_HS_DIR="$TMP/skill-nomark-hs" CC_INSTALL_NO_APP=1 \
  bash "$NS3/install.sh" >"$TMP/skill-nomark.out" 2>&1
rc=$?
assert_eq "a shipped SKILL.md without the marker fails the install (a later install couldn't tell it was ours)" "stopped" \
  "$([ "$rc" -ne 0 ] && grep -q 'shepherd-skill' "$TMP/skill-nomark.out" && [ ! -e "$TMP/skill-nomark-claude/cc-lib.sh" ] && echo stopped || echo ran)"
NS4="$(newskill_repo "$TMP/newskill-badpath")"
printf 'cc-core.lua  skill\n' >> "$NS4/SHIPPED"
CC_INSTALL_CLAUDE_DIR="$TMP/skill-badpath-claude" CC_INSTALL_HS_DIR="$TMP/skill-badpath-hs" CC_INSTALL_NO_APP=1 \
  bash "$NS4/install.sh" >"$TMP/skill-badpath.out" 2>&1
assert_eq "a skill-tagged file outside skills/<name>/ fails the install" "stopped" \
  "$([ "$?" -ne 0 ] && [ ! -e "$TMP/skill-badpath-claude/cc-lib.sh" ] && echo stopped || echo ran)"

# ---- one list of shipped files (2026-09-28) ----
# The same file list was written out five times (the Makefile, both CLAUDE_FILES, the hygiene
# test, core.OUR_HOOK_SCRIPTS), so a new script could be copied by one installer and not the other,
# or copied and never removed. SHIPPED is the one list; these hold everything else to it.
shipped() { awk -v t="$1" '$1 ~ /^[A-Za-z0-9]/ { for (i = 2; i <= NF; i++) if ($i == t) { print $1; next } }' "$ROOT/SHIPPED" 2>/dev/null | LC_ALL=C sort; }
# (2026-12-05: skills/ holds the files tagged `skill`, held to the list just below)
listing() { (cd "$1" && ls -1 | grep -v -e '^settings\.json' -e '^cc-config\.json' -e '^CLAUDE\.md$' -e '^init\.lua$' -e '^skills$' | LC_ALL=C sort); }
assert_eq "SHIPPED names the files that go to ~/.claude" "yes" "$([ -n "$(shipped claude)" ] && echo yes || echo no)"
missing_src=""
for f in $(shipped claude) $(shipped hs); do [ -r "$ROOT/$f" ] || missing_src="$missing_src $f"; done
assert_eq "every file SHIPPED names is in the checkout" "" "$missing_src"
assert_eq "install.sh copies exactly SHIPPED's ~/.claude files" "$(shipped claude)" "$(listing "$DF/claude")"
assert_eq "install.sh copies exactly SHIPPED's ~/.hammerspoon files" "$(shipped hs)" "$(listing "$DF/hs")"
assert_eq "make install copies exactly SHIPPED's ~/.claude files" "$(shipped claude)" "$(listing "$MI/claude")"
assert_eq "make install copies exactly SHIPPED's ~/.hammerspoon files" "$(shipped hs)" "$(listing "$MI/hs")"
missing_src=""
for f in $(shipped skill); do [ -r "$ROOT/$f" ] || missing_src="$missing_src $f"; done
assert_eq "every skill file SHIPPED names is in the checkout" "" "$missing_src"
assert_eq "install.sh copies exactly SHIPPED's skill files" "$(shipped skill)" "$(skills_in "$DF/claude")"
assert_eq "make install copies exactly SHIPPED's skill files" "$(shipped skill)" "$(skills_in "$MI/claude")"
wired="$(jq -r '[.hooks[][].hooks[].command | capture("(?<n>cc-[a-z-]+\\.sh)").n] | unique | .[]' "$ROOT/settings-hooks.json")"
assert_eq "the scripts settings-hooks.json wires are exactly SHIPPED's hooks" "$(shipped hook)" "$wired"

finish
