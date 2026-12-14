#!/usr/bin/env bash
#
# cc-speed.sh - how fast batch work lands, per project, before and after a date or week by week
# (2026-12-14, US-231 / US-232).
#
#   cc-speed.sh [--split YYYY-MM-DD [--days <n>] | --weeks <n>] [--project <pattern>] [--all] [--json]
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
# Periods: with --split (the default, 7 days ago), "before" is the --days (28) days before the date
# and "after" is the date to now; the split is local midnight. With --weeks <n> (1-26) they are the
# last n weeks, Monday 00:00 local to Monday, the current one to now -- the Speed tab's view.
# Medians and p75 are nearest-rank. A worktree or subfolder session counts under its repo. It leads
# with an All projects total, then lists the projects with batch units (--all: every project);
# --project keeps the ones a shell pattern matches. Each project carries its folder (`root`).
# Read-only; prints text, or the numbers with --json. Exit 2 on a bad option.

set -u

FLEET="${CC_FLEET_DIR:-$HOME/.claude/cc-fleet}"
LEDGER="${CC_LEDGER_DIR:-$HOME/.claude/cc-ledger}"
NOW="${CC_SPEED_NOW:-$(date +%s)}"   # test knob: the clock
SPLIT="" DAYS=28 WEEKS="" PROJECT="*" JSON="" ALL=""

usage() { echo "usage: cc-speed.sh [--split YYYY-MM-DD [--days <n>] | --weeks <n>] [--project <pattern>] [--all] [--json]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --split) [ $# -ge 2 ] || usage; SPLIT="$2"; shift 2 ;;
    --days) [ $# -ge 2 ] || usage; DAYS="$2"; shift 2 ;;
    --weeks) [ $# -ge 2 ] || usage; WEEKS="$2"; shift 2 ;;
    --project) [ $# -ge 2 ] || usage; PROJECT="$2"; shift 2 ;;
    --json) JSON=1; shift ;;
    --all) ALL=1; shift ;;
    -h|--help) sed -n '3,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) usage ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "❌ cc-speed.sh needs jq" >&2; exit 1; }
case "$DAYS" in ''|*[!0-9]*|0) echo "❌ --days takes a whole number of days" >&2; exit 2 ;; esac
if [ -n "$WEEKS" ]; then
  [ -z "$SPLIT" ] || { echo "❌ --weeks and --split are two different views: pick one" >&2; exit 2; }
  case "$WEEKS" in ''|*[!0-9]*) echo "❌ --weeks takes a number of weeks, 1-26" >&2; exit 2 ;; esac
  [ "$WEEKS" -ge 1 ] && [ "$WEEKS" -le 26 ] || { echo "❌ --weeks takes a number of weeks, 1-26" >&2; exit 2; }
fi

# local midnight of a YYYY-MM-DD day (BSD date, then GNU); a date for an epoch, local or UTC
day_epoch() { date -j -f '%Y-%m-%d %H:%M:%S' "$1 00:00:00" +%s 2>/dev/null || date -d "$1 00:00:00" +%s 2>/dev/null; }
epoch_day() { date -r "$1" +%F 2>/dev/null || date -d "@$1" +%F 2>/dev/null; }
epoch_utc_day() { date -u -r "$1" +%F 2>/dev/null || date -u -d "@$1" +%F 2>/dev/null; }
epoch_weekday() { date -r "$1" +%u 2>/dev/null || date -d "@$1" +%u 2>/dev/null; }   # 1 = Monday
# local midnight of the day `t` falls in, `n` days later (by noon, so a DST hour can't slip a day)
midnight_plus() { day_epoch "$(epoch_day $(( $(day_epoch "$(epoch_day "$1")") + 43200 + $2 * 86400 )))"; }

# The periods, oldest first: [{key, from, to, days}] -- `to` is exclusive, except the last one's (now).
if [ -n "$WEEKS" ]; then
  MODE=weeks
  WD="$(epoch_weekday "$NOW")"
  THIS_MON="$(midnight_plus "$NOW" $(( 1 - WD )))"
  PERIODS="[]"
  k=$(( WEEKS - 1 ))
  while [ "$k" -ge 0 ]; do
    s="$(midnight_plus "$THIS_MON" $(( -7 * k )))"
    if [ "$k" -eq 0 ]; then e="$NOW"; else e="$(midnight_plus "$THIS_MON" $(( -7 * (k - 1) )))"; fi
    PERIODS="$(printf '%s' "$PERIODS" | jq -c --arg key "$(epoch_day "$s")" --argjson s "$s" --argjson e "$e" \
      '. + [{key: $key, from: $s, to: $e, days: ((($e - $s) / 86400 * 10 | round) / 10)}]')"
    k=$(( k - 1 ))
  done
  FROM_AT="$(printf '%s' "$PERIODS" | jq '.[0].from')"
