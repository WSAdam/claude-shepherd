#!/usr/bin/env bash
# skill-pm.test.sh - the /pm skill Shepherd ships (skills/pm/, 2026-12-05).
#
# The skill is instructions for a session, so most of it can't be unit-tested. What can break
# silently is the seam between its words and the machinery: a file the installers don't ship, a
# missing ownership marker (the next install would take the skill for someone else's and stop
# updating it), a format example in its reference that cc-pm.sh reads differently from what the
# reference claims, or a stage name the script no longer prints. These hold that seam.
source "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
S="$ROOT/skills/pm"
SK="$S/SKILL.md"
FM="$S/references/formats.md"

# ---- the skill file ----
assert_eq "skills/pm/SKILL.md is there" "yes" "$([ -r "$SK" ] && echo yes || echo no)"
assert_eq "it opens with frontmatter" "---" "$(head -1 "$SK")"
fm="$(awk 'NR == 1 { next } /^---[[:space:]]*$/ { exit } { print }' "$SK")"
assert_eq "the frontmatter names the skill pm" "1" "$(printf '%s\n' "$fm" | grep -c '^name: pm$')"
assert_eq "...has a description" "1" "$(printf '%s\n' "$fm" | grep -c '^description:')"
assert_eq "...can be typed as /pm" "1" "$(printf '%s\n' "$fm" | grep -c '^user-invocable: true$')"
assert_eq "...and hints its modes" "1" "$(printf '%s\n' "$fm" | grep -c '^argument-hint: .*init|status|next|plan|add|verify|report')"
# Adam's call, 2026-12-05: it also starts from plain words, so the model must be able to invoke it
assert_eq "...and does not switch off model invocation" "0" "$(printf '%s\n' "$fm" | grep -c 'disable-model-invocation')"
assert_eq "the frontmatter itself holds no marker line (a parser may not take a comment there)" "0" \
  "$(printf '%s\n' "$fm" | grep -c 'shepherd-skill')"
assert_eq "the body carries the shepherd-skill marker the installers look for" "1" "$(grep -c 'shepherd-skill' "$SK")"

