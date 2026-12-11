#!/usr/bin/env bash
# rewake.test.sh - cc-rewake.sh hands an idle session its mailbox message without typing
# (2026-12-11, M1 US-087). Wired on Stop and SessionStart as an async + asyncRewake hook, it waits
# in the background while its session is idle; when Shepherd leaves that session a message
# (FX.mailboxSend), it claims it the way a turn end does and exits 2 -- Claude Code shows stderr
# to the model and wakes the idle session. Nothing is typed, so a session in a VS Code window it
# shares with other sessions gets its message too. Drives the REAL script over throwaway dirs.

. "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT
export CC_STATUS_DIR="$TMP/status" CC_INBOX_DIR="$TMP/cc-inbox" CC_REWAKE_DIR="$TMP/cc-rewake"
export CC_CONFIG_FILE="$TMP/cc-config.json" CC_REWAKE_POLL=0.2 HOME="$TMP/home"
mkdir -p "$CC_STATUS_DIR" "$CC_INBOX_DIR" "$HOME"
RW="$ROOT/cc-rewake.sh"
CWD="/Users/x/Programming/rewake-proj"

status() { printf '{"status":"%s","session_id":"%s","cwd":"%s"}' "$2" "$1" "$CWD" > "$CC_STATUS_DIR/$1.json"; }
# drop <key> <seq> <nonce> <text> [turnEndOnly]: a message as FX.mailboxSend writes it
drop() {
  mkdir -p "$CC_INBOX_DIR/$1"
  jq -nc --arg n "$3" --arg t "$4" --arg teo "${5:-}" '{nonce:$n, text:$t, at:1796900000, from:"shepherd"}
    + (if $teo == "" then {} else {turnEndOnly:true} end)' \
    > "$CC_INBOX_DIR/$1/$(printf '%010d-%06d-%s' 1796900000 "$2" "$3").msg"
}
left() { ls -A "$CC_INBOX_DIR/$1" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
# waiter <key> <name> [max-wait] [session pid]: start the hook in the background; it leaves its
# exit code in $TMP/<name>.rc when it ends. $W is <name>, for `ended`.
waiter() {
  rm -f "$TMP/$2.rc"
  ( printf '{"session_id":"%s","cwd":"%s","hook_event_name":"Stop"}' "$1" "$CWD" \
      | CC_REWAKE_MAX_WAIT="${3:-20}" CC_REWAKE_SESSION_PID="${4:-$$}" bash "$RW" 2> "$TMP/$2.err"
    echo $? > "$TMP/$2.rc" ) &
  W="$2"
}
# ended <name> <seconds>: "yes <rc>" once that waiter exits within the time, else "no"
ended() {
  local i=0 n; n=$(awk -v s="$2" 'BEGIN { printf "%d", s * 10 }')
  while [ "$i" -lt "$n" ]; do
    if [ -s "$TMP/$1.rc" ]; then echo "yes $(cat "$TMP/$1.rc")"; return; fi
    sleep 0.1; i=$((i + 1))
  done
  echo "no"
}

[ -f "$RW" ] || { assert_eq "cc-rewake.sh exists" "yes" "no"; finish; }

# ---- an idle session gets its message, and nothing is typed (2026-12-11) ----
status m1 done
waiter m1 m1
sleep 0.5
assert_eq "an idle session with nothing waiting: the waiter stays" "no" "$(ended "$W" 0.5)"
drop m1 1 aa11 "[shepherd] A ticket from Jabra is waiting for you."
assert_eq "a message arrives: the waiter wakes the session (exit 2) within a couple of polls" "yes 2" "$(ended "$W" 3)"
assert_eq "...with the message as what the model reads, and nothing else on stderr" \
  "$(printf 'Shepherd left this session a message:\n\n[shepherd] A ticket from Jabra is waiting for you.')" "$(cat "$TMP/m1.err")"
assert_eq "...the message is handed over once: gone from the inbox, no claim left" "" "$(left m1)"
assert_eq "...and the waiter's token is gone" "no" "$([ -e "$CC_REWAKE_DIR/m1" ] && echo yes || echo no)"

# ---- two sessions in one VS Code window: only the right one wakes ----
status s1 done; status s2 done
waiter s1 s1; W1=$W
waiter s2 s2; W2=$W
sleep 0.5
drop s1 1 bb22 "[shepherd] for s1 only"
assert_eq "a message for s1 wakes s1" "yes 2" "$(ended "$W1" 3)"
assert_eq "...and s2, in the same window, keeps waiting" "no" "$(ended "$W2" 0.6)"
rm -f "$CC_STATUS_DIR/s2.json"   # s2's session ends (SessionEnd removes its status file)
assert_eq "a session that ended: its waiter leaves quietly (exit 0)" "yes 0" "$(ended "$W2" 2)"
assert_eq "...without waking anything" "" "$(cat "$TMP/s2.err")"

# ---- mid-turn: the turn end hands it over, not the waiter ----
status w1 working
waiter w1 w1
sleep 0.4
drop w1 1 cc33 "[shepherd] mid-turn message"
assert_eq "a session at work is never woken: the message waits" "no" "$(ended "$W" 0.8)"
assert_eq "...untouched in the inbox" "$(printf '%010d-%06d-%s.msg' 1796900000 1 cc33)" "$(left w1)"
status w1 done
assert_eq "...and once the session is idle, the waiter hands it over" "yes 2" "$(ended "$W" 3)"

# ---- what is never handed over this way ----
status d1 done
drop d1 1 dd44 "/compact"
drop d1 2 ee55 "[shepherd] main moved: rebase before you ask to merge" teo
# an mv that notes each rename: a message claimed and put back shows up here
mkdir -p "$TMP/spy"
printf '#!/bin/sh\necho "$*" >> "%s"\nexec /bin/mv "$@"\n' "$TMP/mv.log" > "$TMP/spy/mv"; chmod +x "$TMP/spy/mv"
OLDPATH="$PATH"; PATH="$TMP/spy:$PATH"
waiter d1 d1
PATH="$OLDPATH"
assert_eq "a slash command and a turn-end-only message never wake an idle session" "no" "$(ended "$W" 1)"
assert_eq "...both stay where they are" \
  "$(printf '%010d-%06d-%s.msg %010d-%06d-%s.msg' 1796900000 1 dd44 1796900000 2 ee55)" "$(left d1)"
# 2026-12-11: the slash command was claimed and put back on every poll, so the parallel suite once
# found it renamed aside (...dd44.msg.claim.34095). It is skipped before any claim now.
assert_eq "...and neither is ever taken aside, not even for a moment" "" "$(grep -E 'dd44|ee55' "$TMP/mv.log" 2>/dev/null)"
rm -f "$CC_STATUS_DIR/d1.json"
ended "$W" 2 >/dev/null

# ---- two messages: one wake, both, oldest first ----
status t1 done
drop t1 2 gg77 "[shepherd] second"
drop t1 1 ff66 "[shepherd] first"
waiter t1 t1
assert_eq "two messages waiting: one wake" "yes 2" "$(ended "$W" 3)"
assert_eq "...with both, oldest first" \
  "$(printf 'Shepherd left this session 2 messages, oldest first:\n\n[shepherd] first\n\n[shepherd] second')" "$(cat "$TMP/t1.err")"

# ---- one waiter per session ----
status f1 done
waiter f1 fa; WA=$W
sleep 0.5
waiter f1 fb; WB=$W
assert_eq "a newer waiter for the same session: the older one leaves (exit 0)" "yes 0" "$(ended "$WA" 2)"
drop f1 1 hh88 "[shepherd] for the newest"
assert_eq "...and the newer one hands the message over" "yes 2" "$(ended "$WB" 3)"
assert_eq "...the older one woke nothing" "" "$(cat "$TMP/fa.err")"

# ---- it ends on its own ----
status g1 done
waiter g1 g1 1
assert_eq "nothing arrives within its wait: it leaves (exit 0)" "yes 0" "$(ended "$W" 3)"
assert_eq "...and takes its token with it" "no" "$([ -e "$CC_REWAKE_DIR/g1" ] && echo yes || echo no)"
status h1 done
# 2026-12-11: a killed process's pid can be handed out again at once, so the gone claude is a pid no
# system hands out (above Linux's 4194304 cap and macOS's 99999)
waiter h1 h1 20 9999999
assert_eq "its session's claude process is gone: it leaves" "yes 0" "$(ended "$W" 3)"
# 2026-12-11: macOS gave the dead claude's pid to another process, and `kill -0` read that one as the
# session's -- the waiter stayed on. A pid now running a process that started at another time is gone.
status h2 done
CC_REWAKE_SESSION_START="Thu Jan  1 00:00:00 1970" waiter h2 h2 20 "$$"
assert_eq "its claude's pid now runs another process: it leaves" "yes 0" "$(ended "$W" 3)"
status h3 done
waiter h3 h3 20 "$$"
assert_eq "...while the process it started beside is still the same one, it stays" "no" "$(ended "$W" 1.2)"
rm -f "$CC_STATUS_DIR/h3.json"
ended "$W" 2 >/dev/null

# ---- switched off ----
printf '{"mailbox":{"rewake":false}}' > "$CC_CONFIG_FILE"
status o1 done
drop o1 1 ii99 "[shepherd] not this way"
waiter o1 o1
assert_eq "mailbox.rewake false: the waiter leaves at once" "yes 0" "$(ended "$W" 2)"
assert_eq "...and the message waits for the turn end" "$(printf '%010d-%06d-%s.msg' 1796900000 1 ii99)" "$(left o1)"
rm -f "$CC_CONFIG_FILE"

# ---- the session's end takes its token (both removers) ----
mkdir -p "$CC_REWAKE_DIR"; printf 'x' > "$CC_REWAKE_DIR/r1"
( . "$ROOT/cc-lib.sh"; cc_remove r1 )
assert_eq "cc_remove drops the session's waiter token" "no" "$([ -e "$CC_REWAKE_DIR/r1" ] && echo yes || echo no)"
grep -q 'FX.REWAKE_DIR .. "/" .. key' "$ROOT/claude-dashboard.lua" && got=yes || got=no
assert_eq "...and so does FX.removeStatus" "yes" "$got"

# ---- the wiring ----
for ev in Stop SessionStart; do
  w="$(jq -c --arg ev "$ev" '[.hooks[$ev][].hooks[] | select(.command | test("cc-rewake.sh"))][0]' "$ROOT/settings-hooks.json")"
  assert_eq "$ev runs cc-rewake.sh in the background, able to wake the session" "true true" \
    "$(printf '%s' "$w" | jq -r '"\(.async) \(.asyncRewake)"')"
  HT="$(printf '%s' "$w" | jq -r '.timeout // 0')"
  MW="$(sed -n 's/^MAX_WAIT="\${CC_REWAKE_MAX_WAIT:-\([0-9]*\)}".*/\1/p' "$RW")"
  assert_eq "$ev: its hook timeout ($HT s) outlasts the waiter's own wait ($MW s) by 30s or more" "yes" \
    "$([ -n "$MW" ] && [ "$HT" -ge $(( MW + 30 )) ] && echo yes || echo no)"
done

finish
