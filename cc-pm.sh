#!/usr/bin/env bash
# cc-pm.sh - where a project's plan stands (2026-12-05).
#
#   cc-pm.sh status [--json] [--root <abs folder>] [--stalled-days <n>]
#   cc-pm.sh next-id [<PREFIX>] [--root <abs folder>]
#   cc-pm.sh lead-ids            (stdin: one line each; prints the ids that line leads with, or -)
#   cc-pm.sh --help
#
# Adam has no project manager, so nothing said which of a project's user stories were finished.
# A project's plan is three files in its repo:
#   spec/product/user-stories.md   stories, each leading with an id      - US-012: As a guest, ...
#   spec/product/flows.md          journeys across stories               ## F-01 Guest books and pays
#   TODO.md                        a story's acceptance checks are the lines that LEAD with its
#                                  id(s)                                 - [ ] US-012: ... (checkout)
# and one fact only Shepherd holds: which checks ADAM has checked off in My List
# (~/.claude/cc-worklist.json, then its archive -- a done item moves there after ten days).
#
# `status` joins them into one stage per story. The stage is derived, never typed:
#   scoped    no checks
#   planned   checks exist; none ticked in the file, none marked in My List
#   progress  some ticked ([x] or [~]) or marked, some still open
#   toverify  every check ticked or marked, but not every one by Adam's own click
#             (sub: "live" a [~] check waits on a live run; "run" a Run selected run marked one)
#   verified  every check carries Adam's own mark (done, and not set by a run)
#   baseline  no checks, and the stories file says it shipped before the plan was adopted
#             (<!-- plan-baseline: US-001..US-140 -->): an adopted project's shipped stories
#             don't read "scoped", which means not started
# A journey is staged the same way from its own F- lines. A check row's `mark` is you | run | none
# | gone (My List once held the line and Adam cleared it: nobody can say he verified it).
# `stalled` = a story in progress whose checks haven't moved in plan.stalledDays (default 7).
# A story's `state` (2026-12-07) comes from a note in its line, beside its stage, never instead:
#   active    no state note
#   waiting   _(after US-012, F-01)_ and one of those isn't Verified or baseline yet (`waitingOn`;
#             an id nobody declares is in `afterUnknown`, and waits forever until fixed)
#   parked    _(parked: when <condition>)_   out of the counts and /pm next (`stateNote` = condition)
#   dropped   _(dropped 2026-12-07: why)_    out of every count, the stalled list and the check counts
# Also: `milestones` (spec.md's M<n> table rows, for /pm close) and `toVerify` (every ticked line
# My List doesn't hold as checked off by Adam or cleared, for /pm verify --walk).
#
# The /pm skill and the panel's Plan view both read this output, so the rule lives HERE and only
# here. Read-only: the panel is cc-worklist.json's one writer, and this never writes it or anything
# beside it. The checks come from the MAIN checkout's TODO.md (append-only, so they persist); a
# line only a worktree's branch has is counted under onBranch, not staged. From inside a Claude
# Code session, --root must be that session's own project (D-27: no channel hands one project's
# text to another's session). The line grammar is core.parseTodoFile's and the id grammar
# core.planLeadIds' (cc-core.lua) -- KEEP IN SYNC; tests/fixtures/plan-lines.tsv holds both to it.
# Exit codes: 0 answered (no plan and no My List are answers), 2 refused (the reason is on stderr).
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH:-/usr/bin:/bin}"
# no git here may take an optional lock (index.lock) in a checkout a session is rebasing
export GIT_OPTIONAL_LOCKS=0

# shellcheck source=cc-lib.sh
. "$(dirname "$0")/cc-lib.sh" 2>/dev/null || . "$HOME/.claude/cc-lib.sh"

usage() {
  cat <<'EOF'
cc-pm.sh status [--json] [--root <abs folder>] [--stalled-days <n>]
cc-pm.sh next-id [<PREFIX>] [--root <abs folder>]

Where this project's plan stands.
  status   every user story's stage -- scoped, planned, in progress, to verify, verified -- from
           the TODO.md lines that lead with its id and from the checks Adam has checked off in
           Shepherd's My List; then the journeys, and what has drifted. A story's _(after US-012)_,
           _(parked: when ...)_ or _(dropped ...)_ note is read too; parked and dropped stories
           leave the counts. --json for the full record, milestones and the To verify lane included.
  next-id  the next unused id (US-013). Counts every id in the stories, the flows and TODO.md,
           so a deleted story's id is never handed out again. PREFIX defaults to the stories' own.
The plan is the main checkout's spec/product/user-stories.md, spec/product/flows.md and TODO.md,
wherever in the project you run this. Read-only. From inside a Claude Code session, --root may
only name that session's own project.
EOF
}

