# Claude Shepherd — User Stories

User stories derived from [spec.md](./spec.md) — reverse-engineered from the shipped app
(README + code), capturing what Claude Shepherd does as of 2026-10-04 (after the build program
and mining round 2) as demoable stories. Shepherd is a floating, always-on-top Mac fleet console
for **Claude Code** sessions — one tile per session, with control, observability, automation,
and governance from a single pane.

Stories are grouped by capability area and written in the canonical form
"As a `<role>`, I want `<capability>`, so that `<benefit>`". Three roles recur:
the **fleet operator** (supervising many Claude Code sessions at once), the
**developer** (focused on the work inside one session), and the **reviewer**
(looking at what the fleet did, for governance and accountability).

This is a living document we'll iterate on before extending the pattern to other
projects. Capabilities still in design (a routing topology view, role-addressed
delegation, idle/auto-spawn routing targets) are intentionally omitted until they ship.

Adopted into the project plan (`/pm`) on 2026-12-11. Each story leads with a stable id; ids are
never renumbered or reused. US-001 to US-207 are the stories as they stood, numbered in file
order with their words unchanged, and US-208 to US-227 add what shipped between 2026-11-30 and
2026-12-11. All of them shipped before the plan, so they are named in the baseline below and read
"Shipped before plan" until they get acceptance checks in `TODO.md`. The journeys are in
[flows.md](./flows.md), and the milestones in [spec.md](./spec.md).

<!-- plan-baseline: US-001..US-227 -->

## Fleet overview & status

