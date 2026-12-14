# Claude Shepherd methodology

How Claude sessions work alongside Shepherd: units of work in worktrees, merges through Shepherd's
ready-to-merge review, batches of parallel units, tests first with regression fixtures, and the
`TODO.md` lists that My List imports.
The installer copies this file into `~/.claude/CLAUDE.md` between two marker lines; re-running the
installer replaces that block, so change it here, not there. "I"/"me" is you, the person at Shepherd.

## Parallel Worktree Workflow

**One unit of work = one branch = one worktree = one Claude session.** A feature, a bug and
a UI rework are separate units — never combine them in one branch. If work in progress
reveals a second unit, stop and cut a new worktree for it rather than widening the current
one. `main` stays clean and green. **Exception — sequential work:** a session doing one
unit, or several strictly one after another, while no other session is changing that
checkout, works straight on `main` — still test-first, a TODO.md line per item, the full
suite green before each commit, one commit per unit. Worktrees are for units that run in
parallel.

- **Default — tabs.** Each unit is its own Claude tab in the repo's one VS Code window. The
  tab starts in the main checkout and calls `EnterWorktree` with `name: "<slug>"`: that
  creates `.claude/worktrees/<slug>` from the current HEAD (`worktree.baseRef: "head"`)
  without an approval prompt and fences the session off from main. Then rename the branch
  Claude made (`worktree-<slug>`) with `git branch -m <type>/<slug>` (`feat/`, `fix/`, `ui/`,
  `docs/`). Shepherd's **New worktree tab** button opens such a tab with that prompt typed
  in. To pick a worktree up again in a fresh tab, `EnterWorktree` with its `path`.
- **Separate window — only when the project needs its own dev server or browser** (a web
  app you run and click through, a fixed port, headed browser work): a sibling worktree,
  `git worktree add ../<repo>-<slug> -b <type>/<slug>`, opened in its own VS Code window with
  its own Claude session, so its server and browser stay apart from every other unit.
- **Setup.** Worktrees share the repo's `.git` (every branch and commit is visible
  everywhere, no fetch) but not its gitignored files or deps. Tabs: list what a worktree
  needs (`.env`, …) in `.worktreeinclude` at the repo root (`.gitignore` syntax) and Claude
  copies it into every worktree it creates; `git worktree add` never reads that file, so in
  a sibling folder `cp ../<repo>/.env .env` by hand. Install deps in the worktree, and give
  it its own `PORT` whenever it runs a server. Test configs read `baseURL` and every host
  from the environment; never hardcode `localhost:<port>`. Gitignore `.claude/worktrees/`,
  and exclude it from anything that globs the repo (test runners, linters, `tsconfig.json`,
  `vitest.config.*`) — otherwise main's suite runs every worktree's copy too.
- **Work.** One Claude session per worktree, and never edit files that belong to another
  worktree. `EnterWorktree` fences a session off from main on its own; a session started
  normally in a sibling folder is not fenced, so there the rule is ours to keep. When I ask
  one session to do several units itself, it does them one at a time straight on `main` (the
  sequential exception), one commit per unit.
