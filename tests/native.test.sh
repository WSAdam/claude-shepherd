#!/usr/bin/env bash
# native.test.sh - ~/.claude/cc-native.sh, the PermissionRequest hook that lets Adam answer Claude
# Code's OWN permission prompt -- and a plan's ExitPlanMode -- from the Shepherd card (2026-11-19).
#
# A live spike (VS Code extension, 2026-11-19) proved the shape: a PermissionRequest command hook runs
# BESIDE the tab's own dialog, and its JSON answer on stdout decides the call. A plan's bare allow is
# ignored; it takes updatedInput (the tool_input as given) + a setMode permission update. When the
# tab answers first Claude Code does NOT stop the hook, so the hook watches the transcript for a new
# tool_result and lets go. Two hooks of one session can wait at once, so the answer file is per
# NONCE: $CC_NATIVE_DIR/<key>.<nonce>.answer, claimed with mv; a hook only reads its own.
# Off by default (native.enabled, Adam's call): with it off the hook says nothing at once.
# Side-effect-free: status, native, ask and config under a temp dir.
source "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
export CC_STATUS_DIR="$TMP/status" CC_NATIVE_DIR="$TMP/native" CC_ASK_DIR="$TMP/ask" \
       CC_NATIVE_POLL=0.1 CC_CONFIG_FILE="$TMP/cc-config.json"
mkdir -p "$CC_STATUS_DIR"
H="$ROOT/cc-native.sh"
SF="$CC_STATUS_DIR/s1.json"
TP="$TMP/proj/transcript.jsonl"
mkdir -p "$TMP/proj"

opt_in() { printf '{"native":{"enabled":true}}' > "$CC_CONFIG_FILE"; }
TI_BASH='{"command":"git status","description":"Show working tree status"}'
TI_PLAN='{"plan":"# The plan\n1. Write the failing test\n2. Make it pass"}'
input() { # [tool] [tool_input json] -> a PermissionRequest event for session s1
  jq -nc --arg t "${1:-Bash}" --argjson ti "${2:-$TI_BASH}" --arg cwd "$TMP/proj" --arg tp "$TP" \
    '{session_id:"s1", cwd:$cwd, transcript_path:$tp, permission_mode:"default", prompt_id:"p1",
      hook_event_name:"PermissionRequest", tool_name:$t, tool_input:$ti, permission_suggestions:null}'
}
alive() { date +%s > "$CC_STATUS_DIR/.panel-alive"; }
run() { # <name> [tool] [tool_input] [wait]: the hook in the background; stdout/stderr/exit code under $TMP
  local n="$1"
  (input "${2:-}" "${3:-}" | CC_NATIVE_WAIT="${4:-20}" bash "$H" > "$TMP/out.$n" 2> "$TMP/err.$n"; echo $? > "$TMP/rc.$n") &
}
wait_nonce() { local i n; for i in $(seq 1 80); do n="$(jq -r '.native_nonce // empty' "$SF" 2>/dev/null)"; [ -n "$n" ] && { printf '%s' "$n"; return 0; }; sleep 0.1; done; return 1; }
answer() { # <nonce> <json body> : what Shepherd writes (FX.answerNative), atomically
  mkdir -p "$CC_NATIVE_DIR"
  printf '%s' "$2" > "$CC_NATIVE_DIR/s1.$1.answer.tmp" && mv "$CC_NATIVE_DIR/s1.$1.answer.tmp" "$CC_NATIVE_DIR/s1.$1.answer"
}
fresh() { # [tool]: a session sitting at Claude Code's own prompt for <tool>
  rm -rf "$CC_NATIVE_DIR" "$CC_ASK_DIR" "$SF" "$TMP"/out.* "$TMP"/rc.* "$TMP"/err.*
  jq -nc --arg t "${1:-Bash}" '{name:"proj", status:"approval", since:1, pending:{tool:$t, summary:"git status", message:"git status"}}' > "$SF"
  printf '{"type":"user","message":{"role":"user","content":"go"}}\n' > "$TP"
}
still_waiting() { # <name>: "waiting" if the hook hasn't exited yet
  [ -e "$TMP/rc.$1" ] && echo ended || echo waiting
}

