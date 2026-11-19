#!/usr/bin/env bash
#
# cc-native.sh - PermissionRequest hook: while Claude Shepherd is running, Adam answers Claude
# Code's OWN permission prompt -- and a plan's ExitPlanMode -- with buttons on the session's card
# (2026-11-19). Built switched off, Adam's call: `native.enabled` (Settings > Approvals) turns it on.
#
# What a live spike proved (VS Code extension, 2026-11-19):
#   - The hook runs BESIDE the tab's own dialog: the dialog shows at once while this waits, and the
#     JSON this prints decides the call. Claude carries on.
#   - A plan's bare allow is IGNORED. What works is the tool_input handed back as updatedInput plus a
#     setMode permission update (default = ask before edits, acceptEdits, auto). Keep planning = deny.
#   - When the TAB answers first, Claude Code does not stop this hook: it keeps waiting, and a late
#     answer is ignored harmlessly -- but the card would keep its buttons. So the hook watches the
#     session's transcript for a NEW tool_result line and lets go. (In VS Code that line lands only
#     after the tool finishes, so a long approved tool keeps the card up until then; a card answer
#     meanwhile does nothing.)
#   - When the CARD answers first, the tab keeps showing its dialog, dead. The panel's toast says so.
#   - Two hooks of one session can be waiting at once (a leftover from an answered prompt), so the
#     answer is per NONCE: $CC_NATIVE_DIR/<key>.<nonce>.answer, claimed with mv; a hook reads only
#     its own. Shepherd writes {"nonce","verdict":"allow"|"deny","mode"?,"note"?} there
#     (core.nativeAnswerBody), bound to the nonce it read from the status file.
#
# Publishes native_nonce + native_until + native_tool on the session's status file (cc-status.sh
# publishes the prompt itself as pending, in parallel) and re-arms them ~1Hz if a sibling's write
# drops them. Out of the way -- no output, the tab's dialog decides, exactly as without the hook --
# when native.enabled isn't true, the panel heartbeat is stale, the tool is AskUserQuestion (that is
# cc-ask.sh's), or Adam is away from the Mac ($CC_ASK_DIR/.away, kept by Shepherd). Lets go, silently,
# when the transcript shows the tool's result, a newer prompt's nonce is on the status file, the
# heartbeat goes 20s stale mid-hold (CC_ASK_HB_LOST, cc-ask.sh's rule), or native.waitSeconds (default
# 3600, max 3600; the hook's settings.json timeout is 3630) runs out.
# Only the decision JSON is ever written to stdout; logs go to stderr.

set -u

# shellcheck source=cc-lib.sh
. "$(dirname "$0")/cc-lib.sh" 2>/dev/null || . "$HOME/.claude/cc-lib.sh"

HEARTBEAT_MAX_AGE="${CC_PANEL_MAX_AGE:-5}"
HEARTBEAT_LOST_AGE="${CC_ASK_HB_LOST:-20}"
POLL="${CC_NATIVE_POLL:-0.1}"
PLAN_TOOL="ExitPlanMode"

INPUT="$(cat 2>/dev/null || true)"
cc_have_jq || exit 0
# Off unless switched on (2026-11-19, Adam's call). KEEP IN SYNC with the Settings form's default.
[ "$(cc_config '.native.enabled' 'false')" = "true" ] || exit 0
TOOL="$(cc_get "$INPUT" '.tool_name')"
[ -n "$TOOL" ] || exit 0
[ "$TOOL" = "AskUserQuestion" ] && exit 0   # cc-ask.sh holds questions

# Shepherd must be alive (fresh heartbeat), or we'd wait for nobody.
HB_FILE="$(cc_heartbeat_file)"
[ -f "$HB_FILE" ] || exit 0
HB="$(cat "$HB_FILE" 2>/dev/null || echo 0)"
case "$HB" in ''|*[!0-9]*) HB=0 ;; esac
[ $(( $(cc_now) - HB )) -le "$HEARTBEAT_MAX_AGE" ] || exit 0

SESSION_ID="$(cc_get "$INPUT" '.session_id')"
CWD="$(cc_get "$INPUT" '.cwd')"
[ -n "$CWD" ] || CWD="$PWD"
KEY="$(cc_key "$SESSION_ID" "$CWD")"