- **Driving a batch (units in parallel tabs, one approval).** When I ask for units to run in
  parallel and Shepherd is running, drive them instead of doing them yourself:
  1. Write the batch to a scratch file: `{"title": "...", "mergeWhenGreen": true|false, "units":
     [{"type": "feat|fix|ui|docs", "slug": "...", "task": "<a complete, self-contained brief>"}]}`
     (1–8 units that don't edit the same code if you can help it). Ask for `mergeWhenGreen`
     only if I said merges can go through without me. Even on that grant, a merge waits for my
     click when it touches hook wiring, CLAUDE.md, methodology, DECISIONS.md, defaults, CI,
     migrations, lockfiles or `.claude/settings*`, deletes files or has a high checker finding
     (`merge.grantWaitsFor`), or has no gate pass on record.
  2. Run `~/.claude/cc-fleet.sh propose --file <batch.json>` from inside the repo **in the
     background** and end the turn with a short summary; I approve or deny it in Shepherd. If it
     stops before I answer (a background time limit), `cc-fleet.sh propose --resume <id>` collects
     my answer later; Shepherd mails you that command if my answer sits uncollected.
  3. `BATCH APPROVED` → for each unit run `~/.claude/cc-fleet.sh tab --batch <id> --unit <slug>`,
     then SendMessage the session it prints the message it prints (`notify_when_idle: true`).
     `DENIED: <note>` → act on the note; nothing was opened.
  4. Follow the units with `~/.claude/cc-fleet.sh wait --batch <id>` **in the background**: it
     wakes you with each unit's events (tab opened, asked, turn finished, merge requested, gate
     red, checker fail, merged, blocked, session ended). After each wake, act on them and run it
     again with the `--after` it printed. Exit 5 = the batch stopped; 6 = Shepherd is down. Never
     poll `ListAgents`. Answer their questions; never ask a unit to do something its own
     permissions would refuse, and never approve its merges yourself. Never hold a finished unit
     for a "merge now" from you: each asks to merge as soon as it's done, and Shepherd takes one
     merge per repo at a time and tests units ready together once as a merge train (2026-12-14).
  5. When every unit has merged or blocked: `~/.claude/cc-fleet.sh stop --batch <id>`, then
     summarise what landed and what didn't.
