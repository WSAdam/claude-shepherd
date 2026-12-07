#!/usr/bin/env bash
# phone-uninstall.test.sh - uninstall.sh stops the Remote Control servers Shepherd kept for phone
# spawn (2026-12-07, mining round 5 #17). Once Shepherd is gone nothing manages them, and each one lets
# the Claude app start sessions on this Mac -- so uninstall stops them, purge or not. Only a pid whose
# process is still a `remote-control` server started when its pid file says (D-3): real processes
# here, a fake server, a decoy that isn't one, and a server whose start time doesn't match.
. "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
C="$TMP/claude"; H="$TMP/hs"; A="$TMP/Applications"; mkdir -p "$C/cc-phone" "$H" "$A"
printf '{}\n' > "$C/settings.json"
printf '#!/bin/sh\nwhile :; do sleep 0.2; done\n' > "$TMP/claude-server"
SERVER="$(/bin/sh "$TMP/claude-server" remote-control --spawn same-dir --name shop >/dev/null 2>&1 & echo $!)"
OTHER="$(/bin/sh "$TMP/claude-server" remote-control --spawn same-dir --name other >/dev/null 2>&1 & echo $!)"
DECOY="$(sleep 30 >/dev/null 2>&1 & echo $!)"
cleanup() { kill "$SERVER" "$OTHER" "$DECOY" 2>/dev/null; rm -rf "$TMP"; }
trap cleanup EXIT
sleep 0.3
lstart() { ps -o lstart= -p "$1" | tr -s ' ' | sed -e 's/^ //' -e 's/ $//'; }
alive() { kill -0 "$1" 2>/dev/null && echo alive || echo gone; }
# the pid files as the panel writes them (hs.json.encode: compact, keys in any order)
printf '{"lstart":"%s","pid":%s,"root":"/r/shop"}' "$(lstart "$SERVER")" "$SERVER" > "$C/cc-phone/shop-1.pid"
printf '{"pid":%s,"root":"/r/decoy","lstart":"%s"}' "$DECOY" "$(lstart "$DECOY")" > "$C/cc-phone/decoy-2.pid"
printf '{"pid":%s,"root":"/r/other","lstart":"Mon Jan 1 00:00:00 2001"}' "$OTHER" > "$C/cc-phone/other-3.pid"
printf '{"v":1,"projects":["/r/shop"]}\n' > "$C/cc-phone/projects.json"

run_uninstall() {
  CC_INSTALL_CLAUDE_DIR="$C" CC_INSTALL_HS_DIR="$H" CC_UNINSTALL_APP_DIR="$A" CC_CODE_CLI="$TMP/no-code" \
    bash "$ROOT/uninstall.sh" "$@" 2>&1
}

# ---- phone spawn: uninstall stops Shepherd's own servers, and only them (2026-12-07) ----
out="$(run_uninstall)"
sleep 0.5
assert_eq "uninstall stops the phone-spawn server Shepherd kept" "gone" "$(alive "$SERVER")"
assert_eq "...and says so" "yes" "$(printf '%s' "$out" | grep -q 'phone-spawn server' && echo yes || echo no)"
assert_eq "...never a process that isn't a remote-control server (D-3)" "alive" "$(alive "$DECOY")"
assert_eq "...nor a server that started at another time than its pid file says (pid reuse)" "alive" "$(alive "$OTHER")"
assert_eq "without --purge the opt-in list stays (a reinstall picks it up)" "yes" \
  "$([ -f "$C/cc-phone/projects.json" ] && echo yes || echo no)"
run_uninstall --purge >/dev/null
assert_eq "--purge removes the phone-spawn folder" "gone" "$([ -e "$C/cc-phone" ] && echo there || echo gone)"

finish