# Adam away from the Mac: the tab (and Remote Control) answers, as with cc-ask.sh
if [ -f "$CC_ASK_DIR/.away" ]; then
  echo "[cc-native] 🚶 Adam is away from the Mac -- the tab's own dialog takes it ($KEY)" >&2
  exit 0
fi

WAIT="${CC_NATIVE_WAIT:-$(cc_config '.native.waitSeconds' '3600')}"
case "$WAIT" in ''|*[!0-9]*) WAIT=3600 ;; esac
[ "$WAIT" -ge 1 ] || WAIT=1
[ "$WAIT" -le 3600 ] || WAIT=3600   # the hook's settings.json timeout is 3630s

TOOL_INPUT="$(printf '%s' "$INPUT" | jq -c '.tool_input // {}' 2>/dev/null)"
[ -n "$TOOL_INPUT" ] || TOOL_INPUT='{}'

# Where the transcript ends now: only a tool_result written AFTER this point means the tab answered.
TRANSCRIPT="$(cc_get "$INPUT" '.transcript_path')"
T_FROM=-1
if [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ]; then
  T_FROM="$(wc -c < "$TRANSCRIPT" 2>/dev/null | tr -dc '0-9')"
  [ -n "$T_FROM" ] || T_FROM=-1
fi
# A new tool_result line since the hook started? Plain fixed-string finds over just the new bytes --
# never a `*`-quantified pattern over a read that can end mid-line (CLAUDE.md: the quadratic parse).
tab_answered() {
  [ "$T_FROM" -ge 0 ] || return 1
  local size
  size="$(wc -c < "$TRANSCRIPT" 2>/dev/null | tr -dc '0-9')"
  [ -n "$size" ] && [ "$size" -gt "$T_FROM" ] || return 1
  tail -c "+$(( T_FROM + 1 ))" "$TRANSCRIPT" 2>/dev/null \
    | grep -qF -e '"type":"tool_result"' -e '"type": "tool_result"'
}

mkdir -p "$CC_NATIVE_DIR" 2>/dev/null || true
NOW="$(cc_now)"
NONCE="$$.$NOW"
UNTIL=$(( NOW + WAIT ))
ANSWER_FILE="$CC_NATIVE_DIR/$KEY.$NONCE.answer"
CLAIM="$ANSWER_FILE.claim.$$"
ARM="$(jq -nc --arg n "$NONCE" --argjson u "$UNTIL" --arg t "$TOOL" '{native_nonce:$n, native_until:$u, native_tool:$t}')"
ANSWERED=0