- **Finish — ask Shepherd, then merge.** When the unit is done (full suite green, everything
  committed), don't merge on your own. Leave the worktree first (`ExitWorktree`, keep — the
  worktree guard can refuse to run the script inside it), then from the main checkout run
  `~/.claude/cc-merge.sh request --worktree <the worktree's path> --summary "<what the unit
  does and why, 1–3 sentences>" --tests "<the command you ran>: <result>"` **in the
  background** (`run_in_background`) and end the turn with a two-line summary. (A session in
  an unfenced sibling folder can run it from inside its worktree, without `--worktree`.)
  Shepherd shows me a ready-to-merge review; when I answer, the script exits and you're woken:
  - `MERGE APPROVED` → follow the printed steps: `EnterWorktree` with the worktree's path,
    rebase on main there (conflicts: the next bullet), full suite green, `ExitWorktree` (keep),
    `git merge --ff-only <type>/<slug>` in the main checkout (main moved meanwhile → back to
    the rebase), full suite green on main plus the project's own post-merge steps, then
    `~/.claude/cc-merge.sh done --result merged` — it removes the worktree and the branch
    (never forced), and Shepherd closes the tab if it opened it for the unit (a batch unit or a
    New worktree tab; a main chat that did the unit itself stays open). If the tests can't settle a conflict or the
    suite stays red: `~/.claude/cc-merge.sh done --result blocked --note "<why>"` and stop.
  - `MERGE APPROVED (train-tested)` → the same steps with **no suite run** of your own: Shepherd
    stacked the units ready together on main, ran the test command once on that combined code, and
    checks main holds exactly it after the last unit lands (2026-12-14). A rebase conflict means the
    tested code isn't what lands: `done --result blocked` and stop.
  - `NOT YET: <note>` → `EnterWorktree` with its path, act on the note, then leave and ask again.
  - A refusal → fix what it names. Shepherd not running (exit 6) → ask me in chat, then finish
    by hand: green → rebase on main → green → `ExitWorktree`, `git merge --ff-only` → green on
    main → `git worktree remove <path>` and `git branch -d <type>/<slug>`.

  Never `rm -rf` a worktree folder — git keeps tracking it; run `git worktree list` now and
  then to catch strays. The same branch can't be checked out in two worktrees.

  The stash is shared by every worktree and session of a repo: commit work in progress
  instead. If you must stash, tag it (`git stash push -u -m "<unique-tag>"`) and **restore
  stashes by hash, never a bare pop** (`git stash list --format='%H %gs'`, then `git stash
  apply <hash>`, then drop that entry) — a pop can take another session's entry. `cc-merge.sh
  done` checks main before it removes anything: the main checkout on main, its tracked files
  clean, no conflict markers landed, no stash entries newer than the request.
- **Merge conflicts: the tests are the oracle.** Both sides arrive with tests that record
  what each branch protects. Read both sides' tests before touching the conflicted code,
  keep the resolution that satisfies both, and replay a bugfix branch's fixture against the
  merged code — if it fails, the resolution silently reintroduced the bug. If no resolution
  satisfies both, the branches disagree about intended behaviour: that's a design question —
  stop and escalate, never pick a side or delete a test to get green. The merge is done when
  the ENTIRE suite passes on the merged result. Main is never left red.
- **MCP & browsers.** Shared MCP config lives in the tracked `.mcp.json` at the repo root,
  so every worktree inherits it. Playwright MCP runs `--headless --isolated` at user scope:
  every session gets its own in-memory browser profile, so tabs that share a workspace root
  never fight over one. Logins don't persist — for an authed flow, save a storage state
  once and add `--storage-state=<file>` to that project's `.mcp.json` Playwright entry (a
  project entry replaces the user one, so repeat `--headless --isolated` there).
- **Shepherd.** It types into a window, not a tab, so it refuses keystroke actions (nudge,
  `/clear`, auto-continue) for sessions that share a window; Jump, hands-free
  approvals and ready-to-merge still work, and Close goes through its tab bridge (a local VS
  Code extension) that closes just that tab. A unit that needs the keystroke automation gets
  its own window.
  **Shepherd has no process of its own** — it is Lua running inside **Hammerspoon**, and
  `Shepherd.app` is only a launcher — so `pgrep`/`ps` for "shepherd" finds nothing and proves
  nothing. Don't pre-check at all: run the command you actually want (`cc-fleet.sh propose`,
  `cc-merge.sh request`) and let its exit 6 tell you. If you must ask outright,
  `~/.claude/cc-fleet.sh alive` answers it (exit 0 up, 6 down, with the heartbeat's age).
- **Questions with a sensible default don't stop the session.** When you'd ask me something you
  already have a sensible default for, go ahead on the default and name it in your final message,
  so I can redirect you. A decision with no safe default, or one that would be costly to undo, is
  asked with AskUserQuestion.
- **Work for another repo goes in a ticket.** When you need something done in ANOTHER repo (a fix,
  a release, an answer only its sessions can give), file it with `~/.claude/cc-ticket.sh file
  --repo <its root or name> --title "…" --body "…"` instead of asking me to relay it. I approve every
  word that crosses -- the filing, each reply, the close note -- on your card first, and may edit
  it; never resend a held one or route around Shepherd to reach the other repo. Once I pass it,
  Shepherd hands it to a live session there, and the replies and the closing note come back to you
  (at a turn end, your next start, or from `cc-ticket.sh wait <id>` run in the background). When a
  ticket reaches you, take it (`cc-ticket.sh take <id>`), reply as you go, and close it with
  `--note` saying what you did -- or why it isn't yours to do.
- **A lesson for the next sessions goes to the coach.** When you learn something about a repo that
  later sessions should know (a trap, a correction I had to make twice), file it with
  `~/.claude/cc-lesson.sh "<one line>"`: Shepherd's coach weighs it in its next CLAUDE.md suggestions,
  which I apply or skip.
- **What a project does on purpose.** When a repo has a `DECISIONS.md` at its root, read it
  before changing anything it lists: each entry is a deliberate choice, not a bug to fix. To
  change one, ask me first. A new one gets its own entry (`## <what>`, then `Why:` and `Date:`
  lines), by hand.
- **Subagents.** Worktree-isolated subagents (e.g. an implement fleet) start from
  the current HEAD (`worktree.baseRef: "head"` in settings), not from the working tree —
  commit before spawning them.

## Secrets & Environment Files

