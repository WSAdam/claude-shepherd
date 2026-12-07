---
name: pm
description: >-
  The project manager for the repo you are in: scopes it, tracks which user stories are really
  finished, checks new asks against scope, says what to build next, and reports where things
  stand. Use when the user types /pm, or asks in plain words to scope or plan a project or
  feature ("help me scope this", "set up the plan for this project"), where the project stands
  ("where are we", "what's done", "is the checkout story finished"), what to do next ("what
  should we build next"), whether a new ask fits ("should we add X", "is this in scope"), to
  verify a story or journey, for a status report, or to close out a milestone ("is M1 done",
  "close out the milestone"). Modes: init (interview, then spec + user stories with ids +
  journeys), status, next, plan <story id>, add <ask>, verify <id or area>, verify --walk (the
  To verify lane as one ordered manual pass), report, close <milestone> (a close-out with a
  verdict, lessons and decisions to record). NOT for building a story's code (do that as normal
  work, then /pm verify), NOT for rune's .rune specs (rune:spec), and NOT a place to mark
  anything verified: only the user's own click in Shepherd's My List does that.
user-invocable: true
argument-hint: "[init|status|next|plan|add|verify|report|close] [story id, flow id, milestone, --walk, or the ask]"
---
<!-- shepherd-skill: installed by Claude Shepherd (install.sh); its uninstall removes this folder -->

# /pm: the project manager

Nobody else is doing this job. No one scopes the project up front, tracks which features are
actually finished, checks a new ask against what was agreed, or reports where things stand. You
do, through four plain files and one command.

## How a plan is kept

The plan lives **in the project's repo**, where every session and every teammate can read it:

| File | Holds |
|---|---|
| `spec/product/spec.md` | How the project works: thesis, roles, goals and non-goals, the heart, key flows, milestones, risks, decisions. |
| `spec/product/user-stories.md` | The stories, grouped by capability area. Each **leads with a stable id**: `- US-012: As a **guest**, I want …, so that ….` |
| `spec/product/flows.md` | Journeys: end-to-end paths across several stories, each with an id (`## F-01 Guest books and pays`). |
| `TODO.md` | A story's **acceptance checks**: the lines that lead with its id. `- [ ] US-012: A declined card keeps the form filled (checkout)` |

One fact is not in the repo: **which checks the user has checked off themselves**. That is in
Shepherd's My List, and only their own click puts it there.

A story's **stage is derived, never written down**. `~/.claude/cc-pm.sh status` computes it:

| Stage | Means |
|---|---|
| Scoped | The story exists; it has no checks yet. |
| Planned | It has checks; none is ticked. |
| In progress | Some checks are ticked (`[x]` or `[~]`), some are open. |
| To verify | Every check is ticked, but the user hasn't checked them all off. "needs live run" when a `[~]` waits on a live run. |
| Verified | The user has checked off every check, themselves. |
| Shipped before plan | It shipped before the plan was adopted and has no checks (the baseline). |

So the way to move a story forward is to do the work and tick its checks in `TODO.md`, and the
way to finish it is for the user to look and click. You never write a stage anywhere, and you
never claim a story is verified or done on your own word. Say what the evidence shows.

A story can also carry a **state**, from a note in its own line (exact grammar in `formats.md`).
`cc-pm.sh` reads it into the story's `state` (`active`, `waiting`, `parked`, `dropped`):

| State | Note in the story's line | Means |
|---|---|---|
| Waiting | `_(after US-012, US-014)_` | Its groundwork isn't Verified yet. Its stage is still derived; it reads "waiting on US-012" (`waitingOn`), and `next` skips it. An id nobody declares is listed in `afterUnknown`. |
| Parked | `_(parked: when <condition>)_` | On hold until the condition holds. Out of `next` and the counts; `status` and `next` list it so the user can bring it back (delete the note). |
| Dropped | `_(dropped 2026-12-07: why)_` | Won't be built. Out of every count and the card chip; its checks no longer count. The line and its id stay. |

Writing one of these notes is an edit to the story's text, so it goes through `add` (scope
control) or a direct ask from the user, never on your own initiative.