refuse() { echo "❌ cc-pm: $*" >&2; exit 2; }

# ---- the grammar (jq): ids, stories, flows, TODO lines -------------------------------------
# A jq mirror of core.parseTodoFile (the line, its box, the live-run marker, duplicates collapsed
# with their flags OR-ed) and of core.parseUserStories' reading of what a story bullet is.
PM_DEFS='
def trim: sub("^[ \\t\\r\\n\\f\\x0B]+"; "") | sub("[ \\t\\r\\n\\f\\x0B]+$"; "");
def flines: split("\n") | map(sub("\r$"; ""));
def IDRE: "[A-Z][A-Z0-9]{0,9}-[0-9]{1,6}";
def LEADRE: "^(?<ids>" + IDRE + "(?:[ \\t]*,[ \\t]*" + IDRE + ")*):(?:[ \\t]|$)";
# the ids a text LEADS with: "US-1, US-2: rest" -> ["US-1","US-2"]; an id named later is no link
def leadids: [capture(LEADRE) | .ids | scan(IDRE)];
# US-012 and US-12 are one id
def canon: capture("^(?<p>[A-Z][A-Z0-9]*)-0*(?<n>[0-9]+)$") | .p + "-" + .n;
def pfx: sub("-[0-9]+$"; "");
def idnum: sub("^.*-"; "") | tonumber;
def cut500: if utf8bytelength <= 500 then .
  else . as $s | first(range(500; 0; -1) | $s[0:.] | select(utf8bytelength <= 500)) end;

# The state notes of a story (2026-12-07), each a `_(...)_` in its line: `_(after US-012, F-01)_` waits on
# those ids; `_(dropped 2026-12-07: why)_` and `_(parked: when ...)_` take it out of the counts (the
# date and the text after the colon are optional). Anchored, so an edge-state note that merely
# starts with the word -- `_(dropped connection)_`, `_(after midnight)_` -- is no state.
def DATERE: "[0-9]{4}-[0-9]{2}-[0-9]{2}";
def notes: [match("_\\((.*?)\\)_"; "g") | .captures[0].string | trim];
def statenote($word): first(notes[] | capture("^" + $word + "(?:[ \\t]+(?<on>" + DATERE + "))?[ \\t]*(?::[ \\t]*(?<why>.*))?$")) // null;
def ordered_unique: reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end);
def afterids: [notes[] | capture("^[Aa]fter[ \\t]+(?<ids>" + IDRE + "(?:[ \\t]*,[ \\t]*" + IDRE + ")*)[ \\t]*$") | .ids | scan(IDRE)]
  | ordered_unique;

