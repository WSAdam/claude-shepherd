# The project plan and `/pm`

Shepherd can act as a project's manager: it scopes the project with you, tracks which user stories
are really finished, checks new asks against scope, says what to build next, and reports where
things stand. The plan is ordinary files in the project's repo. Shepherd adds one fact of its own:
which checks **you** have checked off.

There are three parts:

- **The plan's files**, in the project's repo.
- **`/pm`**, a skill a session runs to write and maintain them.
- **The Plan tab and the card chip**, which show where every story stands.

## The files

| File | Holds |
|---|---|
| `spec/product/spec.md` | How the project works: thesis, roles, goals and non-goals, milestones, risks, decisions. Prose; nothing parses it. |
| `spec/product/user-stories.md` | The stories, grouped by capability area (`##` headings). Each leads with a stable id: `- US-012: As a **guest**, I want …, so that ….` |
| `spec/product/flows.md` | Journeys: end-to-end paths across several stories. `## F-01 Guest books and pays`, then a `Stories: US-003, US-012` line and the steps. |
| `TODO.md` | A story's **acceptance checks**: the lines that lead with its id. `- [ ] US-012: A declined card keeps the form filled (checkout)` |

`TODO.md` keeps its [existing contract](fleet.md#my-list): one line per item, append-only, and the
checkbox token is the only thing that ever changes. A bug or a chore carries no id, and that is fine.

The exact formats, with a worked example, are in
[skills/pm/references/formats.md](../skills/pm/references/formats.md).

## Stages

A story's stage is **derived, never typed**. It comes from its checks in the main checkout's
`TODO.md` and from your own checkmarks in My List:

| Stage | Means |
|---|---|
| Scoped | The story has no checks yet. |
| Planned | It has checks; none is ticked. |
| In progress | Some checks are ticked (`[x]` or `[~]`), some are open. |
| To verify | Every check is ticked, but you haven't checked them all off. "needs live run" when a `[~]` check waits on one; "by run" when a [Run selected](fleet.md#my-list) run marked one. |
| Verified | You checked off every check yourself, in My List. |
| Shipped before plan | It shipped before the plan was adopted and has no checks. |

Only your own click makes a story Verified. A session ticking a box moves it to To verify, and a
Run selected run's mark does not count: that is a session doing the item, not you looking at it.

A journey is staged the same way from its own `F-…` lines.

For a project that already shipped, one comment in the stories file names the stories that were
done before the plan existed, so they don't read as not started:
`<!-- plan-baseline: US-001..US-140, US-150 -->`.

## Waiting, parked and dropped stories

A note at the end of a story's line gives it a **state** beside its stage:

| Note | State | What changes |
|---|---|---|
| `_(after US-012, US-014)_` | Waiting | Until each of those is Verified (or shipped before the plan), the story reads **waiting on US-012**. Its stage is still derived from its checks. `/pm next` skips it. A story waiting on an id no story or journey declares is reported. |
| `_(parked: when the payments API ships)_` | Parked | Out of `/pm next`, the counts and the card chip. `/pm status` and `/pm next` list it with its condition, so you can bring it back by deleting the note. |
| `_(dropped 2026-12-07: nobody asked for it)_` | Dropped | Out of every count and the chip, and its checks stop counting. The line and its id stay; ids are never reused. |

The date and the text after the colon are optional. A note that merely starts with the word,
like `_(dropped connection)_`, is an ordinary edge-state note.

## Milestones and close-outs

`spec.md`'s milestone table is read too: a row whose first cell is `M0`, `M1` … is that
milestone, its title the next cell, its stories every id in the rest of the row. `cc-pm.sh
status` lists each milestone with how many of its stories are verified and which are short.

`/pm close M1` closes one out: its stories and their stages, whether the last close-out's action
items got done, and a verdict:

- **accepted**: every story Verified, nothing open;
- **accepted with open items**: every story Verified, something else still open (a journey, a
  parked story, an old action item);
- **not accepted**: a story short of Verified. Only you can override that, through the
  question on the card.

It proposes action items for the next milestone, lessons for later sessions (filed with
`cc-lesson.sh`, the ones you pick) and `DECISIONS.md` entries for you to add. It records the
close-out in `spec/product/close-outs.md` and changes no stage.

## `/pm`

Type `/pm` in a session in the project, or ask in plain words ("where are we on this project",
"what should we build next"). The skill is installed to `~/.claude/skills/pm/`.

| Mode | Does |
|---|---|
| `/pm init` | Establishes the plan. On a new project it interviews you; on existing code it reverse-engineers a draft and asks only what the code can't say; on a project that already has a spec (from `rune:scope`, say) it adopts it, adding ids. Ends when you sign off on the non-goals and the decisions it defaulted. |
| `/pm plan US-012` | Writes a story's acceptance checks into `TODO.md`, before any code. |
| `/pm add <ask>` | Scope control. Places a new ask: already covered, a change to a story, a new story, or against a non-goal. In the last case it asks you before scope grows. |
| `/pm next` | Recommends the next units of work, and offers to run them in sequence or as a batch. |
| `/pm verify US-012` | An evidence pass: finds and runs the test behind each check, flags a ticked check with no evidence, writes a journey's click-through. It never signs off. |
| `/pm verify --walk` | My List's To verify lane as one ordered manual pass, grouped by what has to be running (nothing, the app, a browser). Each step names its `TODO.md` line. It never ticks or verifies anything. |
| `/pm status` | Where things stand, and what needs you. |
| `/pm report stakeholders` | A plain-language where-we-are for someone outside the work. |
| `/pm close M1` | A milestone close-out: its stories, a verdict, the last close-out's action items, and proposed lessons and `DECISIONS.md` entries. Changes no stage. |

Questions come through AskUserQuestion, so with Shepherd running you answer them from buttons on
the session's card. The interview modes run only in a session you are driving; a batch unit never
starts one.

## In the panel

A project with `spec/product/user-stories.md` has a **[Plan tab](fleet.md#plan-tab)**: every
story with its id, stage and checks, a roll-up per area, the journeys, and a line saying what waits
on your click and what has drifted. The plan is the project's main checkout's, whichever instance
you select.

Its card carries a quiet chip, **📐 9/24 ✔**: verified stories out of the tracked ones, then
anything that has drifted. It never makes a card need you. Parked and dropped stories aren't
tracked, so they aren't in it.

On the tab a waiting story's stage reads **Planned · waiting on US-012**; a parked or dropped one
reads **Parked** or **Dropped**, dimmed, with its condition or reason beside it, and its area's
roll-up leaves it out.

When a branch adds or ticks a story's checks, the [merge checker](merging-and-batches.md#story-checks-does-the-diff-deliver-what-the-branch-ticked)
reports, for each one, whether the diff delivers it and whether a test would fail without it. It's
a report: it holds no merge and verifies nothing.

Sessions in a project whose stories carry ids are told the convention when they start: a `TODO.md`
item that serves a story leads with the story's id, and an ask no story covers is named rather than
built silently.

## `cc-pm.sh`

The stage rule lives in one place, `~/.claude/cc-pm.sh`. The skill and the panel both read it.

```sh
~/.claude/cc-pm.sh status          # every story's stage, the journeys, what has drifted
~/.claude/cc-pm.sh status --json   # the full record
~/.claude/cc-pm.sh next-id         # the next unused story id; next-id F for a journey
```

It is read-only. Run from anywhere in a project, it reads that project's main checkout. From inside
a session it reads only that session's own project. A story in progress whose checks haven't moved
in `plan.stalledDays` days (7 by default) is reported as stalled.

## Limits

- Stages need the project in My List (its `TODO.md` imported). Without that nothing can read
  Verified, and the tab says so.
- A check's identity is its exact line text. Rewording a `TODO.md` line loses your checkmark on it,
  which is why the lines are append-only.
- If you clear a checked-off item out of My List, its check reads "cleared from My List" and its
  story stays at To verify: nothing can say you verified it.
- "Mark all done" in My List checks off a whole lane at once, stories' checks included.