## Rules that hold in every mode

- **Start from the facts.** Run `~/.claude/cc-pm.sh status --json` first, every time. It names
  the project root (the main checkout, even from a worktree), says whether a plan exists
  (`plan`: `ok`, `no-ids`, `none`), and gives every story's stage and checks. If the script is
  missing, read the three files yourself and say that the user's own marks can't be read.
- **The plan files are the main checkout's.** Edit them in the checkout you are working in and
  let them reach main the way that project's work does.
- **`TODO.md` keeps its contract.** One physical line per item, written so someone with no
  context can verify it, the place in parentheses at the end. Append at the end. Never reword,
  reorder, merge, move or delete an existing line: the text is the item's identity in My List,
  and rewording it loses the user's checkmark. The checkbox token is the only edit:
  `[ ]` → `[x]` when the work is in and its test is green, `[ ]` → `[~]` when only a live run
  can prove it and that run hasn't happened. Write `(needs live run)` in such a line when you
  add it, never later.
- **Ids are forever.** Get a new one from `~/.claude/cc-pm.sh next-id` (or `next-id F` for a
  journey). Never renumber, never reuse, never drop the id from a story you edit.
- **Ask with AskUserQuestion**, never with a question in prose at the end of a turn. Put the
  recommended option first and keep options short: with Shepherd running, the question is
  answered from buttons on the session's card.
- **Interviews are for a session the user is driving.** `init`, `add`, `next` and `close` talk
  to the user. If Shepherd started this session for a batch unit or a checklist-run item, or you
  are a subagent, do not run them: name the ask in your final message instead. `status`,
  `verify` (with or without `--walk`), `plan` and `report` are fine anywhere.
- **Leave the plan committed.** When a mode changed `spec/product/*`, commit those files alone
  (plus `TODO.md` if the project tracks it), with a plain message, and never push. An
  uncommitted spec edit on main blocks other checks. If the project's own rules say not to
  commit, follow them and list what is uncommitted.
- **Read your references by exact path**: `~/.claude/skills/pm/references/interview.md` and
  `~/.claude/skills/pm/references/formats.md`. Don't search the disk for them.

## Picking the mode

An explicit first word wins: `init`, `status`, `next`, `plan`, `add`, `verify`, `report`,
`close`. `verify --walk` is its own mode (below). Otherwise infer it from what was asked, and
when nothing else fits: `status` if a plan exists, `init` if `plan` is `none` or `no-ids`. Say
which mode you picked in one line before you start.

## init: establish the plan

Read `~/.claude/skills/pm/references/interview.md` and
`~/.claude/skills/pm/references/formats.md` before you start. In short:

1. **Census.** From `cc-pm.sh status --json` and a look at the repo, pick the path:
   - *Greenfield*: no code to speak of, no spec. Full discovery interview.
   - *Existing code, no spec*: read the code first (README, manifests, routes, tests,
     `TODO.md`, docs) and draft the spec and stories from what is actually there. Then ask only
     what code can't tell you.
   - *Spec already there* (`plan` is `no-ids`, or a `spec.md` exists): **adopt it**. Keep the
     words. Add an id to every story, turn a bulleted intro into prose, and ask only the gaps.
2. **Interview**, at most three rounds, proposing a default for everything.
3. **Write** `spec.md`, `user-stories.md` (ids, prose intro) and `flows.md`. For a project that
   already shipped, add the baseline comment so shipped stories don't read as not started.
4. **Plan the first milestone**: acceptance checks for its stories, appended to `TODO.md`
   (see *plan* below). Don't write checks for the whole backlog.
5. **Prove the files parse**: `cc-pm.sh status` must show no stories without an id, no id
   declared twice, no check naming an unknown id.
6. **Sign-off.** Show the user the non-goals, the decisions you defaulted, and the first
   milestone, and ask with AskUserQuestion: sign off, or change something. Loop until they sign.
7. Commit the plan files. Tell the user it now shows on the project's Plan tab in Shepherd and
   that its checks are in My List.

## plan `<story id>`: write a story's acceptance checks