else
  MODE=split
  [ -n "$SPLIT" ] || SPLIT="$(epoch_day $(( NOW - 7 * 86400 )))"
  case "$SPLIT" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) echo "❌ --split takes a date, YYYY-MM-DD" >&2; exit 2 ;; esac
  SPLIT_AT="$(day_epoch "$SPLIT")"
  case "$SPLIT_AT" in ''|*[!0-9-]*) echo "❌ --split $SPLIT isn't a date" >&2; exit 2 ;; esac
  [ "$(epoch_day "$SPLIT_AT")" = "$SPLIT" ] || { echo "❌ --split $SPLIT isn't a date" >&2; exit 2; }
  FROM_AT=$(( SPLIT_AT - DAYS * 86400 ))
  PERIODS="$(jq -nc --argjson f "$FROM_AT" --argjson s "$SPLIT_AT" --argjson n "$NOW" --argjson d "$DAYS" \
    '[{key: "before", from: $f, to: $s, days: $d},
      {key: "after", from: $s, to: $n, days: ((($n - $s) / 86400) | if . < 0.01 then 0.01 else . end | (. * 10 | round) / 10)}]')"
fi
FIRST_FILE="$(epoch_utc_day $(( FROM_AT - 86400 )))"   # ledger files are UTC days

# One stream: a line per unit event, then a line per ledger wait or merge answer.
records() {
  local ev repo lf d
  for ev in "$FLEET"/*.events.jsonl; do
    [ -f "$ev" ] || continue
    repo="$(jq -r '.repo // empty' "${ev%.events.jsonl}.json" 2>/dev/null)"
    [ -n "$repo" ] || continue
    jq -c --arg r "${repo%/}" 'select(.event == "tab_opened" or .event == "merge_requested" or .event == "merged")
      | {k: "unit", p: ($r | split("/") | last), root: $r, b: (.batch // ""), u: (.unit // ""), e: .event, at: (.at // 0)}' "$ev" 2>/dev/null
  done
  for lf in "$LEDGER"/*.jsonl; do
    [ -f "$lf" ] || continue
    d="${lf##*/}"; d="${d%.jsonl}"
    [[ "$d" < "$FIRST_FILE" ]] && continue
    # a unit_timing is a landed unit's times, left by Shepherd before its batch's files are pruned
    jq -c 'if .type == "unit_timing" then
             {k: "unit_t", cwd: (.cwd // ""), name: (.name // ""), b: (.batch // ""), u: (.unit // ""),
              open: .opened, req1: .firstRequest, lastReq: .lastRequest, merged: .merged}
           elif .type == "waited" or .type == "merge_answered" then
             {k: .type, cwd: (.worktree // .cwd // ""), name: (.name // ""), src: (.source // ""), by: (.by // ""),
              s: (.seconds // 0), at: (.ts // 0)}
           else empty end' "$lf" 2>/dev/null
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
  printf '%s' "$c"
}
RECS="$(records)"
ROOTS="$(printf '%s\n' "$RECS" | jq -r 'select(.k != "unit") | .cwd | select(. != "")' 2>/dev/null | sort -u \
  | while IFS= read -r d; do r="$(repo_of "$d")" && [ -n "$r" ] && jq -nc --arg d "$d" --arg r "$r" '{($d): $r}'; done \
  | jq -sc 'add // {}')"
[ -n "$ROOTS" ] || ROOTS='{}'

REPORT="$(printf '%s\n' "$RECS" | jq -sc --argjson periods "$PERIODS" --argjson roots "$ROOTS" --arg all "$ALL" \
    --arg mode "$MODE" --argjson split "${SPLIT_AT:-null}" '
  def med: sort | if length == 0 then null else .[((length + 1) / 2 | floor) - 1] end;
  def p75: sort | if length == 0 then null else .[((length * 3 / 4) | ceil) - 1] end;
  def r1: if . == null then null else (. * 10 | round) / 10 end;
  def r2: if . == null then null else (. * 100 | round) / 100 end;
  ($periods | length) as $n
  # the period an instant falls in (its key), or null outside them all
  | def per($at): [range(0; $n) as $i | $periods[$i] | select($at >= .from and ($at < .to or ($i == $n - 1 and $at == .to))) | .key] | first;
  # a recorded folder -> its repo folder
  def rootOf: if .cwd != "" then ($roots[.cwd] // (.cwd | sub("/\\.claude/worktrees/.*$"; "") | sub("/$"; ""))) else null end;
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
    | . + {waitHoursPerDay: (([.waits[].seconds] | add) / 3600 / (if $d > 0 then $d else 0.01 end) | r2)};
  (map(select(.k == "unit")) | group_by([.p, .b, .u]) | map(
        . as $g
        | ($g | map(select(.e == "merged") | .at) | max) as $m
        | ($g | map(select(.e == "merge_requested") | .at) | sort) as $reqs
        | { p: $g[0].p, root: $g[0].root, b: $g[0].b, u: $g[0].u,
            open: ($g | map(select(.e == "tab_opened") | .at) | min), merged: $m, req1: $reqs[0],
            lastReq: (if $m == null then null else ([$reqs[] | select(. <= $m)] | last) end) })
      | map(select(.open != null))) as $U0
  # landed units of batches whose files are gone, from the ledger -- never one still in the batch files
  | ($U0 | map([.b, .u])) as $live
  | (map(select(.k == "unit_t" and (.open | type) == "number")) | unique_by([.b, .u])
      | map(. as $t | select(any($live[]; . == [$t.b, $t.u]) | not)
            | . + {root: rootOf} | . + {p: (if .root != null then (.root | split("/") | last) else .name end)})
      | map(select(.p != null and .p != ""))) as $T0
  | ($U0 + $T0 | map(. + {per: per(.open)}) | map(select(.per != null))) as $U
  | (map(select(.k == "waited" or .k == "merge_answered")) | map(. + {root: rootOf} | . + {p: (if .root != null then (.root | split("/") | last) else .name end), per: per(.at)})
      | map(select(.per != null and .p != null and .p != ""))) as $L
  | [$periods[].key] as $keys
  | ($periods | map({key: .key, value: .days}) | from_entries) as $D
  | ($keys | map({key: ., value: (. as $pe | $L | any(.k == "merge_answered" and .per == $pe))}) | from_entries) as $A
  | {v: 1, mode: $mode, order: $keys,
     periods: ($periods | map({key: .key, value: {from, to, days}}) | from_entries),
     all: ($keys | map(. as $pe | {key: $pe, value:
            stats($U | map(select(.per == $pe)); $L | map(select(.per == $pe)); $A[$pe]; $D[$pe])}) | from_entries),
     projects: ([$U[].p, $L[].p] | unique | map(. as $p
            | {project: $p, root: ([$U[] | select(.p == $p) | .root] + [$L[] | select(.p == $p) | .root] | map(select(. != null)) | first)}
            + ($keys | map(. as $pe | {key: $pe, value:
                stats($U | map(select(.p == $p and .per == $pe)); $L | map(select(.p == $p and .per == $pe)); $A[$pe]; $D[$pe])})
              | from_entries))
       # by default only the projects with batch units; --all lists every one
       | map(. as $row | select($all != "" or ([$keys[] as $k | $row[$k].units] | add) > 0)))}
  | if $mode == "split" then . + {split: $split} else . end')" \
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

if [ "$MODE" = split ]; then
  HEAD="before: $(epoch_day "$FROM_AT") → $(epoch_day $(( SPLIT_AT - 86400 ))) ($DAYS days) · after: $SPLIT → $(epoch_day "$NOW") ($(printf '%s' "$REPORT" | jq -r '.periods.after.days') days)"
  COLW=18
else
  HEAD="the last $WEEKS weeks, Monday to Monday, from $(epoch_day "$FROM_AT") (this week runs to now)"
  COLW=11
fi
printf '%s' "$REPORT" | jq -r --arg head "$HEAD" --argjson w "$COLW" '
  def pad($n): tostring | . + ([range(0; ([$n - length, 0] | max))] | map(" ") | add // "");
  def mins: if . == null then "—" else "\(.) min" end;
  def w: if .n == 0 then "0" else "\(.n) · \((.seconds / 360 | round) / 10) h" end;
  .mode as $mode | .order as $keys
  | def colname($k): if $mode == "split" then $k else ($k | .[5:]) end;
  def row($label; f): "  " + ($label | pad(40)) + ([$keys[] as $k | (.[$k] | f) | pad($w)] | join(""));
  def merged: if . == null then (if $mode == "split" then "not recorded" else "—" end) else "\(.grant) / \(.click)" end;
  def block:
    "", (.project | pad(42)) + ([$keys[] | colname(.) | pad($w)] | join("")),
    row("batch units (still open)"; "\(.units)" + (if .open > 0 then " (\(.open))" else "" end)),
    row("build: tab → merge request, median"; .buildMin | mins),
    row("merge wait: request → merged, median"; .mergeWaitMin.median | mins),
    row("merge wait, p75"; .mergeWaitMin.p75 | mins),
    row("tab → merged, median"; .totalMin | mins),
    row("merged on your grant / by your click"; .merged | merged),
    row("waits on you: questions"; .waits.question | w),
    row("waits on you: approvals"; .waits.approval | w),
    row("waits on you: merge clicks"; .waits.merge | w),
    row("waits on you: batch proposals"; .waits.batch | w),
    row("waits on you, hours per day"; "\(.waitHoursPerDay) h");
  "⏱ Speed report -- \($head)",
  (if ([.all[].units] | add) == 0 and ([.all[].waits[].n] | add) == 0
   then "", "Nothing recorded in this window: no batch units and no waits in the ledger."
   else ({project: "All projects"} + .all | block), (.projects[] | block) end)'
