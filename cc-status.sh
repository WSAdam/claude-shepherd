#!/usr/bin/env bash
#
# cc-status.sh - record the live state of a Claude Code session so the
# Claude Shepherd dashboard can display and act on it. Called by Claude Code hooks.
#
# Usage: cc-status.sh <event>
#   event is the hook that fired, one of:
#     sessionstart | userpromptsubmit | pretooluse | posttooluse | posttoolusefailure |
#     permissionrequest | notification | stop | stopfailure | precompact | sessionend
#
# The hook event JSON arrives on stdin. We key each session by its session_id
# (so two sessions in the same folder never collide), and merge only the fields
# this event knows into ~/.claude/cc-status/<key>.json, preserving the rest.
#
# Status derived per event:
#   sessionstart    -> idle
#   userpromptsubmit-> working  (+ last_prompt, + turn_id <epoch>.<pid> -- one per prompt, so a
#                     Stop guard blocks once a turn -- clears pending)
#   pretooluse      -> working  (clears pending)
#   posttooluse     -> working  (clears pending)
#   posttoolusefailure -> working (the same as posttooluse: Claude Code fires it INSTEAD when a tool
#                     fails -- a Bash command exiting non-zero, an interrupt -- 2026-10-02)
#   permissionrequest -> approval (+ precise pending from tool_input)
#   notification    -> approval | done | (unchanged)  depending on type (an idle one keeps an error)
#   stop           -> done      (clears pending; working when a mailbox message, a notes request
#                                 or a Stop guard keeps the turn going)
#   stopfailure     -> error     (+ error_kind, error_message: the turn ended on an API error)
#   precompact      -> working   (the session is compacting; prints the notes line for the summary;
#                                 an auto one between turns keeps done/idle/error)
#   sessionend      -> file removed
# Every status but error drops error_kind/error_message.
#
# Field names below (prompt text, notification type/message) are read with
# tolerant fallbacks because they can vary slightly by Claude Code version;
# run once with CC_STATUS_DEBUG=1 to capture raw payloads and confirm.

set -u

EVENT="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"

# shellcheck source=cc-lib.sh
. "$(dirname "$0")/cc-lib.sh" 2>/dev/null || . "$HOME/.claude/cc-lib.sh"

INPUT="$(cat 2>/dev/null || true)"
cc_debug "event=$EVENT raw=$INPUT"

# Build a short, human summary of what a tool wants to do, from its tool_input.
# (PermissionRequest carries the exact tool_input; Notification only a message.)
summarize_tool() { # $1 = json, $2 = tool_name
  local j="$1" tool="$2" s=""
  case "$tool" in
    Bash) s="$(cc_get "$j" '.tool_input.command')" ;;
    Write|Edit|MultiEdit) s="$(cc_get "$j" '.tool_input.file_path')" ;;
    NotebookEdit) s="$(cc_get "$j" '.tool_input.notebook_path')" ;;
  esac
  # Fallbacks for tools with no case arm above (the case arms are the source of
  # truth for known tools): try a generic command/file, else the tool name.
  [ -n "$s" ] || s="$(cc_get "$j" '.tool_input.command')"
  [ -n "$s" ] || s="$(cc_get "$j" '.tool_input.file_path')"
  [ -n "$s" ] || s="$tool"
  # Collapse newlines so a multi-line command stays one line in the tile, then cap.
  printf '%s' "$s" | tr '\n' ' ' | cut -c1-200
}

SESSION_ID="$(cc_get "$INPUT" '.session_id')"
CWD="$(cc_get "$INPUT" '.cwd')"
[ -n "$CWD" ] || CWD="$PWD"
NAME="$(basename "$CWD")"
KEY="$(cc_key "$SESSION_ID" "$CWD")"