# ---- shipped: exactly the folder's files ----
tagged="$(awk '$1 ~ /^[A-Za-z0-9]/ { for (i = 2; i <= NF; i++) if ($i == "skill") { print $1; next } }' "$ROOT/SHIPPED" | LC_ALL=C sort)"
onDisk="$(cd "$ROOT" && find skills -type f | LC_ALL=C sort)"
assert_eq "SHIPPED lists every file under skills/, and nothing that isn't there" "$onDisk" "$tagged"
missing=""
for ref in $(grep -o '~/\.claude/skills/pm/[A-Za-z0-9/_.-]*\.md' "$SK" "$S"/references/*.md | sed 's/^[^:]*://' | sort -u); do
  [ -r "$ROOT/${ref#\~/.claude/}" ] || missing="$missing $ref"
done
assert_eq "every reference the skill names by path is a file it ships" "" "$missing"
assert_eq "the skill tells sessions to start from cc-pm.sh status" "yes" \
  "$(grep -q 'cc-pm.sh status --json' "$SK" && echo yes || echo no)"
# it ships to coworkers too: it speaks of "the user", never of one person
assert_eq "no file of the skill names Adam" "" "$(grep -l 'Adam' "$S"/SKILL.md "$S"/references/*.md 2>/dev/null)"

# ---- the stage names are the script's own ----
for name in "Scoped" "Planned" "In progress" "To verify" "Verified" "Shipped before plan"; do
  assert_eq "cc-pm.sh prints the stage \"$name\"" "yes" "$(grep -q "\"$name\"" "$ROOT/cc-pm.sh" && echo yes || echo no)"
  assert_eq "...and the skill explains it" "yes" "$(grep -q "| $name |" "$SK" && echo yes || echo no)"
done

# ---- the format examples parse, and mean what the reference says they mean ----
P="$TMP/proj"; mkdir -p "$P/spec/product"
# block <info string>: the fenced example carrying that info string, without its fence lines
block() { awk -v want="\`\`\`md $1" '$0 == want { on = 1; next } on && /^```[[:space:]]*$/ { exit } on { print }' "$FM"; }
block "user-stories.md" > "$P/spec/product/user-stories.md"
block "flows.md" > "$P/spec/product/flows.md"
block "TODO.md" > "$P/TODO.md"
block "spec.md" > "$P/spec/product/spec.md"
for f in spec/product/user-stories.md spec/product/flows.md TODO.md spec/product/spec.md; do
  assert_eq "formats.md has an example for $f" "yes" "$([ -s "$P/$f" ] && echo yes || echo no)"
done
P="$(cd "$P" && pwd -P)"
J="$(cd "$P" && env -u CLAUDE_CODE_SESSION_ID CC_WORKLIST_FILE="$TMP/none.json" CC_WORKLIST_ARCHIVE_FILE="$TMP/none-a.json" \
  bash "$ROOT/cc-pm.sh" status --json --root "$P")"
q() { printf '%s' "$J" | jq -r "$1"; }
assert_eq "the examples make a plan" "ok" "$(q .plan)"
assert_eq "...with no story missing its id" "0" "$(q '.noId | length')"
assert_eq "...no id declared twice" "0" "$(q '.dupes | length')"
assert_eq "...no check naming an id no story has" "0" "$(q '.orphans | length')"
assert_eq "...and no journey listing a story that isn't there" "0" "$(q '[.flows[].unknown[]] | length')"
assert_eq "the stages are the ones formats.md says they are" \
  "US-001=baseline US-002=toverify US-003=progress US-004=planned US-005=scoped US-006=scoped US-007=scoped US-008=scoped" \
  "$(q '[.stories | sort_by(.id)[] | .id + "=" + .stage] | join(" ")')"
# 2026-12-07 (mining round 5): a story waits, is parked or is dropped by a note in its line
assert_eq "...and the states too" \
  "US-001=active US-002=active US-003=active US-004=active US-005=active US-006=waiting:US-003 US-007=parked US-008=dropped" \
  "$(q '[.stories | sort_by(.id)[] | .id + "=" + .state + (if .state == "waiting" then ":" + (.waitingOn | join(",")) else "" end)] | join(" ")')"
assert_eq "...the parked one with its when, the dropped one with its date" "when the accountant asks for one|2026-12-07" \
  "$(q '[(.stories[] | select(.id == "US-007") | .stateNote), (.stories[] | select(.id == "US-008") | .stateDate)] | join("|")')"
assert_eq "...and neither is counted" "6" "$(q .counts.stories)"
assert_eq "...the journeys too" "F-01=toverify/live F-02=scoped/-" \
  "$(q '[.flows[] | .id + "=" + .stage + "/" + (.sub // "-")] | join(" ")')"
assert_eq "...and the one item with no story is counted as unlinked, not as an error" "1" "$(q '.unlinked | length')"
assert_eq "the milestone table parses as formats.md says: each milestone and the stories short of Verified" \
  "M0=US-002,US-003 M1=US-004,US-006" \
  "$(q '[.milestones[] | .id + "=" + (.short | join(","))] | join(" ")')"
claim="$(tr '\n' ' ' < "$FM" | tr -s ' ')"
for want in "US-001 Shipped before plan" "US-002 To verify" "US-003 In progress" "US-004 Planned" "US-005 Scoped" \
            "US-006 Scoped, waiting on US-003" "US-007 Parked" "US-008 Dropped" \
            "F-01 To verify (needs live run)" "F-02 Scoped" "M0 is short of US-002 and US-003"; do
  case "$claim" in *"$want"*) r=yes ;; *) r=no ;; esac
  assert_eq "formats.md says so in words: $want" "yes" "$r"
done

# ---- /pm close and /pm verify --walk (mining round 5, 2026-12-07) ----
# Skill text: what can drift silently is a mode the hint doesn't offer, or a promise the text drops.
assert_eq "the argument hint offers close" "1" "$(printf '%s\n' "$fm" | grep -c '^argument-hint: .*|close')"
assert_eq "the description names close and verify --walk" "yes" \
  "$(printf '%s\n' "$fm" | grep -q 'close <milestone>' && printf '%s\n' "$fm" | grep -q 'verify --walk' && echo yes || echo no)"
sec() { awk -v want="$1" 'index($0, want) == 1 { on = 1; print; next } on && /^## / { exit } on { print }' "$SK"; }
close="$(sec '## close')"
for want in "accepted" "accepted with open items" "not accepted" "AskUserQuestion" "cc-lesson.sh" "DECISIONS.md" \
            "changes no stage" "close-outs.md" "action items"; do
  case "$close" in *"$want"*) r=yes ;; *) r=no ;; esac
  assert_eq "/pm close's section says: $want" "yes" "$r"
done
walk="$(sec '## verify --walk')"
for want in "toVerify" "nothing" "app" "browser" "never ticks" "My List"; do
  case "$walk" in *"$want"*) r=yes ;; *) r=no ;; esac
  assert_eq "/pm verify --walk's section says: $want" "yes" "$r"
done
nxt="$(sec '## next')"
for want in "waiting" "parked" "dropped"; do
  case "$nxt" in *"$want"*) r=yes ;; *) r=no ;; esac
  assert_eq "/pm next's section says what it does with a $want story" "yes" "$r"
done
for name in "Waiting" "Parked" "Dropped"; do
  assert_eq "the skill explains the state \"$name\"" "yes" "$(grep -q "| $name |" "$SK" && echo yes || echo no)"
done

finish