def parse_stories:
  reduce flines[] as $l ({area: "", fence: false, open: false, out: []};
    if .open and ($l | test("^(?:  |\\t)")) and ($l | test("^[ \\t\\r\\f\\x0B]*$") | not)
       and ($l | test("^ ? ? ?[-*] ") | not) and ($l | test("^##[ \\t]+") | not)
    then .out[(.out | length) - 1].text += " " + ($l | trim)
    elif ($l | test("^[ \\t]*(?:```|~~~)")) then .fence = (.fence | not) | .open = false
    elif .fence then .open = false
    elif ($l | test("^ ? ? ?[-*] ")) then
      .out += [{area: .area, text: ($l | sub("^ ? ? ?[-*] "; "") | trim)}] | .open = true
    elif ($l | test("^##[ \\t]+")) then .area = ($l | sub("^##[ \\t]+"; "") | trim) | .open = false
    else .open = false end)
  | .out
  | map(select(.text != ""))
  | map(. + {id: (.text | leadids | .[0] // null)})
  | map(.body = (if .id then (.text | sub(LEADRE; "") | trim) else .text end))
  | map(. + {after: (.text | afterids), dropped: (.text | statenote("[Dd]ropped")), parked: (.text | statenote("[Pp]arked"))});

# The milestone table of spec.md (2026-12-07, for /pm close): a table row whose first cell is M<n>
# (bold or not) is that milestone; its title is the next cell, its ids every id in the cells after
# the first. A later row with the same milestone id, and anything in a code fence, is skipped.
def parse_milestones:
  reduce flines[] as $l ({fence: false, seen: {}, out: []};
    if ($l | test("^[ \\t]*(?:```|~~~)")) then .fence = (.fence | not)
    elif .fence then .
    elif ($l | test("^[ \\t]*\\|")) then
      ($l | sub("^[ \\t]*\\|"; "") | sub("\\|[ \\t]*$"; "") | split("|") | map(trim)) as $cells
      | ($cells[0] | gsub("[*`]"; "") | trim | (capture("^(?<id>M[0-9]{1,3})(?![A-Za-z0-9-])") // null)) as $m
      | if $m == null or .seen[$m.id] then .
        else .seen[$m.id] = true
          | .out += [{id: $m.id, title: (($cells[1] // "") | gsub("[*`]"; "") | trim | cut500),
                      ids: ([$cells[1:][] | scan("(?<![A-Za-z0-9-])" + IDRE + "(?![A-Za-z0-9])")] | ordered_unique)}]
        end
    else . end)
  | .out;

# The stories that shipped BEFORE the plan was adopted, from `<!-- plan-baseline: US-001..US-140,
# US-150 -->` comments in the stories file: a set of canonical ids. Such a story with no checks
# reads "baseline", not "scoped" (which means not started). A range stays inside one prefix.
def baseline_set:
  [flines[] | capture("<!--[ \\t]*plan-baseline:(?<b>.*?)-->") | .b | split(",")[] | trim | select(. != "")
   | (capture("^(?<a>" + IDRE + ")[ \\t]*\\.\\.[ \\t]*(?<z>" + IDRE + ")$") // null) as $r
   | if $r then
       (if ($r.a | pfx) == ($r.z | pfx) and (($r.z | idnum) - ($r.a | idnum)) < 20000
        then range($r.a | idnum; ($r.z | idnum) + 1) as $n | ($r.a | pfx) + "-" + ($n | tostring) else empty end)
     elif test("^" + IDRE + "$") then canon else empty end]
  | map({key: ., value: true}) | from_entries;

def parse_flows:
  reduce flines[] as $l ({fence: false, cur: null, out: []};
    if ($l | test("^[ \\t]*(?:```|~~~)")) then .fence = (.fence | not)
    elif .fence then .
    elif ($l | test("^##[ \\t]+")) then
      (if .cur then .out += [.cur] else . end)
      | .cur = ($l | (capture("^##[ \\t]+(?<id>" + IDRE + ")(?<rest>(?:[ \\t:.–—-].*)?)$") // null)
                | if . then {id, title: (.rest | sub("^[ \\t:.–—-]+"; "") | trim), stories: []} else null end)
    elif .cur and ($l | test("^[ \\t]*(?:[-*][ \\t]+)?(?:\\*\\*)?stories(?:\\*\\*)?[ \\t]*:"; "i")) then
      .cur.stories += [$l | sub("^[^:]*:"; "") | scan("(?<![A-Za-z0-9-])" + IDRE + "(?![A-Za-z0-9])")]
    else . end)
  | (if .cur then .out += [.cur] else . end)
  | .out;

def parse_todo:
  reduce flines[] as $l ({order: [], by: {}};
    ($l | (capture("^[ \\t\\f\\x0B]*[-*+][ \\t\\f\\x0B]+\\[(?<m>[ xX~])\\][ \\t\\f\\x0B]+(?<t>.+)$") // null)) as $c
    | if $c == null then . else
        ($c.t | trim | cut500) as $t
        | if $t == "" then . else
            ($c.m == "x" or $c.m == "X") as $done
            | ($c.m == "~") as $wait
            | ($wait or ($t | ascii_downcase | (contains("(needs live run)") or contains("(live check)")))) as $live
            | if .by[$t] then
                .by[$t].done = (.by[$t].done or $done)
                | .by[$t].wait = (.by[$t].wait or $wait)
                | .by[$t].live = (.by[$t].live or $live)
              else .order += [$t] | .by[$t] = {done: $done, wait: $wait, live: $live} end
          end
      end)
  | . as $st
  | [range(0; $st.order | length) as $i
     | $st.order[$i] as $t
     | $st.by[$t]
     | {text: $t, n: $i, box: (if .done then "x" elif .wait then "~" else " " end), live: .live,
        rawids: ($t | leadids)}
     | .ids = (.rawids | map(canon))];
'

# ---- the join: stories x TODO lines x Adam's marks -> stages ---------------------------------
PM_STATUS='
def obj: if type == "object" then . else {} end;
def arr: if type == "array" then . else [] end;
def known($D; $FD): canon as $c | ($D[$c] == true or $FD[$c] == true);
def planpfx($P): pfx as $p | any($P[]; . == $p);
def todoidx: [arr[] | select(type == "object" and .src == "todo" and (.srcText | type) == "string")]
  | map({key: .srcText, value: .}) | from_entries;
def stage_of:
  if length == 0 then {stage: "scoped", sub: null}
  else map(.box != " " or .mark == "you" or .mark == "run") as $t
    | if ($t | any | not) then {stage: "planned", sub: null}
      elif ($t | all) then
        if (map(.mark == "you") | all) then {stage: "verified", sub: null}
        else {stage: "toverify",
              sub: (if any(.[]; .box == "~" and .mark != "you") then "live"
                    elif any(.[]; .mark == "run") then "run" else null end)} end
      else {stage: "progress", sub: null} end
  end;

($store[0] // null) as $S
| ($arch[0] // null) as $A
| ($storiesraw | parse_stories) as $all
| (reduce ($all[] | select(.id != null)) as $s ({seen: {}, uniq: [], dupes: []};
     ($s.id | canon) as $c
     | if .seen[$c] then .dupes += [$s.id] else .seen[$c] = true | .uniq += [$s] end)) as $U
| (if $planfile != "yes" then "none" elif ($U.uniq | length) == 0 then "no-ids" else "ok" end) as $plan
| (if $plan == "ok" then ($flowsraw | parse_flows) else [] end) as $flows0
| $U.seen as $D
| (if $plan == "ok" then ($storiesraw | baseline_set) else {} end) as $B
| ($flows0 | map({key: (.id | canon), value: true}) | from_entries) as $FD
| ([$U.uniq[].id, $flows0[].id] | map(pfx) | unique) as $P
| (if $plan == "ok" then ($todoraw | parse_todo) else [] end) as $rows0
# this project in My List: the tab that recorded this folder as its checkout
| (if $S == null then null else
     [($S.todoMeta | obj) | to_entries[] | select((.value | type) == "object" and .value.cwd == $root) | .key] as $keys
     | if ($keys | length) == 0 then null elif any($keys[]; . == $hint) then $hint else $keys[0] end
   end) as $key
| (if $mylist0 != "ok" then $mylist0 elif $key == null then "not-enrolled" else "ok" end) as $mylist
| (if $key != null then (($S.byProject | obj)[$key] | todoidx) else {} end) as $live
| (if $key != null and $A != null then (($A.byProject | obj)[$key] | todoidx) else {} end) as $old
| (if $key != null then ((($S.todoMeta | obj)[$key] | obj).seen | obj) else {} end) as $seen
| ($rows0 | map(. as $r
    | ($live[$r.text] // $old[$r.text] // null) as $it
    | $r + {
        mark: (if $it == null then (if $key != null and $seen[$r.text] == true then "gone" else "none" end)
               elif $it.done == true then (if (($it.doneBy // "") | tostring) == "" then "you" else "run" end)
               else "none" end),
        last: (if $it == null then null else ([$it.ts, $it.claimTs, $it.doneTs] | map(numbers) | max) end)})) as $rows
| ([$rows[] | select(.rawids | any(planpfx($P))) | .n] | min) as $firstN
| ($U.uniq | map(. as $s
    | ($s.id | canon) as $c
    | [$rows[] | select(.ids | any(. == $c))] as $r
    | ($r | stage_of | if .stage == "scoped" and $B[$c] == true then .stage = "baseline" else . end) as $st
    | ([$r[].last | numbers] | max) as $last
    | {id: $s.id, area: $s.area, text: $s.body, stage: $st.stage, sub: $st.sub, last: $last,
       stalled: ($st.stage == "progress" and $last != null and ($now - $last) >= ($stalledDays * 86400)),
       rows: [$r[] | {text, box, mark, live, last}],
       after: $s.after, dropped: $s.dropped, parked: $s.parked})) as $stories0
| ($flows0 | map(. as $f
    | ($f.id | canon) as $c
    | [$rows[] | select(.ids | any(. == $c))] as $r
    | ($r | stage_of) as $st
    | {id: $f.id, title: $f.title, stories: $f.stories,
       unknown: [$f.stories[] | select((canon as $x | $D[$x] == true) | not)],
       stage: $st.stage, sub: $st.sub, rows: [$r[] | {text, box, mark, live, last}]})) as $flows
# 2026-12-07: a story waits on the ids its _(after ...)_ note names until each is Verified (or shipped
# before the plan); an id no story or journey declares never is. Dropped beats parked beats waiting.
# A dropped or parked story leaves every count and the drift; a waiting one is never stalled.
| (([$flows[] | {key: (.id | canon), value: .stage}] + [$stories0[] | {key: (.id | canon), value: .stage}])
   | from_entries) as $stageOf
| ($stories0 | map(
    ([.after[] | select(canon as $x | ($stageOf[$x] // "") | (. == "verified" or . == "baseline") | not)]) as $w0
    | (if .stage == "verified" or .stage == "baseline" then [] else $w0 end) as $wait
    | (if .dropped != null then "dropped" elif .parked != null then "parked"
       elif ($wait | length) > 0 then "waiting" else "active" end) as $state
    | (if $state == "dropped" then .dropped elif $state == "parked" then .parked else null end) as $note
    | {id, area, text, stage, sub, last, stalled: ($state == "active" and .stalled), rows,
       state: $state, after, waitingOn: $wait,
       afterUnknown: [.after[] | select(known($D; $FD) | not)],
       stateNote: (if $note == null then "" else ($note.why // "" | cut500) end),
       stateDate: (if $note == null then null else $note.on end)})) as $stories
| [$stories[] | select(.state == "active" or .state == "waiting")] as $counted
| ($counted | map({key: (.id | canon), value: true}) | from_entries) as $LIVE
| ($stories | map(select(.state == "dropped") | {key: (.id | canon), value: true}) | from_entries) as $DROP
| ($stories | map({key: (.id | canon), value: .}) | from_entries) as $byId
| [$rows[] | select(.ids | any(. as $c | $LIVE[$c] == true or $FD[$c] == true))] as $linked
| ($rows | map({key: .text, value: true}) | from_entries) as $mainTexts
| {v: 1, root: $root, at: $now, plan: $plan, mylist: $mylist,
   stories: $stories, flows: $flows,
   counts: {
     stories: ($counted | length),
     baseline: ([$counted[] | select(.stage == "baseline")] | length),
     scoped: ([$counted[] | select(.stage == "scoped")] | length),
     planned: ([$counted[] | select(.stage == "planned")] | length),
     progress: ([$counted[] | select(.stage == "progress")] | length),
     toverify: ([$counted[] | select(.stage == "toverify")] | length),
     verified: ([$counted[] | select(.stage == "verified")] | length),
     stalled: ([$counted[] | select(.stalled)] | length),
     flows: ($flows | length),
     checks: ($linked | length),
     toClick: ([$linked[] | select(.box != " " and .mark != "you")] | length),
     waiting: ([$stories[] | select(.state == "waiting")] | length),
     parked: ([$stories[] | select(.state == "parked")] | length),
     dropped: ([$stories[] | select(.state == "dropped")] | length)},
   afterUnknown: [$stories[] | select(.state != "dropped") | . as $s | .afterUnknown[] | {id: ., story: $s.id}],
   milestones: (if $plan != "ok" then [] else [$specraw | parse_milestones[] | .ids as $ids
     | {id, title,
        stories: [$ids[] | canon as $x | select($D[$x] == true) | $byId[$x].id],
        flows: [$ids[] | select(canon as $x | $D[$x] != true and $FD[$x] == true)],
        unknown: [$ids[] | select(planpfx($P)) | select(known($D; $FD) | not)],
        short: [$ids[] | ($byId[canon] // null) | select(. != null)
                | select((.state == "active" or .state == "waiting") and .stage != "verified" and .stage != "baseline")
                | .id]}] end),
   # the To verify lane (2026-12-07, for /pm verify --walk): every line ticked in TODO.md ([x] or [~])
   # that My List does not hold as checked off by the user nor as cleared, in file order; a line
   # that serves only dropped stories is left out
   toVerify: [$rows[] | select(.box != " " and (.mark == "none" or .mark == "run"))
     | select((.ids | length) == 0 or ((.ids | all($DROP[.] == true)) | not))
     | {text, box, live, mark, ids: .rawids}],
   noId: (if $plan == "none" then [] else [$all[] | select(.id == null) | .text] end),
   unlinked: [$rows[] | select(.box == " " and $firstN != null and .n > $firstN
                               and ((.rawids | any(planpfx($P))) | not)) | .text],
   orphans: [$rows[] | . as $r | $r.rawids[] | select(planpfx($P)) | select(known($D; $FD) | not)
             | {id: ., text: $r.text}],
   dupes: $U.dupes,
   onBranch: (if $plan != "ok" then [] else
     [$branches[] | . as $b
      | ($b.todo | parse_todo | map(select(.rawids | any(planpfx($P))) | select($mainTexts[.text] != true))) as $extra
      | select(($extra | length) > 0)
      | {branch: $b.branch, root: $b.root, count: ($extra | length), ids: ([$extra[].rawids[]] | unique)}] end)}
'

# ---- the words version, from the record above -----------------------------------------------
PM_WORDS='
def stagename: {scoped: "Scoped", planned: "Planned", progress: "In progress", toverify: "To verify",
                verified: "Verified", baseline: "Shipped before plan", dropped: "Dropped", parked: "Parked"}[.] // .;
def subname: if . == "live" then " · needs live run" elif . == "run" then " · by run" else "" end;
def cut($n): if length > $n then .[0:$n - 1] + "…" else . end;
def pad($n): if length >= $n then . else . + (" " * ($n - length)) end;
if .plan == "none" then
  "No plan here yet: no spec/product/user-stories.md in \(.root).\nRun /pm init to scope it."
elif .plan == "no-ids" then
  "\(.root) has user stories but none carries an id (\(.noId | length) stories), so there is no plan to track.\nRun /pm init to adopt them."
else
  . as $d
  | ([.stories[] | {key: .id, value: (if .state == "dropped" or .state == "parked" then .state else .stage end)}]
     | from_entries) as $stageOf
  | [.stories[] | select(.state != "dropped" and .state != "parked")] as $counted
  | ["Plan: \(.root)",
     "\(.counts.stories) stories · \(.counts.verified) verified · \(.counts.toverify) to verify · \(.counts.progress) in progress · \(.counts.planned) planned · \(.counts.scoped) scoped"
       + (if .counts.baseline > 0 then " · \(.counts.baseline) shipped before the plan" else "" end)
       + (if .counts.stalled > 0 then " · \(.counts.stalled) stalled" else "" end)
       + (if (.counts.waiting // 0) > 0 then " · \(.counts.waiting) waiting" else "" end)
       + (if (.counts.parked // 0) > 0 then " · \(.counts.parked) parked" else "" end)
       + (if (.counts.dropped // 0) > 0 then " · \(.counts.dropped) dropped" else "" end),
     (if .mylist == "ok" then "My List: \(.counts.toClick) of \(.counts.checks) checks wait on your click"
      elif .mylist == "not-enrolled" then "My List: this project is not in My List, so nothing can read Verified (import its TODO.md there)"
      elif .mylist == "unreadable" then "My List: cc-worklist.json could not be read, so nothing reads Verified"
      else "My List: no cc-worklist.json (Shepherd has never run here), so nothing reads Verified" end),
     ""]
    + ([$counted[].area] | reduce .[] as $a ([]; if any(.[]; . == $a) then . else . + [$a] end)
       | map(. as $area
           | [(if $area == "" then "General" else $area end)]
             + [$counted[] | select(.area == $area)
                | "  \(.id | pad(8)) \((.stage | stagename) + (.sub | subname)
                     + (if .state == "waiting" then " · waiting on " + (.waitingOn | join(", ")) else "" end) | pad(28)) "
                  + "\([.rows[] | select(.box != " ")] | length)/\(.rows | length) ticked, \([.rows[] | select(.mark == "you")] | length) ✔"
                  + (if .stalled then "  (stalled \((($d.at - .last) / 86400) | floor)d)" else "" end)
                  + "  " + (.text | cut(70))]
             + [""])
       | add // [])
    + (if (.flows | length) > 0 then
         ["Journeys"]
         + [.flows[] | "  \(.id | pad(8)) \((.stage | stagename) + (.sub | subname) | pad(28)) \(.title | cut(50))  ["
              + ([.stories[] | . + " " + (($stageOf[.] // "unknown") | stagename)] | join(", ")) + "]"]
         + [""]
       else [] end)
    # 2026-12-07: parked stories are listed so one can be brought back (drop the note); dropped ones say why
    + ([.stories[] | select(.state == "parked")] as $p
       | if ($p | length) > 0 then ["Parked (out of next and the counts; remove the note to bring one back)"]
           + [$p[] | "  \(.id | pad(8)) \(if .stateNote != "" then .stateNote else "no condition given" end | cut(60))  \(.text | cut(50))"] + [""]
         else [] end)
    + ([.stories[] | select(.state == "dropped")] as $x
       | if ($x | length) > 0 then ["Dropped"]
           + [$x[] | "  \(.id | pad(8)) \([.stateDate, (if .stateNote != "" then .stateNote else null end)] | map(strings) | join(": ") | cut(70))"] + [""]
         else [] end)
    + (if ((.milestones // []) | length) > 0 then
         ["Milestones"]
         + [.milestones[] | . as $m
            | ([$m.stories[] | select(($stageOf[.] // "") != "dropped" and ($stageOf[.] // "") != "parked")]) as $in
            | "  \($m.id | pad(8)) \("\([$in[] | select($stageOf[.] == "verified" or $stageOf[.] == "baseline")] | length)/\($in | length) verified" | pad(16)) \($m.title | cut(50))"
              + (if ($m.short | length) > 0 then "  (short: " + ($m.short | join(", ")) + ")" else "" end)
              + (if ($m.unknown | length) > 0 then "  (unknown: " + ($m.unknown | join(", ")) + ")" else "" end)]
         + [""]
       else [] end)
    + [(.afterUnknown // [])[] | "\(.story) waits on \(.id), which no story declares"]
    + (if (.orphans | length) > 0 then ["Checks naming an id no story declares: " + ([.orphans[].id] | unique | join(", "))] else [] end)
    + (if (.dupes | length) > 0 then ["Ids declared by more than one story: " + (.dupes | unique | join(", "))] else [] end)
    + (if (.noId | length) > 0 then ["Stories with no id: \(.noId | length)"] else [] end)
    + (if (.unlinked | length) > 0 then ["Open TODO items with no story: \(.unlinked | length)"] else [] end)
    + [.onBranch[] | "\(.count) checks wait on branch \(.branch)"]
  | join("\n")
end
'

case "${1:-}" in
  -h|--help|help) usage; exit 0 ;;
  '') usage >&2; exit 2 ;;
esac
command -v jq >/dev/null 2>&1 || refuse "jq is required"

CMD="$1"; shift
case "$CMD" in
  status|next-id|lead-ids) ;;
  *) refuse "unknown command: $CMD (status or next-id -- see cc-pm.sh --help)" ;;
esac

if [ "$CMD" = "lead-ids" ]; then
  jq -R -r "$PM_DEFS"' leadids | if length == 0 then "-" else join(",") end'
  exit 0
fi

JSON="" ROOT_ARG="" PREFIX="" SD=""
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON=1; shift ;;
    --root)
      [ $# -ge 2 ] || refuse "--root needs a folder"
      ROOT_ARG="$2"; shift 2 ;;
    --stalled-days)
      [ $# -ge 2 ] || refuse "--stalled-days needs a number"
      SD="$2"; shift 2 ;;
    --*) refuse "unknown option: $1 (see cc-pm.sh --help)" ;;
    *)
      [ "$CMD" = "next-id" ] && [ -z "$PREFIX" ] || refuse "unexpected argument: $1 (see cc-pm.sh --help)"
      PREFIX="$1"; shift ;;
  esac
done

# ---- which project ----
if [ -n "$ROOT_ARG" ]; then
  case "$ROOT_ARG" in /*) ;; *) refuse "--root must be an absolute path" ;; esac
  [ -d "$ROOT_ARG" ] || refuse "--root is not a folder"
  PROOT="$(cc_repo_root "$ROOT_ARG")" || refuse "can't enter the --root folder"
  # D-27: a session reads its own project's plan, never another's through here
  if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
    MINE="$(cc_session_project "$CLAUDE_CODE_SESSION_ID" 2>/dev/null)"
    [ -n "$MINE" ] || MINE="$(cc_repo_root "$PWD" 2>/dev/null)"
    [ "$MINE" = "$PROOT" ] || refuse "a session reads only its own project's plan -- run it from that project, without --root"
  fi
else
  PROOT="$(cc_repo_root "$PWD")" || refuse "can't tell which project this is"
fi
[ -n "$PROOT" ] || refuse "can't tell which project this is"

SF="$PROOT/spec/product/user-stories.md"
FF="$PROOT/spec/product/flows.md"
TF="$PROOT/TODO.md"
SPF="$PROOT/spec/product/spec.md"
PLANFILE=no; [ -f "$SF" ] && PLANFILE=yes
[ -f "$SF" ] || SF=/dev/null
[ -f "$FF" ] || FF=/dev/null
[ -f "$TF" ] || TF=/dev/null
[ -f "$SPF" ] || SPF=/dev/null

# every worktree but the main checkout that has a TODO.md, as {branch, root, todo} records
branch_stream() {
  local wt="" br="" line n=0
  emit() {
    [ -n "$wt" ] || return 0
    local real; real="$(cd -- "$wt" 2>/dev/null && pwd -P)" || return 0
    [ "$real" != "$PROOT" ] && [ -f "$real/TODO.md" ] && [ "$n" -lt 30 ] || return 0
    n=$((n + 1))
    jq -n -c --arg branch "${br:-(detached)}" --arg root "$real" --rawfile todo "$real/TODO.md" \
      '{branch: $branch, root: $root, todo: $todo}' 2>/dev/null
  }
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "worktree "*) emit; wt="${line#worktree }"; br="" ;;
      "branch refs/heads/"*) br="${line#branch refs/heads/}" ;;
    esac
  done < <(git -C "$PROOT" worktree list --porcelain 2>/dev/null)
  emit
}

if [ "$CMD" = "next-id" ]; then
  if [ -n "$PREFIX" ]; then
    printf '%s' "$PREFIX" | grep -qE '^[A-Z][A-Z0-9]{0,9}$' || refuse "not an id prefix: '$PREFIX' (capitals and digits, like US or F)"
  fi
  jq -n -r --arg want "$PREFIX" \
    --rawfile storiesraw "$SF" --rawfile flowsraw "$FF" --rawfile todoraw "$TF" \
    --slurpfile branches <(branch_stream) \
    "$PM_DEFS"'
    ($storiesraw | parse_stories) as $st
    | ($flowsraw | parse_flows) as $fl
    | ([$st[] | .text | leadids[]] + [$fl[] | .id, .stories[]] + [$todoraw | parse_todo[] | .rawids[]]
       + [$branches[] | .todo | parse_todo[] | .rawids[]]) as $ids
    | (if $want != "" then $want else ([$st[] | select(.id != null) | .id | pfx] | .[0] // "US") end) as $p
    | [$ids[] | select(pfx == $p)] as $mine
    | (([$mine[] | idnum] | max // 0) + 1 | tostring) as $n
    | ([$mine[] | sub("^.*-"; "") | length] | max // (if $p == "F" then 2 else 3 end)) as $w
    | $p + "-" + (if ($w - ($n | length)) > 0 then ("0" * ($w - ($n | length))) else "" end) + $n' \
    || refuse "couldn't read the plan's files"
  exit 0
fi

# ---- status ----
NOW="${CC_PM_NOW:-$(cc_now)}"
case "$NOW" in ''|*[!0-9]*) NOW="$(cc_now)" ;; esac
[ -n "$SD" ] || SD="$(cc_config '.plan.stalledDays' '7')"
case "$SD" in ''|*[!0-9]*|0) SD=7 ;; esac

WLF="${CC_WORKLIST_FILE:-$HOME/.claude/cc-worklist.json}"
ARF="${CC_WORKLIST_ARCHIVE_FILE:-$HOME/.claude/cc-worklist-archive.json}"
ML=ok
if [ ! -f "$WLF" ]; then ML=no-store; WLF=/dev/null
elif ! jq -e 'type == "object"' "$WLF" >/dev/null 2>&1; then ML=unreadable; WLF=/dev/null
fi
# an archive that is missing or torn only costs the marks it held
if [ ! -f "$ARF" ] || ! jq -e 'type == "object"' "$ARF" >/dev/null 2>&1; then ARF=/dev/null; fi
HINT="$(printf '%s' "$PROOT" | LC_ALL=C sed 's/[^A-Za-z0-9]/-/g')"

OUT="$(jq -n -c --arg root "$PROOT" --arg hint "$HINT" --arg planfile "$PLANFILE" --arg mylist0 "$ML" \
  --argjson now "$NOW" --argjson stalledDays "$SD" \
  --rawfile storiesraw "$SF" --rawfile flowsraw "$FF" --rawfile todoraw "$TF" --rawfile specraw "$SPF" \
  --slurpfile store "$WLF" --slurpfile arch "$ARF" --slurpfile branches <(branch_stream) \
  "$PM_DEFS$PM_STATUS")" || refuse "couldn't read the plan's files"
[ -n "$OUT" ] || refuse "couldn't read the plan's files"

if [ -n "$JSON" ]; then
  printf '%s\n' "$OUT"
else
  printf '%s' "$OUT" | jq -r "$PM_WORDS"
fi
exit 0
