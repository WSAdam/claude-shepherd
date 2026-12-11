#!/usr/bin/env bash
#
# cc-rewake.sh - hand an idle session its mailbox message without typing (2026-12-11, M1 US-087).
#
# Shepherd leaves a session a message in ~/.claude/cc-inbox/<key>/ (FX.mailboxSend). A busy session
# gets it at its turn end (cc-status.sh stop) and a fresh one at its start (cc_session_context); an
# IDLE one only got it typed into its window, which Shepherd never does in a VS Code window shared
# with other sessions -- there it waited for whatever turn came next. This hook closes that gap.
#
# Wired on Stop and SessionStart as an async + asyncRewake command hook (settings-hooks.json): it
# runs in the background while its session is idle. When a message arrives it claims it the way a
# turn end does (_cc_mailbox_take: renamed aside, nonce checked, a slash command put back) and exits
# 2. Claude Code shows the hook's stderr to the model as a reminder and wakes the idle session
# ("An asyncRewake hook that exits with code 2 wakes an idle session immediately", hooks docs).
#
#   * Only while the session is idle (done/idle): at work, its own turn end hands the message over.
#   * Only messages that may be typed: a turn-end-only one (the main-moved notice) waits for one.
#   * One waiter per session: its token in ~/.claude/cc-rewake/<key>; a newer waiter's token makes an
#     older one leave. It leaves too when the session ends (its status file goes), its claude process
#     is gone, or CC_REWAKE_MAX_WAIT passes, and takes its token with it.
#   * Every message waiting goes in one wake, oldest first, as much as CC_MAILBOX_PART_MAX holds.
#
# stderr IS the model's input on exit 2, so this hook writes nothing else there: it logs to the
# debug log (cc_debug) only. Switch: mailbox.rewake in ~/.claude/cc-config.json (default true).
# Test knobs: CC_REWAKE_POLL, CC_REWAKE_MAX_WAIT, CC_REWAKE_SESSION_PID, CC_REWAKE_SESSION_START.

set -u

# shellcheck source=cc-lib.sh
. "$(dirname "$0")/cc-lib.sh" 2>/dev/null || . "$HOME/.claude/cc-lib.sh"

INPUT="$(cat 2>/dev/null || true)"
# Shepherd's own headless runs are never woken, and without jq nothing can be read.
[ -z "${CC_SHEPHERD_INTERNAL:-}" ] || exit 0
cc_have_jq || exit 0
[ "$(cc_config '.mailbox.rewake' 'true')" = "true" ] || exit 0

POLL="${CC_REWAKE_POLL:-2}"
MAX_WAIT="${CC_REWAKE_MAX_WAIT:-86400}"   # a day; settings-hooks.json's timeout outlasts it