Before any code for the story. Read the story, its edge-state notes, the journeys it is in and
the spec's section on it, then append **3 to 7 lines** to `TODO.md`, each leading with the id:

- One behaviour per line, named the way its test will be named: what happens, where.
- Cover the edges the story carries: empty, error, overflow, the persistence states in its
  `_(…)_` notes. A check nobody could fail is not a check.
- A check that only a running app can prove carries `(needs live run)`.
- A check that serves two stories leads with both: `- [ ] US-012, US-020: …`.

The checks are the test-first seam: each one becomes a failing test before its fix. Finish by
running `cc-pm.sh status` and quoting the story's line: it should now read Planned.

## add `<ask>`: scope control

A new ask arrives. Before anyone builds it, place it:

| It is… | Do |
|---|---|
| Already covered by a story | Name the story and its stage. Nothing to add. |
| A change to an existing story | Edit the story's text, **keeping its id**. Append new checks (never edit old ones). Note the change under the spec's settled decisions with the date. |
| New, and inside the goals | Add a story with the next id under the right area; add it to a journey if it belongs in one; offer to `plan` it. |
| Against a non-goal, or a real expansion of scope | Stop and ask the user with AskUserQuestion: **Add to scope** / **Park for later** / **Decline**. Record the answer in `spec.md` (a new goal, a "Later" entry, or a sharper non-goal). |
| A bug | A `TODO.md` line worded for the broken behaviour, leading with the story id when one owns that behaviour. No new story. |

Say in one line where it landed and what it costs: which journeys and milestones it touches.

## next: what to build now

From the status and the spec's milestone ladder, recommend the next **one to three units of
work**. Prefer, in order: checks that are ticked but waiting on a live run you can do now;
stories In progress (finish before starting); the journey closest to provable; the earliest
unfinished milestone. For each unit give a slug, the story ids, and the checks it must tick.
A story with no checks gets `plan` first.

Only stories whose `state` is `active` are candidates. Skip a `waiting` story, and if it is
the obvious next one, recommend what it waits on (its `waitingOn`) instead. Never recommend a
`parked` or `dropped` story. After the recommendation, list every parked story with its
condition (`stateNote`) in one line each, so the user can bring one back.

Then ask the user how to run them (AskUserQuestion): here, one after another, or as a parallel
batch when they don't touch the same code. For a batch, follow the project's own batch
instructions (with Shepherd: `cc-fleet.sh propose`).

## verify `<story id | flow id | area>`: an evidence pass

You are checking, not signing off.

- For each check of the story: find the test that proves it and run it. Report the test's file
  and result. A ticked check with no test and no other evidence is the most useful thing you can
  report: say so plainly, and do not untick it yourself.
- A check still open whose behaviour is already in and green: tick it (`[ ]` → `[x]`), that is
  what the box means.
- For a journey (`F-…`): write the click-through from `flows.md` as numbered steps with what to
  expect at each. If the project has a way to drive it (a browser harness, a CLI, a seed
  script), drive it and report what you saw. If only a human can, hand the steps to the user.
- End with exactly what is left for the user: the lines to look at and click in My List.

## verify --walk `[id | area]`: the To verify lane as one manual pass

Everything the user still has to look at, as **one ordered walk** they can do in a sitting.
You write the walk; the user walks it. It never ticks, unticks or verifies anything, and you
don't run the checks for them (that is plain `verify`).

1. Take `toVerify` from `cc-pm.sh status --json`: every `TODO.md` line ticked (`[x]` or `[~]`)
   that the user hasn't checked off in My List, in file order, with its `box`, `live` flag,
   `mark` and the `ids` it leads with. A check of a dropped story is already left out. With an
   id or area argument, keep only the lines that lead with those stories' ids.
2. **Group the steps by what has to be running**, in this order, so each thing starts once:
   - **nothing**: the proof is a file, a test result or a command's output; nothing to start.
   - **app**: the project's app, server or process has to be running, but no page needs
     clicking (`[~]` lines and `(needs live run)` checks usually land here: deploy, then look).
   - **browser**: a page has to be clicked through: UI, layout, a journey (`F-…`) walk. The app
     from the group above stays up.
   Inside a group, follow the stories file's order; journeys go last; lines with no id after
   them.