# ---- off by default, and out of the way ----
fresh; alive; rm -f "$CC_CONFIG_FILE"
start=$(date +%s); out="$(input | CC_NATIVE_WAIT=20 bash "$H")"; took=$(( $(date +%s) - start ))
assert_eq "native.enabled absent: the hook says nothing (off by default)" "" "$out"
[ "$took" -le 2 ] && got=fast || got="slow (${took}s)"
assert_eq "...at once" "fast" "$got"
assert_eq "...and holds nothing" "" "$(jq -r '.native_nonce // empty' "$SF")"

fresh; alive; printf '{"native":{"enabled":false}}' > "$CC_CONFIG_FILE"
out="$(input | CC_NATIVE_WAIT=20 bash "$H")"
assert_eq "native.enabled false: nothing" "" "$out"
assert_eq "...nothing held" "" "$(jq -r '.native_nonce // empty' "$SF")"
opt_in

fresh; alive
out="$(input AskUserQuestion '{"questions":[{"question":"Which?","options":[{"label":"A"}]}]}' | CC_NATIVE_WAIT=20 bash "$H")"
assert_eq "AskUserQuestion is cc-ask.sh's: this hook says nothing" "" "$out"
assert_eq "...and holds nothing" "" "$(jq -r '.native_nonce // empty' "$SF")"

fresh; rm -f "$CC_STATUS_DIR/.panel-alive"
start=$(date +%s); out="$(input | CC_NATIVE_WAIT=20 bash "$H")"; took=$(( $(date +%s) - start ))
assert_eq "Shepherd not running: nothing, the tab's dialog answers" "" "$out"
[ "$took" -le 2 ] && got=fast || got="slow (${took}s)"
assert_eq "...with no wait" "fast" "$got"

fresh; echo 1 > "$CC_STATUS_DIR/.panel-alive"
out="$(input | CC_NATIVE_WAIT=20 bash "$H")"
assert_eq "a stale heartbeat counts as not running" "" "$out"
assert_eq "...nothing held" "" "$(jq -r '.native_nonce // empty' "$SF")"

fresh; alive; mkdir -p "$CC_ASK_DIR"; : > "$CC_ASK_DIR/.away"
start=$(date +%s); out="$(input | CC_NATIVE_WAIT=20 bash "$H" 2> "$TMP/err.away")"; took=$(( $(date +%s) - start ))
assert_eq "Adam away from the Mac: nothing held, nothing on stdout" "" "$out"
[ "$took" -le 2 ] && got=fast || got="slow (${took}s)"
assert_eq "...at once" "fast" "$got"
assert_eq "...no nonce on the card" "" "$(jq -r '.native_nonce // empty' "$SF")"
rm -f "$CC_ASK_DIR/.away"

# ---- held, then allowed from the card ----
fresh; alive
run a
N="$(wait_nonce)" || N=""
assert_eq "a held prompt publishes its nonce on the session" "yes" "$([ -n "$N" ] && echo yes || echo no)"
assert_eq "...and which tool it holds (native_tool)" "Bash" "$(jq -r '.native_tool // empty' "$SF")"
until_at="$(jq -r '.native_until // 0' "$SF")"; now=$(date +%s)
[ "$until_at" -ge $(( now + 15 )) ] && [ "$until_at" -le $(( now + 21 )) ] && got=yes || got="no ($until_at vs $now)"
assert_eq "...and when it lets go (native_until)" "yes" "$got"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"allow"}')"
wait_for "$TMP/rc.a" 80
assert_eq "an allow with the right nonce: exit 0" "0" "$(cat "$TMP/rc.a")"
assert_json "...a PermissionRequest decision" "$TMP/out.a" '.hookSpecificOutput.hookEventName' "PermissionRequest"
assert_json "...that allows the call" "$TMP/out.a" '.hookSpecificOutput.decision.behavior' "allow"
assert_json "...with no input or mode change for an ordinary tool" "$TMP/out.a" \
  '.hookSpecificOutput.decision | has("updatedInput") or has("updatedPermissions")' "false"