# Let go on every way out -- only if the nonce is still ours: a newer prompt owns the fields then.
# Answered from the card, the prompt is over: the tool runs (or Claude reads the refusal), so the
# card stops asking -- pending goes and the session reads working -- unless the pending is another
# tool's or an armed gate owns the card. One jq + one mv, as in cc-ask.sh (Claude Code waits for the
# hook to exit, trap included).
let_go() {
  local f tmp
  f="$(cc_file "$KEY")"; tmp="${f}.tmp.$$"
  if [ -f "$f" ] && jq -c --arg n "$NONCE" --arg t "$TOOL" --argjson done "$ANSWERED" --argjson now "$(cc_now)" '
       select(.native_nonce == $n) | del(.native_nonce, .native_until, .native_tool)
       | if $done == 1 and .status == "approval" and ((.gate // "") != "waiting")
            and ((.pending | type) == "object") and ((.pending.tool // "") == $t)
         then del(.pending) | .status = "working" | .since = $now | .updated = $now
         else . end' "$f" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    mv "$tmp" "$f"
  else
    rm -f "$tmp" 2>/dev/null || true
  fi
  rm -f "$CLAIM" 2>/dev/null || true
}
trap let_go EXIT
trap 'exit 0' TERM INT HUP

# The answer body -> Claude Code's decision JSON, or nothing when it isn't a usable answer for THIS
# prompt: another nonce, an unknown verdict, or a plan approved without a mode the card offers.
# KEEP the modes IN SYNC with core.NATIVE_PLAN_MODES.
decide() {
  printf '%s' "$1" | jq -c --arg n "$NONCE" --arg tool "$TOOL" --arg plan "$PLAN_TOOL" --argjson ti "$TOOL_INPUT" '
    select(type == "object" and .nonce == $n)
    | if .verdict == "allow" then
        if $tool == $plan then
          ((.mode // "") | tostring) as $m
          | select(["auto", "acceptEdits", "default"] | index($m) != null)
          | {behavior:"allow", updatedInput:$ti,
             updatedPermissions:[{type:"setMode", mode:$m, destination:"session"}]}
        else {behavior:"allow"} end
      elif .verdict == "deny" then
        ((.note // "") | tostring | gsub("^\\s+|\\s+$"; "") | .[0:500]) as $note
        | {behavior:"deny",
           message:((if $tool == $plan
                     then "Keep planning -- the plan was not approved from the Claude Shepherd panel"
                     else "Denied from the Claude Shepherd panel" end)
                    + (if $note == "" then "." else ": " + $note end))}
      else empty end
    | {hookSpecificOutput:{hookEventName:"PermissionRequest", decision:.}}' 2>/dev/null
}

cc_merge "$KEY" "$ARM"
echo "[cc-native] ⏳ holding $TOOL's prompt for Shepherd beside the tab's dialog ($KEY, up to ${WAIT}s)" >&2

SECONDS=0
last_check=-1
poked=0
while [ "$SECONDS" -lt "$WAIT" ]; do
  if [ -f "$ANSWER_FILE" ] && mv "$ANSWER_FILE" "$CLAIM" 2>/dev/null; then
    BODY="$(cat "$CLAIM" 2>/dev/null)"
    rm -f "$CLAIM" 2>/dev/null || true
    if [ "$(cc_get "$BODY" '.nonce')" = "$NONCE" ]; then
      OUT="$(decide "$BODY")"
      if [ -n "$OUT" ]; then
        ANSWERED=1
        echo "[cc-native] ✅ $(cc_get "$BODY" '.verdict') for $TOOL from Shepherd ($KEY)" >&2
        printf '%s\n' "$OUT"
        exit 0
      fi
      echo "[cc-native] ⚠️ an answer this prompt can't take (verdict or mode) was ignored ($KEY)" >&2
    else
      echo "[cc-native] ⚠️ an answer naming another prompt was thrown away ($KEY)" >&2
    fi
  fi
  if [ "$SECONDS" -ne "$last_check" ]; then
    last_check="$SECONDS"
    # Shepherd stopped mid-hold (cc-ask.sh's rule): nobody will answer on the card any more
    HB="$(cat "$HB_FILE" 2>/dev/null || echo 0)"
    case "$HB" in ''|*[!0-9]*) HB=0 ;; esac
    if [ $(( $(cc_now) - HB )) -gt "$HEARTBEAT_LOST_AGE" ]; then
      echo "[cc-native] 💤 Shepherd stopped (its heartbeat is over ${HEARTBEAT_LOST_AGE}s old) -- the tab's dialog has it ($KEY)" >&2
      exit 0
    fi
    # The tab answered first: the tool's result (or its refusal) is in the transcript
    if tab_answered; then
      echo "[cc-native] ↩️ answered in the tab -- letting go ($KEY)" >&2
      exit 0
    fi
    # cc-status.sh's read-modify-write can land a pre-arm snapshot over ours: put the nonce back.
    # A FOREIGN nonce is a newer prompt's hook: it owns the card now.
    CUR="$(cc_read_field "$KEY" '.native_nonce')"
    if [ -z "$CUR" ]; then
      cc_merge "$KEY" "$ARM"
    elif [ "$CUR" != "$NONCE" ]; then
      echo "[cc-native] ↪️ a newer prompt took the card -- letting go ($KEY)" >&2
      exit 0
    fi
  fi
  # Wake the panel once the card can show the prompt (our nonce AND cc-status.sh's pending), through
  # the quiet ask dir Shepherd already watches (cc-ask.sh's .poke). First 5s only.
  if [ "$poked" -eq 0 ] && [ "$SECONDS" -lt 5 ] \
     && jq -e --arg n "$NONCE" --arg t "$TOOL" '.native_nonce == $n and .status == "approval" and (.pending.tool // "") == $t' \
          "$(cc_file "$KEY")" >/dev/null 2>&1; then
    mkdir -p "$CC_ASK_DIR" 2>/dev/null && : > "$CC_ASK_DIR/.poke" 2>/dev/null || true
    poked=1
  fi
  sleep "$POLL"
done

echo "[cc-native] ⌛ no answer from Shepherd in ${WAIT}s -- the tab's dialog has it ($KEY)" >&2
exit 0
