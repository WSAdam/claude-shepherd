#!/usr/bin/env bash
# attribution-defaults.test.sh - Claude Code's own `attribution` setting ships off (2026-12-07,
# mining round 5). Adam never wants a Co-Authored-By trailer or any AI attribution in commits or
# PRs; until now only CLAUDE.md asked for that, and every session's system prompt still told it to
# add the trailer. Claude Code 2.1.x has the setting (its settings schema: attribution.commit /
# .pr, empty string hides it; .sessionUrl false drops the Claude-Session trailer Remote Control
# adds). The shipped defaults carry the OBJECT form -- older Claude Codes reject true/false there.
# The installer's merge (install.sh step 3b) adds it only to a settings.json that has made no
# attribution choice of its own: an `attribution` of any shape, or the older includeCoAuthoredBy,
# is left exactly as it is.

. "$(dirname "$0")/lib.sh"

# hermetic, as install.test.sh: no pre-flight `make test`, no companion extension, no app bundle
export CC_INSTALL_SKIP_TESTS=1 CC_INSTALL_NO_BRIDGE=1 CC_INSTALL_NO_APP=1

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT

install_into() { # <claude dir>
  CC_INSTALL_CLAUDE_DIR="$1" CC_INSTALL_HS_DIR="$1-hs" bash "$ROOT/install.sh" >/dev/null 2>&1
}
OFF='{"commit":"","pr":"","sessionUrl":false}'

# ---- the shipped defaults (2026-12-07) ----
assert_json "the shipped Claude Code settings turn attribution off (commit, pr, session link)" \
  "$ROOT/defaults/claude-settings.json" '.attribution | tojson' "$OFF"
assert_json "...in the object form, which every Claude Code version reads" \
  "$ROOT/defaults/claude-settings.json" '.attribution | type' "object"

# ---- a fresh install gets it ----
FR="$TMP/fresh"; mkdir -p "$FR"
install_into "$FR"
assert_json "fresh install: no Co-Authored-By trailer in commits" "$FR/settings.json" '.attribution.commit' ""
assert_json "fresh install: no attribution in PR descriptions" "$FR/settings.json" '.attribution.pr' ""
assert_json "fresh install: no Claude-Session trailer from Remote Control" "$FR/settings.json" '.attribution.sessionUrl' "false"

# ---- an upgrade (settings.json from before this) gains it, once ----
UP="$TMP/upgrade"; mkdir -p "$UP"
printf '%s\n' '{"effortLevel":"low"}' > "$UP/settings.json"
install_into "$UP"
assert_json "upgrade: a settings.json with no attribution choice gains the off setting" "$UP/settings.json" \
  '.attribution | tojson' "$OFF"
assert_json "...and keeps its own settings" "$UP/settings.json" '.effortLevel' "low"
up_once="$(jq -S . "$UP/settings.json")"
install_into "$UP"
assert_eq "...and a re-run changes nothing" "$up_once" "$(jq -S . "$UP/settings.json")"

# ---- a user's own attribution choice is theirs, whole ----
# Their own commit text is one choice about attribution: the merge must not fill pr/sessionUrl
# around it (the scalar walk would have, leaf by leaf).
OWN="$TMP/own"; mkdir -p "$OWN"
printf '%s\n' '{"attribution":{"commit":"Reviewed-by: me"}}' > "$OWN/settings.json"
install_into "$OWN"
assert_json "a user's own attribution object is kept exactly as it is" "$OWN/settings.json" \
  '.attribution | tojson' '{"commit":"Reviewed-by: me"}'

# `attribution: false` is valid (the same as all-off) -- and walking a default path through a
# boolean throws in jq, which the merge's catch turned into "add NO default at all".
BOOL="$TMP/bool"; mkdir -p "$BOOL"
printf '%s\n' '{"attribution":false}' > "$BOOL/settings.json"
install_into "$BOOL"
assert_json "a user's attribution: false is kept" "$BOOL/settings.json" '.attribution' "false"
assert_json "...and every other default still arrives" "$BOOL/settings.json" '.worktree.baseRef' "head"

TRUE="$TMP/true"; mkdir -p "$TRUE"
printf '%s\n' '{"attribution":true}' > "$TRUE/settings.json"
install_into "$TRUE"
assert_json "a user who turned attribution back on (true) keeps it" "$TRUE/settings.json" '.attribution' "true"
assert_json "...and every other default still arrives" "$TRUE/settings.json" '.effortLevel' "high"

# The older key, includeCoAuthoredBy, is a choice about the same thing: leave it be.
LEG="$TMP/legacy"; mkdir -p "$LEG"
printf '%s\n' '{"includeCoAuthoredBy":true}' > "$LEG/settings.json"
install_into "$LEG"
assert_json "a user who set the older includeCoAuthoredBy gets no attribution setting on top" \
  "$LEG/settings.json" 'has("attribution")' "false"
assert_json "...their includeCoAuthoredBy is kept" "$LEG/settings.json" '.includeCoAuthoredBy' "true"
assert_json "...and every other default still arrives" "$LEG/settings.json" '.remoteControlAtStartup' "true"

finish