assert_eq "stdout is one JSON document and nothing else" "1" "$(jq -c . "$TMP/out.a" | wc -l | tr -d ' ')"
assert_eq "the nonce is spent once answered" "" "$(jq -r '.native_nonce // empty' "$SF")"
assert_eq "...and so are the until and the tool" "" "$(jq -r '(.native_until // "") | tostring' "$SF")$(jq -r '.native_tool // empty' "$SF")"
assert_eq "the card stops asking: the session reads working (the tool runs now)" "working" "$(jq -r '.status' "$SF")"
assert_eq "...with its pending gone" "null" "$(jq -r '.pending' "$SF")"
assert_absent "the answer is claimed (single use)" "$CC_NATIVE_DIR/s1.$N.answer"

# ---- denied from the card ----
fresh; alive
run b
N="$(wait_nonce)" || N=""
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"deny", note:"use git diff instead"}')"
wait_for "$TMP/rc.b" 80
assert_json "a deny refuses the call" "$TMP/out.b" '.hookSpecificOutput.decision.behavior' "deny"
case "$(jq -r '.hookSpecificOutput.decision.message' "$TMP/out.b")" in
  *"use git diff instead"*) got=carried ;; *) got="lost: $(cat "$TMP/out.b")" ;; esac
assert_eq "...carrying Adam's note to the session as the reason" "carried" "$got"
assert_eq "...and the session reads working again" "working" "$(jq -r '.status' "$SF")"

fresh; alive
run c
N="$(wait_nonce)" || N=""
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"deny"}')"
wait_for "$TMP/rc.c" 80
assert_json "a deny with no note still refuses" "$TMP/out.c" '.hookSpecificOutput.decision.behavior' "deny"
case "$(jq -r '.hookSpecificOutput.decision.message' "$TMP/out.c")" in
  *Shepherd*) got=says ;; *) got="silent: $(cat "$TMP/out.c")" ;; esac
assert_eq "...with a message that says where it came from" "says" "$got"

# ---- a plan (ExitPlanMode): Auto / Accept edits / Ask before edits, or keep planning ----
for mode in auto acceptEdits default; do
  fresh ExitPlanMode; alive
  run "p-$mode" ExitPlanMode "$TI_PLAN"
  N="$(wait_nonce)" || N=""
  answer "$N" "$(jq -nc --arg n "$N" --arg m "$mode" '{nonce:$n, verdict:"allow", mode:$m}')"
  wait_for "$TMP/rc.p-$mode" 80
  assert_json "plan approved with $mode: allowed" "$TMP/out.p-$mode" '.hookSpecificOutput.decision.behavior' "allow"
  assert_json "...with the plan handed back as given (a bare allow is ignored)" "$TMP/out.p-$mode" \
    '.hookSpecificOutput.decision.updatedInput.plan' "$(printf '%s' "$TI_PLAN" | jq -r .plan)"
  assert_json "...and the session's mode set to $mode" "$TMP/out.p-$mode" \
    '.hookSpecificOutput.decision.updatedPermissions | map("\(.type)/\(.mode)/\(.destination)") | join(",")' "setMode/$mode/session"
done

fresh ExitPlanMode; alive
run q ExitPlanMode "$TI_PLAN"
N="$(wait_nonce)" || N=""
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"allow"}')"
sleep 0.6
assert_eq "a plan allowed with no mode is ignored (still waiting)" "waiting" "$(still_waiting q)"
assert_absent "...and thrown away" "$CC_NATIVE_DIR/s1.$N.answer"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"allow", mode:"bypassPermissions"}')"
sleep 0.6
assert_eq "a plan allowed into a mode the card doesn't offer is ignored" "waiting" "$(still_waiting q)"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"deny", note:"split step 2"}')"
wait_for "$TMP/rc.q" 80
assert_json "Keep planning: the plan is refused" "$TMP/out.q" '.hookSpecificOutput.decision.behavior' "deny"
case "$(jq -r '.hookSpecificOutput.decision.message' "$TMP/out.q")" in
  *"planning"*"split step 2"*) got=yes ;; *) got="no: $(cat "$TMP/out.q")" ;; esac
