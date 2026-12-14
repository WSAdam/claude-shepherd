#!/usr/bin/env bash
#
# cc-speed.sh - how fast batch work lands, per project, before and after a date (2026-12-14, US-231).
#
#   cc-speed.sh [--split YYYY-MM-DD] [--days <n>] [--project <pattern>] [--all] [--json]
#
# Adam asked how to tell whether a workflow change (the parallel suite, same-code reuse, capture
# gates) actually made the work land faster. This reads only what Shepherd already records:
#
#   * batch units (~/.claude/cc-fleet/<id>.events.jsonl): build = tab opened -> its first merge
#     request; merge wait = the request that merged -> merged (so a Not yet's rework isn't counted
#     as waiting); tab opened -> merged. A unit belongs to the period its tab opened in.
#   * the ledger (~/.claude/cc-ledger/<day>.jsonl, written while ledger.enabled is on): how long
#     sessions waited on Adam, by kind (`waited`: question, approval, merge, batch), and who let each
#     merge through (`merge_answered`: grant or adam, recorded from 2026-12-14 on -- a period with none
#     says "not recorded", never 0).
#
# Periods: "before" is the --days (default 28) days before --split, "after" is --split to now; the
# split is local midnight and defaults to 7 days ago. Medians and p75 are nearest-rank. A worktree
# or subfolder session counts under its repo. It leads with an All projects total, then lists the
# projects with batch units (--all: every project); --project keeps the ones a shell pattern matches.
# Read-only; prints text, or the numbers with --json. Exit 2 on a bad option.

set -u

FLEET="${CC_FLEET_DIR:-$HOME/.claude/cc-fleet}"
LEDGER="${CC_LEDGER_DIR:-$HOME/.claude/cc-ledger}"
NOW="${CC_SPEED_NOW:-$(date +%s)}"   # test knob: the clock
SPLIT="" DAYS=28 PROJECT="*" JSON="" ALL=""

usage() { echo "usage: cc-speed.sh [--split YYYY-MM-DD] [--days <n>] [--project <pattern>] [--all] [--json]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --split) [ $# -ge 2 ] || usage; SPLIT="$2"; shift 2 ;;
    --days) [ $# -ge 2 ] || usage; DAYS="$2"; shift 2 ;;
    --project) [ $# -ge 2 ] || usage; PROJECT="$2"; shift 2 ;;
    --json) JSON=1; shift ;;
    --all) ALL=1; shift ;;
    -h|--help) sed -n '3,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) usage ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "❌ cc-speed.sh needs jq" >&2; exit 1; }
case "$DAYS" in ''|*[!0-9]*|0) echo "❌ --days takes a whole number of days" >&2; exit 2 ;; esac

# local midnight of a YYYY-MM-DD day (BSD date, then GNU); a date for an epoch, local or UTC
day_epoch() { date -j -f '%Y-%m-%d %H:%M:%S' "$1 00:00:00" +%s 2>/dev/null || date -d "$1 00:00:00" +%s 2>/dev/null; }
epoch_day() { date -r "$1" +%F 2>/dev/null || date -d "@$1" +%F 2>/dev/null; }
epoch_utc_day() { date -u -r "$1" +%F 2>/dev/null || date -u -d "@$1" +%F 2>/dev/null; }

[ -n "$SPLIT" ] || SPLIT="$(epoch_day $(( NOW - 7 * 86400 )))"
case "$SPLIT" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) echo "❌ --split takes a date, YYYY-MM-DD" >&2; exit 2 ;; esac
SPLIT_AT="$(day_epoch "$SPLIT")"
case "$SPLIT_AT" in ''|*[!0-9-]*) echo "❌ --split $SPLIT isn't a date" >&2; exit 2 ;; esac
[ "$(epoch_day "$SPLIT_AT")" = "$SPLIT" ] || { echo "❌ --split $SPLIT isn't a date" >&2; exit 2; }
FROM_AT=$(( SPLIT_AT - DAYS * 86400 ))
FIRST_FILE="$(epoch_utc_day $(( FROM_AT - 86400 )))"   # ledger files are UTC days