SESSION_ID="$(cc_get "$INPUT" '.session_id')"
CWD="$(cc_get "$INPUT" '.cwd')"
[ -n "$CWD" ] || CWD="$PWD"
KEY="$(cc_key "$SESSION_ID" "$CWD")"
case "$KEY" in ''|.|..|*/*) exit 0 ;; esac
STATUS_FILE="$(cc_file "$KEY")"
INBOX="$CC_INBOX_DIR/$KEY"

# The session's claude process: the first ancestor that isn't a shell (Claude Code runs a hook
# through one). Its death ends the wait.
claude_pid() {
  local pid="$PPID" comm i=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$i" -lt 6 ]; do
    comm="$(ps -o comm= -p "$pid" 2>/dev/null)"
    case "${comm##*/}" in
      sh|bash|zsh|dash|-sh|-bash|-zsh|env) ;;
      '') return 0 ;;
      *) printf '%s' "$pid"; return 0 ;;
    esac
    pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
    i=$((i + 1))
  done
}
PID="${CC_REWAKE_SESSION_PID:-$(claude_pid)}"
case "$PID" in *[!0-9]*) PID="" ;; esac
# Its start time is its identity (2026-12-11): macOS hands a freed pid to the next process almost at
# once, so `kill -0` alone can't tell a claude that is gone from whatever took its pid -- the
# parallel suite's "it leaves" check caught a waiter staying on for a reused pid.
pid_start() { local s; s="$(ps -o lstart= -p "$1" 2>/dev/null)"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
PID_START=""
[ -z "$PID" ] || PID_START="${CC_REWAKE_SESSION_START:-$(pid_start "$PID")}"
claude_alive() { # its pid still runs the process it ran when we started (kill -0 when ps can't say)
  if [ -n "$PID_START" ]; then [ "$(pid_start "$PID")" = "$PID_START" ]; else kill -0 "$PID" 2>/dev/null; fi
}

# Our token: the newest waiter for this session wins; an older one sees another token and leaves.
mkdir -p "$CC_REWAKE_DIR" 2>/dev/null || exit 0
TOKEN_FILE="$CC_REWAKE_DIR/$KEY"
TOKEN="$$-$(cc_now)-${RANDOM}"
UNTIL=$(( $(cc_now) + MAX_WAIT ))
printf '%s %s %s\n' "$TOKEN" "$UNTIL" "${PID:-0}" > "$TOKEN_FILE.tmp.$$" 2>/dev/null \
  && mv "$TOKEN_FILE.tmp.$$" "$TOKEN_FILE" 2>/dev/null || exit 0
ours() { local t _; read -r t _ < "$TOKEN_FILE" 2>/dev/null || return 1; [ "$t" = "$TOKEN" ]; }
leave() { ours && rm -f "$TOKEN_FILE" 2>/dev/null; exit "${1:-0}"; }
trap 'leave 0' TERM INT HUP
cc_debug "rewake: 🚀 waiting for $KEY's mail (pid ${PID:-?}, ${MAX_WAIT}s)"

# Every message that may be handed over now, oldest first (the names lead with time and order).
# Prints the wake text; returns 1 when there was none.
take_all() {
  local f text out="" n=0
  for f in "$INBOX"/*.msg; do
    [ -f "$f" ] || continue
    [ "$(jq -r '.turnEndOnly == true' "$f" 2>/dev/null)" = "true" ] && continue
    text="$(jq -r '.text // empty' "$f" 2>/dev/null)"
    # never handed over: skipped before any claim, so it isn't taken and put back every poll
    { [ -z "$text" ] || _cc_mailbox_slash "$text"; } && continue
    [ -z "$out" ] || [ $(( ${#out} + ${#text} + 2 )) -le "$CC_MAILBOX_PART_MAX" ] || break
    text="$(_cc_mailbox_take "$f" rewake "$KEY" 2>/dev/null)" || continue
    [ -z "$out" ] || out="$out"$'\n\n'
    out="$out$text"
    n=$((n + 1))
  done
  [ -n "$out" ] || return 1
  if [ "$n" -eq 1 ]; then printf 'Shepherd left this session a message:\n\n%s' "$out"
  else printf 'Shepherd left this session %s messages, oldest first:\n\n%s' "$n" "$out"; fi
}

START="$(cc_now)"
i=0
while :; do
  ours || { cc_debug "rewake: $KEY has a newer waiter -- leaving"; exit 0; }
  [ -f "$STATUS_FILE" ] || { cc_debug "rewake: $KEY ended -- leaving"; leave 0; }
  [ $(( $(cc_now) - START )) -lt "$MAX_WAIT" ] || { cc_debug "rewake: $KEY waited ${MAX_WAIT}s -- leaving"; leave 0; }
  # the claude process, every few polls (a process spawn); a mailbox look is builtins only
  if [ -n "$PID" ] && [ $(( i % 5 )) -eq 0 ] && ! claude_alive; then
    cc_debug "rewake: $KEY's claude ($PID) is gone -- leaving"; leave 0
  fi
  if [ -d "$INBOX" ] && compgen -G "$INBOX/*.msg" >/dev/null 2>&1; then
    case "$(cc_read_field "$KEY" '.status')" in
      done|idle)
        if WAKE="$(take_all)"; then
          ours && rm -f "$TOKEN_FILE" 2>/dev/null
          cc_debug "rewake: ✅ woke $KEY with its mail"
          printf '%s' "$WAKE" >&2
          exit 2
        fi ;;
    esac
  fi
  sleep "$POLL"
  i=$((i + 1))
done