- US-001: As a **fleet operator**, I want one always-on-top card per project — a repo's main checkout and its worktrees, or one folder — showing the instance that most needs me and a live color-coded status, so that I can see the whole fleet at a glance without hunting through windows.
- US-002: As a **fleet operator**, I want each session keyed by its session_id, so that two sessions in the same folder stay two distinct instances — each listed in its card's Instances view — even while they share one card.
- US-003: As a **fleet operator**, I want a tile to pulse red when its session needs permission or input, so that I can tell instantly which agent is blocked on me right now.
- US-004: As a **fleet operator**, I want a tile to turn green when its turn finishes, so that I know which sessions are ready for my next instruction.
- US-005: As a **fleet operator**, I want stale tiles to dim after ~90s of silence and disappear on SessionEnd, so that the grid reflects what's actually alive after a crash or clean exit.
- US-006: As a **fleet operator**, I want a "done" tile to self-heal back to "working" when the transcript shows the model resumed, so that an auto-continued turn isn't mistaken for one waiting on me.
- US-007: As a **fleet operator**, I want each tile to show time-in-state, the latest prompt, and the exact command being requested on an approval, so that I can triage what a session needs before opening it.
- US-008: As a **fleet operator**, I want a live "Doing:" activity peek from the selected session's transcript, so that I can see what an agent is currently working on without switching to it.
- US-009: As a **fleet operator**, I want duplicate "ghost" tiles left by /clear or restart auto-pruned by matching them to the same window, so that the grid stays clean without manual cleanup.
- US-010: As a **fleet operator**, I want a tool that failed (a Bash command that exited non-zero, an interrupted tool) to stop counting as in flight, so that automated sends to that session aren't refused until it happens to run another tool.
- US-011: As a **fleet operator**, I want a live Claude Code session that Shepherd's hooks never reported to show as a grey card in its own row, with its folder, busy/idle and "restart it to get live status", so that a session the panel can't track isn't forgotten.
- US-012: As a **fleet operator**, I want one banner (and a phone push when escalation push is on) once every local session has been idle for 15 minutes, armed again only when one works again, so that a fleet that ran out of work while I was away tells me once.
- US-013: As a **fleet operator**, I want an opt-in voice that speaks the fleet idle alert, and optionally the moment a session starts needing me, so that I hear it when I'm not looking at the screen.
- US-218: As a **fleet operator**, I want the 🐑 in the macOS menu bar to show how many sessions need me, even while the panel is hidden, so that I know when to look without opening it.
- US-219: As a **fleet operator**, I want an error card to lead with whose side failed (my network, the Mac asleep, an expired Claude login, or Claude's side) and what to do about it, so that I don't chase a fault that isn't mine.

## Projects & worktrees

- US-014: As a **fleet operator**, I want a repo's main checkout and its sibling worktrees to share one project card, so that parallel units of work on one project read as one project instead of unrelated tiles.
- US-015: As a **fleet operator**, I want a project card to show whichever instance most needs me, with its branch and a one-line summary of the others, so that I can triage a whole project from one card.
- US-016: As a **fleet operator**, I want a button in the top-right of every card that opens the project's Instances view, so that I can see every instance's status, branch and pending ask in one list and focus any of them.
- US-017: As a **fleet operator**, I want double-clicking a project card to jump to the instance that needs me most — the one blocked longest, then one still running, then the newest finished one I haven't looked at, else the one most recently active — so that one gesture always lands where I'm needed.
- US-018: As a **fleet operator**, I want a project card to read Working while any of its instances is still running, never Ready for you, so that a green card means the whole project is actually waiting on me.
- US-019: As a **fleet operator**, I want a finished instance to stop outranking the others once I've jumped to it, until it finishes again, so that double-click doesn't keep sending me back to results I've already read.
- US-020: As a **fleet operator**, I want the Instances view to list the repo's worktrees that have no session and open one in its editor with Claude, so that I can resume parked work without hunting for the folder.
- US-021: As a **fleet operator**, I want a folder nested inside a repo that isn't its own repo (a scratch folder) to keep its own card, so that unrelated work isn't folded into the project that happens to contain it.
- US-022: As a **developer**, I want the detail panel to stay on the instance I selected even when its card starts showing a different one, so that a nudge I'm typing never goes to the wrong worktree.
- US-023: As a **fleet operator**, I want to switch project cards off (`stacks.enabled`) and get one card per session back, so that I can fall back if folding ever gets in my way.
- US-024: As a **fleet operator**, I want a Claude tab that moved into its own worktree to show that worktree's branch on the project card and in Instances, so that I can tell my tabs apart and never reopen a worktree a tab is already working in.
- US-025: As a **developer**, I want a New worktree tab button that opens a Claude tab in the repo's window with the prompt to enter a named worktree already typed in, so that starting a parallel unit takes one form and one Return instead of a manual setup.
- US-026: As a **developer**, I want Open on an idle worktree under .claude/worktrees/ to resume it in a new tab of the repo's window, so that a parked unit comes back where the rest of the project's tabs live.
- US-027: As a **fleet operator**, I want Close on a session that shares its VS Code window to close just that session's Claude tab, so that I can clean up a finished tab without a keystroke that might hit the wrong one.
- US-028: As a **developer**, I want a worktree tab that finished its unit to ask me to merge instead of merging on its own, so that nothing reaches main without my say.
- US-029: As a **fleet operator**, I want a ready-to-merge card with a review — commits, changed files, the full diff, the session's summary and test claim — checked by Shepherd's own git, so that I can approve a merge from the panel with confidence.
- US-030: As a **fleet operator**, I want merges I approve in one repo to run one at a time in the order I clicked, so that parallel units never race each other into main.
- US-031: As a **developer**, I want Not yet to send my note back to the waiting tab, so that it can fix what I saw before asking again.
- US-032: As a **fleet operator**, I want a merged unit's tab to close by itself once Shepherd has confirmed the merge, so that finished tabs don't pile up in the window.
- US-033: As a **fleet operator**, I want a leftover claude process with no tab marked on its card with End session, so that it stops passing for a second tab and blocking the real one.
- US-034: As a **developer**, I want Jump to bring a session's own tab to the front, so that I land on the chat I meant in a window with several tabs.
- US-035: As a **developer**, I want to let a Claude session drive a batch of worktree units on my single approval, so that parallel work doesn't need me to open tabs, press Return and click every merge.
- US-036: As a **fleet operator**, I want to decide in the batch approval whether Claude may merge its units without my click, so that I keep the last word on main when I want it.
- US-037: As a **fleet operator**, I want a batch's merge permission to cover only each unit's own session and branch, and Stop batch to revoke it at once, so that the grant can't be stretched.
- US-038: As a **developer**, I want a session's question to flash on its card with its answers as buttons, and my click to answer it, so that a session waiting on me never waits for me to find its tab.
- US-039: As a **developer**, I want every card that waits on me to read Needs you with a red pulse and always offer a button, so that I never miss one and never face a red card with nothing to press.
- US-040: As a **developer**, I want Shepherd's messages inside its own panel instead of centre-screen overlays, so that nothing covers the windows I'm working in.
- US-214: As a **developer**, I want the Changes tab to show everything a worktree did since it branched (commits, uncommitted and new files) and its card and Instances row to carry a +N −M chip, so that I can see a unit's whole change at a glance.

## Merge evidence & batches

- US-041: As a **fleet operator**, I want my Merge click to carry the unit's own fast-forward of main even in Claude Code's auto mode, and the card to read Working while Shepherd is still checking the request, so that approving a merge in Shepherd is enough and a card only asks me when there's something to press.

- US-042: As a **fleet operator**, I want Shepherd to run a project's test suite itself in the worktree before a merge review calls the unit ready, one gate per repo at a time, so that "tests pass" is Shepherd's evidence rather than the session's claim.
- US-043: As a **fleet operator**, I want a gate that couldn't run (a locked suite, a missing command) reported as couldn't-run, never as a failure, so that I don't learn to dismiss red gates.
- US-044: As a **reviewer**, I want every merge request scanned for red flags in its diff and reviewed by a read-only headless model, with 🔎 Verify to run the same review on any session, so that a merge nobody read still gets a second pair of eyes.
- US-045: As a **fleet operator**, I want a red gate run again at the merge-base so the review splits the failures into already failing on main and new in this branch, so that a unit cut from a red main doesn't take the blame for main's failures.
- US-046: As a **developer**, I want a worktree session whose files overlap a merge that just landed to get one mailbox note saying main moved and to rebase before asking to merge, so that it learns before a red gate or a conflict tells it.
- US-047: As a **fleet operator**, I want a routine that checks main is green on my schedule and marks every card of the repo "⚠ main is red", with the failing lines, when it isn't, so that a main that broke between merges is caught before the next unit's gate.
- US-048: As a **fleet operator**, I want a merge on my batch grant to go through only on Shepherd's own gate pass (and the checker's, when it's on), so that my grant never rests on a session's word.
- US-049: As a **fleet operator**, I want a merge on my batch grant to wait for my click when its diff touches hook wiring, session instructions, the decision log, the shipped defaults, CI, migrations, lockfiles or Claude settings, deletes a tracked file, or drew a high-severity checker finding, so that my one approval covers the routine merges and the risky ones still come to me.
- US-050: As a **fleet operator**, I want a proposed batch's full briefs scanned for risky asks (force push, push to main, deleting or skipping tests, rm -rf, secrets, CI or deploy files, two units on one file) and each flag listed with its words in the review, without holding Approve, so that a risky line past the review's cut gets my eyes before the units run.
- US-051: As a **developer** driving a batch, I want `cc-fleet.sh propose --resume <id>` to collect an answer given after my `propose` stopped waiting, so that a late approval doesn't strand the batch.
- US-052: As a **developer** driving a batch, I want to be mailed the command that collects my batch's answer once it has sat uncollected for 30 seconds, so that an approved batch doesn't sit idle until someone asks what happened.
- US-208: As a **reviewer**, I want a unit's next merge review after my Not yet to lead with only what changed since, with per-file seen marks that reset when a file changes again, so that I re-review the fix instead of the whole branch.
- US-209: As a **reviewer**, I want to click lines in the merge review's diff to write notes that go back to the unit as one prompt with my Not yet, so that my feedback points at the exact code.
- US-210: As a **reviewer**, I want the merge checker to report, for each story check a branch ticks, whether the diff delivers it and has a test, and a green gate to say how many tests it saw, so that a green run with zero tests or an untested check shows before I merge.
- US-211: As a **fleet operator**, I want a batch unit's tab to open in its repo's VS Code window without that window coming to the front (on an older tab bridge, only once I've paused typing, with my own window given back), so that approving a batch never pulls a window up while I'm typing elsewhere.
- US-228: As a **developer**, I want a full test run that already passed on this exact code (the same commit, nothing uncommitted) to count wherever that same code is tested again (on main after a fast-forward, Shepherd's post-merge gate, a deploy, the installer), so that a unit pays for its suite once instead of six times.
- US-229: As a **developer**, I want Shepherd's own test suite to run its independent files several at a time, with the few that touch real state kept one at a time, and to print each file's time, so that a full run takes a couple of minutes instead of five to eight.
- US-230: As a **fleet operator**, I want a repo whose gate Shepherd doesn't run itself to count the unit's own run of its test command, captured by Shepherd's hook for that exact commit, as the gate's pass, so that a batch unit there merges on my grant without my click and without a second run.
- US-231: As a **fleet operator**, I want a before/after report per project of how long batch units take to build and to merge, how many merges went through on my grant versus my click, and how long sessions waited on me, from what Shepherd already records, so that I can tell whether a workflow change actually made the work land faster.
- US-232: As a **fleet operator**, I want a Speed tab beside Compare that shows, week by week across every project, how many batch units landed, how long they took from tab to merge, how many merged on my grant and how long sessions waited on me, with Shepherd's changelog entries marked on their weeks and a before/after view around any of them, so that I can see whether a change I made actually sped the work up.
- US-233: As a **fleet operator**, I want the batch units that are ready to merge at the same time stacked on top of main in Shepherd's own integration worktree, tested once together, and then released in order with no suite run of their own (falling back to one at a time when the stack conflicts or its test fails), so that five units land in minutes instead of waiting on five serial suite runs.

## Stop guards

- US-053: As a **developer**, I want a turn that ends by asking me a question in prose to be sent back once to ask it with AskUserQuestion, so that a question buried at the end of a report lands on the card as buttons instead of looking like a finished session.
- US-054: As a **reviewer**, I want a turn that claims done while its diff since main switches a test off, focuses one, deletes one or leaves a stub to be sent back once per commit with those lines, so that a suite that is green only because a test stopped running is caught before the merge request.
- US-055: As a **fleet operator**, I want a unit that says it's done, with commits ahead of main and no merge request, reminded once per commit to ask to merge (and told the finish steps again after a compaction), so that finished units don't sit forgotten in their worktrees.
- US-056: As a **developer**, I want every Stop guard to fire at most once per turn or commit, never in plan mode or where Shepherd isn't running, and to stand down for a mailbox message, so that a guard never loops or talks over real input.
- US-212: As a **reviewer**, I want red flags to catch a loosened test (lint or type suppressions, [skip ci], continue-on-error, --no-verify, raised timeouts or thresholds, swallowed exceptions, rewritten snapshots) in the merge checker and the done guard, so that a branch can't go green by weakening its checks.
- US-213: As a **developer**, I want a turn that says it's done while TODO.md lines it wrote are still open to be sent back once (its own switch, off by default), and a Settings switch for each of the four Stop guards, so that done means the work list agrees.

## Crossings between projects

- US-057: As a **fleet operator**, I want a ticket one project's session files for another to wait on the filing session's card as a red Needs you, with its exact title and body, until I approve it, so that projects never use Shepherd to talk to each other behind my back.
- US-058: As a **fleet operator**, I want every reply and close note on a ticket held the same way, on the card of the session that wrote it, so that nothing travels back between projects without me either.
- US-059: As a **fleet operator**, I want to edit a held crossing before I approve it, and the receiving session to see "(edited by Adam)" on what I changed, so that I translate what crosses instead of only allowing or blocking it.
- US-060: As a **fleet operator**, I want Deny to keep a crossing back and tell its session my note, at once if it's live or at its next start, so that the session knows why and doesn't try another way round.
- US-061: As a **fleet operator**, I want a crossing to wait for me however long it takes, through its session's /clear and end, and to show on the 🎫 board when its session has no card, so that nothing is lost or decided by a timeout.
- US-062: As a **developer**, I want only a ticket's filer, its holder and its target repo's sessions to take or read it -- a session's repo being where it launched, not where it cd'd -- so that a third project can't reach a ticket by its id.

## Session observability

- US-063: As a **fleet operator**, I want an errored tile to show a coarse cause badge (budget exceeded, timeout, runtime error, model error, user cancelled), so that I know why a session froze without reading its logs.
- US-064: As a **developer**, I want the panel to show a session's current plan and TODO list, so that I can see what the agent intends to do next.
- US-065: As a **fleet operator**, I want unlabeled tiles optionally auto-named from their first prompt, so that I can recognize sessions without relabeling each one by hand.
- US-066: As a **fleet operator**, I want a loop-watchdog badge when a session keeps repeating the same tool call, so that I can spot an agent stuck re-running a failing command.
- US-067: As a **fleet operator**, I want optional native macOS banners when a session needs me, finishes, or auto-approves a tool, so that I'm pulled back to it even when the panel isn't in front of me.
- US-068: As a **reviewer**, I want an optional post-run self-summary typed into a session after each turn, so that the running log carries a short record of what the agent just did.
- US-069: As a **fleet operator**, I want an optional clickable "PR #N open/merged" badge per repo, so that I can track a session's pull request status without leaving the panel.
- US-070: As a **fleet operator**, I want a host-stats strip (CPU/memory/disk/uptime/load) plus fleet idle-since in the insights overlay, so that I can tell when the machine is too pressured to take on more work.
- US-071: As a **fleet operator**, I want subagents and Workflow fan-outs listed in an Agents tab grouped by Workflow with a running/total rollup, so that I can see and drill into delegated background work.
- US-072: As a **fleet operator**, I want a tile to show a "⚙ N" pill and "Running N agents" while background subagents work, so that a busy session isn't mistaken for one idly waiting on me.
- US-073: As a **reviewer**, I want a 0–100 run score per session computed from the ledger with a trend sparkline, so that I can spot sessions whose quality is degrading.

## Controlling a session

- US-074: As a **developer**, I want to jump straight to a session's editor window from its tile, so that I can take over hands-on without searching my Spaces.
- US-075: As a **developer**, I want to approve or deny a pending permission prompt from the panel, so that I can unblock a session without switching to it.
- US-076: As a **developer**, I want a Stop button that interrupts the current turn, so that I can halt an agent going the wrong direction.
- US-077: As a **developer**, I want a one-click Continue when a session freezes on an API error, so that I can resume the same aborted turn instead of relaunching it.
- US-078: As a **developer**, I want a multi-line nudge box where Enter sends and Shift+Enter adds a newline, so that I can type or paste a multi-item instruction that arrives intact.
- US-079: As a **developer**, I want to paste an image into the nudge box and send it as an attachment, so that I can hand a session a screenshot or diagram.
- US-080: As a **developer**, I want to set a session's reasoning effort live from an Effort dropdown, so that I can dial a model up or down for the task at hand.
- US-081: As a **developer**, I want to switch a session's permission mode (Default/Accept edits/Plan) live, so that I can loosen or tighten autonomy without restarting it.
- US-082: As a **developer**, I want to switch a running session's model live from a Model dropdown reflecting what's actually running, so that I can change models mid-task without a fresh session.
- US-083: As a **developer**, I want Clear and Compact buttons with a confirm, so that I can reset or shrink a session's context safely from the panel.
- US-084: As a **fleet operator**, I want an Improve action that sends this repo's un-applied leaderboard insights to a session as a review-first prompt, so that I can fold in suggested improvements without blind wholesale edits.
- US-085: As a **developer**, I want Shepherd to refuse, and say why, any keystroke action for a session whose VS Code window holds other Claude sessions, so that a nudge, queued task or close meant for one tab never lands in another.
- US-086: As a **developer**, I want the Wants and Why lines clamped to two lines but click-to-expand, so that I can scan many tiles yet still read the full reasoning when I care.
- US-087: As a **fleet operator**, I want Shepherd to leave a session a message in its mailbox, handed over when its turn ends or at its next start and typed only into a window of its own, so that automation reaches a session mid-turn or in a shared window without keystrokes landing in the wrong tab.

## Headless approvals (the gate)

- US-088: As a **fleet operator**, I want a one-click "Headless approvals" switch that arms the gate and turns off every auto-policy, so that I can approve/deny reliably with no window focus or keystrokes.
- US-089: As a **fleet operator**, I want the gate to hold a configurable list of risky tools (Bash/Write/Edit/…) until I decide, so that an agent can't run a dangerous tool without my sign-off.
- US-090: As a **fleet operator**, I want headless approvals to work for both terminal and VS Code-extension sessions, so that my whole fleet is governable regardless of editor.
- US-091: As a **fleet operator**, I want to override the gated-tool list per session (Default/All/None/Custom), so that I can lock down a risky experiment while letting a trusted session run free.
- US-092: As a **fleet operator**, I want pattern allow/deny globs where deny always wins, so that I can pre-authorize safe commands and hard-block dangerous ones fleet-wide.
- US-093: As a **fleet operator**, I want the gate to fall back to Claude's native prompt if I don't answer in time, so that a session is never permanently wedged waiting on me.
- US-220: As a **fleet operator**, I want a prompt waiting on me to lead the card's detail panel, ahead of a merge review and a checker verdict that scrolls in its own capped box, so that the button I need is never below the panel's edge.

## Spawning sessions

- US-094: As a **fleet operator**, I want a New session modal to launch a session in a chosen folder and editor, so that I can start work from the panel without a terminal.
- US-095: As a **fleet operator**, I want to start a brand-new project that opens reliably past the cold-start/trust prompts and lands its initial task, so that a fresh folder actually starts working.
- US-096: As a **fleet operator**, I want savable presets that spawn a folder+editor+mode bundle in one click, so that I can relaunch a familiar setup instantly.
- US-097: As a **fleet operator**, I want fuzzy folder search over my project roots as I type, so that I can pick a project by a name fragment instead of a full path.
- US-098: As a **fleet operator**, I want a folder browser and recent-folder chips, so that I can find and reopen projects I work in often.
- US-099: As a **fleet operator**, I want to choose the editor (Terminal/Kitty/VS Code/Cursor) and permission mode at spawn, so that each session starts the way that task needs.
- US-100: As a **fleet operator**, I want spawning to be dry-run until I explicitly opt in, so that I can preview the exact launch command before anything actually runs.
- US-101: As a **fleet operator**, I want Shepherd-spawned local sessions to register Claude Code Remote Control automatically, so that I can drive them from claude.ai or mobile with no extra step.
- US-215: As a **fleet operator**, I want Start new project to be a four-step wizard (Where, Name, GitHub on my account or an org and private by default, Start) that refuses a taken name or a folder with files before anything is made, so that a new project starts with its folder, first commit and repo in one go.
- US-216: As a **fleet operator**, I want a new VS Code project's first prompt pasted only once its Claude session has started, so that a slow extension start never swallows the prompt.
- US-217: As a **fleet operator**, I want a project I choose to keep a Claude Remote Control server in its main checkout, with sessions started from the Claude app marked 📱 from phone on its card, so that I can start work in that project from my phone.

## Providers & models

- US-102: As a **fleet operator**, I want named provider profiles that inject env vars + a model id into the launch, so that I can run sessions against different models and backends.
- US-103: As a **fleet operator**, I want gateway providers that set a base URL to an Anthropic-compatible endpoint, so that I can run Gemini/OpenAI/local models through LiteLLM while keeping Shepherd's controls.
- US-104: As a **fleet operator**, I want providers to reference an env-var name for the key rather than store the secret, so that my API keys never live in Shepherd's config or process.
- US-105: As a **fleet operator**, I want the tile to badge the model that's actually running, so that I can confirm at a glance which backend a session is on.

## Automation & policies

- US-106: As a **fleet operator**, I want one settings file (and a ⚙ Settings panel) governing all automatic behavior, with only a few named conveniences on before I opt in and a fresh install's defaults spelled out, so that I always know what can act on my fleet.
- US-107: As a **fleet operator**, I want escalation that nags harder (stronger pulse, optional sound/push) when an approval waits too long, so that a forgotten prompt eventually gets my attention.
- US-108: As a **fleet operator**, I want optional focus-pop of the editor when a session completes or needs approval, so that the right window comes forward at the moment it matters.
- US-109: As a **fleet operator**, I want a per-session risk indicator computed from its ledger history, so that I can notice a session accumulating denials and odd behavior.
- US-110: As a **fleet operator**, I want collision warnings when two active sessions share a working directory, so that two agents don't silently clobber each other's edits.
- US-111: As a **fleet operator**, I want a Drain action that finishes the current turn then closes a session, so that I can retire a session without interrupting its work.
- US-112: As a **fleet operator**, I want manual and automatic respawn of a session frozen mid-turn, capped per folder, so that a crashed run recovers without me and a crash-loop can't thrash.
- US-113: As a **fleet operator**, I want optional Auto-Continue that resumes a session frozen on an API error, capped per folder, so that transient connection failures recover hands-free.

## The coach

- US-114: As a **fleet operator**, I want a coach that reads a repo's recent sessions (weekly, on enough new evidence, or from a 🧭 Coach button) and proposes up to five CLAUDE.md edits with their evidence, so that the corrections I keep making become instructions sessions read.
- US-115: As a **fleet operator**, I want Apply to write and commit CLAUDE.md alone, refused if the file changed since the coach read it or has uncommitted edits, and Undo to take an applied edit back in a commit of its own, so that a suggestion can never clobber my file and every change is reversible.
- US-116: As a **fleet operator**, I want every Apply, Skip (with an optional one-line why) and Undo kept in a lessons ledger the next run reads, so that an applied suggestion isn't proposed again and a skipped one comes back only with new evidence.
- US-117: As a **reviewer**, I want each applied edit judged on the sessions since (working, still seen with quotes, or no data yet) and a Sharpen that reruns the coach on that edit alone, so that I can tell which instructions work and improve the ones that don't.
- US-118: As a **developer**, I want `cc-lesson.sh "<one line>"` to file a lesson for my repo's next coach run, and enough new evidence to start a run before its weekly day (under a daily dollar cap), so that a lesson learned mid-session reaches the coach without waiting a week.
- US-119: As a **fleet operator**, I want the coach to review the repo's Claude Code auto-memory (delete, rewrite, keep or promote a note into CLAUDE.md) with a backup and Undo, so that stale memory stops steering sessions.
- US-120: As a **fleet operator**, I want a lesson learned in two or more repos proposed as one rule for a marked block in my global ~/.claude/CLAUDE.md, applied only on my click with a backup and Undo, so that a lesson every repo learns is written once for all of them.

## Fleet navigation & bulk actions

- US-121: As a **fleet operator**, I want a search bar that filters the grid by name/project/status/group as I type, so that I can find a session fast in a large fleet.
- US-122: As a **fleet operator**, I want to tag sessions into named groups and scope the grid to one, so that I can supervise a cohort of related sessions together.
- US-123: As a **fleet operator**, I want bulk Approve all / Stop all over the currently visible sessions, so that I can act on many sessions at once instead of one by one.
- US-124: As a **fleet operator**, I want the Fleet bar to shrink its buttons rather than wrap to a second row, so that a narrow panel keeps the whole fleet row on one line.
- US-125: As a **fleet operator**, I want a custom persistent relabel per project keyed to its launch folder, so that a tile keeps a meaningful name across reloads, respawns, and directory changes.

## Global hotkeys

- US-126: As a **fleet operator**, I want a hotkey to approve the front approval from any app, so that I can unblock the waiting session without raising the panel.
- US-127: As a **fleet operator**, I want a hotkey that jumps to the session that most needs me (approval, then error, then stall), so that I always land on the most urgent one first.
- US-128: As a **fleet operator**, I want hotkeys to cycle-jump sessions, spawn a new one, and show/hide the panel, so that I can drive the fleet from the keyboard.
- US-129: As a **fleet operator**, I want every hotkey remappable in config with a live in-panel legend, so that I can avoid conflicts and never forget the bindings.
- US-221: As a **fleet operator**, I want ⌘⌥G to open a list of every session where typing a few letters and Return jumps to one, so that I can reach any session from the keyboard.

## Audit log & governance

- US-130: As a **reviewer**, I want an opt-in append-only JSONL ledger of session lifecycle, prompts, tool requests, and gate decisions with provenance, so that I have an accountable record of what the fleet did.
- US-131: As a **reviewer**, I want a Fleet insights overlay aggregating turns, approval/denial rates, decision provenance, and time the fleet spent blocked on me, so that I can see where my attention is the bottleneck.
- US-132: As a **fleet operator**, I want a notification-history view of what fired while I was away, so that I can catch up on escalations, stalls, and auto-actions I missed.
- US-133: As a **reviewer**, I want a one-click shift report rolling up what the fleet did over a window, so that I can summarize unattended activity and copy it out.
- US-134: As a **reviewer**, I want a session-history browser with filter/sort/pin and scoped multi-select delete of the recorded history (never Claude's transcripts), listing every transcript Claude Code still has beside the ledger's sessions, so that I can review, prune and find any past conversation in one place.
- US-135: As a **reviewer**, I want per-row redact/export/purge and a GC'd retention policy on the ledger, so that I can keep the record useful without it growing unbounded or leaking sensitive lines.
- US-136: As a **reviewer**, I want session-lineage rollups for auto-respawns and /clears, so that I can recognize a crash-loop survivor instead of seeing a churn of unrelated session ids.
- US-137: As a **fleet operator**, I want to search every live and dead session's transcript Claude Code still has and the ledger, so that I can answer "which session touched this file?" across the fleet.
- US-138: As a **reviewer**, I want a "Review activity" prompt that sends a ledger slice to a session as a read-only governance review, so that an agent can assess risky actions without editing anything.

## Past sessions & transcripts

- US-139: As a **reviewer**, I want to ask any session a question (live or long finished) from its detail panel, a fleet-search hit or a History row, answered by a read-only fork of its own conversation, so that I learn what it did or why without interrupting it or reviving it.
- US-140: As a **developer**, I want ↻ Resume on a History row to reopen a past session with its conversation, as its VS Code tab or with claude -r, only once Shepherd has verified it isn't running anywhere, so that I pick up last week's work without forking a session that's still live.

## Token & usage tracking

- US-141: As a **fleet operator**, I want a per-tile context-fullness bar with a numeric percent, so that I can tell which session to /compact before it auto-compacts.
- US-142: As a **fleet operator**, I want a fleet token total and an estimated API-equivalent dollar figure in the footer, so that I can gauge overall consumption at a glance.
- US-143: As a **fleet operator**, I want real plan-window (5h and weekly) utilization bars from my Claude login, so that I can see how close I am to my usage limits.
- US-144: As a **fleet operator**, I want all usage read locally from transcripts with the plan call being a metadata-only request, so that monitoring usage spends no model tokens.

## Working with a session's project

- US-145: As a **developer**, I want a Changes tab showing the session folder's git status with click-to-expand colorized diffs, so that I can review what an agent changed without leaving the panel.
- US-146: As a **developer**, I want a Transcript tab with recent turns and search, so that I can read back what happened in a session.
- US-147: As a **developer**, I want a Rewind tab of checkpoints and recorded activity, so that I can revisit a session's earlier states.
- US-148: As a **developer**, I want a Decisions tab showing the session's recent gate decisions with provenance, so that I can see what the gate has been doing right where I act.
- US-149: As a **developer**, I want a project-aware User Stories tab to view and edit spec/product/user-stories.md grouped by capability area, so that I can keep a project's stories current from inside Shepherd.
- US-150: As a **developer**, I want a soft warning on any story missing the mandatory "so that", so that I keep stories in the canonical form without it blocking my save.
- US-151: As a **developer**, I want story saves hash-guarded against external edits and written atomically with non-story content preserved verbatim, so that editing stories can never corrupt or clobber my file.
- US-152: As a **developer**, I want an Export action that archives a session's transcript plus metadata and reveals it in Finder, so that I can keep a record of a finished session.
- US-227: As a **developer**, I want a Compare tab that sets my week's commits and lines beside up to five GitHub users', so that I can see how my output compares.

## Remote sessions (SSH bridge)

- US-153: As a **fleet operator**, I want SSH-provider sessions running on a remote box to appear as live ⇄ tiles, so that I can monitor remote agents alongside local ones.
- US-154: As a **fleet operator**, I want remote tiles to be headless-only with approve/deny routed back as nonce-bound decision files, so that I can govern remote sessions safely without keystroke control.
- US-155: As a **fleet operator**, I want a stalled remote sync to show "bridge offline" on the tile, so that I don't trust a stale remote status as current.

## Reference catalogs (MCPs & Skills)

- US-156: As a **fleet operator**, I want a read-only catalog of installed MCP servers with scope/transport/command but never secret values, so that I can see what's configured without exposing credentials.
- US-157: As a **fleet operator**, I want an on-demand re-check that merges live connector health (connected/failed/needs-auth) into the list, so that I can confirm my MCPs are actually working.
- US-158: As a **fleet operator**, I want a list of my skills and slash commands plus the CLI's built-ins, so that I can see what capabilities are available to my sessions.
- US-159: As a **fleet operator**, I want a CLI-tools panel showing each external dependency as installed/missing with its resolved path, so that I can tell what's set up and what falls back.

## Worklist (My List)

- US-160: As a **fleet operator**, I want a built-in checklist that swaps in over the tiles, so that I can track my own to-dos without leaving the panel.
- US-161: As a **fleet operator**, I want a global list plus one tab per project that has a live session OR a saved list, persisted by launch-folder identity, so that a project's to-dos never disappear when its window is idle or closed.
- US-162: As a **fleet operator**, I want to add, check, delete, and clear worklist items, so that I can manage my list without leaving the panel.
- US-163: As a **fleet operator**, I want one modal that captures an item's subject, details, and expected date, so that a to-do carries its context instead of being a bare line of text.
- US-164: As a **fleet operator**, I want to nudge an item's expected date a day at a time with ◀ ▶, so that I can reschedule without opening the date picker.
- US-165: As a **fleet operator**, I want a checklist of sub-steps inside an item that saves the moment I tick one, so that I can check off mini pieces as I go without losing progress.
- US-166: As a **fleet operator**, I want each list row to show its date (amber today, red overdue) and its checklist progress, so that I can see what's pressing at a glance.
- US-167: As a **fleet operator**, I want a read-only MASTER tab that rolls every open item up by date priority, tagged with its list, so that I can see everything I owe across projects in one place.
- US-168: As a **fleet operator**, I want to tick an item done from MASTER and have it write to its own list, so that I can clear work from the rollup without switching tabs.
- US-169: As a **fleet operator**, I want clicking a MASTER row to jump to that item's tab with the item open, so that the rollup is a way in, not a dead end.
- US-170: As a **fleet operator**, I want a MASTER "Recently completed" drawer showing what I finished in the last 7 days across all lists, so that I can review recent progress without hunting through each scope's Done.
- US-171: As a **fleet operator**, I want each scope's Done area ordered by due date, so that completed work reads in a predictable order.
- US-172: As a **fleet operator**, I want every Done row to show both the date it was expected and the date I actually finished it, so that I can see whether I hit my own deadlines.
- US-173: As a **fleet operator**, I want to paste text into any modal field (subject, details, a step), so that I can drop in context without it landing in the nudge box.
- US-174: As a **fleet operator**, I want a repo's main checkout and its worktrees to share one My List tab that imports every worktree's TODO.md, so that I verify a project's work in one place however many branches are in flight.
- US-175: As a **fleet operator**, I want a TODO line that appears in several worktrees' copies to import once, so that a repo that commits TODO.md doesn't hand me every item again per worktree.
- US-176: As a **fleet operator**, I want a line that exists only on a branch to show that branch until it reaches main, so that I know which unit of work it belongs to.
- US-177: As a **fleet operator**, I want a removed worktree's items to stay in My List instead of being flagged missing, so that finishing and removing a worktree never loses what I still have to verify.
- US-178: As a **fleet operator**, I want ▶ Run… to work through items I pick one at a time, each in a fresh session in the repo's main checkout with its brief typed in for me to send, and its tab closed once the item is done, so that a list of small jobs gets done while I verify.
- US-179: As a **fleet operator**, I want a run I started to set my checkmark (✓ by run) only on Shepherd's own evidence (the box ticked in its file and a turn that did something, or the item's own session reporting done) and never on import, so that a checkmark still means I, or a run I started, checked it.
- US-180: As a **fleet operator**, I want a run to stop after three items in a row finish nothing, and to pause for a live-run item, a blocked report or a batch in the repo, so that a run never churns through my list unattended.
- US-181: As a **fleet operator**, I want To do / To verify / All lanes under the import row, with Mark all marking only the lane I'm looking at, so that the work an automation says it finished doesn't bury the work still to do.
- US-182: As a **fleet operator**, I want a `[~]` line (the work is in, only a live run is left) to sit in To verify, so that what waits on my live check is with the rest of what waits on me.
- US-183: As a **fleet operator**, I want a heads-up on a project's card and a count on 📋 My List once 30 items wait for my check or one has waited a day, with one banner per crossing, so that I look before the pile grows to hundreds.
- US-184: As a **fleet operator**, I want double-clicking a card that shows that heads-up to open My List on that project's To verify lane, so that the alert takes me straight to what to review.

## Project plan

- US-185: As a **developer**, I want a `/pm init` interview that scopes a project into a spec, user stories with stable ids and journeys — adopting a spec that already exists, or reverse-engineering one from the code — so that every project starts from an agreed plan instead of a chat I have to remember.
- US-186: As a **developer**, I want a story's acceptance checks to be the TODO.md lines that lead with its id, so that the work list I already verify is also the evidence a story is done.
- US-187: As a **fleet operator**, I want each story's stage derived from its checks and from my own My List checkmarks, never typed, so that Verified means I looked and not that a session said so.
- US-188: As a **fleet operator**, I want a check marked only by a Run selected run to leave its story at To verify, so that a session doing an item is never mistaken for me checking it.
- US-189: As a **fleet operator**, I want a story I verified more than ten days ago to still read Verified after My List archives its items, so that the plan doesn't forget finished work.
- US-190: As a **fleet operator**, I want stories that shipped before the plan was adopted named in one baseline comment, so that an adopted project's shipped work doesn't read as not started.
- US-191: As a **fleet operator**, I want the Plan tab to show every story's id, stage and checks, a roll-up per area and the journeys, from the project's main checkout whichever instance I select, so that one card shows one plan.
- US-192: As a **fleet operator**, I want a quiet chip on a project's card with verified/total stories and what has drifted, refreshed only when My List or a plan file changes, so that I see progress without it ever ranking a card or costing a tick.
- US-193: As a **developer**, I want `/pm add` to place a new ask against the spec — already covered, a change, a new story, or against a non-goal — and to ask me before scope grows, so that scope creep is a decision and not an accident.
- US-194: As a **developer**, I want `/pm next`, `/pm verify`, `/pm status` and `/pm report` to say what to build next, gather the evidence behind a story's checks, and write where things stand for me or a stakeholder, so that the project is managed even though nobody else manages it.
- US-195: As a **developer**, I want a session in a project with a plan told at start that a TODO.md item serving a story leads with its id, so that sessions keep the plan linked without my reminding them.
- US-196: As a **developer**, I want `cc-pm.sh status` to be the one place the stage rule lives, read-only and limited to a session's own project, so that the skill and the panel can never disagree and no project reads another's plan through it.
- US-197: As a **fleet operator**, I want the installers to ship the `/pm` skill into ~/.claude/skills without ever touching a same-named skill that isn't Shepherd's, so that a coworker's install gets the project manager and keeps their own skills.
- US-224: As a **developer**, I want a story's own line to say that it waits on another story, is dropped, or is parked until a condition holds, so that the plan shows what's blocked or set aside without deleting anything.
- US-225: As a **developer**, I want `/pm close <milestone>` to give a verdict (accepted, with open items, or not accepted), propose lessons and DECISIONS.md entries, and change no stage, so that a milestone ends with a record instead of a guess.
- US-226: As a **fleet operator**, I want `/pm verify --walk` to turn the To verify lane into one ordered manual pass, grouped by what has to be running, so that I can verify a pile of finished work in one sitting.

## Keeping the Mac & fleet running

- US-198: As a **fleet operator**, I want a ☕ keep-awake toggle that prevents sleep even with the lid closed, so that long unattended agent runs aren't interrupted.
- US-199: As a **fleet operator**, I want a 🔒 soft-lock overlay that blocks input while everything keeps running, so that I can step away with the fleet working and casual access deterred.
- US-200: As a **fleet operator**, I want a force-unlock chord and release on quit/reboot, so that a typo at the lock screen can never lock me out.

## Personalization & ergonomics

- US-201: As a **fleet operator**, I want to hide detail-panel tabs I don't use and have my last-open tab remembered per project, so that the panel shows only what I care about.
- US-202: As a **developer**, I want AskUserQuestion options rendered as clickable buttons, answered through the cc-ask.sh hook (which hands my answer to Claude, so no picker is involved) and, when the hook isn't holding the question, driven directly on Kitty or jumped to on VS Code, so that I can answer an agent's question from the panel whatever its editor.
- US-203: As a **fleet operator**, I want selectable themes, so that the panel fits how I like to work.
- US-204: As a **fleet operator**, I want a Stream Deck integration mirroring panel actions, so that I can drive the fleet from physical keys.

## Install & first run

- US-205: As a **fleet operator**, I want a ~5-minute install plus an optional Dock launcher and launch-on-startup, so that I can get Shepherd running and keep it running with little setup.
- US-206: As a **fleet operator**, I want a way to test the panel without Claude and confirm my hook payloads once, so that I can verify the setup before relying on it for real sessions.
- US-207: As a **fleet operator**, I want an always-reliable menu-bar 🐑 icon to show the panel, so that I can bring it back even after a native Dock-minimize.
- US-222: As a **fleet operator**, I want Claude Code's own commit attribution off in the settings a fresh install writes, while the installer keeps an attribution setting I already chose, so that commits read as mine without overriding my own choice.
- US-223: As a **fleet operator**, I want Diagnostics to warn when the headless claude Shepherd runs (checker, coach, audit) is older than the one my sessions run, so that its reviews never run on a stale CLI.