# One stream: a line per unit event, then a line per ledger wait or merge answer.
records() {
  local ev repo lf d
  for ev in "$FLEET"/*.events.jsonl; do
    [ -f "$ev" ] || continue
    repo="$(jq -r '.repo // empty' "${ev%.events.jsonl}.json" 2>/dev/null)"
    [ -n "$repo" ] || continue
    jq -c --arg p "${repo%/}" 'select(.event == "tab_opened" or .event == "merge_requested" or .event == "merged")
      | {k: "unit", p: ($p | split("/") | last), b: (.batch // ""), u: (.unit // ""), e: .event, at: (.at // 0)}' "$ev" 2>/dev/null
  done
  for lf in "$LEDGER"/*.jsonl; do
    [ -f "$lf" ] || continue
    d="${lf##*/}"; d="${d%.jsonl}"
    [[ "$d" < "$FIRST_FILE" ]] && continue
    jq -c 'select(.type == "waited" or .type == "merge_answered")
      | {k: .type, cwd: (.worktree // .cwd // ""), name: (.name // ""), src: (.source // ""), by: (.by // ""),
         s: (.seconds // 0), at: (.ts // 0)}' "$lf" 2>/dev/null
  done
}

# The repo a recorded folder belongs to, by git where the folder still exists: a session started in a
# repo's subfolder (`backend`) or a worktree counts under the repo (2026-12-14). A folder that's gone
# falls back to the path rule in the report (a .claude/worktrees/<slug> counts under its repo).
repo_of() {
  local d="$1" c
  [ -d "$d" ] || return 1
  c="$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  case "$c" in */.git) c="${c%/.git}" ;; *) return 1 ;; esac
  printf '%s' "${c##*/}"
}
RECS="$(records)"
ROOTS="$(printf '%s\n' "$RECS" | jq -r 'select(.k != "unit") | .cwd | select(. != "")' 2>/dev/null | sort -u \
  | while IFS= read -r d; do r="$(repo_of "$d")" && [ -n "$r" ] && jq -nc --arg d "$d" --arg r "$r" '{($d): $r}'; done \
  | jq -sc 'add // {}')"
[ -n "$ROOTS" ] || ROOTS='{}'

REPORT="$(printf '%s\n' "$RECS" | jq -sc --argjson from "$FROM_AT" --argjson split "$SPLIT_AT" --argjson now "$NOW" \
    --argjson days "$DAYS" --argjson roots "$ROOTS" --arg all "$ALL" '
  def med: sort | if length == 0 then null else .[((length + 1) / 2 | floor) - 1] end;
  def p75: sort | if length == 0 then null else .[((length * 3 / 4) | ceil) - 1] end;
  def r1: if . == null then null else (. * 10 | round) / 10 end;
  def r2: if . == null then null else (. * 100 | round) / 100 end;
  def per($at): if $at >= $split and $at <= $now then "after" elif $at >= $from and $at < $split then "before" else null end;
  def proj: if .cwd != "" then ($roots[.cwd] // (.cwd | sub("/\\.claude/worktrees/.*$"; "") | sub("/$"; "") | split("/") | last))
            else .name end;
  # one period of units ($u) and ledger records ($l); $answered: the ledger kept merge answers then
  def stats($u; $l; $answered; $d):
    {units: ($u | length), open: ($u | map(select(.merged == null)) | length),
     buildMin: ($u | map(select(.req1 != null) | (.req1 - .open) / 60) | med | r1),
     mergeWaitMin: ($u | map(select(.merged != null and .lastReq != null) | (.merged - .lastReq) / 60)
                    | {median: (med | r1), p75: (p75 | r1)}),
     totalMin: ($u | map(select(.merged != null) | (.merged - .open) / 60) | med | r1),
     merged: (if $answered then {grant: ($l | map(select(.k == "merge_answered" and .by == "grant")) | length),
                                 click: ($l | map(select(.k == "merge_answered" and .by == "adam")) | length)} else null end),
     waits: (reduce ("question", "approval", "merge", "batch") as $s ({};
              .[$s] = {n: ($l | map(select(.k == "waited" and .src == $s)) | length),
                       seconds: ($l | map(select(.k == "waited" and .src == $s) | .s) | add // 0)}))}
    | . + {waitHoursPerDay: (([.waits[].seconds] | add) / 3600 / $d | r2)};
  ((($now - $split) / 86400) | if . < 0.01 then 0.01 else . end) as $afterDays
  | (map(select(.k == "unit")) | group_by([.p, .b, .u]) | map(
        . as $g
        | ($g | map(select(.e == "merged") | .at) | max) as $m
        | ($g | map(select(.e == "merge_requested") | .at) | sort) as $reqs
        | { p: $g[0].p, open: ($g | map(select(.e == "tab_opened") | .at) | min), merged: $m, req1: $reqs[0],
            lastReq: (if $m == null then null else ([$reqs[] | select(. <= $m)] | last) end) })
      | map(select(.open != null) | . + {per: per(.open)}) | map(select(.per != null))) as $U
  | (map(select(.k != "unit")) | map(. + {p: proj, per: per(.at)}) | map(select(.per != null and .p != null and .p != ""))) as $L
  | {before: $days, after: $afterDays} as $D
  | (["before", "after"] | map({key: ., value: (. as $pe | $L | any(.k == "merge_answered" and .per == $pe))}) | from_entries) as $A
  | {v: 1, split: $split,
     periods: {before: {from: $from, to: $split, days: $days}, after: {from: $split, to: $now, days: ($afterDays | r1)}},
     all: (["before", "after"] | map(. as $pe | {key: $pe, value:
            stats($U | map(select(.per == $pe)); $L | map(select(.per == $pe)); $A[$pe]; $D[$pe])}) | from_entries),
     projects: ([$U[].p, $L[].p] | unique | map(. as $p | {project: $p} + (["before", "after"] | map(. as $pe | {key: $pe, value:
            stats($U | map(select(.p == $p and .per == $pe)); $L | map(select(.p == $p and .per == $pe)); $A[$pe]; $D[$pe])})
            | from_entries))
       # by default only the projects with batch units; --all lists every one
       | map(select($all != "" or (.before.units + .after.units) > 0)))}')" \
  || { echo "❌ couldn't read the records" >&2; exit 1; }

# --project: a shell pattern over the project names
KEEP="[]"
while IFS= read -r name; do
  [ -n "$name" ] || continue
  # shellcheck disable=SC2254
  case "$name" in $PROJECT) KEEP="$(printf '%s' "$KEEP" | jq -c --arg n "$name" '. + [$n]')" ;; esac
done <<EOF2
$(printf '%s' "$REPORT" | jq -r '.projects[].project')
EOF2
REPORT="$(printf '%s' "$REPORT" | jq -c --argjson keep "$KEEP" '.projects |= map(select(.project as $p | $keep | index($p)))')"

if [ -n "$JSON" ]; then printf '%s\n' "$REPORT"; exit 0; fi

BEFORE="$(epoch_day "$FROM_AT") → $(epoch_day $(( SPLIT_AT - 86400 ))) ($DAYS days)"
AFTER="$SPLIT → $(epoch_day "$NOW") ($(printf '%s' "$REPORT" | jq -r '.periods.after.days') days)"
printf '%s' "$REPORT" | jq -r --arg before "$BEFORE" --arg after "$AFTER" '
  def pad($n): tostring | . + ([range(0; ([$n - length, 0] | max))] | map(" ") | add // "");
  def mins: if . == null then "—" else "\(.) min" end;
  def w: if .n == 0 then "0" else "\(.n) · \((.seconds / 360 | round) / 10) h" end;
  def row($label; $b; $a): "  " + ($label | pad(40)) + ($b | pad(18)) + $a;
  def block:
    . as $p
    | "", ($p.project | pad(42)) + ("before" | pad(18)) + "after",
      row("batch units (still open)"; "\($p.before.units)" + (if $p.before.open > 0 then " (\($p.before.open))" else "" end);
                                       "\($p.after.units)" + (if $p.after.open > 0 then " (\($p.after.open))" else "" end)),
      row("build: tab → merge request, median"; $p.before.buildMin | mins; $p.after.buildMin | mins),
      row("merge wait: request → merged, median"; $p.before.mergeWaitMin.median | mins; $p.after.mergeWaitMin.median | mins),
      row("merge wait, p75"; $p.before.mergeWaitMin.p75 | mins; $p.after.mergeWaitMin.p75 | mins),
      row("tab → merged, median"; $p.before.totalMin | mins; $p.after.totalMin | mins),
      row("merged on your grant / by your click";
          (if $p.before.merged == null then "not recorded" else "\($p.before.merged.grant) / \($p.before.merged.click)" end);
          (if $p.after.merged == null then "not recorded" else "\($p.after.merged.grant) / \($p.after.merged.click)" end)),
      row("waits on you: questions"; $p.before.waits.question | w; $p.after.waits.question | w),
      row("waits on you: approvals"; $p.before.waits.approval | w; $p.after.waits.approval | w),
      row("waits on you: merge clicks"; $p.before.waits.merge | w; $p.after.waits.merge | w),
      row("waits on you: batch proposals"; $p.before.waits.batch | w; $p.after.waits.batch | w),
      row("waits on you, hours per day"; "\($p.before.waitHoursPerDay) h"; "\($p.after.waitHoursPerDay) h");
  "⏱ Speed report -- before: \($before) · after: \($after)",
  (if (.all.before.units + .all.after.units) == 0 and ([.all[].waits[].n] | add) == 0
   then "", "Nothing recorded in this window: no batch units and no waits in the ledger."
   else ({project: "All projects"} + .all | block), (.projects[] | block) end)'