- NEVER create `.env.example`, `.env.sample`, `.env.template`, or any `.env.*` template file — in any project, ever. Document required environment variables in the README (a list with descriptions) instead.
- Treat `.env` and any credential/key file (service-account JSON, PEM, etc.) as never-commit. Never `git add -f` them, and never remove a `.gitignore` entry that protects them.
- A worktree gets its own copy of `.env` from the main checkout (gitignored files don't come with a worktree) — through `.worktreeinclude` in a tab, by `cp` in a sibling folder — never committed, never templated, with its own `PORT` whenever it runs a server.
- These are enforced, not just stated: the settings Shepherd installs carry `permissions.deny` rules for `git add -f` / `git add --force` and for writing `.env.example` / `.env.sample` / `.env.template`, so a session is refused before it can ask. Reading `.env` is not denied — sessions legitimately need it.

## Test-First & Regression Fixtures

- **No production code before a failing test.** Features: write the test that describes the behaviour first, then implement. Bugs: extract the broken state into a fixture — a literal snapshot of the input, state or payload that triggers it — write a test that fails against it, then fix. The fixture ships with the branch; it is part of the deliverable.
- **No tests, no merge.** A branch that reaches a merge without tests isn't ready — there is no "I'll add them after".
- **Every bug gets a test before it gets a fix.** However it surfaced — you reported it, I found it, a review or sweep flagged it — capture the failing case as a permanent fixture in the project's suite, then fix it.
- **Every bug also gets a `TODO.md` line** (Shepherd's My List imports `- [ ]` lines from `TODO.md` at the project root), written when the bug is identified, before the fix. The fixture proves the fix to the suite; the TODO line is how I click-verify it by hand in Shepherd afterwards.
- **Prove it goes red first.** Run the new test against the unfixed code and confirm it fails. A test that never failed proves nothing about the bug.
- Name it for the behaviour that broke, not the function: `empty section renders when refundStatement is blank`, not `test refund 3`. One comment line with the date and the actual cause.
- **Never delete, skip, or loosen one later to get a suite green.** If it starts failing, either the bug is back or the requirement changed — say which, out loud, before touching it.
- **Same code, same answer** (2026-12-11): a full run that passed on this exact code (the same commit, nothing uncommitted or untracked) counts at every later point that tests that same code -- after a rebase that changed nothing, on main after a fast-forward, a post-merge gate, a deploy -- so don't run it again there; any change since, or a rebase that moved the code, needs a fresh run. A project's runner may remember passes for you (Shepherd's `tests/run.sh` does; `FORCE=1` overrides).
- **No extra verification runs without my OK** (2026-12-11: a session spent ~15 min running a suite 10× under synthetic CPU load, in the background, to "prove" a flake fixed). The gate is the project's lint plus its tests at the points above — nothing more. No soak or repeat loops ("N runs in a row"), no runs under artificial load, no long background checks I didn't ask for. A flaky test is proven fixed by a deterministic fixture that reproduces its cause and goes red first, not by re-running it. Never write a TODO/acceptance check that needs repeated runs to tick. If you think a longer check is worth it, ask with AskUserQuestion first and say how long it takes.
- Fixtures live with the project's existing tests (`*.test.ts` under Vitest or `node --test`, `busted`, …). Don't stand up a parallel harness.
- On a multi-bug sweep, every bug I actually fix still earns a fixture. Report any I could not cover, and why — don't quietly skip them.

**When it isn't a unit test** — layout, rendering, contrast, encoding, config drift — still leave something executable:

- DOM/visual → assert the measurement (geometry, computed style, overflow, contrast ratio), not the screenshot.
- Whole-file corruption (encoding, escaping, malformed markup) → a check that parses or greps the built artifact.
- Genuinely un-automatable → commit the reproduction steps as an explicitly skipped test naming the reason. That is the one sanctioned skip; it is not the same as skipping to go green.

## Shepherd TODO Files (persistent work lists)

Shepherd imports `TODO.md` from a project's root into that project's My List in the
dashboard. That list is my verification pass: I click each item off myself after
inspecting the work. Follow this contract in every project:

- **Persist the plan before you work it.** Whenever the work has more than one
  deliverable — a feature build, a refactor, or a bug-fix session/sweep — write every
  item to `TODO.md` at the project root *before* starting the first one. In-session
  todo/plan state dies with a `/clear`; this file is what survives. Append
  newly-discovered work items as you go.
- **Format:** one item per line, `- [ ] <text>`. Write each item so it's verifiable on
  its own by someone with no session context — name the behaviour and the place
  (`- [ ] Plan-limit alert fires once per whole percentage point (alerts.lua)`),
  not `- [ ] fix alerts`. One PHYSICAL line — never hard-wrap or indent-continue an
  item: Shepherd imports only the first line, so a wrapped item ships truncated
  mid-sentence. Long detail belongs in prose or the project's notes, not in the item.
- **Only checkbox lines exist to Shepherd.** Headings, prose, journal/"Cleared"
  narratives, and `- **bold**` bullets are all invisible to My List. A project may
  keep whatever notes it likes in TODO.md, but a bug or feature recorded only in
  prose was never recorded — it must also have its own `- [ ]`/`- [x]` line.
- **Bug fixes are items too, not just features.** Every bug fixed — a one-off or part
  of a sweep — gets its own `- [ ]` line the moment it's identified, worded for the
  broken behaviour like its regression fixture (ideally the same wording, so the list
  item, the fixture, and the fix correlate). Flip it to `[x]` only when the fix is in
  AND its fixture is green.
- **Append-only text.** Add new items at the end. Never reword, reorder, merge, or
  delete an existing item — the text is the item's identity in Shepherd, and editing
  it orphans my verification state. If an item was wrong, leave it and add a
  corrected one. The checkbox token is the only edit ever made to an existing line.
  Moving a finished item into a "Cleared"/changelog section, or striking it through,
  IS deleting it — Shepherd flags it as missing instead of done. The line keeps its
  place forever; only its checkbox token ever changes.
- **`- [x]` means "the automation finished this" — nothing more.** Flip `[ ]` → `[x]`
  only when you have actually completed and self-checked the item (code written,
  tests green). It surfaces in Shepherd as a "done" badge. It does NOT check the item
  off my list — my checkmark is set only by my own click, or by a checklist run I started
  from My List (**▶ Run selected**), which marks the items it finished (shown as ✓ by run;
  I can uncheck them). No other automation, hook, or file edit ever sets it. Never present
  `[x]` as final sign-off.
- **`- [~]` means "only a live run can check this".** Some items no test can prove —
  deploy and look at the panel, click through the running app, probe the live
  process. Write `(needs live run)` (or `(live check)`) in such an item's text when you
  add the line: My List shows it with a ▶ live run chip for its whole life, `[x]`
  included. When the work is in but the live run that proves it hasn't happened (a
  worktree can't deploy, say), flip `[ ]` → `[~]` (My List then lists it under To
  verify), and `[~]` → `[x]` once that run has passed. `[~]` is never done. Only the checkbox token
  changes: never add the marker to an existing line later, because that rewords it.
- **Never clear the list.** Don't delete `TODO.md` or strip completed items when the
  run ends — the done-but-unverified items are exactly what I walk through afterwards.
  I clear items after verifying them.
- **Worktrees.** A worktree session writes its items to TODO.md at *its own* root — that
  is the project root for that session. If the repo commits TODO.md, commit it with the
  branch and make sure `.gitattributes` has `TODO.md merge=union`, so appends from
  parallel branches merge without conflicts; if it doesn't, gitignore TODO.md so an
  untracked copy can't block `git worktree remove`. Shepherd's My List folds every
  worktree's TODO.md into the project's one tab — a line in several copies imports once,
  a branch-only line shows its branch until it reaches main — and a removed worktree's
  items stay there to be verified.

## Project plan (user stories, checks, `/pm`)

A project can carry a plan Shepherd tracks: `spec/product/spec.md` (how it works),
`spec/product/user-stories.md` (stories, each leading with a stable id: `- US-012: As a …`),
`spec/product/flows.md` (journeys, `## F-01 …`), and each story's acceptance checks as the
`TODO.md` lines that lead with its id. The `/pm` skill writes and maintains them (`/pm init` to
establish a plan; `plan`, `add`, `next`, `verify`, `status`, `report` after that).

- **A check is a `TODO.md` line that leads with its story's id**: `- [ ] US-012: A declined card
  keeps the form filled (checkout)`. Same contract as every other item: one physical line,
  append-only, only the checkbox token changes. A bug or a chore carries no id.
- **A stage is derived, never written.** `~/.claude/cc-pm.sh status` says where every story
  stands; never record a stage in a file, and never call a story verified. Only my own click in
  My List makes it Verified: ticking a box moves it to To verify.
- **Write the checks before the code** (`/pm plan US-012`): each check names a behaviour its test
  will carry, so the plan and the test-first rule are one step.
- **An ask no story covers is a scope question, not a task.** Name it; in a session I'm driving,
  `/pm add` places it. Never widen a story's meaning silently, and never renumber or reuse an id.