3. **Each step names its `TODO.md` line word for word**, so the user can find it in My List's
   To verify lane, then says what to do and what to expect. A line a Run selected run marked
   (`mark` is `run`) says so: the user checks the run's work, and unchecks the item if it's wrong.
4. Head the **app** group with how this project starts its app (README, package scripts,
   Makefile), and the **browser** group with the URL, when you can tell them.
5. End with the count per group and one line: check each item off in My List's To verify lane
   as you go; nothing here has been marked.

## status: where things stand

Run `cc-pm.sh status` and report from it: the count line; each area with its stories' stages;
journeys; then what needs attention, in this order: checks waiting on the user's click, stories
stalled, checks naming unknown ids, stories waiting on an id no story declares (`afterUnknown`),
stories with no id, open `[DECIDE]` items in the spec. Name the waiting stories and what each
waits on, and list every parked story with its condition so the user can bring one back. Leave
dropped stories out unless asked. Close with the three most useful next actions. Keep it to what
changed and what needs someone.

## report `[me|stakeholders]`: a written where-we-are

`me` (the default) is the status, tightened to a page. `stakeholders` is for someone outside the
work: plain language, by milestone, no ids and no file names. Five parts: done since last time,
in progress, next, risks, decisions needed from them. Write it for a reader who has two minutes.
State the audience in the line you hand it over with, so the user can correct it.

## close `<milestone>`: a milestone close-out

A look back at one milestone of `spec.md` (`M1`), ending in a verdict. It **changes no stage**:
it never ticks a check, edits a story or writes a state note. It reads; the user decides; you
record. The format of the record is in `formats.md` (`spec/product/close-outs.md`).

1. **Find the milestone** in `milestones` from `cc-pm.sh status --json`: its `stories`, `flows`,
   `unknown` ids and `short` (its counted stories not yet Verified or shipped before the plan).
   If it isn't there, say the milestone table doesn't list it (see `formats.md`) and stop.
2. **List its stories and their stages**, one line each, with the state of any that are
   waiting, parked or dropped, and its journeys with theirs.
3. **Check the last close-out's action items.** Read the last section of
   `spec/product/close-outs.md` (if there is one) and look up each action item's `TODO.md` line
   word for word: open, ticked (and in `toVerify`, so waiting on the user's click), or checked
   off. An item you can't find was reworded or removed: say so.
4. **The verdict**, from the facts:
   - **accepted**: every counted story is Verified (or shipped before the plan), its journeys are
     Verified, and nothing else is open.
   - **accepted with open items**: every counted story is Verified, but something is still open:
     a journey short of Verified, a parked story, an earlier action item still open, an id in
     `unknown`, a check waiting on the user's click.
   - **not accepted**: any story in `short`. This is forced. Ask the user with AskUserQuestion
     (**Not accepted** recommended, or **Accept with open items**) and say which stories are
     short; only their answer can override it, and an override is recorded as theirs, with the
     short stories listed as open items.
5. **Propose, don't apply.** From what the milestone took (stalled stories, checks that had no
   evidence, scope that moved, things the user had to correct twice):
   - **action items**: new work for the next milestone, each a `TODO.md` line with no story id;
   - **lessons** for later sessions, one line each: with `~/.claude/cc-lesson.sh` present,
     the ones the user picks are filed with it (`cc-lesson.sh "<one line>"`); without it, list
     them for the project's notes;
   - **`DECISIONS.md` entries**: a choice made on purpose during the milestone that a later
     session might take for a bug. Write each as the user would add it (`## <what>`, then
     `Why:` and `Date:` lines) and leave adding them to the user: never edit `DECISIONS.md`.
   Ask once with AskUserQuestion (multiple questions in one call, multi-select): which action
   items to record, which lessons to file.
6. **Record it.** Append the close-out to `spec/product/close-outs.md`, append the chosen action
   items to `TODO.md` (open, no id), file the chosen lessons, and commit the plan files. Then
   show the proposed `DECISIONS.md` entries, ready to paste.