assert_eq "...told to keep planning, with Adam's note" "yes" "$got"

# ---- answers that aren't this hook's ----
fresh; alive
run d
N="$(wait_nonce)" || N=""
answer "999.111" "$(jq -nc '{nonce:"999.111", verdict:"allow"}')"
sleep 0.6
assert_eq "another nonce's answer file is not read (still waiting)" "waiting" "$(still_waiting d)"
[ -e "$CC_NATIVE_DIR/s1.999.111.answer" ] && got=left || got=taken
assert_eq "...and is left for its own hook" "left" "$got"
answer "$N" '{"nonce":"12.34","verdict":"allow"}'
sleep 0.6
assert_eq "an answer in our file naming another nonce is ignored" "waiting" "$(still_waiting d)"
assert_absent "...and thrown away" "$CC_NATIVE_DIR/s1.$N.answer"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"maybe"}')"
sleep 0.6
assert_eq "an unknown verdict is ignored" "waiting" "$(still_waiting d)"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"deny"}')"
wait_for "$TMP/rc.d" 80

# ---- the tab answered first, or a newer prompt took over: let go, say nothing ----
fresh; alive
printf '{"type":"user","message":{"role":"user","content":[{"tool_use_id":"toolu_old","type":"tool_result","content":"x"}]}}\n' >> "$TP"
run e "" "" 60
N="$(wait_nonce)" || N=""
sleep 1.5
assert_eq "a tool_result already in the transcript before the prompt doesn't end the hold" "waiting" "$(still_waiting e)"
printf '{"type":"user","message":{"role":"user","content":[{"tool_use_id":"toolu_1","type":"tool_result","content":"On branch main"}]}}\n' >> "$TP"
wait_for "$TMP/rc.e" 40 && got=yes || got=no
assert_eq "a NEW tool_result in the transcript (the tab answered): the hook exits within seconds" "yes" "$got"
assert_eq "...with nothing on stdout" "" "$(cat "$TMP/out.e" 2>/dev/null)"
assert_eq "...and its nonce gone from the card" "" "$(jq -r '.native_nonce // empty' "$SF")"
assert_eq "...leaving the status to the session's own hooks" "approval" "$(jq -r '.status' "$SF")"

fresh; alive
run f "" "" 60
N="$(wait_nonce)" || N=""
jq -c '.native_nonce = "77.88"' "$SF" > "$SF.t" && mv "$SF.t" "$SF"
wait_for "$TMP/rc.f" 40 && got=yes || got=no
assert_eq "a newer nonce on the status file (a newer prompt): the hook exits" "yes" "$got"
assert_eq "...silently" "" "$(cat "$TMP/out.f" 2>/dev/null)"
assert_eq "...leaving the newer hook's nonce alone" "77.88" "$(jq -r '.native_nonce // empty' "$SF")"

fresh; alive
run g "" "" 60
N="$(wait_nonce)" || N=""
echo $(( $(date +%s) - 120 )) > "$CC_STATUS_DIR/.panel-alive"   # Shepherd stopped two minutes ago
wait_for "$TMP/rc.g" 40 && got=yes || got=no
assert_eq "Shepherd stops mid-hold (stale heartbeat): the hook exits" "yes" "$got"
assert_eq "...silently (the tab's dialog is still up)" "" "$(cat "$TMP/out.g" 2>/dev/null)"
assert_eq "...and its nonce is gone from the card" "" "$(jq -r '.native_nonce // empty' "$SF")"
case "$(cat "$TMP/err.g" 2>/dev/null)" in *heartbeat*) got=said ;; *) got=silent ;; esac
assert_eq "...and the hook's log says why" "said" "$got"

fresh; alive
run h "" "" 1
wait_for "$TMP/rc.h" 80; sleep 0.1
assert_eq "no answer before the wait runs out: nothing on stdout" "" "$(cat "$TMP/out.h")"
assert_eq "...and the nonce is let go" "" "$(jq -r '.native_nonce // empty' "$SF")"

