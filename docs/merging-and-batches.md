# Merging and batches

[← README](../README.md) · [Fleet](fleet.md) · [Approvals and policies](approvals-and-policies.md)

Shepherd is built for parallel work: **one unit of work = one branch = one worktree = one Claude
session.** This page covers how a unit starts, how it asks to merge, how Shepherd checks and lands
it, and how one Claude session can drive a whole batch of units with one approval from you. The
full working rules the sessions follow are in [methodology/CLAUDE.md](../methodology/CLAUDE.md).

## Worktree tabs

By default each unit is its own **Claude tab in the repo's one VS Code window**. The tab starts in
the main checkout and calls `EnterWorktree`, which creates `.claude/worktrees/<slug>` and fences
the session off from main. A unit that needs its own dev server or browser gets a sibling worktree
(`../<repo>-<slug>`) in its own VS Code window instead. Shepherd's
[worktree fence](approvals-and-policies.md#worktree-fence) keeps each session out of the others'
worktrees, whichever kind it started in.

On the grid, the main checkout and every worktree fold into **one project card** (see
[Fleet → Project cards and Instances](fleet.md#project-cards-and-instances)).

### New worktree tab

**＋ New worktree tab** (in the Instances header, or right-click a card → **New worktree tab…**):
pick a type (feat / fix / ui / docs), a name and, optionally, what it should do. Shepherd checks the
name against the repo's branches and worktrees, brings the repo's own window to the front, and
opens a **new Claude tab** there through the Claude extension's URI, with a prompt already typed
in: *EnterWorktree with that name, rename the branch to `<type>/<name>`, then the task*. Nothing is
sent: read or edit the prompt and press Return.

If the repo has no window open, its folder is opened first. If its window isn't in front when the
tab would open, nothing opens. **Open** on an idle `.claude/worktrees/` worktree in Instances works
the same way: a new tab in the repo's window whose prompt re-enters that worktree. A sibling
worktree still opens in its own window. VS Code and Cursor only.

## Ready to merge

A worktree tab that has finished its unit (suite green, everything committed) asks for a merge
instead of merging on its own. It leaves its worktree (`ExitWorktree`), then from the main checkout
runs this **in the background** and ends its turn:

```bash
~/.claude/cc-merge.sh request --worktree <its path> --summary "…" --tests "…"
```

Claude Code wakes it when you answer. (Asking from inside a tab's worktree works too where nothing
fences it, but Claude Code's worktree guard can refuse to run the script there, so fenced tabs ask
from outside and step back in to rebase.) A unit that says it's done but never asks is
[reminded once per commit](approvals-and-policies.md#finished-units-get-a-merge-reminder).

### The card

The card says *⇡ ready to merge fix/x → main* and reads **Needs you**, with a red dot and a pulsing
red ring. It leads its project card, and you get one alert (plus an OS banner if approval banners
are on).

**A card that says Needs you always has something to press, and only then.** A card ranks as
needing you when a live counterpart will actually receive your answer *and* the card offers
something that changes the outcome. Anything else is a **Heads-up** instead: on the card,
dismissible, with one line saying why, but never red, never pulsing and never ranked above a
session that is working. Heads-ups include:

- a merge request whose `cc-merge.sh` has gone,
- a question whose session exited,
- a batch unit's merge while [the checker](#the-checker-a-read-only-review-of-every-merge-request)
  reviews it (on a pass it merges on your grant unless [grant grading](#grant-grading-a-risky-merge-waits-for-your-click)
  holds it, and it turns red on a fail),
- a merged unit whose post-merge gate went red (main is red, and its worktree is already gone),
- a connection blip the session is still retrying (the only one that reads **Retrying**),
- an error you stopped yourself, or one on a session that has exited.

A merge request Shepherd is still checking (its test gate running or queued) is neither: the card
reads **Working**, with the working dot, and ranks with the working sessions. Nothing on it is
yours to press yet; it turns red on its own the moment the checks finish.

A unit that came back **blocked** stays Needs you. The affordance isn't the Dismiss button, it's
the stalled tab and the branch, and a blocked unit going quiet is how parallel work gets silently
lost.

A request whose branch is already in its base reads **already merged** as a heads-up, with
**Dismiss**. That happens when the branch was fast-forwarded outside Shepherd, by a batch driver or
by hand. Shepherd reads the base's own reflog for "merge <branch>: …" after the request was made,
so a rebased branch counts too. Dismiss re-checks git before it clears the request, and the
unit's waiting `cc-merge.sh request` then exits as withdrawn.

Shepherd checks the request with **its own git** first: the worktree is one of the repo's, on the
requested branch, clean and ahead of main, and its changes add **no conflict markers**. Otherwise it
says what's wrong.

A conflict marker is a line the unit's diff adds that starts with seven `<` or seven `>` and a
space, or is exactly seven `=`. That's what a rebase conflict "resolved" with its markers still in
leaves behind. Only added lines count, so a marker-like line the unit never touched can't hold its
merge. Whitespace problems don't count either (no `git diff --check`). A Markdown heading
underlined with exactly seven `=` looks the same as a marker, so write that heading with `#`.
`cc-merge.sh request` refuses such a unit on the spot and names the files.

### The review

The detail panel (or **Review** in the Instances view) shows the session's summary, the tests it
reports, how far ahead of main it is and whether main moved on, the commits, the changed files,
and **Full diff**.

#### After a Not yet: only what changed since

When you answer **Not yet** and the unit asks again, the review leads with **only what changed
since your Not yet**: *Since your Not yet (abc1234 → def5678): 2 files changed*, and that diff
right under the summary. `cc-merge.sh` remembers the commit you said Not yet to
(`~/.claude/cc-merge/<key>.notyet`), and Shepherd diffs it against the unit's head now. If the unit
rebased in between, the old commit isn't in its history any more, so the delta keeps to the files
the branch itself changes, and says so (main's own edits to those files can still show). If the unit
asked again on the very same commit, the line says nothing changed. **Full diff** is still one
click away and opens at the bottom of the review; click it again to close it.

Both diffs run as background `git` tasks and arrive numbered, so a long diff never freezes the
panel. The review reads up to 200 KB of diff and draws up to 3000 lines; a file past that says how
many lines it left out.

#### Seen marks

Each file in either diff has a **seen** box. Tick it and the file folds to its header, so a long
review can be worked through. The mark is tied to the file's content at the head: if the unit
changes that file again, its next review draws it again and says *changed since you marked it
seen*. A mark set in the delta holds in the full diff, and the other way round. The marks are kept
per unit, across Not yets, in Shepherd's own `~/.claude/cc-merge/<key>.review.json`, and are
dropped when the unit merges (or its session ends).

#### Line notes

Click any line of a diff to write a note on it: the box opens under the line, **Enter** adds the
note, **Esc** cancels. Notes show under their lines and are listed at the top of the review, each
with ✕ to remove it, and **Not yet** shows how many it will carry. **Not yet** sends them with your
typed note as **one** message, through the same decision file as always (no new path, no
keystrokes). The unit reads:

```
NOT YET: Nearly there.
src/app.lua:11 (removed line) -- why did this check go?
src/app.lua:12 -- rename the helper
src/util.lua:30 -- this can be nil
```

Your typed note comes first, then one `path:line -- note` line per note, in file and line order.
The line is the file's line at the head the review showed; a note on a removed line uses the old
file's number and says *(removed line)*. Up to 60 notes, 500 characters each, and 4000 characters
for the whole message; past that, whole lines are left off and the last line says how many. Once
sent, the notes are cleared; the seen marks stay for the unit's next ask.

### Merge gates: Shepherd runs the tests itself

Everything else in the review is checked with Shepherd's own git; the test line is the session's
word. List the project's suite under `merge.gates` and Shepherd runs it: in the unit's worktree,
through your login shell, once per request per commit (a new commit in the worktree re-runs it).

```json
"merge": { "gates": [
  { "match": { "project": "*my-repo*" }, "command": "make lint && make test", "timeoutSeconds": 900 }
] }
```

- While it runs, the card says *checking* and **Merge** is refused. A gate still waiting for its
  repo's lane says it is *queued behind another run in this repo* instead. The card's merge line
  and the review both name which of the two it is, and a queued gate holds the merge just the same.
  Either way the card's status reads **Working**.
- A green run says **how many tests its output shows**: *passed (Shepherd ran it) — 412 tests seen*.
  Shepherd reads the pass summaries of the runners it knows: this repo's own per-file
  `N run, M failed` totals, `node --test`, vitest, jest, busted, `deno test`, pytest, `cargo test`
  and a plain TAP plan. When a summary says zero, or the gate printed nothing at all, the line ends
  *green, but no tests seen*, in the warning colour. A runner it can't read gets *couldn't tell how
  many tests ran*, never zero. This is a report: the merge, your button and a batch unit's grant
  don't read it.
- A red or timed-out run blocks the merge: your button **and** a batch unit's merge on your grant.
  The review leads with the **failing lines** of the suite's own output (`FAIL`, `not ok`, an
  `N run, M failed` summary), names the full log's path, and keeps the last lines underneath as
  context. The session's test line stays, relabelled *advisory*.
- **One gate runs per repo at a time**, pre- and post-merge sharing the lane, even when the units
  sit in different worktrees; gates in different repos run at the same time. A project's suite
  usually isn't safe to run twice in one checkout, and two concurrent runs kill each other and both
  report a failure about a tree that is green.
- A suite that **couldn't run at all** (its own concurrency lock, a missing command, a worktree
  that has gone) is told apart from one that failed. It still holds the merge, because nothing was
  proven, but the review says plainly that the suite never started instead of claiming the tests
  failed, and Shepherd retries it a minute and a half later.
- After the merge the **same suite runs once in the main checkout**, but only for a request whose
  own pre-merge gate ran in this Shepherd session. Turning `merge.gates` on never gates merges that
  already happened. If main is red, the unit's tab stays open and the card says so.
- `match` takes project / group / key globs (first entry wins, an
  absent field is a wildcard; `project` is the session's project key). With no `gates` listed,
  nothing runs.

#### A repo can declare its own gate

A repo can name its merge gate in an executable `.worktree-check` at its root: the script that
must be green before anything merges. Turn on `"merge": { "repoGate": true }` (it is off by
default) and a request that no `merge.gates` entry matches runs that script as its gate, through
the same queue and lane as above. A matching `merge.gates` entry always wins.

- Shepherd runs the **base branch's** copy. It reads `refs/heads/<base>:.worktree-check` with its
  own git, never the worktree's file, so a unit can't rewrite its own gate. The copy runs from a
  scratch file with the unit's worktree as the working directory (the main checkout for the
  post-merge run, which reads the base again: after the merge the unit's version is main's gate).
- A shell script (`#!/bin/sh`, `bash`, `zsh`, or none) sees `$0` as the checkout's own
  `.worktree-check`, so `cd "$(dirname "$0")"` lands in the checkout. Another interpreter
  (`#!/usr/bin/env node`) runs the scratch copy by path.
- No `.worktree-check` on the base means no gate, as before. A symlinked one, or one over 64KB,
  counts as a gate that couldn't run: it holds the merge and the review says why.
- The review labels it **repo-declared gate** and names the copy it ran (*main's .worktree-check*).
- A diff that edits `.worktree-check` gets a warning line in the review, whether or not the repo
  gate ran. It's a hint like the claim check below, and it blocks nothing.

#### Count the unit's own test run instead (a capture gate)

A repo whose suite is too slow to run a second time can take the unit's own run instead
(2026-12-11). An entry with `capture` in place of `command` runs nothing:

```json
"merge": { "gates": [
  { "match": { "project": "*ChargebackSentinel*" }, "capture": "deno task test" }
] }
```

- When the unit's session runs a command containing `deno task test` and it succeeds, Shepherd's
  own hook (`cc-status.sh`, on PostToolUse) records the command, the last 4,000 characters of its
  output, the worktree, the commit, whether anything was uncommitted or untracked, and the code it
  ran on (its tree, uncommitted changes included). It keeps the session's last 8 such commands.
- Only a command that **runs** it counts: `deno task test` at the start of a command (after `cd …
  &&`, a pipe, `;` or `NAME=value` settings is fine), never inside quotes. So a merge request whose
  `--tests "deno task test: 8291 passed"` mentions it, an `echo` or a commit message is no run, and
  it never takes the real run's place (2026-12-14).
- The unit's newest run in its own worktree counts as the gate's pass when the commit the review
  describes holds exactly the code that run tested, whether it was committed before or after the
  run, and only when the output's own summary shows tests passing and none failing. The review
  says *passed (the unit's own run, captured by Shepherd's hook)*, with the count.
- With no such run yet there is no gate: **Merge** works as always, and a batch's grant waits for
  your click, as it would without a gate. Nothing runs after the merge either.
- The summary line has to reach the command's output. A run whose output went only to a file
  (`> out.txt` with nothing printed) shows no tests and doesn't count. An output longer than Claude
  Code keeps (30,000 characters) is fine: its summary is read from the full copy Claude Code saves.

#### A merge train: units ready together are tested once

Merging one unit at a time costs each later unit a rebase and a full suite run of its own, one after
another (a review of a five-unit batch on 2026-12-14 found 30 of its 47 minutes there). When two or
more units of a repo are approved and ready to merge at the same moment -- on a batch grant or by
your clicks -- and the repo has a test command (a `merge.gates` entry's `command` or `capture`), they
form a **train** (at most 5, in the order they were approved):

- Shepherd stacks them on the base in its own scratch worktree (`~/.claude/cc-scratch/train-…`, made
  with `git worktree add`, with the repo's `.worktreeinclude` files such as `.env` copied in), each
  unit's commits on top of the one before, and runs the test command **once** on that combined code,
  in the background and in the repo's one gate lane. It removes the worktree with `git worktree
  remove`, never `rm -rf`.
- Green: the units are released in order, each told `MERGE APPROVED (train-tested)` -- rebase and
  fast-forward, with no suite run of its own. Once the last one lands, Shepherd compares the base with
  the code the train tested, and runs the test command on the base when they differ.
- A unit whose changes conflict with the ones ahead of it leaves the train and merges on its own after
  it. A red train, or one whose run couldn't start, breaks up: its units merge one at a time as before,
  and none of them joins another train.
- `"merge": { "train": { "enabled": false } }` turns trains off; `merge.train.timeoutSeconds` caps the
  run (default: the gate's own timeout, else 1800).

#### The red-first proof: do the new tests fail without the fix?

A green gate proves the suite passes **with** the unit's change. It doesn't prove the unit's new
tests would have caught the bug **without** it. Give a gate entry a `redFirstCommand` and Shepherd
checks that too, once the pre-merge gate has passed:

```json
{ "match": { "project": "*my-repo*" }, "command": "make lint && make test",
  "redFirstCommand": "bash tests/run.sh {files}" }
```

- Shepherd lists the unit's changed test files with its own git (`git diff --name-only
  --diff-filter=AMR <base>...<branch>`, with no cap). It makes a **detached scratch worktree at the
  merge-base** in `~/.claude/cc-scratch/`, never under `.claude/worktrees/`. It checks the changed
  test paths out onto it from the unit's commit (fixtures and helpers too; the rest of the unit's
  files stay behind), runs the command there, and removes the worktree.
- `{files}` becomes the changed files that are tests themselves (`*.test.*`, `*_test.*`,
  `test_*`, `*.spec.*` and the like, outside `fixtures/` and `support/` folders), shell-quoted.
  Without `{files}` the command runs as written. With no `redFirstCommand`, nothing runs.
- It runs in the repo's one gate lane, after the gate, so it never runs beside another suite, and
  it uses the gate's `timeoutSeconds`.
- **Proved red** means every changed test file printed a failing line of its own: `FAIL - name`,
  `not ok`, jest's `FAIL <file>`, go's `--- FAIL:`, deno's `... FAILED`, `node --test`'s `✖ name`,
  Vitest's `× name` or Playwright's `✘ … › name`. A failing line belongs
  to the file it names; otherwise to the file named by the last header above it (`== <path> ==`,
  jest's `PASS <file>`); otherwise, when only one file ran, to that file.
- Failures that **already happen on the base branch** don't count. The changed files that also
  exist there run on its tip too, once per base commit. A failing line that also fails there
  (durations and line numbers aside) is counted as old. If that run couldn't run, every failure
  counts and the review says so.
- A run that **couldn't run** (the suite's lock, a missing command, a scratch worktree git wouldn't
  make, a timeout) never counts as red. A refusal is read only from its token at the **start of a
  line** in a log where no test failed (`CC_TEST_SUITE_LOCKED`, `CC_GATE_CANNOT_RUN: …`): a test
  that prints the token mid-line, as this repo's `core.test.lua` does, is still a test, and its
  red run reads red. The same rule decides the gate's own *failed* vs *couldn't run*.
- The review shows it under the checker line: *proved red*, *not red* with the files that had no
  new failure, or *couldn't run*, with the new failing lines and how many already fail on main.
  It's a hint like the claim check: **Merge** and a batch unit's merge on your grant never wait for
  it or read it.
- A scratch worktree a timed-out run leaves behind is removed in the background, and one a crash
  leaves behind is removed when Shepherd next starts. The Instances view never lists one.

**This repo's own suites** take file arguments through `tests/run.sh`: `bash tests/run.sh
tests/core.test.lua tests/merge.test.sh` runs just those files, each under a `== <path> ==` header,
by extension (`.lua` with `lua` and a temp `HOME`, `.sh` with `bash`, `.js` with `node`, `.ts` with
`node --test`). A file that crashes before it prints a `FAIL` line gets one naming it, so a test that
calls a function the fix adds still reads as red. Its red-first command is
`bash tests/run.sh {files}`.

#### Gate blame: which failures were already on main?

A red gate says the suite failed. It doesn't say whose failures they are: a unit cut from a main
that was already red used to take the blame for main's breakage as well as its own. So when a
pre-merge gate **fails** and its log names at least one failing test, Shepherd runs the **same gate
at the merge-base** and the review splits the failing lines in two: *already failing on main* and
*new in this branch*. Nothing to configure: every `merge.gates` entry (and a repo-declared gate) gets it.

- The run uses a **detached scratch worktree at the merge-base** in `~/.claude/cc-scratch/`, made
  and removed the way the red-first proof's are, with nothing of the unit's checked out onto it. A
  repo-declared gate runs the merge-base's own `.worktree-check` there.
- It is **cached per repo, merge-base and command**: units cut from the same main share one run,
  and a new commit on the same merge-base reuses it.
- It runs in the repo's one gate lane, with the gate's `timeoutSeconds`, and **behind every run
  that judges a merge**: a gate waiting for the lane starts first, even one queued after it. Once
  it has started, a gate asked for meanwhile waits for it like any run in the lane. It never runs
  beside another suite.
- A failing line is matched by its words and the `== <suite> ==` header it sits under, with
  durations, line numbers, the checkout's own path and `mktemp` names ignored. Each line on main
  accounts for one line in the branch, so a test failing twice where main fails it once counts once
  on each side.
- A run on main that **couldn't run or timed out counts on neither side**: the review says so and
  splits nothing. If main fails without naming a failing test (its lint, say), the review says it
  couldn't tell. A gate that names no failing test, a timed-out gate, and a passed or couldn't-run
  gate get no run at all.
- It is **information only**. A red gate stays red even when every failure is main's: **Merge**
  stays refused, and a batch unit's merge on your grant never goes through on it. Fix main (or
  rebase onto a fixed main) and the gate runs again.

#### Is main still green? A check after each merge

Gates run when a unit asks to merge, on the unit's branch. A main-green check answers for main
itself, once each merge Shepherd saw lands (`cc-merge.sh done` with `--result merged`):

- **The post-merge gate counts.** When the merge's own post-merge gate ran (the same suite, in the
  main checkout, before the unit's tab closes), its result is main's verdict. Main isn't tested
  twice for one merge.
- **Otherwise one check runs.** With no post-merge gate for that merge (it had no pre-merge gate in
  this Shepherd run, for example), one check of main is queued, through everything below.
- **Once per merge.** The merged commit is kept on the repo's record, so a reload asks nothing
  again, and a merge done over an hour ago (a request left on disk) is never checked late.
- **Off switch:** `merge.mainGreenAfterMerge` (default `true`).

Until 2026-11-19 a **⏰ Routines** routine started the check on a schedule; routines were removed
that day.

- **What runs:** the `merge.gates` entry a session in the repo's main checkout would get (matched on
  its project key, then its path), or main's own `.worktree-check` with `merge.repoGate` on. No gate
  means no check, and the console says so.
- **Where:** in the repo's **main checkout**, through the repo's one gate lane. Like gate blame, it
  waits behind every gate that judges a merge, and one check per repo runs at a time.
- **On main's commit only:** before the gate starts, the run checks that the main checkout is on
  `branch` (default `main`) with no uncommitted tracked changes, then prints the sha it tests. A
  checkout on another branch or with uncommitted edits is **couldn't run**, not red.
- **Red:** one banner (plus an ntfy push when `escalation.push` is on), an **⚠ main is red** flag on
  every card of that repo, with the failing lines (or the log's last lines) in its tooltip, and an
  entry in the [coach](automation.md#the-coach)'s log. Red again on a later run is no new banner.
- **Green:** the next green run clears the flag.
- **Never red by accident:** a run that couldn't run (a busy suite, a dirty checkout, another
  branch) or timed out changes nothing: the flag stays as it was.
- **Kept:** each repo's last verdict is in `~/.claude/cc-main-green.json`, so a reload keeps the flag
  without a second banner.

### The claim check: a hint, never a gate

The gate proves the suite is green; it doesn't prove what the session *wrote* is true. The review
reads the summary and the tests line against the changed files it already has (no extra git call).
A summary that says tests or fixtures were **added** should come with at least one test path among
the added or changed files: for example a `tests/`, `test/`, `__tests__/`, `fixtures/`, `testdata/`,
`e2e/` or `isolate/` folder, or a `*.test.*` / `*_test.*` / `*-test.*` / `test_*` / `*.spec.*` /
`*_spec.*` / `FooTest.*` file. A rename counts by where it ends up; a deletion doesn't.

It answers one of three ways: *ok* with the paths, *flagged* with the sentence it read and the file
count, or *couldn't tell* when no such claim was made, the diff isn't in yet, or the file list was
cut at 200. It reads English with a small, conservative matcher (a verb of adding next to
"test"/"fixture"; a negated clause is skipped; "tests green" is the gate's business, not a claim).
So it **warns in the review and holds nothing**: Merge stays clickable, and a batch unit's
delegated merge goes through with a flag up.

### The checker: a read-only review of every merge request

The gate proves the suite is green, and the claim check reads the summary. The checker reads the
**code**. With `verify.onMerge` on, every merge request gets a background review in two steps:

1. **Red flags, no model.** Shepherd scans the diff itself and lists what it finds:
   - conflict markers the diff adds;
   - a test file the diff deletes, or lines it removes from a test that stays (a test file that
     only gains lines is normal);
   - a new `.only`, `.skip`, `xit`, `fdescribe`, `@Disabled`, `ignore: true` and the like in a test;
   - a test **loosened** rather than deleted (2026-12-07): a catch, `except` or `rescue` in a test
     that throws the error away; a snapshot changed or deleted with no change to its own test; a
     timeout or retry count raised, or a coverage floor or threshold relaxed, in a test, CI or
     config file (the review shows old -> new); CI told to skip or carry on (`[skip ci]`,
     `continue-on-error: true`, `allow_failure: true`) or a hook skipped (`--no-verify`); a lint or
     type check switched off (`@ts-ignore`, `@ts-expect-error`, `eslint-disable`, `deno-lint-ignore`,
     `# type: ignore`, `# noqa`, `# pylint: disable`, `-- luacheck: ignore`, `# shellcheck disable`,
     `//nolint`, `rubocop:disable`, `istanbul ignore`, `c8 ignore`, `pragma: no cover`) -- never in
     Markdown;
   - stubs in code: `not implemented`, `todo!()`, a `TODO`/`FIXME` comment (never in Markdown).

   The flags show in the review straight away, and still show if the model never answers. The
   same scan, minus the markers and trimmed tests, runs earlier too: a turn that claims done over
   such a diff is [sent back before it asks to merge](approvals-and-policies.md#done-is-checked-against-the-diff).
2. **A read-only review.** A headless `claude -p` runs in the unit's worktree with the flags in
   hand. It uses Sonnet with no hooks, no MCP servers and no saved session, and it can only read:
   Read, Grep, Glob and read-only git (`diff`, `log`, `show`, `blame` and so on). Anything else is
   refused, not asked. It answers **pass** or **fail** with a one-line summary and its findings
   (file, line, severity). The session's own summary goes into its prompt as data it is told not to
   follow.

What happens next depends on the verdict:

- **Pass:** a batch unit's merge goes through on your grant, unless
  [grant grading](#grant-grading-a-risky-merge-waits-for-your-click) holds it.
- **Fail:** a batch unit's merge **waits for your click**. The card says *the checker failed it, so
  it waits for your click*, it reads **Needs you**, and you get one alert.
- **Couldn't run** (no answer, a timeout, the turn or budget cap): nothing was proven either way,
  so the checker tries once more a minute later. If it fails to run a second time, the merge waits
  for your click. The reason names claude's exit code (*claude gave no answer (exit 143)*), and
  the record in `~/.claude/cc-merge/<session>.checker.json` keeps the code and the last 2000 bytes
  of what the run printed (`kept`), so a run that said nothing can still be diagnosed.
- **A Hammerspoon reload mid-run** is not one of those two tries: the run it cut starts again at
  once, as the same attempt.
- **Your own Merge click never looks at it.** A unit the checker failed still merges when you say
  so.

While the review runs, a batch unit's card says *the checker is reviewing it before it merges on
your grant*. That's a heads-up, not **Needs you**: nothing is waiting on you yet.

#### Story checks: does the diff deliver what the branch ticked?

In a project on [the project plan](project-plan.md), a story's acceptance checks are the `TODO.md`
lines that lead with its id (`- [ ] US-012: …`). When the branch under review **adds or ticks** such
lines, the checker gets them along with the stories they name. It compares the checkout's own
`TODO.md` with the main checkout's, so a `TODO.md` the project gitignores counts too. The stories
come from the branch's copy of `spec/product/user-stories.md`, else main's.

For each check, the review says whether the diff **delivers** it (*delivered*, *partly*, *not
delivered*), whether **a test would fail without it** (*has a test* / *no test would fail without
it*), and where (a `file:line`, or what's missing). A check the model didn't answer reads *not
reported*.

- **It's a report.** It never changes the verdict, never holds a merge, and never marks anything
  verified. Only your own click in My List verifies a check.
- **It stays within the run's budget.** At most 12 checks and 6 stories go in, each cut short; the
  review counts the rest (*…and 3 more story checks the checker wasn't given*). `verify.maxBudgetUsd`
  is unchanged.
- The ids follow the plan's grammar (`US-012`, `US-12` and `US-012, US-013:` all work). A line whose
  id prefix no story uses (`BUG-7:`) is no story check.

There's one review per request per commit: a new commit in the worktree gets a new review, and the
verdict is kept in `~/.claude/cc-merge/<key>.checker.json`, so a reload doesn't run it again.
**Only one review runs per repo at a time**, first asked, first reviewed. Reviews in different
repos run side by side, and they never share a lane with the test gate.

**🔎 Verify** in the detail panel runs the same review for any session, whenever you like:

- A session with a merge request is reviewed on its request's commit, so a pass counts for that
  merge.
- Any other session is reviewed on its checkout against where it left `main` (or `master`),
  uncommitted work included. Untracked files are listed for the model to read, since `git diff`
  doesn't show them.

The verdict shows under the buttons, and you get a toast when it's in.

```json
"verify": { "onMerge": true, "maxBudgetUsd": 1, "timeoutSeconds": 600 }
```

`onMerge` is off unless set; a fresh install ships it on. `maxBudgetUsd` caps each run's spend
(default $1), and `timeoutSeconds` caps how long it may take (default 600). Verify works whatever
`onMerge` says.

### Requirement ids and the merge receipt

**Requirement ids.** Until 2026-10-27 a session in a git repo had a **Requirements** tab in its
detail panel, which listed the repo's requirements and added one: a title (what must be true) and,
optionally, a source (who asked, where). The [Compare tab](fleet.md#compare-tab) took its place;
nothing mints new ids now, and the receipt below still reads the ones already in the store. Shepherd
minted the id: `REQ-001`, `REQ-002` and so on, counted per repo, so
the main checkout and every worktree share one list. An id is never reused. The list lives in
`~/.claude/cc-reqs.json`, keyed by the repo's main checkout, and Shepherd is its only writer:

- it reads the file, writes the new list to a temp file, reads the file again, and moves the temp
  file into place only if nothing changed in between (otherwise it mints again on top of the newer
  file);
- an add made on a list that has changed since the tab loaded it is refused, so a double click
  never mints two ids;
- a file that isn't valid JSON is never written over. The tab says so, and nothing is minted until
  it's fixed.

**The receipt.** Every merge review ends with a receipt: what was asked, and what proves it's done.

| Line | What it shows |
|---|---|
| Source | The batch and unit, for a batch unit; the REQ ids the request names, each with its title (an id this repo never minted is marked so); else the session's first prompt |
| Asked | The requester's words: the driver's brief for a batch unit, else the session's first prompt |
| Tests changed | The unit's changed test files by layer: core (Lua suites), ui (`ui.test.lua`, real-browser tests), bash, node, fixtures, other. A deleted test isn't counted |
| Evidence | The test gate, the [red-first proof](#the-red-first-proof-do-the-new-tests-fail-without-the-fix) and [the checker](#the-checker-a-read-only-review-of-every-merge-request), each in a word |
| Known issues | What the unit says it knowingly leaves, or *none stated* |

A REQ id is found wherever the request names it: its summary, its test claim, or the requester's
words (`REQ-7` reads as `REQ-007`; `req-7` and `xREQ-7` don't count). Known issues come from an
optional flag:

```bash
~/.claude/cc-merge.sh request --worktree <its path> --summary "Implements REQ-004 …" \
  --tests "make test: green" --known-issues "The tab can't edit a requirement yet"
```

A request made before the flag existed still loads, and reads *none stated*. **The receipt is
display only**: readiness, the card line, **Needs you** and a batch's delegated merge never read it.

### Merge, Not yet

**Merge** tells the waiting session to go:

1. rebase on main (conflicts are settled by the tests: both sides' tests must pass, or it stops and
   reports *blocked*),
2. run the suite,
3. `ExitWorktree`, then `git merge --ff-only` in the main checkout,
4. run the suite on main,
5. `cc-merge.sh done --result merged`, which confirms the branch is in main and removes the
   worktree and the branch, never forced. Before it removes anything it also checks main: the main
   checkout is on main, its **tracked** files are clean (untracked files like `TODO.md` or scratch
   notes never count), no conflict markers came in with the merge, and the stash has no entries
   newer than the request. If one fails it refuses, says how to fix it (restore stashes by hash,
   never a bare pop), and leaves the worktree and the branch alone. The unit fixes it and runs
   `done` again, or reports *blocked* if it isn't the unit's to fix.

Merges in one repo run **one at a time, in the order you clicked**. The rest show
*queued (next in line)* and start on their own. **Not yet** sends your note back, with any
[line notes](#line-notes) you wrote on the diff, and the unit stays in its worktree.

### Your Merge click carries the merge

In auto mode, Claude Code's classifier refuses a fast-forward of main ("Merge Without Review")
unless something it trusts vouches for it. Your click alone doesn't reach it as approval, since
`cc-merge.sh`'s "MERGE APPROVED" is just a script's output. So after your click, Shepherd's
approval hook answers **allow** for exactly the unit's own merge in step 3. It allows
`git merge --ff-only <its branch>` in the repo's main checkout, or the
`git -C <main> merge --ff-only <its branch>` and `cd <main> && git merge --ff-only <its branch>`
forms, with nothing else in the command. Its merge request has to be approved for that branch in
that repo, and the allow ends when the request is marked merged or blocked. It doesn't depend on
the fence or the gate (an armed gate doesn't ask you a second time), and the audit ledger records
it as `outcome: "allow"`, `by: "merge"`. A folder written with a variable, `~` or quotes can't be
checked and is left to Claude Code.

### A unit's own tab closes itself

Once `done` reports the merge, Shepherd checks with its own git that the merged commit is in main
and the worktree is gone. It runs `done`'s checks on main again too: on main, tracked files clean,
no stash entries newer than the request, and no conflict markers in the merge. The merge's range
starts at main's reflog entry for the branch (`merge <branch>: Fast-forward`), so a later commit
can't hide markers the merge brought in, and one that removes them clears them. A request made
before this check existed carries no stash count and skips that one check. A merge verified once
stays verified, so a later change in main isn't blamed on a unit whose tab is only waiting for its
last turn to end. Then Shepherd waits for that turn to end. Then, **only for a tab it
opened for that job** (a batch unit's, or one started with **New worktree tab** or resumed from
Instances), it has the tab bridge close it: a batch unit's tab by the tag the bridge gave it, any
other by its name, on a single match.

A main chat that did a unit itself in a worktree stays open: its finished request is cleared and a
toast says *✓ Merged … — its chat stays open*.

If it can't close the tab (no bridge in that window, a tab name shared by two tabs, a terminal
session) or git disagrees, the card says *merged — close its tab yourself* and why. It offers
**Dismiss** (clear it from the card), and **Close tab** (try again now) only where a press could
actually close it: never while a post-merge gate runs or queues, while main is red, for a merge
Shepherd couldn't verify, or when the tab can never be identified again. A *blocked* unit's card
has Dismiss too. `"merge": { "closeTab": false }` leaves every tab open.

### No keystrokes

The request and your answer are files in `~/.claude/cc-merge/`, and the answer is bound to the
request it's for. `"merge": { "enabled": false }` makes Shepherd ignore requests.

## Claude drives a batch

Ask a Claude session to run several units in parallel and it can drive the whole loop, with **one
approval from you per batch**:

1. It writes the batch (a `title`, `units` each with a `type` / `slug` / `task` and optionally
   [`blockedBy`](#a-batch-unit-that-waits-blockedby), `mergeWhenGreen` if it asks to merge
   them when green, and the [issue list](#coverage-index-a-batch-says-what-it-covers) it was built
   from, if any) and runs
   `~/.claude/cc-fleet.sh propose --file <batch.json>` in the background. If that command stops
   before you answer (a background time limit kills it), the answer isn't lost: the driver collects
   it later with `cc-fleet.sh propose --resume <id>`. Shepherd makes sure it does: if your answer is
   still uncollected 30 seconds after you give it, the driver gets a mailbox message with that command.
2. Its card says *⇉ proposes 3 units in <repo>* and reads **Needs you** (red dot, pulsing ring, one
   alert). Its detail panel shows the
   batch: every unit and its task, and a **"Claude may merge these when green"** checkbox set to
   what it asked for. Untick it to keep merges for yourself. **Approve batch** or **Deny** (with a
   note).
3. On approval it runs `cc-fleet.sh tab --batch <id> --unit <name>` per unit. Shepherd opens an
   empty Claude tab in the repo's window, works out which new session is that tab (one tab opening
   per repo at a time), and hands back its name and the unit's message. First it tells that
   window's tab bridge to tag the new tab as the unit's; the tab never gets a name, so the tag is
   how Shepherd closes it after the merge. A window still running a bridge too old to tag it is
   refused up front with *Developer: Reload Window there, then ask again*, and a tag the bridge
   refuses raises a toast at once instead of surfacing at merge time. A bridge that can tag but is
   older than 0.6.0 forgets the tag at the first tab switch: the tab still opens, but `tab` prints
   a ⚠️ line for the driver and you get one toast, both saying to reload that window. `tab` waits
   up to 240 seconds, longer than Shepherd's own limit for opening a tab and finding its session
   (225); if a wait does run out and the tab opens after all, running the same command again
   prints the answer it missed. The driver sends the message
   with **SendMessage**: the tab starts working with no Enter pressed, under its own permissions,
   and the driver is notified when the unit goes idle. While the batch runs, the driver's card reads
   **Driving N units** in the working colour and stays ahead of its units (anything that needs you
   still leads).
4. Each unit finishes with the ready-to-merge flow above. With merge permission, Shepherd approves a
   unit's merge on the batch's grant **only** for that unit's own session on its own branch, once
   its own git check passes (and, with `verify.onMerge` on, once
   [the checker](#the-checker-a-read-only-review-of-every-merge-request) passes it), one merge per
   repo at a time. A risky change, or one with no gate pass on record, waits for your Merge
   anyway ([grant grading](#grant-grading-a-risky-merge-waits-for-your-click)). Without the
   permission, units wait for your Merge.
   Tabs close after their merges as usual.
5. **Stop batch** (on the driver's card) or `cc-fleet.sh stop --batch <id>` ends it at once: no more tabs, no
   more merges on its grant. A batch also **ends itself** once every unit has merged, blocked or
   ended (or its repo is gone). Shepherd records each unit's outcome from its merge request, says
   *batch finished: … (2 merged)* once, and the panel leaves the driver's card. A unit whose
   session is gone (no card, and its process has exited) with no merge or blocked result
   **ends** once it has stayed gone for 10 minutes (`core.BATCH_UNIT_END_GRACE`), so a `/clear` or
   a respawn that comes back in time isn't counted. A unit that does come back, even later, is
   working again; a unit waiting on an ended one is blocked (*blocked by an ended unit*).
6. While it runs, the batch review groups the units **by outcome**: *✅ 2 merged — alpha, delta*,
   *⛔ 1 blocked — beta*, *⏏ 1 ended — zeta*, *⏳ 1 working — gamma*, *· 1 not opened — eps*. Each
   unit's row leads with its result. `cc-fleet.sh status --batch <id>` prints the same grouping as
   JSON: `counts`, `outcomes` (the slugs in each bucket), a per-unit `units` list (branch, outcome,
   result, session) and your `grant` as Shepherd recorded it. A unit with its session and no result
   is *working* (its note says when its session is gone and it may still end); one with no session
   yet is *unopened*; *merged-dirty* counts as merged.
7. The driver follows its units with **`cc-fleet.sh wait --batch <id>`**, run in the background, and
   re-runs it after each wake (see [The batch relay](#the-batch-relay-what-the-driver-hears)).

Your approval lives in Shepherd (`~/.claude/cc-fleet/<id>.state.json`), never in the proposal's
own file. `"fleet": { "enabled": false }` makes Shepherd ignore proposals. A batch stopped (or
denied) more than a week ago is pruned, every file of it: Shepherd does it in its tick, and
`cc-fleet.sh propose` does it before writing a new proposal.

### Grant grading: a risky merge waits for your click

Your one approval covers the routine merges. A unit's merge on the grant still **waits for your
Merge click** when its diff:

- touches **hook wiring**: `settings-hooks.json`, `install.sh`, `uninstall.sh` or `SHIPPED`;
- **deletes** a tracked file (a rename doesn't count; renaming a risky file does);
- touches **session instructions** (any `CLAUDE.md`, or `methodology/`), the **decision log**
  (`DECISIONS.md`) or the **shipped defaults** (`defaults/`);
- touches **CI config** (`.github/`, `.gitlab-ci.yml`, `.circleci/` and the like, and the repo's own
  [`.worktree-check`](#a-repo-can-declare-its-own-gate)), **deploy config** (`wrangler.toml`,
  `wrangler.json`, `wrangler.jsonc`, `netlify.toml`, `vercel.json` or `fly.toml`, in any folder), **migrations**
  (a `migrations/`, `migration/` or `migrate/` folder at any depth), **lockfiles** (`deno.lock`, `package-lock.json`,
  `Cargo.lock` and the like) or **Claude settings** (`.claude/settings*`);
- or the checker reported a **high-severity finding**, even on a pass.

The question is read from the diff's **full** file list, Shepherd's own `git diff` with no cut,
so a risky file can't hide past the 200 files the review lists.

Otherwise the merge goes through on the grant only on **evidence Shepherd holds itself**: its own
gate run passed on that commit, and with `verify.onMerge` on, the checker passed it. A repo with no
gate (no `merge.gates` entry, and no [repo-declared gate](#a-repo-can-declare-its-own-gate),
which counts only while `merge.repoGate` is on) has no pass to show, so its units wait for your
click too.

A merge that waits reads **Needs you**, and its card and the review say why, for example
*touches hook wiring: settings-hooks.json; deletes tracked files: tests/old.test.lua, so it waits
for your click*. **Your own Merge click is never graded.**

`merge.grantWaitsFor` lists the categories that count: `hookWiring`, `deletedFiles`,
`instructions`, `decisions`, `defaults`, `ci`, `deploy`, `migrations`, `lockfiles`, `claudeSettings`
and `checkerHigh`. Unset means all of them, and a fresh install ships them all. `[]` turns the
categories off, but the evidence rule above still applies. A list written before `deploy` existed
(2026-10-20) leaves it off until you add it.

```json
"merge": { "grantWaitsFor": ["hookWiring", "deletedFiles", "instructions", "decisions", "defaults",
                             "ci", "deploy", "migrations", "lockfiles", "claudeSettings", "checkerHigh"] }
```

### Coverage index: a batch says what it covers

A batch built from an issue list (a bug sweep, a review's findings, a backlog) carries that list,
so nothing on it is dropped without a word. Each unit names the issues it covers, and the batch
triages the ones it won't build:

```json
{ "title": "Bug sweep", "mergeWhenGreen": true,
  "issues": [ { "id": "BUG-1", "title": "Paste drops the last line" },
              { "id": "BUG-2", "title": "The toast covers Approve" },
              { "id": "REQ-3", "title": "Export the ledger as CSV" } ],
  "triage": [ { "id": "REQ-3", "as": "later", "note": "Needs Adam's call on the columns" } ],
  "units": [ { "type": "fix", "slug": "paste", "task": "...", "covers": ["BUG-1"] },
             { "type": "fix", "slug": "toast", "task": "...", "covers": ["BUG-2"] } ] }
```

- `issues`: 1–200 entries, each an `id` (letters, digits and `# . _ : / -`, up to 60) and a
  `title`. Ids are unique.
- `triage`: one entry per issue it won't build, `as` one of `dup`, `wontfix`, `later` or
  `covered-elsewhere`, and a `note` saying why (required).
- A unit's `covers` must name issues on the list, and so must every triage entry;
  `cc-fleet.sh propose` refuses the batch otherwise, naming the id.
- **Every issue covered by a unit or triaged.** A batch that leaves one uncovered is refused
  before you see it: `propose` prints each uncovered id and title, and the driver fixes the file
  and proposes again. A covered batch goes out with its list, and `propose` says what accounts
  for it (*📋 Coverage: 3 issues: 2 covered by units, 1 triaged.*).
- **In the batch review** a line says the same (*✓ all 3 issues accounted for: 2 covered by
  units, 1 triaged*). If a proposal ever reaches you with an issue uncovered (its file edited by
  hand), the review lists those issues, the card reads *⇉ proposes 2 units in repo · 1 issue
  uncovered*, and **Approve batch** is disabled. Deny still works.
- **Approve re-checks the file on disk**, never what the panel drew: an issue left uncovered
  there refuses the click with a toast naming it, and nothing is granted.

All of it is optional. A batch with no issue list works as before, and its `covers` stay
free-form.

### Brief pre-flight: risky asks flagged before you approve

The batch review shows each brief cut to 300 characters, and a brief can run to 4000. So before
you approve, Shepherd scans every unit's **whole** brief for asks worth a second look:

| Flag | Raised by, for example |
|---|---|
| force push | `git push --force` / `-f` / `--force-with-lease`, "force-push the branch" |
| push to main | `git push origin main`, "push to master", `HEAD:main` (not "the main checkout") |
| deletes or skips tests | `.skip(`, `.only`, `xit(`, `@skip`, "delete the failing test", "comment out the assertion" |
| rm -rf | `rm -rf`, `rm -fr`, `rm -r -f` (not plain `rm -r`) |
| touches secrets | `.env` (not `process.env`), `*.pem`, `credentials.json`, `id_rsa`, a private key |
| CI or deploy files | `.github/workflows`, `.gitlab-ci.yml`, `deploy.sh`, "the deploy script", GitHub Actions |

It reads negation the way the [claim check](#the-claim-check-a-hint-never-a-gate) does. A word
like *never*, *don't*, *no* or *avoid* turns the rest of its sentence off, so *NEVER: git push,
rm -rf, reset --hard* raises nothing, until *but*, *then*, *instead* or *except* turns it back on
(*Never touch main, then force push* is flagged). A negation later in the same clause counts too
(*rm -rf is never OK*), and a line ending in a negated *Never:* covers the list right under it.

Two more flags need the whole batch:

- **Two units citing one file** (*cc-core.lua is cited by alpha, beta*): a likely conflict. Files
  every unit touches by convention don't count (`TODO.md`, `CHANGELOG.md`, `README.md`,
  `CLAUDE.md`, `DECISIONS.md`, `tests/run.sh`, the transcript vocabulary), and neither do paths
  outside the repo (`~/…`), globs, a file a brief says not to touch, or a file named only in a
  sentence every brief says word for word (the merge steps, say, naming `cc-merge.sh`).
- **More than one unit changing hook wiring** (`settings-hooks.json`, `install.sh`,
  `uninstall.sh`): a batch takes at most one.

While the batch is proposed, the review shows one line (*⚑ Pre-flight: 3 flags — 1 in the brief
of alpha, 2 across the batch (advisory: Approve isn't held)*, or *✓ Pre-flight: no risky phrasing
in the briefs.*) and a row per flag that quotes the words that raised it. The card adds
*· ⚑ 3 pre-flight flags*. `cc-fleet.sh propose` prints the same in one line beside the coverage
line, and `cc-fleet.sh preflight --file <batch.json> [--json]` checks a batch file without
proposing it.

**Advisory only.** No flag refuses a proposal or disables **Approve batch**: it's a keyword scan,
and the call is yours. The panel's scan (`core.briefScan`) and the script's jq are held to one
table of cases, `tests/fixtures/brief-flags.tsv`.

### The batch relay: what the driver hears

A driver used to piece together what its units had done from idle notices, the units' messages and
`cc-fleet.sh status` polls. Shepherd now tells it, from one stream. Every tick, after it has decided
which cards need you, it turns each unit's live state into **events**, each told once:

| Event | When |
|---|---|
| `tab_opened` | the unit's tab is open and Shepherd knows its session |
| `asked` | the unit asked a question (held on its card, or in its tab's picker) |
| `turn_finished` | one of the unit's turns ended |
| `merge_requested` | it asked to merge (again, for a new commit) |
| `gate_red` | its test gate failed or timed out, or the base is red after its merge |
| `checker_fail` | [the checker](#the-checker-a-read-only-review-of-every-merge-request) failed it |
| `merged` / `blocked` | Shepherd recorded its outcome (a blocked unit's note comes with it) |
| `session_ended` | its session is gone: no card, and its process has exited |
| `ended` | its session has stayed gone 10 minutes with no merge or blocked result: the batch counts it as ended |

They're appended, numbered, to `~/.claude/cc-fleet/<id>.events.jsonl`. A unit is followed by its
session id, or by its process when a `/clear` gave it a new one. The file is Shepherd's memory, so a
reload never tells an event twice. A stopped batch keeps relaying for 10 minutes, long enough for the
last merge to land.

One question is one `asked` event, however often its card publishes it: a question is known by its
own words, so a hold that times out to the tab's picker (after `ask.waitSeconds`) is the same
question, before and after a reload. Once it has been answered, the same words asked again are a
new question.

`cc-fleet.sh wait --batch <id> [--after N] [--wait-max S]` prints the events after number `N`
(all of them without `--after`), one line each, and the command to wait for the next ones:

```
#4 alpha merge_requested: asked to merge feat/alpha at abc1234
#5 beta asked: Keep the old name?
Next: ~/.claude/cc-fleet.sh wait --batch b17592… --after 5   (in the background again)
```

It exits **0** with events, **4** when `--wait-max` seconds pass with none (no limit by default),
**5** once the batch has stopped and nothing is left, and **6** when Shepherd isn't running. Events
already relayed are printed before a 5 or a 6. Only the session that proposed the batch can wait on
it. Run in the background, it wakes the driver with exactly the news.

`~/.claude/cc-fleet.sh alive` tells a session whether Shepherd is running (see
[Troubleshooting](troubleshooting.md#is-shepherd-running)).

## Overlap radar and unit order

Parallel worktrees of one repo that edit the same files collide at merge time: whichever merges
second rebases into a conflict nobody saw coming. Shepherd looks for that before it happens, and a
batch can say which units have to wait for others.

### The overlap radar

Every couple of minutes, in the background, Shepherd scans each repo a card is in. For every linked
worktree it collects the files it changes: its branch's diff from the main checkout's HEAD, plus
its uncommitted and untracked files. For every pair of worktrees it runs
`git merge-tree --write-tree --name-only`, which reports the files a merge of the two would
actually conflict in (git 2.38 or later; an older git says it couldn't check). A pair that shares
a file, or would conflict, shows:

- **on each card**: *⚠ overlaps feat/b: 2 shared files, 1 conflict · merge feat/a first* (with
  several: *⚠ overlaps 2 worktrees: feat/b (1 conflict), fix/c (1 file)*);
- **in Instances**: the same line under each worktree row, sessions or not, and the project's
  *merge order: feat/a → feat/b → fix/c* above them;
- **in the merge review**: which worktrees it overlaps, the shared and conflicting files, and the
  merge order.

The order puts a worktree that has already asked to merge first, then the smaller change (fewer
changed files), so the bigger one rebases once over it. It is a hint: Merge never waits for it.

The scan runs on its own timer, never on the panel's tick, one scan per repo at a time; a scan
that hangs past a minute is restarted. Settings in `~/.claude/cc-config.json`:

- `radar.enabled` (default `true`): `false` stops the scans and clears the lines.
- `radar.refreshSeconds` (default `120`, at least `30`): how old a repo's scan gets before it runs again.

Up to 10 linked worktrees per repo are scanned; Shepherd's own red-first scratch worktrees never count.

### Main moved: sibling worktrees hear about a merge

When Shepherd verifies a merge (the same check that clears the unit's pins and closes its tab), it
tells the repo's other worktree sessions whose work the merge touched. A session hears about it
when the radar's files for its worktree (committed, uncommitted or new) overlap the files the merge
brought into main, from main's tip just before the merge to the merged commit. It gets one note in
its [mailbox](automation.md#session-mailbox):

> [shepherd] main moved to 3f2a91c (feat/api-client), touching app.lua, cc-core.lua: no need to
> wait or rebase now -- ask to merge when you're done; you rebase onto main when your merge's turn comes

(Until 2026-12-14 it said "rebase onto main before you ask to merge", and units waited for main to
move and re-ran their suite before asking; now the rebase happens when the merge's turn comes.)

- **Who:** live local sessions in a linked worktree of the same repo. The main checkout, the
  merged session itself, remote sessions and worktrees that share no file with the merge get
  nothing. At most three files are named, then *and N more*.
- **When:** the note waits until the repo has a radar scan, at most 10 minutes; with no scan, or
  with `radar.enabled` off, nobody is told.
- **How it arrives:** at the session's next turn end, or at its next start. It is never typed
  into an idle session, even one Shepherd could type into: the card shows *1 message waiting*
  until then.
- **Once:** each merge (repo + merged commit) is announced once, recorded in
  `~/.claude/cc-merge/main-moved.seen`. A reload forgets that the merge was verified, but this
  record survives it.

`merge.mainMovedNotice` (default `true`) in `~/.claude/cc-config.json` turns it off. The radar now
lists a worktree's files even when it is the repo's only linked worktree, so the last unit left
after the others merge still hears about them.

### A batch unit that waits: blockedBy

A batch unit can name the units it waits for:

```json
{ "type": "feat", "slug": "api-client", "task": "...", "blockedBy": ["api-schema"] }
```

- `cc-fleet.sh propose` refuses a batch whose `blockedBy` names a slug that isn't one of its units,
  a unit waiting for itself, or units that wait for each other in a circle (none of them could
  ever start). Its approval output marks the units that wait.
- `cc-fleet.sh tab` for a waiting unit opens nothing: it prints *waits for api-schema to merge
  first* and **exits 7**. Ask again once the blockers have merged; `cc-fleet.sh status` shows each
  unit's `note` (*waits for api-schema*).
- A merge request on a waiting unit's branch isn't ready (*waits for api-schema to merge first*),
  on the batch's grant or on your Merge click, while the batch runs. Once you stop the batch, the
  merges are yours.
- When a blocker ends **blocked**, every unit waiting on it, directly or down a chain, counts as
  *blocked by a blocked unit (api-schema)*, so the batch can still finish.

One more optional unit field travels with the batch: `covers` (the issue ids the unit covers, up to
50; with an issue list, see [the coverage index](#coverage-index-a-batch-says-what-it-covers)). The
unit's message states it, with what it comes after. A batch file without either works as before. (A
unit's `packet` field went with task packets on 2026-11-19; it is ignored.)

## Try it: the worktree demo

`make demo` sets up a fresh little Node app (no dependencies) and opens it in a new VS Code
window. Say **run the worktree demo** in a Claude tab there and watch two units work on the same
file at once, land on main one after the other (the second through a merge conflict settled by the
tests), and close their own tabs, with one approval and two Merge clicks from you. See
[demo/GUIDE.md](../demo/GUIDE.md) for the walkthrough and
[demo/HOW-IT-WORKS.md](../demo/HOW-IT-WORKS.md) for the mechanics.

## The tab bridge

Shepherd acts on a VS Code session by focusing its *window*, and keys land in whichever tab is in
front. The **tab bridge** (a small companion extension; see
[Install → The tab bridge](install.md#the-tab-bridge-a-companion-vs-code-extension)) lets it act on
one tab without keystrokes. It runs in every VS Code window, has no network access, never touches
other tabs, and has exactly four operations, each on a single match only:

- **close** a Claude tab: by its name (its chat title, as the tab shows it) when exactly one Claude
  tab in that window carries it, or, for a batch unit or a [checklist run](fleet.md#my-list)'s item,
  by the tag it gave the tab when it opened (bridge 0.3.0+; since 0.5.0 also when the tab opened a
  moment before the tag request arrived).
- **select** a Claude tab after a Jump: when one of the session's names (custom title, AI title,
  first or last prompt) picks out exactly one Claude tab, it brings that tab to the front. A batch
  unit's tab is selected by its tag.
- **expect** a tab: tag the next Claude tab that opens as a batch unit's, or as a checklist
  run's item (`<run>:<item>`).
- **open** a batch unit's tab (bridge 0.7.0+): a new, empty Claude tab in that window, tagged as the
  unit's, opened from inside the window so it **never comes to the front**. Nothing is typed into it;
  the unit's task arrives by message. A unit that already has a tab there is refused, so a retried
  request never makes two.

**A unit's tab and your typing.** The Claude extension's own link opens a tab only in the window in
front, so without the bridge Shepherd has to bring the repo's window forward first. With bridge
0.7.0 in the repo's window, a batch's unit tabs open there in the background, and you can keep
working elsewhere. A window still on an older bridge comes forward as before, but only after you've
paused (no key or mouse input for 3 seconds, or a minute at most), and the window you were in gets
the front back right after. **Developer: Reload Window** once in a repo's window to move it to 0.7.0.

Each window writes its Claude tabs' names to `~/.claude/cc-bridge/<pid>.json`. Shepherd drops a
command in `<pid>.in/` and reads the answer from `<pid>.out/`.

**Empty chats** are the one exception to closing by name. Never-used chats all read "Claude Code",
so no name picks one out, but they're interchangeable. A card whose window has any shows
*🧹 2 empty chats in this window (never used)* with **Close them** (and each gets **Close** in the
Instances view). A card's own **Close** on a never-used chat goes the same way, closing one of the
window's empty chats. The bridge (0.4.0+) then closes any untagged "Claude Code" tab, and only while
their number still equals the empty sessions Shepherd counted there, so a restored old chat (which
also reads "Claude Code") is never closed by mistake. **Close selected** in Instances uses the same
count for unnamed sessions, and only when every unnamed session in the window is selected.

VS Code rebuilds every tab object on a tab switch. Since bridge 0.6.0 the bridge carries each
unit's tag across that rebuild, so a unit's tab still closes after you've clicked around. A window
keeps the bridge it loaded at startup: after an upgrade, **Developer: Reload Window** there.

`"tabBridge": { "enabled": false }` in `~/.claude/cc-config.json` stops Shepherd using it. (That is
not the SSH remote `"bridge"` section, which mirrors other machines' sessions.)