# SessionEnd: drop the tile and any leftover decision file, then we're done.
if [ "$EVENT" = "sessionend" ]; then
  # 2026-09-29: why it ended (Claude Code's `reason`: clear, logout, prompt_input_exit, ...) and
  # its projectKey (from transcript_path, as below), for the Time view's per-project count.
  if cc_ledger_enabled; then
    END_PK="$(cc_get "$INPUT" '.transcript_path')"
    case "$END_PK" in
      */projects/*/*.jsonl) END_PK="${END_PK##*/projects/}"; END_PK="${END_PK%%/*}" ;;
      *) END_PK="" ;;
    esac
    cc_ledger_append "$(jq -nc \
      --arg sid "$SESSION_ID" --arg key "$KEY" --arg name "$NAME" --arg cwd "$CWD" \
      --arg pk "$END_PK" --arg r "$(cc_get "$INPUT" '.reason')" \
      '{type:"session_end", session_id:$sid, key:$key, name:$name, cwd:$cwd}
       + (if $pk == "" then {} else {projectKey:$pk} end)
       + (if $r == "" then {} else {reason:$r} end)')"
  fi
  cc_remove "$KEY"
  echo "[cc-status] ✅ removed session '$NAME' ($KEY)" >&2
  exit 0
fi

# Without jq we can't merge; write a minimal file so the panel still shows it.
if ! cc_have_jq; then
  # permissionrequest maps to approval like the jq path (line ~152) -- the fallback
  # predates the PermissionRequest hook; defaulting it to "working" showed a session
  # blocked on the permission prompt as busy (the opposite of the panel's purpose).
  case "$EVENT" in
    notification|permissionrequest) STATUS="approval" ;;
    stop) STATUS="done" ;;
    stopfailure) STATUS="error" ;;
    sessionstart) STATUS="idle" ;;
    *) STATUS="working" ;;
  esac
  # JSON-escape the interpolated string values (cwd/name can legally contain a
  # double-quote, backslash, or control char on Unix/macOS); STATUS is one of our
  # own literals so it needs no escaping. Without this the file would be malformed
  # and parseStatusList would silently drop the tile.
  # Emit `editor` even here (cc_detect_editor is pure shell, no jq): focusProject routing
  # depends on it; omitting it would paste VS Code chat keystrokes into a real
  # terminal/Kitty window. (The R1-31 auto-model guard read it too, until model
  # auto-routing was removed 2026-11-19.)
  FB_EDITOR="$(cc_detect_editor)"
  # R3-25: write atomically (temp + mv, the cc_merge/cc_del_field idiom) so a concurrent
  # 1Hz dashboard poll never observes an empty/partial file (which the JSON decode drops,
  # flickering the tile for a tick). Capture cc_now ONCE so updated==since on a fresh write
  # (two separate $(cc_now) calls could skew by 1s).
  NOW="$(cc_now)"
  FB="$(cc_file "$KEY")"
  FBTMP="${FB}.tmp.$$"
  printf '{"session_id":"%s","name":"%s","cwd":"%s","status":"%s","editor":"%s","updated":%s,"since":%s}\n' \
    "$(cc_json_str "$SESSION_ID")" "$(cc_json_str "$NAME")" "$(cc_json_str "$CWD")" \
    "$STATUS" "$(cc_json_str "$FB_EDITOR")" "$NOW" "$NOW" > "$FBTMP" && mv "$FBTMP" "$FB"
  echo "[cc-status] ⚠️  jq not found; wrote minimal $STATUS for '$NAME'" >&2
  exit 0
fi

# Detect the host editor from the inherited env (this hook runs as a child of
# `claude`), so the panel can route actions per session: Kitty remote control vs
# the VS Code/Cursor GUI. Anything not clearly Kitty defaults to vscode behavior.
EDITOR_KIND="$(cc_detect_editor)"  # shared detector in cc-lib.sh (used by cc-popup.sh too)
PERMISSION_MODE="$(cc_get "$INPUT" '.permission_mode')"
EFFORT="${CLAUDE_EFFORT:-}"
# The backend the session is running against (set by the provider profile at spawn
# via ANTHROPIC_MODEL / ANTHROPIC_BASE_URL), so the panel can show + verify it.
MODEL="${ANTHROPIC_MODEL:-}"
BASE_URL="${ANTHROPIC_BASE_URL:-}"
KITTY_WID="${KITTY_WINDOW_ID:-}"
KITTY_SOCK="${KITTY_LISTEN_ON:-}"

# Decide the new status (and any extras) from the event.
STATUS="working"
SET_PROMPT=""
SET_PENDING=""
CLEAR_PENDING="1"
PENDING_IF_ABSENT=""
PROMPT_ACTIVE=""   # a genuine native prompt is up (Notification) -> mark pending.prompt
PENDING_TOOL=""
PENDING_MSG=""
ASK_JSON=""
CHANGE_JSON=""     # an Edit / Write / MultiEdit's capped change (cc_pending_change), for the card's diff
PLAN_JSON=""       # an ExitPlanMode's capped plan (cc_pending_plan), for the card that approves it (2026-11-19)

case "$EVENT" in
  sessionstart)
    STATUS="idle"
    ;;
  userpromptsubmit)
    STATUS="working"
    SET_PROMPT="$(cc_get "$INPUT" '.prompt_text')"
    [ -n "$SET_PROMPT" ] || SET_PROMPT="$(cc_get "$INPUT" '.prompt')"
    ;;
  pretooluse|posttooluse|posttoolusefailure)
    STATUS="working"
    # 2026-09-18: what the session is waiting ON. The transcript does not grow until a tool
    # RETURNS, so a nine-minute Bash used to look exactly like a wedged session to the hung
    # watchdog. Both events carry tool_use_id, so a parallel subagent's PostToolUse (they share
    # one session_id, and one status file) cannot clear the main turn's in-flight tool.
    TOOL_ID="$(cc_get "$INPUT" '.tool_use_id')"
    if [ "$EVENT" = "pretooluse" ]; then
      TOOL_NAME="$(cc_get "$INPUT" '.tool_name')"
      TOOL_SET="1"
      # 2026-12-07 (stopGuards.openItems): which TODO.md lines this session writes is read by keeping
      # each TODO.md a tool call names before it runs and diffing it after. The pattern test first:
      # almost no call names a TODO.md, and it costs no jq.
      case "$INPUT" in *TODO.md*) cc_todo_before "$KEY" "$INPUT" "$CWD" ;; esac
    else
      HELD="$(cc_read_field "$KEY" '.tool_use_id')"
      if [ -z "$HELD" ] || [ "$HELD" = "$TOOL_ID" ]; then TOOL_CLEAR="1"; fi
      cc_todo_after "$KEY" "$TOOL_ID"   # pure bash unless cc_todo_before kept a snapshot for this call
      # 2026-12-11 (US-230): a successful test run a capture gate names is recorded for the merge review
      if [ "$EVENT" = "posttooluse" ]; then
        case "$INPUT" in *'"Bash"'*) [ "$(cc_get "$INPUT" '.tool_name')" = "Bash" ] && cc_capture_test_run "$KEY" "$INPUT" "$CWD" ;; esac
      fi
    fi
    # AskUserQuestion carries the multiple-choice questions in tool_input; capture
    # them so the panel can render the options (the session is now waiting on you).
    if [ "$EVENT" = "pretooluse" ] && [ "$(cc_get "$INPUT" '.tool_name')" = "AskUserQuestion" ]; then
      ASK_JSON="$(printf '%s' "$INPUT" | jq -c '.tool_input.questions // empty' 2>/dev/null)"
      if [ -n "$ASK_JSON" ]; then
        STATUS="approval"; SET_PENDING="1"; CLEAR_PENDING=""
        PENDING_TOOL="AskUserQuestion"
        PENDING_MSG="$(cc_get "$INPUT" '.tool_input.questions[0].question')"
      fi
    fi
    ;;
  permissionrequest)
    # The precise event: carries tool_name + tool_input, so we can show the
    # exact command/file being requested rather than a generic message.
    STATUS="approval"; SET_PENDING="1"; CLEAR_PENDING=""
    PENDING_TOOL="$(cc_get "$INPUT" '.tool_name')"
    # AskUserQuestion can arrive as a PermissionRequest too (not only PreToolUse).
    # Capture its questions/options like the PreToolUse arm so the summary is the
    # QUESTION (not the bare tool name) and the panel can render the choices --
    # summarize_tool has no AskUserQuestion case, so it would otherwise fall through
    # to the tool name and leave an option-less "wants: AskUserQuestion" tile.
    if [ "$PENDING_TOOL" = "AskUserQuestion" ]; then
      ASK_JSON="$(printf '%s' "$INPUT" | jq -c '.tool_input.questions // empty' 2>/dev/null)"
      PENDING_MSG="$(cc_get "$INPUT" '.tool_input.questions[0].question')"
    fi
    [ -n "$PENDING_MSG" ] || PENDING_MSG="$(summarize_tool "$INPUT" "$PENDING_TOOL")"
    # 2026-11-19 (round 4 #3): the change itself, capped, so the card can show what Approve allows
    case "$PENDING_TOOL" in Edit|Write|MultiEdit) CHANGE_JSON="$(cc_pending_change "$INPUT")" ;; esac
    # 2026-11-19 (native prompts from the card): a plan is approved there into a mode -- show the plan
    [ "$PENDING_TOOL" = "ExitPlanMode" ] && PLAN_JSON="$(cc_pending_plan "$INPUT")"
    ;;
  notification)
    NTYPE="$(cc_get "$INPUT" '.notification_type')"
    [ -n "$NTYPE" ] || NTYPE="$(cc_get "$INPUT" '.type')"
    PENDING_MSG="$(cc_get "$INPUT" '.message')"
    case "$NTYPE" in
      *permission*|*elicitation_dialog*|*elicitation_url_dialog*|*agent_needs_input*)
        # 2026-10-15: Claude Code 2.1.296 added elicitation_url_dialog and agent_needs_input --
        # both wait on Adam exactly like elicitation_dialog; unmatched, the card stayed Working.
        # Generic fallback: only sets pending if PermissionRequest hasn't
        # already recorded the precise command (PENDING_IF_ABSENT). A Notification
        # means Claude Code is GENUINELY prompting (the "Allow this bash command?"
        # dialog is up), not just a permission CHECK that may auto-resolve -- mark
        # the pending so the panel's stale-approval heal never hides it as "working".
        STATUS="approval"; SET_PENDING="1"; CLEAR_PENDING=""; PENDING_IF_ABSENT="1"; PROMPT_ACTIVE="1"
        PENDING_TOOL="$(cc_get "$INPUT" '.tool_name')"
        ;;
      *idle*)
        STATUS="done"
        # 2026-09-28: the idle notice that follows a turn ended by an API error must not turn
        # the error StopFailure recorded into "done" -- nothing else would bring it back.
        [ "$(cc_current_status "$KEY")" = "error" ] && STATUS="error"
        ;;
      "")
        # Type unknown (older builds): a bare Notification usually means
        # Claude wants you. Treat as approval and surface the message.
        STATUS="approval"; SET_PENDING="1"; CLEAR_PENDING=""; PENDING_IF_ABSENT="1"; PROMPT_ACTIVE="1"
        ;;
      *)
        # auth_success / elicitation_complete / etc. - don't change status,
        # just refresh the timestamp below.
        STATUS="$(cc_current_status "$KEY")"
        [ -n "$STATUS" ] || STATUS="idle"
        CLEAR_PENDING=""
        ;;
    esac
    ;;
  stop)
    STATUS="done"
    # 2026-09-29: the session mailbox. A message Shepherd left this session is handed over now:
    # the stop is blocked with it (cc_stop_decision, at the end), so the session carries on with
    # it and stays working. Never while stop_hook_active -- that stop ends a turn a block already
    # kept going, and blocking it again could loop -- and never in Shepherd's own internal runs.
    # (The folder test first: most sessions have no inbox, and it costs no jq.)
    if [ -d "$CC_INBOX_DIR/$KEY" ] && [ -z "${CC_SHEPHERD_INTERNAL:-}" ] \
       && [ "$(cc_get "$INPUT" '.stop_hook_active')" != "true" ]; then
      STOP_MAIL="$(cc_mailbox_claim "$KEY" stop)" && STATUS="working"
    fi
    # 2026-09-29: auto-compact with notes (unit 16). Past the due-at Shepherd left this session, the
    # first turn end of a compaction cycle asks it to write its notes before Claude Code compacts
    # it (cc_notes_request: never while stop_hook_active or in plan mode). Blocked, it stays working.
    # (The file test first: with compaction off there is no due-at, and it costs nothing.)
    if [ -f "$CC_NOTES_DIR/$KEY.due-at" ] && [ -z "${CC_SHEPHERD_INTERNAL:-}" ]; then
      STOP_NOTES="$(cc_notes_request "$KEY" "$INPUT")" && STATUS="working"
    fi
    # 2026-10-02: the Stop guards (mining round 2). A turn that ended the wrong way -- asking Adam a
    # question in prose (stopGuards.question), saying it's done over a diff that skips, focuses or
    # deletes tests or leaves a stub (stopGuards.fakeDone, 2026-10-03), or a unit saying it's done
    # without asking to merge (stopGuards.unfinished, 2026-10-03) -- is sent back once with a reason, through
    # cc_stop_decision, and stays working. A mailbox message stands them down: it is new input, maybe
    # the very answer. (cc_stop_guard reads the config first: with every switch off it costs one jq.)
    if [ -z "${STOP_MAIL:-}" ] && [ -z "${CC_SHEPHERD_INTERNAL:-}" ]; then
      STOP_GUARD="$(cc_stop_guard "$KEY" "$INPUT")" && STATUS="working"
    fi
    ;;
  precompact)
    # 2026-09-29: Claude Code is about to compact the session (auto or /compact): it is working.
    STATUS="working"
    # 2026-10-28: but an auto compaction can run in the background between turns and land only at
    # the next prompt -- no Stop follows it, so "working" stuck for 22h. Between turns it changes
    # nothing; a typed /compact still reads working until SessionStart(compact) sets idle.
    if [ "$(cc_get "$INPUT" '.trigger')" != "manual" ]; then
      BETWEEN="$(cc_current_status "$KEY")"
      case "$BETWEEN" in done|idle|error) STATUS="$BETWEEN" ;; esac
    fi
    ;;
  stopfailure)
    # 2026-09-28: a turn that ends on an API error (a usage limit, an outage, an expired login)
    # fires StopFailure INSTEAD of Stop; unmapped, the tile stayed "working" for good. Record
    # Claude Code's own error kind and the message it showed -- the panel names the cause
    # (core.errorReasonFor), so the taxonomy stays in one place.
    STATUS="error"
    ERR_KIND="$(cc_get "$INPUT" '.error')"
    case "$ERR_KIND" in ''|*[!a-z_]*) ERR_KIND="unknown" ;; esac
    [ "${#ERR_KIND}" -le 40 ] || ERR_KIND="unknown"
    ERR_MSG="$(cc_get "$INPUT" '.last_assistant_message')"
    [ -n "$ERR_MSG" ] || ERR_MSG="$(cc_get "$INPUT" '.error_details')"
    [ -n "$ERR_MSG" ] || ERR_MSG="API error: $ERR_KIND"
    ERR_MSG="$(printf '%s' "$ERR_MSG" | tr '\n' ' ' | cut -c1-300)"
    ;;
  *)
    STATUS="working"
    ;;
esac
# Only an error keeps error_kind/error_message; any other status drops them in the merge below.
CLEAR_ERROR=""
[ "$STATUS" = "error" ] || CLEAR_ERROR="1"

NOW="$(cc_now)"

# since = when we entered this status OR when a fresh prompt was armed. Keep it if the
# status is unchanged so the dashboard shows an accurate time-in-state -- EXCEPT when a new
# pending is being armed (SET_PENDING): a back-to-back approval->approval (a stuck earlier
# prompt whose resolution event was missed, then a NEW PermissionRequest) must advance
# `since` to the new prompt's arm time. The dashboard's progressed-heal compares the
# transcript against `since`; a preserved EARLIER arm time would read the live newer prompt
# as "already moved past" and heal it to "working", hiding a session actually blocked on
# you. A bg-agent SIBLING merge never sets SET_PENDING (it is NATIVE_GUARDED below), so this
# does NOT restart the escalation clock every tick (the R3-15 concern still holds).
PREV="$(cc_current_status "$KEY")"
if [ "$STATUS" != "$PREV" ] || [ -n "$SET_PENDING" ]; then
  SINCE="$NOW"
else
  SINCE="$(cc_read_field "$KEY" '.since')"
  # Coerce a non-numeric/empty .since (hand-edit, rsync-mirror, partial write) to
  # NOW: --argjson below requires valid JSON, so a non-numeric value would wedge
  # every further update for this tile. Mirrors core.parseStatusList's tonumber
  # hardening on the reader side (cc-core.lua).
  case "$SINCE" in ''|*[!0-9]*) SINCE="$NOW" ;; esac
fi

# Build the merge patch.
# 2026-10-02: each prompt starts a turn, named turn_id (<epoch>.<pid>: two prompts in one second are
# still two turns). A Stop guard blocks once per turn by it (cc_stop_guard, cc-lib.sh).
TURN_ID=""
[ "$EVENT" = "userpromptsubmit" ] && TURN_ID="$NOW.$$"
PATCH="$(jq -nc \
  --arg sid "$SESSION_ID" \
  --arg name "$NAME" \
  --arg cwd "$CWD" \
  --arg status "$STATUS" \
  --argjson updated "$NOW" \
  --argjson since "$SINCE" \
  --arg turn "$TURN_ID" \
  '{session_id:$sid, name:$name, cwd:$cwd, status:$status, updated:$updated, since:$since}
   + (if $turn == "" then {} else {turn_id:$turn} end)')"

# The in-flight tool rides on the patch (no extra jq spawn beyond this one): set on
# PreToolUse, nulled on the matching PostToolUse. Null rather than deleted because the patch is
# a deep MERGE -- the reader treats a non-numeric tool_started_at as nothing in flight.
if [ -n "${TOOL_SET:-}" ]; then
  PATCH="$(printf '%s' "$PATCH" | jq -c --arg tn "$TOOL_NAME" --arg ti "$TOOL_ID" --argjson ta "$NOW" \
    '. + {tool_name:$tn, tool_use_id:$ti, tool_started_at:$ta}')"
elif [ -n "${TOOL_CLEAR:-}" ]; then
  PATCH="$(printf '%s' "$PATCH" | jq -c '. + {tool_name:null, tool_use_id:null, tool_started_at:null}')"
fi

if [ -n "$SET_PROMPT" ]; then
  TRIMMED="$(printf '%s' "$SET_PROMPT" | cut -c1-200)"
  PATCH="$(printf '%s' "$PATCH" | jq -c --arg lp "$TRIMMED" '. + {last_prompt:$lp}')"
fi

if [ "$EVENT" = "stopfailure" ]; then
  PATCH="$(printf '%s' "$PATCH" | jq -c --arg k "$ERR_KIND" --arg m "$ERR_MSG" '. + {error_kind:$k, error_message:$m}')"
fi

# Record the transcript path (for the dashboard's live activity peek).
TRANSCRIPT="$(cc_get "$INPUT" '.transcript_path')"
if [ -n "$TRANSCRIPT" ]; then
  PATCH="$(printf '%s' "$PATCH" | jq -c --arg tp "$TRANSCRIPT" '. + {transcript_path:$tp}')"
fi

# Host editor (always) + live mode/effort/kitty handles (when present), so the
# panel can route per session and display current mode/effort.
PATCH="$(printf '%s' "$PATCH" | jq -c --arg ed "$EDITOR_KIND" '. + {editor:$ed}')"
[ -n "$PERMISSION_MODE" ] && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$PERMISSION_MODE" '. + {permission_mode:$v}')"
# Sticky cycle membership: once a session is ever observed in an OPTIONAL mode
# (bypassPermissions/auto), that mode is in its real Shift+Tab rotation for the
# session's lifetime. Record it under mode_cycle -- the final apply below uses
# jq's RECURSIVE `. * $patch` merge, so memberships accumulate and every later
# event that omits mode_cycle preserves it. cc-core's parseStatusList lifts this
# onto item.modeCycle and handleAction sizes the set-mode press count from it;
# without the record the dashboard computes wrap-arounds over the 3-mode cycle
# while the session cycles through 4+, landing set-mode on the wrong (and
# possibly permission-free) mode.
case "$PERMISSION_MODE" in
  bypassPermissions|auto)
    PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$PERMISSION_MODE" '.mode_cycle = {($v): true}')" ;;
esac
# #16: effort/model come from the spawn-time env ($CLAUDE_EFFORT / ANTHROPIC_MODEL),
# which does NOT track a live /effort or /model switch -- but the dashboard's
# set-effort/set-model DO persist the switched value into this file (FX.patchStatus).
# Re-patching from env on every hook event stomped that back to the stale spawn-time
# value one event later (the Effort/Model dropdowns snapped back within ~1s). Write
# each only when the file doesn't carry one yet (first event of a session, incl. the
# fresh file a /clear mints): the spawn-time value still lands, a live switch survives.
[ -n "$EFFORT" ] && [ -z "$(cc_read_field "$KEY" '.effort')" ] \
  && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$EFFORT" '. + {effort:$v}')"
[ -n "$MODEL" ] && [ -z "$(cc_read_field "$KEY" '.model')" ] \
  && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$MODEL" '. + {model:$v}')"
[ -n "$BASE_URL" ]   && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$BASE_URL"   '. + {base_url:$v}')"
# Record kitty handles ONLY for sessions the detector classifies as kitty:
# KITTY_WINDOW_ID/KITTY_LISTEN_ON are ordinary inherited env vars, so a VS Code/
# Cursor cold-started from a kitty shell (`code .`) hands every hosted session
# the launching kitty window's identity. Publishing that forged pair made
# core.staleDuplicateKeys' termId (which prefers kitty sock#wid over host_window)
# identical across ALL editor windows -- cross-window false prunes of live tiles,
# a shared respawn budget, and dashboard keystrokes routed via `kitty @` into the
# launching shell instead of the session.
if [ "$EDITOR_KIND" = "kitty" ]; then
  [ -n "$KITTY_WID" ]  && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$KITTY_WID"  '. + {kitty_window_id:$v}')"
  [ -n "$KITTY_SOCK" ] && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$KITTY_SOCK" '. + {kitty_listen_on:$v}')"
  # #19: a Shepherd kitty RESPAWN carries its predecessor's retry-budget key in
  # CC_SHEPHERD_LINEAGE (set by FX.spawnSession). Publish it so core.budgetKey
  # keys the successor's budget to the SAME lineage -- the relaunch's own
  # socket/window ids are brand new, so without this the respawn cap never binds.
  # Kitty-gated like the handles above: a VS Code session cold-started from that
  # kitty window's shell must not inherit the lineage (same forged-env threat).
  [ -n "${CC_SHEPHERD_LINEAGE:-}" ] && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$CC_SHEPHERD_LINEAGE" '. + {budget_lineage:$v}')"
fi

# Non-Kitty per-window host id (VS Code/Cursor) so the panel can auto-prune /clear
# ghosts (kitty uses its window id above). Computed once per session: reuse the value
# already in the file; only walk the process tree when it's absent (≈first event of a
# session, incl. the fresh session a /clear mints) so the hot hook path stays cheap.
if [ "$EDITOR_KIND" != "kitty" ]; then
  HOST_WINDOW="$(cc_host_window "$KEY")"   # reuse stored id; walk the tree only when absent
  [ -n "$HOST_WINDOW" ] && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$HOST_WINDOW" '. + {host_window:$v}')"
  # The session's OWN process pid, from the same walk. host_window cannot tell a
  # /clear ghost from a live sibling -- one editor window hosts many sessions -- but
  # /clear keeps the SAME process and mints a new session id, so a shared pid means
  # one of the two tiles is a retired session. Cached in the file like host_window.
  SESSION_PID="$(cc_session_pid "$KEY")"
  [ -n "$SESSION_PID" ] && PATCH="$(printf '%s' "$PATCH" | jq -c --arg v "$SESSION_PID" '. + {session_pid:$v}')"
fi

# Don't let a generic Notification clobber a precise pending that
# PermissionRequest already recorded this turn.
if [ -n "$SET_PENDING" ] && [ -n "$PENDING_IF_ABSENT" ]; then
  [ -n "$(cc_read_field "$KEY" '.pending.summary')" ] && SET_PENDING=""
fi

if [ -n "$SET_PENDING" ]; then
  SUMMARY="$PENDING_MSG"
  [ -n "$SUMMARY" ] || SUMMARY="$PENDING_TOOL"
  PATCH="$(printf '%s' "$PATCH" | jq -c \
    --arg tool "$PENDING_TOOL" --arg msg "$PENDING_MSG" --arg sum "$SUMMARY" \
    '. + {pending:{tool:$tool, summary:$sum, message:$msg}}')"
  # Attach the AskUserQuestion questions/options so the panel can render them.
  if [ -n "$ASK_JSON" ]; then
    PATCH="$(printf '%s' "$PATCH" | jq -c --argjson ask "$ASK_JSON" '.pending.ask = $ask')"
  fi
  # ...and an Edit / Write / MultiEdit's change (cc_pending_change), for the card's diff
  if [ -n "${CHANGE_JSON:-}" ]; then
    PATCH="$(printf '%s' "$PATCH" | jq -c --argjson ch "$CHANGE_JSON" '.pending.change = $ch')"
  fi
  # ...and an ExitPlanMode's plan (cc_pending_plan), for the card that approves it (2026-11-19)
  if [ -n "${PLAN_JSON:-}" ]; then
    PATCH="$(printf '%s' "$PATCH" | jq -c --argjson pl "$PLAN_JSON" '.pending.plan = $pl')"
  fi
fi

# A genuine native prompt is up (a Notification fired -- the "Allow this bash command?"
# dialog -- not just a permission CHECK that may auto-resolve): mark the pending so the
# panel's stale-approval heal keeps showing "needs you" instead of treating an
# auto-running tool as working. Marks the NEW pending just written OR the precise one a
# PermissionRequest already recorded this turn (PENDING_IF_ABSENT kept it): the recursive
# `*` merge below adds .pending.prompt without clobbering tool/summary.
if [ -n "$PROMPT_ACTIVE" ]; then
  PATCH="$(printf '%s' "$PATCH" | jq -c '.pending = ((.pending // {}) + {prompt:true})')"
fi

# R1-36: cc-approve.sh (the gate) and THIS hook run in parallel under the same
# PreToolUse matcher group, both read-modify-writing <key>.json. While the gate is
# armed (gate=="waiting") it OWNS the tile's status/since/pending: a sibling event's
# {status:working}+pending-clear would revert the approval status and delete the
# pending block (incl. its nonce), and a sibling PermissionRequest/AskUserQuestion
# would REPLACE the gate's pending with a nonce-less one -- the panel then shows one
# request while Approve answers another (the decision still binds via gate_nonce).
# So EVERY event that writes status/pending is guarded, not just pre/posttooluse;
# the notification arms are already covered by PENDING_IF_ABSENT above.
# R3-15: `since` is stripped too -- the gate recorded since:T1 (when the approval
# started) and the dashboard's stale-approval escalation measures (now - since); a
# sibling merge of since:$NOW would restart that clock every tick so the threshold
# never trips. `updated` still flows (tile stays fresh).
GATE_GUARDED=""
case "$EVENT" in
  pretooluse|posttooluse|posttoolusefailure|userpromptsubmit|stop|stopfailure|permissionrequest) GATE_GUARDED="1" ;;
esac
# A gate whose waiter is gone shields nothing (2026-10-19). cc-approve.sh's nonce is "<its pid>.<start>",
# and only that process tears the gate down. When Claude Code killed it at the hook timeout, every later
# event kept the shield: the tile sat on a dead "Wants: ... Approve" through the tool's end, the turn's
# Stop and Adam's next prompt. The clear happens INSIDE the merge pass below, and only while the file
# still carries that same nonce, so a fresh arming by a live waiter is never touched. Unknown nonce
# shapes stay guarded.
DEAD_GATE=""
if [ -n "$GATE_GUARDED" ]; then
  DG_NONCE="$(cc_read_field "$KEY" '.gate_nonce')"
  if [[ $DG_NONCE =~ ^([0-9]+)\.[0-9]+$ ]] && ! kill -0 "${BASH_REMATCH[1]}" 2>/dev/null \
     && ! ps -p "${BASH_REMATCH[1]}" >/dev/null 2>&1; then
    DEAD_GATE="$DG_NONCE"
  fi
fi

# The NATIVE permission prompt (gate not armed -- the default install) needs the
# same shielding: once permissionrequest publishes {status:approval, pending}, a
# concurrent sibling pretooluse/posttooluse (parallel subagents share the parent
# session_id) must not wipe it -- no further hook fires while the prompt sits, so
# the tile would show "working" forever on a session actually blocked on you. The
# one event that legitimately resolves it is the approved tool's own PostToolUse:
# same tool_name AND the same summary the pending was recorded with (recomputed by
# the same rules). userpromptsubmit/stop still clear (the prompt is gone once the
# turn moves on -- also the recovery path after a native deny), and a SET_PENDING
# event (a fresh PermissionRequest/AskUserQuestion) still replaces: newest wins.
NATIVE_GUARDED=""
case "$EVENT" in
  pretooluse|posttooluse|posttoolusefailure)
    if [ -z "$SET_PENDING" ]; then
      NATIVE_GUARDED="1"
      if [ "$EVENT" != "pretooluse" ]; then   # a tool's own end, successful or failed
        P_TOOL="$(cc_read_field "$KEY" '.pending.tool')"
        if [ -n "$P_TOOL" ] && [ "$P_TOOL" = "$(cc_get "$INPUT" '.tool_name')" ]; then
          if [ "$P_TOOL" = "AskUserQuestion" ]; then
            # AskUserQuestion is answered SEQUENTIALLY (one in flight per turn), so its
            # OWN PostToolUse IS the resolution -- a tool-name match is enough. Requiring
            # the incoming question to equal the recorded summary wrongly pinned the tile
            # on "approval" forever whenever the pending was armed via a PermissionRequest
            # (summary = the bare tool name -- summarize_tool has no Ask arm), so the
            # answered session showed "needs you" while it worked on. The summary check
            # still guards every OTHER tool (a pending Bash vs a different Bash completing).
            NATIVE_GUARDED=""
          else
            EV_SUM="$(summarize_tool "$INPUT" "$P_TOOL")"
            [ -n "$EV_SUM" ] || EV_SUM="$P_TOOL"
            [ "$EV_SUM" = "$(cc_read_field "$KEY" '.pending.summary')" ] && NATIVE_GUARDED=""
          fi
        fi
      fi
    fi ;;
esac

# Apply the patch in ONE atomic read-modify-write (the cc_merge temp+mv idiom) with
# the guard decided INSIDE the same jq pass on the same snapshot. The previous
# read-.gate-then-merge left a TOCTOU window: cc-approve's arming merge could land
# between the `.gate` read and our write, so the {status:working} merge + pending
# delete reverted the freshly armed gate and the panel never showed the approval
# for the whole GATE_TIMEOUT poll.
# A new pending also fully REPLACES the old one here: jq's recursive `*` preserves
# an object key the patch doesn't carry, so a new pending WITHOUT an `ask` (e.g. a
# Write PermissionRequest following an AskUserQuestion) would otherwise leave the
# stale `pending.ask` behind, leaking dead option buttons onto an unrelated
# approval tile -- the old pending is dropped first so the fresh one is authoritative.
# #28: the snapshot->jq->mv itself was still a lost-update window: cc-approve's
# arming cc_merge (gate:"waiting" + gate_nonce + pending) can land between our
# `cat` and our `mv` -- both hooks run in parallel for the same PreToolUse event --
# and the mv then replaced the file with output computed from the PRE-ARM snapshot,
# dropping gate, pending AND gate_nonce (unlike the jq-level clear R1-36 covers, a
# full-file clobber loses the top-level nonce too: the panel never shows the request
# and the waiter polls blind for the whole GATE_TIMEOUT). Optimistic-concurrency
# commit: after computing the merge, re-read the file and only mv if it is still the
# snapshot we computed from; otherwise recompute from the fresh content -- the
# retried jq pass then sees gate=="waiting" and takes the guard branch, preserving
# the arming. Bounded tries keep the hook from livelocking; the residual race
# (re-check -> mv, a few syscalls, no jq spawn inside) is orders of magnitude
# narrower than the ~15-30ms jq window it closes, and the exhausted-tries commit
# equals the old behavior. Full closure needs the writers to share a lock or the
# gate to verify/replay its arming (a cc-approve.sh change).
MF="$(cc_file "$KEY")"
MTMP="${MF}.tmp.$$"
MERGE_JQ='
   (if $dead != "" and .gate_nonce == $dead then
      del(.gate, .gate_nonce)
      | (if (.pending | type) == "object" and .pending.nonce == $dead then del(.pending) | .status = "working" else . end)
    else . end)
   | (if ($gg != "" and .gate == "waiting")
      or ($ng != "" and .status == "approval" and (.pending | type) == "object") then
     # a live approval owns status/since/pending; only refresh the rest
     . * ($patch | del(.status, .since, .pending))
   else
     (if $setp != "" then del(.pending) else . end) * $patch
     | (if $clrp != "" then del(.pending) else . end)
   end)
   | (if $clre != "" then del(.error_kind, .error_message) else . end)'
APPLY_TRIES=0
while :; do
  CUR="$(cat "$MF" 2>/dev/null)"
  [ -n "$CUR" ] || CUR='{}'
  if printf '%s' "$CUR" | jq -c \
       --argjson patch "$PATCH" \
       --arg gg "$GATE_GUARDED" --arg ng "$NATIVE_GUARDED" --arg dead "$DEAD_GATE" \
       --arg setp "$SET_PENDING" --arg clrp "$CLEAR_PENDING" --arg clre "$CLEAR_ERROR" \
       "$MERGE_JQ" > "$MTMP" 2>/dev/null; then
    :
  # Self-heal a corrupt status file, same as cc_merge (cc-lib.sh): invalid JSON on
  # disk fails the merge above on EVERY subsequent hook event, so the tile vanishes
  # from the panel -- approvals included -- and the session can never republish
  # itself until SessionEnd. Retry from {}: it succeeds iff the PATCH is valid
  # (i.e. the failure was the file), rebuilding the tile from this event's fields.
  # The guards read .gate/.status of the input, so from {} they simply don't fire.
  # The #28 re-check below covers this branch too: if cc-approve's arming healed
  # the file first, the next iteration merges into it instead of clobbering it.
  elif printf '{}' | jq -c \
       --argjson patch "$PATCH" \
       --arg gg "$GATE_GUARDED" --arg ng "$NATIVE_GUARDED" --arg dead "$DEAD_GATE" \
       --arg setp "$SET_PENDING" --arg clrp "$CLEAR_PENDING" --arg clre "$CLEAR_ERROR" \
       "$MERGE_JQ" > "$MTMP" 2>/dev/null; then
    :
  else
    rm -f "$MTMP" 2>/dev/null || true
    break
  fi
  RECHECK="$(cat "$MF" 2>/dev/null)"
  [ -n "$RECHECK" ] || RECHECK='{}'
  if [ "$RECHECK" = "$CUR" ] || [ "$APPLY_TRIES" -ge 3 ]; then
    mv "$MTMP" "$MF"
    break
  fi
  APPLY_TRIES=$(( APPLY_TRIES + 1 ))
done

# ---- Audit ledger: record the governance-relevant lifecycle event ----------
# Tool usage is logged only when it needed a decision (PermissionRequest) or is an
# AskUserQuestion (the session is waiting on you) — not every Read/Grep/etc. When
# the gate is armed the resolved allow/deny is logged separately by cc-approve.sh.
if cc_ledger_enabled; then
  # Stable per-launch-folder id from transcript_path (…/projects/<ENC>/…), to
  # mirror cc-core's projectKey; empty until the first transcript path arrives.
  PROJECT_KEY=""
  case "$TRANSCRIPT" in
    */projects/*/*.jsonl)
      PROJECT_KEY="${TRANSCRIPT##*/projects/}"; PROJECT_KEY="${PROJECT_KEY%%/*}" ;;
  esac
  LBASE="$(jq -nc \
    --arg sid "$SESSION_ID" --arg key "$KEY" --arg name "$NAME" \
    --arg pk "$PROJECT_KEY" --arg cwd "$CWD" \
    '{session_id:$sid, key:$key, name:$name, projectKey:$pk, cwd:$cwd}')"
  case "$EVENT" in
    sessionstart)
      # 2026-09-29: and how it started (startup, resume, clear, compact), for the Time view
      cc_ledger_append "$(printf '%s' "$LBASE" | jq -c --arg s "$(cc_get "$INPUT" '.source')" \
        '. + {type:"session_start"} + (if $s == "" then {} else {source:$s} end)')" ;;
    userpromptsubmit)
      LP="$(printf '%s' "$SET_PROMPT" | cut -c1-200)"
      cc_ledger_append "$(printf '%s' "$LBASE" | jq -c --arg p "$LP" '. + {type:"prompt", prompt:$p}')" ;;
    permissionrequest)
      cc_ledger_append "$(printf '%s' "$LBASE" | jq -c \
        --arg t "$PENDING_TOOL" --arg s "$PENDING_MSG" '. + {type:"tool_request", tool:$t, summary:$s}')" ;;
    pretooluse)
      [ "$PENDING_TOOL" = "AskUserQuestion" ] && cc_ledger_append "$(printf '%s' "$LBASE" | jq -c \
        --arg t "$PENDING_TOOL" --arg s "$PENDING_MSG" '. + {type:"tool_request", tool:$t, summary:$s}')" ;;
    precompact)
      # 2026-09-29: each compaction, with what triggered it and whether notes were saved for it
      NOTES_SAVED=false; [ -s "$CC_NOTES_DIR/$KEY.notes.md" ] && NOTES_SAVED=true
      cc_ledger_append "$(printf '%s' "$LBASE" | jq -c --arg t "$(cc_get "$INPUT" '.trigger')" \
        --argjson n "$NOTES_SAVED" '. + {type:"compaction", trigger:$t, notes:$n}')" ;;
  esac
fi

# ---- What the new session is told (2026-09-28) ----
# Claude Code adds SessionStart stdout to the session's context; nothing else here prints to
# stdout. Printed once, last, after the status file is written: the parts read this session's
# identity (claude pid, kitty lineage) from it.
if [ "$EVENT" = "sessionstart" ]; then
  cc_session_context "$(cc_get "$INPUT" '.source')" "$KEY" "$CWD"
fi

# ---- What a finished turn is told (2026-09-29) ----
# The Stop decision, printed once, last, through its one builder: a message from the mailbox, the
# auto-compact notes request and a Stop guard's reason (2026-10-02) each keep the turn going, in
# that order.
if [ "$EVENT" = "stop" ]; then
  cc_stop_decision "${STOP_MAIL:-}" "${STOP_NOTES:-}" "${STOP_GUARD:-}"
  # 2026-10-04: the editor pops for a finished turn (focus.popOnComplete) from here, and only for a
  # stop that ends the turn -- cc-popup.sh beside this script in the Stop group couldn't see a
  # block. In the background, so the hook returns at once.
  if [ -z "${STOP_MAIL:-}${STOP_NOTES:-}${STOP_GUARD:-}" ]; then
    ( bash "$(dirname "$0")/cc-popup.sh" "${CLAUDE_PROJECT_DIR:-$CWD}" complete --after-stop >/dev/null 2>&1 & )
  fi
fi

# ---- What the compaction summary is told (2026-09-29) ----
# Claude Code adds a PreCompact hook's stdout to the summary's instructions: saved notes come back.
if [ "$EVENT" = "precompact" ] && [ -z "${CC_SHEPHERD_INTERNAL:-}" ]; then
  cc_precompact_context "$KEY"
fi

echo "[cc-status] ✅ $EVENT -> $STATUS for '$NAME' ($KEY)" >&2
exit 0