# ---- the nonce survives a sibling hook clobbering the status file ----
fresh; alive
run i
N="$(wait_nonce)" || N=""
printf '{"name":"proj","status":"approval","pending":{"tool":"Bash","summary":"git status"}}' > "$SF"
N2="$(wait_nonce)" || N2=""
assert_eq "a clobbered nonce is written back, unchanged" "$N" "$N2"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"deny"}')"
wait_for "$TMP/rc.i" 80

# ---- the wait ----
fresh; alive; printf '{"native":{"enabled":true,"waitSeconds":99999}}' > "$CC_CONFIG_FILE"
(input | env -u CC_NATIVE_WAIT bash "$H" > "$TMP/out.j" 2> "$TMP/err.j"; echo $? > "$TMP/rc.j") &
N="$(wait_nonce)" || N=""
left="$(( $(jq -r '.native_until // 0' "$SF") - $(date +%s) ))"
[ "$left" -ge 3590 ] && [ "$left" -le 3601 ] && got=yes || got="no (${left}s)"
assert_eq "native.waitSeconds is capped at 3600 (the hook's timeout is 3630)" "yes" "$got"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"deny"}')"
wait_for "$TMP/rc.j" 80
fresh; alive; opt_in
(input | env -u CC_NATIVE_WAIT bash "$H" > "$TMP/out.k" 2> "$TMP/err.k"; echo $? > "$TMP/rc.k") &
N="$(wait_nonce)" || N=""
left="$(( $(jq -r '.native_until // 0' "$SF") - $(date +%s) ))"
[ "$left" -ge 3590 ] && [ "$left" -le 3601 ] && got=yes || got="no (${left}s)"
assert_eq "with no waitSeconds the hold lasts up to an hour" "yes" "$got"
answer "$N" "$(jq -nc --arg n "$N" '{nonce:$n, verdict:"deny"}')"
wait_for "$TMP/rc.k" 80

# ---- the hook looks for the answer often, and never busy-loops ----
mkdir -p "$TMP/bin"
cat > "$TMP/bin/sleep" <<'STUB'
#!/bin/sh
echo "$1" >> "$SLEEP_LOG"
exec /bin/sleep "$1"
STUB
chmod +x "$TMP/bin/sleep"
fresh; alive
export SLEEP_LOG="$TMP/sleeps"; : > "$SLEEP_LOG"
(input | env -u CC_NATIVE_POLL PATH="$TMP/bin:$PATH" CC_NATIVE_WAIT=2 bash "$H" > "$TMP/out.l" 2> "$TMP/err.l"; echo $? > "$TMP/rc.l") &
wait_for "$TMP/rc.l" 80
longest="$(sort -n "$SLEEP_LOG" | tail -1)"
awk -v l="${longest:-9}" 'BEGIN { exit !(l <= 0.1) }' && got=yes || got="no (sleeps ${longest:-none}s)"
assert_eq "by default the hook looks for the answer at least every 0.1s" "yes" "$got"
awk -v l="$(sort -n "$SLEEP_LOG" | head -1)" 'BEGIN { exit !(l >= 0.05) }' && got=yes || got=no
assert_eq "...and never busy-loops (every wait is a real sleep)" "yes" "$got"

# ---- SessionEnd leaves no answer behind ----
mkdir -p "$CC_NATIVE_DIR"
: > "$CC_NATIVE_DIR/s1.12.34.answer"; : > "$CC_NATIVE_DIR/s1.12.34.answer.claim.99"; : > "$CC_NATIVE_DIR/s1.56.78.answer.tmp.5"
: > "$CC_NATIVE_DIR/s10.12.34.answer"
( . "$ROOT/cc-lib.sh"; cc_remove s1 )
assert_absent "cc_remove drops the session's answer files" "$CC_NATIVE_DIR/s1.12.34.answer"
assert_absent "...a claim" "$CC_NATIVE_DIR/s1.12.34.answer.claim.99"
assert_absent "...and a torn write" "$CC_NATIVE_DIR/s1.56.78.answer.tmp.5"
[ -e "$CC_NATIVE_DIR/s10.12.34.answer" ] && got=kept || got=gone
assert_eq "...but never another session's (s10 is not s1)" "kept" "$got"

finish
