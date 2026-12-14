# Changelog

Notable changes to Claude Shepherd. Format loosely follows
[Keep a Changelog](https://keepachangelog.com/); this is a personal tool with no
versioned releases, so entries are dated. Earlier history is in `git log`.

## 2026-12-14 — Merge trains: units ready together are tested once

- **Units ready to merge together are tested once.** A review of a five-unit Chargeback Sentinel
  batch found 30 of its 47 minutes in the merges: each unit waited for the one ahead, then rebased
  and ran the 3.6-minute suite on its own. Now the units approved and ready in one repo at the same
  moment form a train: Shepherd stacks them on the base in its own scratch worktree (with the repo's
  `.worktreeinclude` files), runs the test command once, and releases them in order with a
  train-tested approval -- rebase and fast-forward, no suite run each. Once the last lands, the base
  must hold exactly the tested code, or the command runs on it. A unit that conflicts merges alone
  after; a red train falls back to one at a time. `merge.train.enabled` turns it off.
- Fixed: a unit's test run whose output went past Claude Code's 30,000-character cut didn't count as
  its capture gate's pass (the summary was cut off), so its merge waited for your click. The summary
  is now read from the full output Claude Code saves.
- Compare calls GitHub one call at a time, a second apart, and stops at the first rate-limited
  answer; it had tripped GitHub's secondary rate limit 6 times in 5 days.

## 2026-12-11 — Faster builds: a parallel suite, one run per commit, captured gates

- **The full suite runs six suites at a time.** One run dropped from 5–8 minutes to about 1:45,
  with the same checks in every suite. Output still prints whole, in list order, with each suite's
  time and the slowest ones at the end. Suites that touch real state (the real `make`,
  Hammerspoon) still run alone. `CC_TEST_JOBS` sets how many at once.
- **A full run that passed on this exact code counts again.** `make test` on a clean commit whose
  suite already passed says so and runs nothing (`FORCE=1` runs it anyway); that covers main after
  a fast-forward, `make setup` and `make deploy` on the same code. Shepherd's post-merge gate skips
  itself when main is the commit its pre-merge gate passed. A unit's full runs drop from about six
  to two.
- **A unit's own test run can be its gate's pass (a capture gate).** A `merge.gates` entry with
  `"capture": "<command>"` doesn't run anything: Shepherd's hook records the unit's own run of that
  command, and it counts when it ran in the unit's worktree, on a clean tree, at the commit asking to
  merge, and its output shows tests passing. A batch grant then merges without your click. Set up for
  Chargeback Sentinel (`deno task test`).
- Fixed: the mail waiter claimed a slash-command message and put it back on every poll, and it
  could stay on after its claude was gone when macOS handed that pid to another process.

## 2026-12-11 — M1: known gaps closed

- **A merge review survives the unit's `/clear`.** Your seen marks, the line notes you haven't
  sent and the "since your Not yet" view used to live in files tied to the session, and a `/clear`
  (a new session) lost them. They now belong to the unit (its worktree): the next review still
  leads with what changed since your Not yet, files you marked stay folded unless they changed,
  and unsent notes go with your next Not yet (notes already sent never go twice). They're dropped
  when the unit merges or you dismiss its finished request.
- **An idle session gets its mailbox message without typing.** A message Shepherd left an idle
  session was typed into its window, and in a VS Code window shared with other sessions it just
  waited. A new background hook, `cc-rewake.sh` (on Stop and SessionStart), now wakes that one
  session with the message, shared window or not. While it's waiting, Shepherd types nothing; if
  a message still sits there 20 seconds after it was left, the old behaviour takes over.
  `"mailbox": { "rewake": false }` turns it off. **Run `make setup` once** to wire the new hook.
- **The approval gate takes a late answer.** An Approve or Deny that landed just as the gate's
  wait ran out was dropped, and the session fell back to Claude Code's own prompt. The gate now
  looks once more before giving up.
- Two tests that failed now and then under load (a batch's pre-flight line, the gate's timeout)
  wait by the clock and measure the right thing, each with a fixture that reproduces the slow machine.

## 2026-12-11 — The checker's verdict box scrolls

- Fixed: under a merged branch's review, the checker's verdict (story checks, a dozen red flags)
  grew into one long green block that filled the detail panel. It now stops at the review box's
  height and scrolls; a short verdict still takes only the room it needs.

## 2026-12-09 — A waiting prompt leads the detail panel

- Fixed: a card waiting on you could hide what to press. Once a merge had been approved, its
  checker verdict (story checks, red flags) moved out of the review's capped box into a block with
  no height limit, and pushed the **Wants:** line and **Approve / Deny** below the panel's bottom
  edge. Now, while a prompt waits on the card (the hands-free gate, Claude Code's own prompt held
  for the card, or a held question), it and its buttons come first, and the merge review and the
  checker's verdict follow below the buttons. They move back once it's answered. A note you're
  typing in the review stays put until you click away.

## 2026-12-08 — A batch's unit tabs open without pulling their window forward

- A batch unit's tab used to bring its repo's VS Code window to the front (the Claude extension
  opens a tab only in the window in front), so approving a batch and switching to something else
  meant a window jumping up mid-typing. The **tab bridge 0.7.0** opens the unit's empty tab from
  inside the window instead, tagged as the unit's, and nothing comes forward. It types nothing
  into the tab, and it refuses a unit that already has one, so a retry never makes two.
- A window still on an older bridge comes forward as before, but only once you've paused (no key
  or mouse input for 3 seconds, or a minute at most), and the window you were in gets the front
  back right after. **Developer: Reload Window** once in a repo's window moves it to 0.7.0.

## 2026-12-07 — Mining round 5: review, safety, the fleet, the phone and `/pm`

- **Merge review.** The **Changes tab** shows everything a worktree did since it branched (commits,
  uncommitted and new files), and its card and Instances row carry a **+N −M** chip
  (`branchDiff.enabled`, `branchDiff.refreshSeconds`: default 120, at least 30). After **Not yet**,
  the unit's next review leads with only what changed since, with per-file seen marks, and **line
  notes** on the diff go back to the unit as one prompt. A green gate says how many tests its output
  showed, and *green, but no tests seen* in the warning colour. For a branch that ticks story-id
  TODO lines, the checker reports per check whether the diff delivers it and has a test (report
  only).
- **Safety.** Red flags (the merge checker and the fakeDone Stop guard) now also catch a loosened
  test: lint/type suppressions, `[skip ci]`, `continue-on-error`, `--no-verify`, raised timeouts or
  thresholds, swallowed exceptions, rewritten snapshots. A new Stop guard, `stopGuards.openItems`
  (off by default), sends back once a turn that says done while TODO.md lines it wrote are still
  `[ ]`. Settings → Approvals → Stop guards has a switch for each of the four guards.
- **Attribution.** Claude Code's own attribution is off in `defaults/claude-settings.json`, so no
  session adds a `Co-Authored-By` trailer; the installer keeps an attribution setting you already
  have untouched. Diagnostics warns when the headless claude Shepherd runs (checker, coach, audit)
  is older than your sessions' claude.
- **Fleet.** **⌘⌥G** opens a list of every session; type a few letters and press Return to jump.
  The 🐑 in the menu bar shows how many sessions need you, even while the panel is hidden.
- **Start sessions from your phone.** Per project, off by default: right-click its card → **Phone
  can start sessions here**. Shepherd keeps one `claude remote-control --spawn same-dir` running in
  the project's main checkout, and a session started that way reads **📱 from phone**. Anyone signed
  in to your claude.ai account can then start sessions on this Mac, so turn it on only where that's
  acceptable. See
  [Start sessions from your phone](docs/providers-and-integrations.md#start-sessions-from-your-phone).
- **`/pm`.** A story can wait on another (`_(after US-012)_` reads Waiting, and `/pm next` skips
  it), be dropped (`_(dropped: why)_` leaves the counts) or be parked with a "when".
  `/pm close <milestone>` gives a verdict (accepted, with open items, or not accepted), proposes
  lessons and DECISIONS.md entries, and writes `spec/product/close-outs.md`. `/pm verify --walk`
  turns the To verify lane into one ordered manual pass.

## 2026-12-07 — Start new project is a wizard, with a GitHub repo

- **Start new project** in the New session dialog is now four steps: **Where** (the folder the
  project goes in), **Name** (with the folder and the GitHub repo name it will get, checked as you
  type), **GitHub** (on by default, under your own account, or pick one of your orgs; private
  unless you pick public) and **Start** (a summary, the launch options, and **Scope it first**,
  which starts the session on `/pm init`).
- `cc-newproject.sh` does the work: a folder with `README.md`, `.gitignore` and `.gitattributes`,
  a first commit on `main`, then `gh repo create` and a push. A taken repo name, an unreachable
  GitHub or a folder that already has files refuses **before anything is made**, and the wizard goes
  back to the step to fix. If the repo can't be made after the folder was, the session still starts
  and a toast says why.
- The owners come from `gh` (the account it's signed in as, then the orgs you're an active member
  of); an org that doesn't let you create repos is listed but can't be picked. Without `gh`, or
  signed out, the GitHub step says so and the project is made without a repo.
- Fixed: a working session's card read **Heads-up** when an old merge request of its had landed
  outside Shepherd. An acknowledge-only merge notice no longer takes a working card's word; it shows
  once the turn ends.

## 2026-12-05 — The project plan and `/pm`

- New (Adam: "I do not have a project manager"): the **`/pm` skill** does that job on the repo a
  session is in. `/pm init` interviews, or adopts a spec that is already there, or reverse-engineers
  one from existing code, and writes `spec/product/spec.md`, user stories that lead with stable ids
  (`US-012`) and journeys in `flows.md` (`F-01`). `plan` writes a story's acceptance checks, `add`
  places a new ask against scope and asks before scope grows, `next` recommends the next units,
  `verify` gathers the evidence behind a story's checks, `status` and `report` say where things
  stand. It starts from `/pm` or from plain words.
- A story's **acceptance checks are the `TODO.md` lines that lead with its id**, so My List, your
  own checkmark and `(needs live run)` apply to them unchanged. Its **stage is derived, never typed**:
  Scoped, Planned, In progress, To verify, Verified. Verified means you checked off every check
  yourself; a session's `[x]`, or a Run selected mark, leaves it at To verify.
- The stories tab is now the **Plan** tab: each story's id, stage and checks, a roll-up per area,
  the journeys, and what waits on your click. It reads the project's **main checkout**, whichever
  instance you select (it used to read the session's cwd, so a worktree or a subfolder showed
  another copy or no tab).
- A project with a plan carries a quiet chip on its card, **📐 9/24 ✔**, plus anything that has
  drifted. It never makes a card need you, and a quiet tick costs nothing: it refreshes only when
  My List or a plan file changes.
- `cc-pm.sh status` is the one place the stage rule lives; the skill and the panel both read it.
  Read-only, and from inside a session it reads only that session's own project.
- Sessions in a project whose stories carry ids are told the convention at start.
- The installers can ship a Claude Code skill (`SHIPPED`'s `skill` tag) and never touch a
  same-named skill that isn't Shepherd's. See [The project plan](docs/project-plan.md).

## 2026-11-30 — Whose side an error is on; copying text out of the panel

- An error card now leads with whose side failed instead of `[runtime error]`: **📡 Your network**
  (DNS, no route), **💤 Mac slept mid-reply**, **🔑 Claude login expired**, or **☁️ Claude's side**
  (a 5xx or overloaded). The detail pane adds what to do about it. An error that could be either
  side (`ECONNRESET`, "the response stopped arriving") keeps the old wording.
- Text in the detail pane can be selected, and **⌘C** copies it (the panel never receives the
  normal Copy command, so it goes the way ⌘V already does). Buttons, tabs and cards stay
  unselectable.

## 2026-11-19 — Claude Code's own prompts and plans, answered on the card (off by default)

- New (Adam's call, built switched off): with **Answer Claude Code's own prompts in Shepherd** on
  (Settings → Approvals, `native.enabled`), the `cc-native.sh` hook (`PermissionRequest`) waits
  beside the tab's own permission dialog. The card's Approve and Deny (with its reason) answer it
  through `~/.claude/cc-native/<key>.<nonce>.answer`, bound to the nonce on the status file. Nothing
  is typed, so a shared VS Code window takes them too, and so do ⌘⌥A and Approve all.
- A plan (`ExitPlanMode`) shows its text, capped, with **Approve · Auto / Accept edits / Ask before
  edits** and **Keep planning**. Claude Code ignores a plan's bare allow, so the answer hands the
  plan back as given with a `setMode` update.
- The tab's dialog stays up after a card answer, and the toast says to ignore it. When the tab
  answers first, the hook sees the tool's result in the transcript and lets go. It also lets go
  for a newer prompt, a stopped Shepherd, or the wait (`native.waitSeconds`, 3600).
- Every "may the card answer this?" decision is `core.nativeAnswerAllowed`, which checks validity
  only for now. Adam's hard rules go there next.

## 2026-11-13 — Right-click → Clear status

- New (Adam's ask): right-click a card → **Clear status (mark idle)** for a card that reads wrong. It
  writes the card's status file idle and drops the prompt or error it held (`core.clearedStatus`),
  with a `status_cleared` ledger event. Nothing is typed into the session; its next hook writes the
  real status again. The line appears only on a red, Error or Working card.
- Shepherd's own live holds are never cleared. With a question held on the card, or the approval
  gate waiting on a tool, the line is greyed out and says what to do instead. The file is checked
  again at the click, so a hold that turned up while the menu was open refuses the clear.

## 2026-11-13 — A prompt dismissed in the tab clears its card

- Fixed: Chargeback Sentinel's card stayed red over Claude Code's own "switch to Opus 4.8?"
  question after Adam closed it with X. Dismissing a prompt (X on a question, Esc on a permission
  dialog) writes the interrupt marker to the transcript and fires no hook, so the status file kept
  "approval". A card waiting on Adam also stopped reading its transcript once it went stale (90s),
  so nothing could have seen the marker.
- A card waiting on Adam now reads its transcript even when stale. An interrupt marker newer than
  the prompt (`core.approvalDismissed`) makes the card **idle**. It's idle rather than done, so no
  queue autofeed, drain close or Done banner fires into a session Adam just stopped. An older
  marker proves nothing: a dialog Claude Code raises on its own writes nothing, so it can sit
  after one.

## 2026-11-12 — Questions reach Remote Control while you're away from the Mac

- Fixed: on Remote Control Adam saw none of his sessions' questions. While Shepherd runs,
  `cc-ask.sh` held each one on its Shepherd card for up to 15 minutes. A held question never
  reaches the tab, so the phone had nothing to show.
- While the Mac is locked, Shepherd's 🔒 is up, or there's been no keyboard or mouse for 2 minutes
  (`ask.awayIdleSeconds`), a question now goes straight to its tab, where Remote Control shows it.
  A question already held is handed to the tab the moment Adam walks away. Shepherd keeps
  `~/.claude/cc-ask/.away` while he's away, and the hook reads it.
- Changed (Adam's call): at the Mac, a question is held on its card for 2 minutes instead of 15
  (`ask.waitSeconds` default 120), then the tab and Remote Control get it too. A question can't be
  answerable in both places at once: while the hook holds it the tab draws no picker, and once
  the picker is up Shepherd can't click it.

## 2026-11-12 — A merge that happened outside Shepherd can be dismissed

- Fixed: Chargeback Sentinel's batch driver fast-forwarded `fix/alert-split-payments` into master
  (8ff19d0) while Adam was on Remote Control, and removed its worktree. The merge request stayed
  "requested": a red Needs you, Merge greyed out with "Not ready: the worktree isn't one of this
  repo's worktrees any more … 0 commits ahead", and Dismiss refused. Nothing on the card could
  clear it.
- The merge check now reads the base's reflog. A request whose branch shows up there as
  "merge <branch>: …", after the request was made, reads **already merged** as a heads-up with
  Dismiss. It runs no test gate or checker. Dismiss re-checks git first, and the unit's waiting
  `cc-merge.sh request` exits as withdrawn.

## 2026-11-09 — Submit answers on a held question's card

- Fixed: on Chargeback Sentinel's multi-select question, Adam picked his options on the card, found
  no way to submit and handed the question back to the tab. The submit was an 11px chip reading
  "Send", at 40% opacity until a pick. It is now a **Submit answers** button under the options
  (**Submit** on a one-click question), readable before anything is picked. It shares one row with
  **Answer in the tab instead**: two equal halves, the same height and text size (Adam's call).
- "Answer in the tab instead" now logs what the form held, such as "(2 picked, Submit was on)", so a
  hand-back after a missed Submit shows in Shepherd's console.

## 2026-11-04 — A background task's answer is never lost

- Fixed: yesterday's streaming fix (`FX.taskStreamed`) cured the 64KB pipe hang. But a streamed
  answer's last chunk can land after hs.task's exit callback. Live, 1 in 40 commit-stats calls lost
  its whole answer that way, and 33 in 40 once, which left two of today's commits on Compare without
  their lines.
- Every task whose answer is read now runs through `FX.taskToFiles`: stdout and stderr go to two
  scratch files, which are read once the child has exited. That covers Compare's gh calls, a packet's
  cited-code read, kitty's screen read and the background-jobs `ps`.
- Only a spawned kitty window, whose output is drained and never read, is still streamed.

## 2026-11-04 — A session waiting on a background job reads Working

- Fixed: a session that ends its turn to wait on a background job reads Working, but the job count
  read only the transcript's last 256KB. Custom-browser's sweep started 354KB back, behind 17
  minutes of browser snapshots, so its card read Heads-up while the sweep ran. The count now reads
  back over the whole job window (30 minutes): it doubles the read until it reaches before the
  window, never past 16MB, and only when the transcript changes.
- Changed (Adam's call): a background job counts for as long as its shell is still running, at any
  age, instead of 30 minutes after it started. The sweep was still running at 43 minutes and its
  card read Heads-up again. Every 15 seconds Shepherd runs one `ps` in the background and matches
  each job to a Bash-tool shell of the session's `claude` process that started with it. A dev
  server's shell can't keep a dead job counting, and a job whose shell is gone stops at once. The
  30-minute cap only stands in until that check has answered.

## 2026-11-03 — Big output never stalls a background task

- Fixed: the three other tasks whose output reaches hs.task's pipes and can pass 64KB now stream it
  through one helper, `FX.taskStreamed`, like Compare:
  - A kitty session's screen read before typing (`FX.kittyScreen`). It waits on the main thread, so a
    big window of colour-coded text would have frozen the panel.
  - A task packet's cited-code read (`FX.packetRead`). Cites into long lines would leave the form on
    "Reading the cited code…" for good.
  - A spawned kitty window. Its own log lines would eventually block the window.
- Every other task sends its output to a file, or prints a line or two.

## 2026-11-03 — Compare reads big answers from GitHub

- Fixed: Hammerspoon's `hs.task` never hands back output past the 64KB pipe buffer unless it is
  read as it streams. WSAdam/pilot's 30-day commit list (a fork of a busy repo, ~90KB) never
  arrived, so every check waited out the 120s deadline and the tab read "WSAdam: timed out". Each
  gh answer is now read as it streams in.

## 2026-11-03 — Compare has a 30 days tab

- Added: a **30 days** tab after Last week: the rolling last 30 days (today and the 29 before),
  with commits, lines, a thin bar per day and each person's repos. A check now reads 30 days of
  commits instead of two weeks, so the first check after this change asks GitHub for more lines.

## 2026-11-03 — Clearing My List goes back to the cards

- Changed: once "✓ Mark all done" is confirmed, or the Done section's "Clear" is clicked, My List
  closes and the cards show again. How many Mark all marked now comes as a toast.

## 2026-11-02 — The usage estimate drops its 5-hour row

- Changed: Anthropic no longer has a 5-hour limit, so when the official numbers can't be read the
  footer's estimate shows the 7-day window only.

## 2026-11-02 — Compare counts forks and new repos

- Fixed: Compare found each person's repos only through GitHub's commit search, which skips a fork
  with fewer stars than its parent and a new repo until it's indexed. A fork made that day
  (WSAdam/pilot) never showed. After each search, Compare now also lists that person's own repos
  pushed since last Monday (yours include private ones; anyone else's are public ones) and counts
  the ones the search missed.

## 2026-11-02 — The usage footer shows the official weekly bar again

- Fixed: Anthropic's usage endpoint began answering `five_hour: null`, with the weekly window still
  there. The footer drew the official bars only when `five_hour` was present, so it fell back to the
  local estimate and said "no Claude login token found", though the token was there and the call
  answered 200. Either window now draws the official bars (each row only when its window came back),
  and the fallback says the real reason: no login token, can't reach Anthropic, an HTTP status, or a
  reply with no usage window.

## 2026-10-28 — A finished session no longer reads Working after a background compaction

- Fixed: Claude Code 2.1.310 can prepare an auto-compaction in the background after a turn ends,
  and apply it only at the next prompt. Its PreCompact hook set the card to working and no Stop
  followed, so a finished session read Working for 22 hours. An auto PreCompact between turns now
  leaves the card done, idle or error; a /compact you type still reads working until it finishes.

## 2026-10-27 — A Compare tab in the Requirements tab's place

- Added: **Compare**, a weekly leaderboard in the detail panel. Adam: "i want to get rid of the
  requirements tab and instead have a compare tab, i want to be able to list up to 5 github users
  and have it track our commits + lines per day vs the people on the comparison list". You and up to
  5 GitHub users, ranked by commits or lines (+added / −deleted, lockfiles and build output skipped),
  with a bar per day, This week / Last week, and a click on a name for the repos they wrote to.
  Nobody else sets anything up: Shepherd reads GitHub through your `gh` login, so it counts every repo
  that login can read. Per person, one commit search names the repos; each repo's own commit list
  since last Monday is what counts, because GitHub's search still listed a commit a force-push had
  removed (jonkopp17's `8dfaced` in crm-sdk, a 404 when fetched). A grey "+N private elsewhere" from
  GraphQL's `restrictedContributionsCount` was dropped after the live check: Adam's own row read +78
  against the 80 private commits Compare had already counted (the count includes private work your
  login can see, and is 0 for anyone who doesn't share it). Nothing calls GitHub until the tab is
  first opened; then a check runs once a day, on Refresh and when the list changes, as background
  `gh` calls four at a time (`FX.compareStart`, `core.compareApply`), never on the tick. A hung call
  is ended after 120 s; a failed check says why and retries an hour later. State in
  `~/.claude/cc-compare.json` (`uninstall.sh --purge` removes it). Tests: `tests/compare.test.lua`,
  `tests/compare-view.test.js`, the `core.compare*` block in `tests/core.test.lua`.
- Fixed: **Compare showed 0 for alejamef**, 37 commits in `mrg-keystone/notes-app` that day. GitHub's
  `commits?author=alejamef&since=…` returned none of them (`author=` alone, or her noreply email with
  `since=`, did). Compare now lists each repo since last Monday without the author filter and matches
  every commit's author login itself, in any case; a teammate's commit in the same repo isn't counted.
- Added: **nicknames.** Right-click a name on the board or its chip, type, Return; Escape cancels.
  The GitHub login shows on hover, an empty nickname goes back to it, and a half-typed nickname
  survives the check's repaints but never follows a second right-click into someone else's box.
- Removed: the **Requirements** tab, its tile flag, its bridge handlers and `FX.mintReq`. A merge
  review's receipt still shows the `REQ-NNN` ids already in `~/.claude/cc-reqs.json`; nothing mints
  new ones.

## 2026-10-22 — Shepherd stops freezing on big transcripts

- Fixed: **the panel froze for up to 1.75 s at a time.** Adam: "shepherd is running like shit,
  lagging and taking a while". A 60-second live profile (every tick, `FX.*`/`core.*` call and
  `hs.execute` timed inside the running VM, drawn as a flame graph) put 69% of the tick in one call:
  a synchronous `grep` of a session's WHOLE transcript for its rename (`custom-title`), made every 30 s
  per session to name its VS Code tab (`FX.sessionTabCandidates`, `FX.sessionTabLabel`). The
  transcripts had grown to 100-264 MB. Typical tick 56 ms; 1 in 20 over 1.4 s. Now
  `FX.customTitleLines` scans a transcript once in the background (`hs.task`), then reads only the
  bytes appended since, in Lua (`core.customTitleChunk`); a shorter or much larger file gets a fresh
  background scan. `tests/tab-title-scan.test.lua` drives it, and `ui.test.lua` pins that no
  synchronous whole-transcript grep comes back.

## 2026-10-22 — Remote Control on every card

- Added: **a card says when its session is out of Remote Control.** Three VS Code tabs restored
  together on 2026-10-16 came back without it, though `remoteControlAtStartup` is on, and nothing
  showed it for six days: the `/rc` sweep is terminal-only, and spawn's `--remote-control` never
  reaches a tab the extension starts. Adam: "this repo is not in remote control and several others
  aren't, i thought we had a feature for making sure they were in remote control at all time".
  Claude Code's session file (`~/.claude/sessions/<pid>.json`) carries a `bridgeSessionId` while a
  session is connected; a card whose session has none shows **⊘ no Remote Control**
  (`FX.stepRemoteControl`, `core.rcStateFor`, `core.rcChip`).
- Added: **Shepherd connects a VS Code or Cursor tab that stays out**: idle or finished, alone in its
  window, out for 90 seconds, extension 2.1.257+ -> `/remote-control` typed once (`core.rcFixTargets`).
  Never twice (a second one disconnects), never into a shared window (the chip stays for Adam's
  click), never a gateway session. `remoteControl.sweepOnStartup` turns it off with the `/rc` sweep;
  `remoteControl.dryRun` records it without typing. `tests/remote-control.test.lua` drives it.

## 2026-10-22 — The selected card's panel sits under the cards

- Changed: **a selected card's panel comes right after the cards**, above the fleet token bars and
  the commit lines, instead of at the very bottom. Its Approve, merge review and crossing boxes used
  to sit below the commit drawer, so every approval meant scrolling past both. Adam: "i want these
  requests and such to sit above the commits and such rather than at the very bottom, tired of
  having to scroll down to approve". `tests/commits-layout.browser.test.js` measures it at 400px and
  580px: the panel under the cards, above the plan bars, with the commit lines still below them.

## 2026-10-20 — Off Deno

Deno support ends in six months, and Adam's projects are moving to Cloudflare and Astro. Shepherd
itself never needed Deno (it is Lua and bash); only the worktree demo did.

- Changed: **the worktree demo runs on Node alone.** `make demo` (was `deno task demo`) runs
  `demo/setup.ts` with Node, which Shepherd already requires; Node 22.18+ runs the `.ts` files as
  they are. Every run's starter app is a dependency-free Node + TypeScript project: `npm test` runs
  `node:test`, `npm run check` proves a finished run, and the driver's playbook, permissions and
  `CLAUDE.md` name no Deno command. The repo's `deno.json` is gone; `make demo-test` runs the
  demo's suite, and `tests/run.sh` runs it with every Deno directory taken off `PATH`. CI now runs it
  too, since it needs only Node.
- Added: **a `deploy` grant category.** A batch unit's merge on the grant waits for Adam's click when
  it changes a `wrangler.toml`, `wrangler.json` or `wrangler.jsonc` (or `netlify.toml`,
  `vercel.json`, `fly.toml`) in any folder: that file carries the bindings, routes and vars a deploy
  uses, and grant grading knew no deploy file at all. Unset `merge.grantWaitsFor` and the shipped
  default include it; a list written before today leaves it off until `deploy` is added. The brief
  pre-flight's CI-or-deploy flag (both twins) knows `wrangler.json` / `wrangler.jsonc` too.
- Added: **red-first proof and gate blame read the JS runners' failing tests**: `node --test`'s
  `✖ name`, Vitest's `× name` and Playwright's `✘ … › name` (`core.isRunnerFailMark`). Node's
  `✖ failing tests:` heading isn't a test. Deno's `... FAILED` stays known while Deno projects last.
- Changed: **docs and the shipped methodology name no Deno-only setup as the example**:
  `vitest.config.*` beside `tsconfig.json` as a config that must exclude `.claude/worktrees/`, tests as
  `*.test.ts` under Vitest or `node --test`, `npm run dev` / `astro dev` / `wrangler dev` as the dev
  servers that never count as a running job (pinned in core.test.lua). Deno stays where Shepherd still
  supports it: `deno publish` is held, `deno.lock` is graded, Deno's failure lines are read.
- Added: **always-ask holds a Cloudflare production deploy.** `npm publish` waited for Adam's click,
  but `wrangler deploy` ran without one. Two built-in rules now hold `wrangler deploy`,
  `wrangler pages deploy`, `wrangler versions deploy` and the old `wrangler publish` (direct, or
  through `npx`, `bunx`, `pnpm dlx`/`exec`, `yarn dlx` or `npm exec`, which the parser now looks
  through), and a package script named `deploy` or `deploy:<env>` (`npm run deploy`,
  `pnpm run deploy:prod`, `yarn deploy`, `bun run deploy`). `make deploy` and pnpm's own
  `pnpm deploy` stay free. Adding `deploy` to the held words grows the quote-split regex that crashed
  bash 3.2 on 2026-10-19, so it was measured: 0 crashes in 600 fresh hook runs under load.

## 2026-10-19 — My List reads past a TODO.md's 500th line

- Fixed: **My List stopped receiving new items** once a project's TODO.md passed 500 items.
  `core.parseTodoFile` kept only the first 500 unique lines, and TODO.md is append-only, so every
  later line was dropped before the import saw it, with nothing in any log. This repo crossed 500 on
  2026-10-13 (55 lines never imported) and ChargebackSentinel did too (115). Adam: "my list is blank,
  i've seen nothing to review or check off since we instituted that flow". The cap is now
  `core.TODO_MAX_ITEMS` (10000), a file past it logs how many lines it left out, and parser rev 2
  re-reads every enrolled TODO.md once after the upgrade, so the missing lines arrive without their
  files changing (`tests/worklist-cap.test.lua`).
- Fixed: **the approval hook could crash and let a command through.** The 2026-10-15 `$'...'` fix
  (310308a) added `$'` and `$"` to the quote-split separators, one alternation between every letter
  of every held word. The bigger regex made macOS bash 3.2 segfault inside `[[ =~ ]]` in about 1.5%
  of `cc-approve.sh` runs (exit 139, no answer). Claude Code then ran the command with no always-ask
  hold and no gate. The separators are back to their e60b13a size, and a text with `$'` or `$"` goes
  straight to the parser instead (`_CC_AA_DOLQ_RE`), which already decodes both. `gate.test.sh` pins
  the separators and runs the real hook 400 times fresh.
- Fixed: **an empty band between the title bar and the toolbar.** The whole panel page scrolls, and
  nothing turned off WebKit's elastic overscroll, so a trackpad scroll past the top could leave the
  page pulled down while it re-rendered mid-bounce. The page no longer bounces past its edges
  (`overscroll-behavior:none`). Adam: "what's with this weird gap at the top?"
- Fixed: **a card stuck on a dead "Wants: … Approve".** The gate's wait counted 480 polls of
  `sleep 0.25` instead of the clock; each poll costs more than that (`sleep` is a process, every
  fourth one runs `jq`), so the 120s wait plus start-up ran past Claude Code's 130s hook timeout.
  The killed hook never disarmed, and `cc-status.sh` kept honouring its `gate:"waiting"` on every
  later event: the tool's end, the turn's Stop, Adam's next prompt. His Approve 22 minutes later
  answered nobody. Adam: "are you still working? i saw the wants me to click approve and i clicked
  it but i don't see any forward progress". The wait now also ends by the clock (`GATE_TIMEOUT` + 1),
  and a gate whose waiter process is gone (its nonce is `<pid>.<start>`) no longer shields the tile.

## 2026-10-15 — Logged bugs fixed

Eight units, run as one batch with every merge on Adam's click, then four follow-ups on main.

- Fixed: **red-first proof on this repo**. Every red-first run here read "couldn't run (exit 1)" and
  was retried every 90s, because core.test.lua prints the gate lines it builds, refusal token and
  all, and `core.mergeGateOutcome` took the token anywhere in the log as a refusal. A refusal now
  counts only when its token starts a line, in a log with no failing test.
- Fixed: **always-ask through quoting**. `git p"ush"`, `r'm' -rf`, `pu\sh` and a line-continued
  `pu\<newline>sh` are joined by bash into the held word, but both cheap keyword looks read the raw
  text, so those commands ran without a click. Then the same for `$'...'` and `$"..."`: `r$'m' -rf`,
  `r$"m" -rf`, and an escape like `git $'p\x75sh'` (the parser now decodes `$'...'` the way bash
  does, `_cc_sc_ansic`; a word that decodes to a control or non-ASCII character stays an expansion).
- Fixed: **talk mode's holes**. `git ls-remote --upload-pack` (and `--exec`, `-u` and any
  abbreviation) and `git grep -O`/`--op=` in any spelling run a program, and no longer count as
  read-only. A talk-mode session can't edit Shepherd's own control files: everything `~/.claude/cc-*`
  plus `settings.json` / `settings.local.json`. Memory, plans, projects and notes stay writable.
- Fixed: **a grant merge that changes the repo's `.worktree-check`** (the gate `merge.repoGate` runs)
  waits for Adam's click like a CI change.
- Fixed: **Notification types `elicitation_url_dialog` and `agent_needs_input`** (Claude Code
  2.1.296) read as Needs you, not Working.
- Fixed: **a batch unit whose session ended** with no merge or blocked result settles as "ended"
  after 10 minutes (`core.BATCH_UNIT_END_GRACE`), so the batch can finish; the driver hears it once.
- Fixed: **the panel's own git takes no optional locks** in a checkout (`core.GIT`), so its status
  and diff reads can't leave a unit's rebase failing on `index.lock`.
- Fixed: **an agent profile's policy bundle reaches the session it spawns** (`core.pendingPolicy`,
  taken at SessionStart by `cc_take_pending_policy`). And a bundle's own `alwaysAsk` commands now
  reach the gate: the resolved-policy file (`core.policyFileFor`) left them out.
- Fixed: **a main-green check's verdict** was lost when the routine fired again, or Adam clicked Run,
  before the tick judged the finished run: `FX.mainGreenFire` dropped it unjudged. It is judged first
  now (`FX.mainGreenJudge`). This was the 6-failure flake in maingreen.test.lua under load.

## 2026-10-14 — Crossings: Adam approves what one project sends another

- Added: **Crossings**. Adam: "projects should not be able to utilize having shepherd to talk to each
  other, that needs to be an approved translation between the two rather than something automatic".
  A ticket a session files for another repo, and every reply and close note on it, used to reach
  the other side on its own: ticket `t1792000806-…` went confirmations-bot → ChargebackSentinel and
  back with two replies before anyone looked. Now `cc-ticket.sh` leaves each one as a request in
  `~/.claude/cc-cross/`, and the writing session's card goes red with the exact text in boxes Adam
  can edit. **Approve** publishes what the boxes say into the ticket (the receiver sees "(edited by
  Adam)" on anything he changed) and **Deny** keeps it back, telling the session his note. Shepherd
  keeps its own record of each one and is the only publisher (`FX.stepCrossings`,
  `FX.crossDecide`, `core.crossTicketPublish`). A crossing never expires, survives its session's
  `/clear` and end, and waits on ☰ → 🎫 Tickets when its session has no card. Tickets filed before
  2026-10-15 went through as they were (D-27).
- Changed: only a ticket's filer, its holder and its target repo's sessions can `take` or `show` it.
  Any session could before, by id. A session's repo is where it launched, not where it has `cd`'d
  (`cc_session_project`). A ticket whose close note waits for Adam isn't offered or taken again.
- Changed: a card red only for its own crossing can still be offered tickets and cc-send prompts, and
  its generic Approve/Deny are locked: the crossing has its own.
- Added: **cc-send crossings**. A `cc-send.sh` from a Claude session to a session of another project
  is held on the sender's card like a ticket (`FX.sendHold`), and nothing is delivered until Adam
  approves it, edited if he likes. With `--wait`, Shepherd follows the reply itself
  (`core.sendFollowStep`, the Lua twin of cc-send.sh's jq reducer, run against it on every
  fixture) and holds it on the replying session's card. The CLI prints only the reply Adam passes
  on, and never learns where the other session's transcript is. Who sent a request is read from the
  CLI's process ancestry (`core.ancestorSession`), so unsetting or borrowing a session id doesn't
  make it local. A send held for a project with no live session reads as a heads-up, and Approve
  waits for one. A Deny exits the waiting CLI with 7. Same-project sends and Adam's own terminal are
  unchanged.

## 2026-10-13 — My List lanes and review, merges in auto mode

### My List

- Added: the **My List review heads-up**. A project whose My List has 30 items to verify, or one
  waiting more than 24 hours, shows a Heads-up on its cards at rest ("31 to verify in My List ·
  oldest 26h — double-click to review"). Double-clicking such a card opens My List on that project's
  To verify lane. The 📋 My List button shows a red count while any project is over the line, and one
  banner fires per crossing (no repeat within 6h, none on a reload). The clock is `claimTs`: when the
  file first ticked the line, stamped by the import; items claimed before the upgrade start it once.
  `worklist.reviewCount` / `worklist.reviewHours` move the lines, and 0 turns a rule off. It is a
  heads-up, never Needs you (no session receives the answer). It waits while a project's session has
  just finished unseen, and the per-tick check reads the cached store (one stat on a quiet tick).

- Changed: My List splits open items into **To do · To verify · All**, a row of chips under
  **⇪ All projects** / **✓ Mark all N done**. To verify is every open item whose file claims it: a
  ticked line (**✓ auto**) or a `[~]` line, whose work is in and only the live run is left. To do is
  everything else. Each chip counts its items, the pick is remembered across tabs and reloads, and
  **✓ Mark all N done** counts and marks only the lane you're looking at (MASTER: that lane in every
  project). Adam's list had reached 262 open items, 243 of them claims waiting for his check, with
  the ~19 items of real work buried among them.
- Changed: the **Filter this list…** box now shows on the 🗄 Archive tab only, and the
  **▶ live run** toggle is gone; the ▶ chip on each such row stays.
- Changed: `core.parseTodoFile` notes a `[~]` box (`wait`), and the import stores it as `fileWait`.
  On the first tick after the upgrade, Shepherd re-reads every enrolled `TODO.md` once
  (`ccTodoParseRev`), so `[~]` items imported earlier reach To verify without waiting for their
  file to change.

### Merging

- Fixed: after Adam clicked **Merge**, the unit's `git merge --ff-only <branch>` in main was
  refused by Claude Code's auto-mode classifier ("Merge Without Review"). Nothing Shepherd answered
  vouched for it: the fence only steps aside, and only from inside the worktree. The approval hook
  now answers **allow** for exactly the session's own approved merge: its branch, into its repo's
  main checkout, with nothing else in the command (`cc_approved_merge`, ledger `by: "merge"`). A
  hook's allow skips the classifier, and an armed gate no longer asks a second time
  (`tests/gate.test.sh`, "an approved merge runs in auto mode").
- Changed: a card whose merge request Shepherd is still checking (its test gate running or queued)
  reads **Working**, with the working dot, ranks with the working sessions, and draws a working
  ring on the lock. It used to read **Heads-up**. Adam: "if something is still working i expect it
  to say working not heads-up". Nothing on it is his to press until the checks finish, and then it
  turns red as before (`core.mergeChecking`).

### Fleet

- Fixed: a permission prompt waiting in a VS Code window shared with other sessions read
  **Heads-up**, not **Needs you**. An always-ask `git push`, sent 14s after a `make deploy` reload,
  found the panel's heartbeat stale, so the gate handed it to Claude Code's own prompt. Shepherd
  can't press that from the card, but the session waits on Adam until he answers in its tab, the
  same as a question whose hold lapsed. Adam: "again, heads-up should have been a needs you here"
  (`core.needsYouKind`).
- Fixed: the Fleet bar read **✅ Approve all (1)** for that same prompt, though a click could only
  toast a refusal: Shepherd won't type into a window that hosts other sessions. Approve all, Stop all
  and the bulk nudge now count only what they can do there, an armed gate's Approve
  (`core.selectActionable` and its panel twin `actionableKeys`, both read
  `tests/fixtures/bulk-shared-window.tsv`).
- Fixed: the 🔒 lock read "3 working" over four busy cards. A session whose turn had ended with
  background work still going (its card "Running 1 job") wasn't counted and drew no ring, though
  the cards rank it as running. `core.lockState` now counts `bg_active` as working.
- Fixed: **Close selected** closed nothing when Adam picked the two never-used sessions in
  Shepherd's own window. One of their tabs read "Report merged unit to dr…", an old chat's title
  left by a session-link reopen, not "Claude Code", so the window's count (1) didn't match
  Shepherd's (2). Adam's call widens the rule (`core.unclaimedTabs`): when a window's Claude tabs
  equal its live sessions with a tab, and every unnamed session is selected, the tabs no named
  session claims close. "Claude Code" ones close by count, any other by its own single-match name.

## 2026-10-04 — Fixes after mining round 2

- Fixed: the stub check (the fake-completion Stop guard and the merge checker's red flags) took a
  path or route for a TODO comment, because a "/" counted as a comment opener: the checklist
  runner's `root .. "/TODO.md"` was sent back as a stub. A comment opener now has to start the
  line or follow a space or another opener, and a file name or folder after the word (`TODO.md`,
  `todo/`) doesn't count; `// TODO`, `# TODO`, `-- FIXME` and `/* FIXME` still do
  (`tests/fixtures/red-flags/todo-paths.diff`).
- Fixed: the question guard sent a turn back for reporting a question someone else asked. The
  batch driver's "It left one question in your Shepherd Inbox: should a turn be sent back once per
  commit…?" ended its paragraph on "?", and that alone read as asking Adam. A question behind a
  reporting frame (a colon after "asks", "asked", "left", "filed" and the like) now counts only when
  the question itself is put to the reader ("Want…", "Should I…", "you"). `cc-scrub.js` keeps the
  frame's verbs in an assistant's text, so a scrubbed corpus reads the same.
- Fixed: every batch's pre-flight said "cc-merge.sh is cited by" all its units, because each brief
  ends with the same merge steps, which name it. A sentence every brief in the batch says word for
  word is now boilerplate, and the files it names count for no unit (both scanners:
  `core.batchBriefFlags` and `cc-fleet.sh`'s jq). Two units naming a file in their own words are
  still flagged, wherever the boilerplate sits.
- Fixed: Diagnostics' **Claude Code hooks wired** counted which of Shepherd's hook scripts appeared
  anywhere in `settings.json`, so an install missing a newer event's group (`PostToolUseFailure`)
  still read fully wired. It now counts each event + script `settings-hooks.json` wires
  (`core.HOOK_WIRING`, 18 today; a test keeps the two in step) and names any that's missing.
- Fixed: with `focus.popOnComplete` on, the editor popped for a stop a Stop guard was sending back:
  `cc-popup.sh` runs beside `cc-status.sh` in the Stop group and couldn't see the block.
  `cc-status.sh` now pops it, in the background, only when the stop ends the turn (no guard,
  mailbox or notes block), and the Stop group's own `cc-popup.sh complete` stands down. No wiring
  change, so no `make setup` needed.
- Fixed: the loop watchdog read three different Greps (or Globs) of one folder as one call made
  three times: `core.toolCallSig` signed a search by its path alone. A search is now signed by its
  whole input, like an edit; the same search run again is still a repeat.
- Fixed: a coach edit applied by exact match wrote its text as the coach gave it, so a two-line
  edit put a bare newline into a CRLF `CLAUDE.md`. It now goes in with the file's own line
  endings, as an addition and a re-wrapped match already did.
- Fixed: a list item the coach added under a list got a blank line before it when the list's last
  item wrapped onto an indented line, splitting the list in two. The add now walks back over a
  wrapped item's continuation lines, and the new item joins the list.
- Fixed: an applied coach edit the model said nothing about read "No data · the N sessions since
  never came near it", a claim nobody made. Such a verdict is now kept as unanswered and reads
  "No data · the coach gave no verdict on the N sessions since".

## 2026-10-04 — Mining round 2

Everything the second feature-mining round landed (from Maestro, Gas Town, ECC, oh-my-claudecode
and OpenRig), one line per unit, grouped by area. The README's
[feature tour](README.md#feature-tour) links each feature's reference page. The failed-tool fix
that came first has its own section below (2026-10-02).

### "Done" means done (Stop guards)

- Questions asked in prose come back (`stopGuards.question`, on in `defaults/`): a turn whose last paragraph asks Adam a question in plain text is sent back once by the Stop hook, to ask it with AskUserQuestion so it lands on the card. Code, quotes and a question answered in the same breath don't count; never in plan mode, in internal runs, while a question is held, after a mailbox message or where the panel isn't running. Builds the Stop-guard base A2/A3 extend (`cc_stop_guard` in `cc-lib.sh`: precedence mailbox > notes > guards, a once-marker per session and turn in `~/.claude/cc-guard/`, `turn_id` stamped at each prompt, one `stop_guard` ledger event per block), with a corpus of ten real turn-final messages, scrubbed; the scrubber now keeps the words the guard reads in an assistant's own text.
- Finished units get a merge reminder (`stopGuards.unfinished`, on in `defaults/`): a session in a `.claude/worktrees/` worktree whose last message claims done (`cc_claims_done`: done / complete / ready to merge / all … green, negation-aware and masked like the question guard; A3 reuses it), with commits ahead of main and no merge request for that worktree (matched by path, from any session), is sent back once per head sha: ExitWorktree, then `cc-merge.sh request --worktree …` in the background. Not while `background_tasks` run or the question guard fires, and never for a commit Adam answered Not yet (`cc-merge.sh` now records the request's `head` and leaves `cc-merge/<key>.notyet`, removed in both removers). After a compaction a unit's session is told the finish steps again (a new `finish` context part).
- "Done" is checked against the diff (`stopGuards.fakeDone`, on in `defaults/`): a turn whose last message claims done (`cc_claims_done`, checked first) while its diff from the merge-base with main to the working tree adds a `.skip`/`.only`/`xit`/`fdescribe`/`@Disabled`… to a test, deletes a test, or adds a stub in code is sent back once per head sha with the lines (up to 8, then a count). The diff is cut at 200,000 bytes (`-U0`, `GIT_OPTIONAL_LOCKS=0`). The scan is `cc_diff_red_flags`, an awk port of `core.diffRedFlags`' skip/only, stub and deleted-test rules; `tests/stop-guards.test.sh` runs both over `tests/fixtures/red-flags/*.diff` (and CRLF copies) and needs the same flags and `core.redFlagLine` wording. Guard order is now question > fakeDone > unfinished. The merge checker's skip list gains `fdescribe(`.

### The coach

- Coach lessons ledger: every Apply, Skip (with an optional one-line reason typed next to Skip)
  and Undo is kept per repo (`~/.claude/cc-coach/<repo>.lessons.json`), and the next run's prompt
  carries it, so an applied suggestion isn't proposed again and a skipped or undone one comes back
  only with new evidence, saying what is new; a repeat's row says "seen in N runs". Skips used to be
  lost when the next run replaced the record.
- Coach edit outcomes: each run judges the applied `CLAUDE.md` edits at least 3 of its sessions
  postdate, against what each was expected to change: working, still seen (with quotes) or no
  data; fewer sessions read "no data yet", decided by Shepherd, not the model. The verdict shows on
  the edit's row under Applied edits, next to a new **Sharpen**, which runs the coach on that edit
  alone for a better wording of it.
- Coach memory review: each run also reads the repo's Claude Code auto-memory (`MEMORY.md` and its
  notes) and may propose deleting, rewriting or keeping a note, or promoting one into `CLAUDE.md` as an
  ordinary edit row. **Delete it** / **Rewrite it** refuse when a session changed the file since the
  coach read it, back it up in `~/.claude/cc-coach/<repo>.memory-backup/` first, keep `MEMORY.md`'s
  index lines in step, and **Undo** restores it; nothing outside the repo's memory folder is touched.
- Coach evidence runs: with `coach.evidence.minItems` set, a repo's coach no longer waits for its
  weekly day once enough new evidence arrives since its last run (Shepherd's log entries, then the
  corrections and interrupts in its transcripts), after a 24h cooldown and under a daily dollar cap
  across repos. `cc-lesson.sh "<one line>"` (new) files a lesson from inside a repo; Shepherd puts
  it in the coach's log as a filed lesson, which the next run reads and which counts as evidence.
- Coach across repos: with `coach.enabled`, at most once a day, when 2+ repos have applied coach lessons it
  hasn't compared yet, one headless Sonnet run in its own lane (`coach|global`, $1) groups the same lesson
  across repos (the model's call, never fuzzy Lua) and proposes each group as one rule for a marked,
  4KB-capped block in `~/.claude/CLAUDE.md`. Apply is a click under **Across repos** in the Coach overlay:
  refused once the file changed since the run read it, written through a link to its target, backed up
  first in `~/.claude/cc-coach/global.claude-backup/`; Undo restores that backup. Never mirrored into
  `methodology/CLAUDE.md`.
- Fixed: the coach's across-repos run counted only repos with a lessons ledger, so repos whose edits
  were applied before the ledger existed (they live only in `<repo>.applied.json`) were left out, and no
  grouping run could start until each repo's own coach ran again. Their applied history now counts at once.

### Steering sessions

- Added: **Seance**. Ask any session a question, live or long finished, from its detail panel, a
  Find-in-fleet hit or a History row. A read-only headless fork of its own conversation
  (`claude -p --resume <transcript> --fork-session --no-session-persistence`) answers in place, in
  the session's model with a budget sized from its context. It runs in its own lane, never behind a
  repo's checker. Nothing is saved, and the session's transcript is only read.
- Hands-off hold: **Hold** (tile menu, detail panel) puts one session on hold and **❄ Freeze** in the
  toolbar holds the fleet, with a HOLD / FROZEN badge. Every automatic send stands down: the
  automation door (a **held** row in the Trace), the drain close, scheduled spawns, merges on a batch
  grant (they wait for your click), and in the hooks the Stop guards, the notes request and the resume
  wake. Each skipped send is listed in the detail panel and never replayed. Mail waits and goes out
  once the hold is lifted. Flags are `~/.claude/cc-hold/<pid>` (survives `/clear`), `key-<key>` and `.fleet`.
- Queue hold & fleet view: **Hold** on a queued line parks it in place (stored with the line as
  `{text, held}`; an old queue file reads as before), and auto-feed, Feed next and the router feed the next
  line that isn't held; ☰ → 📑 Queues lists every `cc-queue/*.json` with its sessions, held lines and a
  packet line's last drift check, with Hold / Release, ▲ ▼ and ✕ (asks first).
- Fleet idle alert: once every local session has been idle or done for `alerts.idleMinutes` (on, 15),
  Shepherd sends one macOS banner, plus an ntfy push when escalation push is on, and arms again only
  when a session works again (`core.fleetIdleAlertDue`). An interrupted turn counts as idle on its
  transcript marker, never a quiet one. `alerts.voice` (off) speaks it through `hs.speech`, and
  `alerts.voiceEvents: ["needsYou"]` also says when a session starts needing you.

### My List

- Playbooks in My List: **📘 Add a playbook…** on a project tab picks a markdown checklist through the
  Mac's file chooser (never a path typed into the panel). Its `- [ ]` lines import like `TODO.md`'s
  (`core.worklistImportPlaybook` over the same merge, `src = "playbook"`), grouped under the file's
  name, and a per-tick watch keeps their ✓ auto and ▶ live run chips in step with the file. Importing
  never ticks a row. **Remove playbook** stops the import and keeps its items to verify. The sources
  list is `playbooks` in `cc-worklist.json`.
- Run selected in My List: **▶ Run…** on a project tab picks open items (nothing preselected) and
  **Run selected** works through them one at a time, each in a fresh tab in the repo's main checkout,
  opened through the expect-tag machinery with its brief typed in (Adam sends it; no keystroke). A file
  line counts once its box is ticked and the turn didn't do nothing; any other item once its own
  session runs the new `cc-run.sh done` (or `blocked`). Then `core.worklistRunCheck` sets Adam's
  checkmark with `doneBy = "run:<id>"` (**✓ by run**), only for a run he started. Import still never does.
  Three misses in a row stop a run; a live-run item, a blocked report or a batch pauses it; a hold or
  freeze holds it; one run per repo. Runs are `~/.claude/cc-run/<id>.run.json`.

### Merging

- Gate blame: a pre-merge gate that fails with failing test lines (`core.gateBlameDue`) gets the same gate command run at the merge-base in a detached scratch worktree (`core.redFirstRunCmd`, nothing applied; a repo-declared gate runs the merge-base's own `.worktree-check`), cached per repo + merge-base + command (`core.gateBlameKey`) and queued in the repo's gate lane as `low`, so `core.mergeGateReleases` starts it only when no gate that judges a merge is waiting there. The review's `v.gateBlame` (`core.gateBlameVerdict`) splits the failing lines into already failing on main and new in this branch, matched per `== <suite> ==` section with durations, line numbers, the checkout's path and mktemp names normalised away, one main line per branch line; a run on main that couldn't run or timed out counts on neither side. Informational only: readiness, the card line, "needs you" and the delegated merge never read it.
- Main-green check: a routine with `"action": "gate"` (**Check main is green** on the ⏰ Routines board; opt-in per repo, optional `branch`, default `main`) runs the repo's merge gate (`core.mainGreenGateFor`) in its main checkout through the repo's gate lane as `low`, after checking the checkout is on that branch with no uncommitted tracked changes (else couldn't-run, `core.mainGreenRun`). Red raises one banner (and ntfy with escalation push), an **⚠ main is red** flag on every card of the repo with the failing lines in its tooltip, and a `mainred` coach-log entry; the next green clears it (`core.mainGreenVerdict`). Couldn't-run and timed-out runs change nothing. A fleet freeze or a held session of the repo skips the check (listed). Verdicts persist in `~/.claude/cc-main-green.json`.
- Main moved notice (`merge.mainMovedNotice`, default on): at the verified-merge edge (`FX.mergeAutoClose`), the merge's files (the verify command's new `@@files`, read by `core.mergeVerifyFiles`, never by the verdict) are matched against each other live worktree session's radar files (`core.mainMovedTargets`: same repo, not the main checkout, the merged session or a remote one). Each session that overlaps gets one turn-end-only mailbox note through `FX.deliverTo` (`core.mainMovedMessage`: "main moved to <sha7> (<unit>), touching <files>: rebase onto main before you ask to merge"). A turn-end-only message is never typed (`core.mailboxRoute`'s typeable count; `FX.mailboxClaim` passes it over), and it is announced once per repo + merged sha in `~/.claude/cc-merge/main-moved.seen`, across reloads. Fixed with it: the radar scanned a repo with only ONE linked worktree as empty, so the last sibling left after a merge had no files to match.
- Grant grading: a batch unit's merge on Adam's grant waits for his Merge click when its diff touches
  hook wiring, `CLAUDE.md`/`methodology/`, `DECISIONS.md`, `defaults/`, CI, migrations, lockfiles or
  `.claude/settings*`, deletes a tracked file, or the checker reported a high-severity finding
  (`core.grantRisk`, read from a new uncapped `@@allfiles` facts section). Otherwise it merges only on
  evidence Shepherd holds: the gate's pass for that commit, plus the checker's pass with
  `verify.onMerge` on, so an ungated repo's units now wait too. The card says why; his own click is
  never graded. `merge.grantWaitsFor` lists the categories (all on).

### Batches

- Added: **Brief pre-flight**. A proposed batch's full briefs (not the review's 300-character cut) are scanned for force push, push to main, deleting or skipping tests, `rm -rf`, secrets and CI or deploy files, negation-aware ("never git push" doesn't count), plus two units citing one file and more than one hook-wiring unit; the review lists each flag with the words that raised it, the card counts them, and `cc-fleet.sh propose` prints one line (`cc-fleet.sh preflight` checks a file without proposing). Advisory only: Approve is never held. The panel's Lua and the script's jq answer to one table, `tests/fixtures/brief-flags.tsv`.
- Fixed: a batch Adam approved after the driver's `cc-fleet.sh propose` had stopped waiting (killed at
  a 10-minute background limit) was stranded: nothing could collect the answer, the batch read
  "proposed" for good, and it had to be proposed and approved again. `cc-fleet.sh propose --resume <id>`
  now collects a late answer, for the session that proposed it only.
- Fixed: nothing told the driver when its approval was stranded, so an approved batch sat until Adam
  asked what was going on. An answer still uncollected 30 seconds after Adam gives it now mails the
  driving session (once) the `cc-fleet.sh propose --resume <id>` command that acts on it.

### Sessions Shepherd couldn't see, and History

- Grey cards: a live interactive session in `~/.claude/sessions/<pid>.json` that no status file covers
  (started before Shepherd's hooks, or with hooks off) gets a grey card in its own row under the grid,
  with its folder, Claude Code's busy/idle and "restart it to get live status" (never an `sdk-*` headless
  run, Shepherd's own `claude -p` included). It's matched by pid, or
  by session id for a terminal status file that records no pid, and must stay alive (`FX.probeAlive`) and
  unmatched for 15s first. Built in `refreshList` (`FX.stepHookless`, `core.hooklessSessions`) and kept on
  `FX.hookless`, never in the tick's list, so no sender, needs-you, close verdict, restart snapshot or count sees one.
- Kept transcripts: every transcript of a project ★-pinned in 🗂 History is copied into
  `~/.claude/cc-keep/<project>/<session>.jsonl` (mode 700) once its session ends, and again when it
  grows, with an async `cp -c` (APFS clone) on its own 5-minute timer, one task at a time. The ★ set,
  which lives in the panel's localStorage, now reaches Lua (`keep-pins`, kept in `cc-keep/pins.json`).
  History (**📦 kept** / **📦 kept copy only**), fleet search and Seance read the copy once Claude Code
  has deleted the original. Nothing deletes a copy on its own: unstarring offers **Remove kept
  copies**, confirmed first, and `uninstall.sh --purge` leaves the folder. Diagnostics shows
  `cleanupPeriodDays` (30 when unset) with **Keep transcripts 365 days**, which writes only that key
  (`core.settingsNumberCmd`, atomic and symlink-aware like the env writer).
- Past sessions: 🗂 History also lists every transcript in `~/.claude/projects` and every kept copy
  (AI title or first prompt, size, date), read by a background scan (`FX.refreshPastSessions`, 60 a pass,
  never the tick). **↻ Resume** reopens a verified-dead session (`core.pastLiveness`: no card, no live
  `~/.claude/sessions` entry, no process holding its id): VS Code through `core.restartTabUri` and
  `FX.openClaudeTab`, now its second caller (the D-14 pins say so), and a terminal one with `claude -r`. Spike
  S4 found a missing transcript opens an empty tab, so a kept-only session gets its copy put back
  first, never over a file.
- Restart outcomes: a Restart fleet row no longer ends at "opened" (a link went out, a line was typed).
  Each reopened session ends as **resumed** (its hooks wrote again, or a session file names it under a
  new process), **came back fresh** (a new session in its folder, named only while no other reopened
  session waits there) or **didn't come back** (neither within 5 minutes), shown as a chip on its row,
  recorded as `restart_outcome` and summed up in one toast per run (`core.restartOutcome`).

## 2026-10-02 — A failed tool no longer stays "in flight"

- Fixed: Claude Code fires `PostToolUseFailure` instead of `PostToolUse` when a tool fails (a Bash
  command that exits non-zero, an interrupted tool), and Shepherd wired no hook for it. The failed
  tool stayed marked as running, even after the turn ended, so every automated send to that session
  (auto-feed, the router, rules, auto-continue, the self-summary) was refused with "tool" until it
  ran another tool. `cc-status.sh posttoolusefailure` now clears it like a successful tool's end,
  and a cancelled AskUserQuestion takes its question off the card. Needs `make setup`.

## 2026-09-30 — The coach offers a fresh run on a stale suggestion

- Coach overlay: a suggestion whose Apply is refused because `CLAUDE.md` changed since the coach
  read it now has **Run the coach again** next to Skip (a `DECISIONS.md` entry refused for the same
  reason too). No other refusal shows it: a fresh run only fixes a file that moved.
- Coach overlay: while the coach runs, its line shows how long it has been reading, ticking every
  second, and when it gives up (`coach.timeoutSeconds`), so a slow run doesn't look like a dead one.
- Coach: each suggestion now says what sessions do today and what they are expected to do once it
  is applied (**Today** / **Expected after** in the overlay), and an applied edit's commit message
  carries both, so `git log -- CLAUDE.md` reads as a record of what each change was for.
- Coach: every applied edit is kept in a per-repo history that outlives the next run (**Applied
  edits** in the overlay: its commit, the text before and after, what it was expected to change),
  and **Undo** takes one back out of `CLAUDE.md` in a commit of its own. Nothing is rewritten.
- Fixed: an edit applied before the coach kept a history was seeded into it in memory only, so the
  next coach run (which replaces the run's record) lost it. The seeded history is now written to
  its file, and a run seeds it before replacing the record.
- Fixed: CI (ubuntu) was red from the build program's first push. The coach test stood in for
  Hammerspoon's file API with BSD `stat -f`, and the `cc_remove` reap test ran the bash library
  `cc-lib.sh` through plain `sh` (dash on ubuntu). Both now work on Linux, and
  `tests/portability.test.sh` catches either mistake on a Mac.
- Fixed: a coach suggestion was refused with "its text isn't in CLAUDE.md any more" when the text
  was there, only hard-wrapped differently from how the coach quoted it. Apply now finds a quote
  that differs only in line wrapping or spacing (exactly once, never inside a code fence), leaves
  the file's own lines as they are, and the alert no longer claims the text was removed.
- Fixed: the panel could stop answering clicks altogether (after a screen unlock on 2026-09-30).
  The page was left scrolled 491px with nothing to scroll, so it was drawn in place but clicks
  landed 491px off. The panel now puts a page that is scrolled past its content back, on every
  refresh, on a resize and when it comes back into view.
- Coach overlay: a suggestion that only adds text but whose quote isn't in `CLAUDE.md` (the coach
  paraphrased it) gets **Add to the section anyway**: only the new part goes in, at the end of its
  section, committed like any Apply, and recorded (history, Undo) as what was written. Rewrites
  don't get it. Such a suggestion, and any whose quote isn't in the file exactly once, now also
  offers **Run the coach again**, with a tooltip that says the quote doesn't match rather than that
  the file changed.
- Coach overlay: a skipped suggestion (or `DECISIONS.md` entry) has **Bring back**, which puts it
  back with the ones waiting. Skip was final before.

## 2026-09-30 — The build program

Everything the build program landed, one line per unit, grouped by area. The README's
[feature tour](README.md#feature-tour) links each feature's reference page.

### Cards and statuses

- A turn that ends on an API error or a usage limit reads as an error instead of Working (the transcript's `isApiErrorMessage` record, and a new StopFailure hook); a usage limit reads `[budget exceeded]` with its reset time, and auto-continue skips it.
- A finished card says how its last turn ended (done / made progress / only planned / did nothing / blocked / needs follow-up), Shepherd's own sends are marked `[shepherd]`, and task notifications or compaction summaries are no longer read as Adam's prompt.
- Batch units and very long turns get their turn label too: with no prompt from you in the last 256KB, the turn starts at the newest message from another session, or covers the whole 256KB.
- A session whose turn ended while a background shell job still runs reads **Running 1 job** instead of "Ready for you", until the job finishes or is stopped; dev servers and watchers don't count, and a job stops counting after 30 minutes.
- Each card says what its session is working on: your latest prompt (the transcript's `last-prompt` record, skipping `[shepherd]` sends), or for a batch unit its unit, with chips for the tool running now and the skill in use; the detail panel shows it under the name.
- Pinned links: a new shipped `cc-pin.sh add|rm|list` (needs `CLAUDE_CODE_SESSION_ID`) keeps up to 8 links per worktree in `~/.claude/cc-pins/<encoded git root>.json`, so they survive `/clear`; they show as escaped chips in the card's badge row and the detail panel, and a click opens an http(s) link in the browser or a file under the git root with `/usr/bin/open` given an argv. Links with a shell metacharacter, whitespace, a quote or a control character are refused, and every click re-checks the link against Shepherd's own git root and the file's real path (`core.pinCheck` / `core.pinOpenPlan`; `tests/fixtures/pin-links.tsv` holds the CLI and the panel to one table). A verified merge clears the unit's pins, and both removers drop the pins of a worktree whose folder is gone.
- Scheduled-tasks lock check (`schedLock.enabled`, default on; `schedLock.refreshSeconds` 60): a project card shows 🔒 when a launch folder's `.claude/scheduled_tasks.lock` is dead (its pid gone, or `LC_ALL=C TZ=UTC ps -o lstart=` no longer reads its `procStart`, a reused pid), committed (`git ls-tree HEAD`, cached per HEAD sha) or held by a live session on another card (by session id, else by pid after a `/clear`), with the fix in its tooltip (`git rm --cached` plus a `.gitignore` line, or `rm`), which Shepherd never runs (`core.schedLockVerdict` / `schedLockView` / `schedLockCards`). One background probe per refresh (`FX.refreshSchedLocks` on its own 30s timer, an hs.task with stdout in a scratch file, Shepherd's own pid as the ps control), never the tick; a malformed lock (maybe mid-write) is left alone.

### Usage, cost and time

- A session set to `[1m]` (in settings.json, settings.local.json or a spawn's model) reads a 1M context window, so its context bar no longer shows 100% at 200k.
- Token totals count each API message once (Claude Code writes one record per content block), include subagent transcripts, and price 1-hour cache writes at their own rate.
- Usage totals survive a Hammerspoon reload: the per-transcript offsets, totals, 7-day events and seen message ids are saved to `~/.claude/cc-usage-state.json` (every 5 minutes and on shutdown), so a reload reads only new bytes instead of every transcript from byte 0.
- Each commit in the commit drawer names the session that made it, and a live one opens its Transcript: `cc-commits.sh` lists the `[branch sha] subject` lines `git commit` printed into the transcripts (`@@commitsess`), matched to commits by subject and author time so a rebase keeps the link. Commit messages are untouched.
- Commits made with `git commit -q` link to their session too: the subject is read from the `git commit` command (a heredoc, `-m`, or a `-F` file), which lifted today's linked commits from 2 of 33 to 33 of 33.
- Where the time went: ⏱ Time in the detail panel (one session) or a card's Instances (the project) says in plain sentences how long went on waiting for you, usage limits, stalls, errors and API retries, how turns ended, the cache hit rate, 5-minute vs 1-hour cache writes and the subagents' share. The tick ledgers `waited{source, seconds}`, `hung_end` and `error_end` as each episode ends, `session_start`/`session_end` gain `source`/`reason`, and a background index (`FX.refreshTimeIndex`, its own timer) reads only the transcript bytes that changed.
- How often each skill works: the time index (unit 34, its background pass, never the tick) now emits one episode per Skill tool_use or `<command-message>`-first slash-skill prompt -- id, skill, goal (the turn's prompt, `core.skillGoalOf`), span (the records carrying that `attributionSkill`) and outcome (unit 9's `core.turnOutcome` over what the turn did from the invocation on, through the new `core.turnEvidenceNew/Add/End` that `core.turnEvidence` now walks with), folded incrementally with the index; a subagent's inherited attribution starts no run, a skill it calls itself is one. 🔌 MCPs & Skills shows "N runs · x% ok" per skill (`core.skillOutcomes`: done / made progress ok; blocked / did nothing / interrupted not ok; follow-up, planned and running not counted) and its newest runs, each labelled ok / not ok by a click into `~/.claude/cc-skill-labels.json` (atomic; a hand label wins). No session remover touches that file; `--purge` removes it.

### Reaching a session

- Session mailbox: `FX.mailboxSend` leaves a session a `[shepherd]`-marked message in `~/.claude/cc-inbox/<key>/` (one `<time>-<order>-<nonce>.msg` per message, never a slash command). `cc-status.sh stop` hands the oldest over by blocking the stop with it (`cc_stop_decision`, printed once at the end; never while `stop_hook_active`), a resumed or compacted session is shown what still waits (`cc_session_context`'s mailbox part), and an idle session is typed a one-line nudge only in kitty or a VS Code window of its own; in a shared window the card says **1 message waiting**. Each message is claimed by rename, so it arrives once; a body whose nonce isn't its name's is left alone. Reaped with the session, listed in Diagnostics, ledgered as `mailbox_sent` / `mailbox_delivered`.
- cc-send: a new shipped `cc-send.sh <project|session> "prompt" [--wait] [--timeout S]` hands a live session a prompt from any shell through the session mailbox. Shepherd picks the target (`core.sendTarget`: a session by key or name, a project by root or name -> its best live session, idle before busy, never one waiting on you, never the caller; none or ambiguous is refused with the choices) and delivers through `FX.deliverTo`, the helper tickets will reuse; `--wait` follows the transcript to the end of the turn that takes the prompt and prints only the reply on stdout. Requests live in `~/.claude/cc-send/` and go with the session that made them; the ledger records `send_delivered` / `send_refused`.
- Cross-repo tickets: a new shipped `cc-ticket.sh file --repo <root|name> --title T [--body B] | take | reply | close --note N | wait | show | list` lets a session file work for another repo's sessions. Each is `~/.claude/cc-tickets/<id>.json`, changed only by claiming the file with a rename (`cc_ticket_update` / `FX.ticketUpdate`). Shepherd offers each open ticket to the target repo's least-busy live session (`core.ticketCandidates` on `core.sendCandidates`) through `FX.deliverTo`; an offer not taken in 45 minutes, or whose holder's session is gone, is reclaimed and passed to another. Replies and the closing note (required) reach the other side through its mailbox, at its next start (`[Shepherd: tickets]`) or from `wait`. A ticket no session can take waits on its repo's card (🎫 N, **Open a tab for it**) and on ☰ → 🎫 Tickets. Both removers put an ended session's tickets back; `--purge` removes `cc-tickets/`.
- Decisions inbox: `cc-decide.sh ask --question … --default … [--options a|b|c] [--blocking]` lets a session with a sensible default go ahead instead of stopping (non-blocking prints the default at once; `--blocking`, in the background, prints Adam's answer or the default at its timeout). Questions are `~/.claude/cc-decide/<key>.<epoch>-<pid>.json`, answers `<id>.answer` bound to the record's nonce read from disk and claimed with `mv`. ☰ → 📥 Inbox lists open questions and held AskUserQuestions fleet-wide, answerable in place; a late answer reaches a live session through its mailbox and a stopped one at its next start (a `[Shepherd: decisions]` part), and one that is the default only closes it. A blocking question needs Adam; an open one is a heads-up, both inside `core.needsYouKind`. Both removers drop a session's open questions (an answered one waits for its next start); `--purge` removes `cc-decide/`.
- Restart the fleet in place: Shepherd keeps `~/.claude/cc-restart.json` in step with the fleet (written whole, only on a change: id, folders, editor, window, permission mode, model, turn in progress; an ended session stays `restart.keepHours`, one Shepherd drops itself leaves), and **☰ → ♻️ Restart fleet** previews what would reopen, where and how before anything does. **Reopen** brings back only sessions verified dead (no live process in `~/.claude/sessions` or `ps`, start times compared, Shepherd's own pid as the control), one at a time and each at most once: a VS Code/Cursor tab through the Claude extension's link for that session (`core.restartTabUri`, D-14 revised for this path only, re-verified right before the URI goes out), a kitty/Terminal session with `claude -r <id>` (`core.spawnExtraFlags` gains `resume`) in its own window when that is still idle at a shell, else a new one, and `Continue` typed once where a turn was in progress, through the readiness check. `restart.dryRun` / `automation.dryRun` record it in the Automation trace and open nothing.

### Automation

- Automated typing waits until the session can take it (`core.readyToType`): auto-feed, routing, a rule's nudge/continue, auto-continue, the self-summary and the `/rc` sweep never type mid-turn, into an approval or held question, during a tool, within 3s of a status change, or twice at once; in kitty, only into an empty composer (Adam's half-typed text, a menu or the trust dialog refuse, via `kitty @ get-text`), with the text and its Return as two writes. A refusal is ledgered once as `typing_refused` and the session is left alone until its status changes.
- Automation dry run and trace: every automatic effect goes through one door, `FX.automationAct` (the typed ones inside `FX.typeWhenReady`'s slot; auto-respawn, ending a tab-less leftover, a rule's log/relabel/feed, a mailbox send, arming a resume and its push at their call sites). `automation.dryRun` (all) or a feature's own `.dryRun` (`autoContinue`, `queue`, `rules`, `respawn`, `summary`, `resume`, `tabless`, `mailbox`, `remoteControl`) records `would_<kind>` and acts on nothing, after the readiness checks; both are switchable in Settings → Automation and kept through a Save. Each decision (acted, would, refused and why) lands in ☰ → ⚡ Automation trace and the detail panel's ⚡ Trace, newest first with repeats as ×N (`core.collapseTrace`), and once per new row in the ledger (`would_<kind>`, `automation`). Outside a dry run nothing an effect does changed; `queue.dryRun` lost its own side door (it used to only print) and moved into the new Settings section.
- Auto-continue backs off when turns change nothing: a turn labelled did nothing or only planned no longer resets the attempt budget, and from the second in a row (per launch folder) the next continue, auto-continue's or a rule's, waits 2 minutes, doubling up to 30 (`autoContinue.backoff.startSeconds` / `maxSeconds`); the card reads "backing off · 4m", and your own prompt or a turn that made progress resets it. `autoContinue.enabled` is on in `defaults/`.
- Resume at the limit reset (`resume.enabled`, on in `defaults/`): a new `cc-resume.sh` (StopFailure, matcher `rate_limit`, `async` + `asyncRewake`) arms `~/.claude/cc-resume/<key>.json` when a usage limit stops a turn, waits for Shepherd's nonce-bound plan (the plan meter's `resets_at` for the full window, else `core.parseResetTime` on "resets 3pm (Zone)"), and at the reset plus 15–75s jitter prints "[shepherd] The usage limit has reset: continue the task." and exits 2. Once per window per session (kept in hs.settings), no re-arm before a clean Stop, a per-model limit says "switch model", kitty/terminal stand down while Claude Code's own `autoContinueAtUsageLimit` is on (it is when unset; only an explicit `false` hands them to Shepherd). The idle rewake is unverified, so 2 minutes past the reset Shepherd types the line where typing is allowed, or in a shared VS Code window says "limit reset — continue it" and pushes to the phone; never twice. The card says "resumes at 3:00pm" with Resume now and Cancel.
- Handoff notes: each finished turn writes `~/.claude/cc-notes/<key>.handoff.md` (last result, files touched, errors, the worktree's open TODO lines, the transcript); after `/clear` the new session is told where its predecessor's note is (matched by the claude pid), and a respawned session starts with the whole note once (`cc-notes/pending/`). `cc-status.sh sessionstart` prints them through `cc_session_context`, labelled and capped at 8,000 characters; notes are pruned after 14 days, and `respawn.enabled` is on in `defaults/`.
- Auto-compact with notes (`compact.enabled`, on in `defaults/`; ⚙ Settings → Auto-compact): Shepherd sets `env.CLAUDE_AUTOCOMPACT_PCT_OVERRIDE` in `~/.claude/settings.json` to `compact.atPct` (85) through `FX.setClaudeSettingsEnv` (that key only, atomic, symlink-aware, an unparsable file left alone; turning it off removes only Shepherd's own value), and leaves each live session `~/.claude/cc-notes/<key>.due-at` `notesLeadPct` (5) points earlier, measured as Claude Code does (the window less its 20k output reserve; `[1m]`-aware): 144k/153k tokens of 200k, 784k/833k of 1M. At the first turn end past it, `cc-status.sh stop` blocks once per compaction cycle through `cc_stop_decision`, asking for `<key>.notes.md` (never while `stop_hook_active` or in plan mode; the card stays working). A new `cc-status.sh precompact` (PreCompact group) tells the summary the notes come back, and SessionStart(compact) hands them back through `cc_session_context`, up to 12 KB. 📝 on the card, a Notes line in the detail panel, a Diagnostics warning when an installed claude (CLI or an extension's bundled binary, grepped in the background once per version) stops mentioning the override. Ledgered as `notes_requested` and `compaction`.
- Task packets: **+ Packet** in the queue panel saves a task with its evidence -- cited `path:line[-line]` ranges read at the session's HEAD in the background (`core.PACKET_READ_SH`) and kept with that sha, repro steps and done-when -- atomically to `~/.claude/cc-queue/<qk>.packets.json`, and queues an `@packet:pN <title>` token (never read as an `@role:`). At feed time `renderFeed` types the packet only while every cited range is unchanged at the receiving worktree's HEAD (`FX.packetGate`: a background re-read, verdicts keyed by the HEAD `FX.gitHead` reads from the repo's files); otherwise the task stays queued, the card says `📦 cited code moved: …` (escaped) and `packet_moved` is ledgered once per episode. Auto-feed holds the done edge's feed while a packet is checked (`core.packetAutofeed`), the router skips, Feed next goes once the check lands. A batch unit's `packet` is checked at the repo's HEAD before `FX.fleetOpenTab` opens its tab (refused with the reason when it moved) and its evidence goes into the unit's message.
- The coach: weekly (`coach.enabled`, off by default; `coach.day`, catching up after sleep) or from a session's **🧭 Coach** button, Shepherd digests the repo's last 10 transcripts (corrections, interrupts, tool errors, denials with a note, Not yet notes; ~30KB, `core.coachDigest`) plus its own log of merge notes and checker findings, and a headless read-only Sonnet (`FX.runHeadless`, the checker's lane, never while that repo's checker runs, `coach.maxBudgetUsd` $1) proposes up to 5 `CLAUDE.md` edits with evidence and optional `DECISIONS.md` entries. They wait behind a 🧭 chip on the card; the Coach overlay's **Apply** writes and commits `CLAUDE.md` alone (`git commit -- CLAUDE.md`, plain message), refused when the file changed since the coach read it (hash) or has uncommitted edits. A run a reload killed reads lost and is retried, never a verdict; bad JSON is couldn't-run. `--purge` removes `cc-coach/`.

### Approvals and safety

- Always-ask commands: `git push`, `rm -rf`, `git reset --hard` / `clean -f` / `branch -D` / `worktree remove --force` / `checkout -- .`, any publish, `gh release create` and `gh pr merge` wait for your click on the card even with the gate unarmed; no autopilot, auto-allow, repeat approval or bundle passes them, and with Shepherd closed the hook answers "ask". Compound and wrapped forms count, quoted text doesn't (`cc_always_ask_match`); extras in Settings or a bundle's `alwaysAsk`.
- Talk mode: one click in the tile menu or the detail panel makes a session discussion only (`~/.claude/cc-talk/<key>`, a TALK badge on the tile). Its edits outside `~/.claude/` and the scratchpads, and every shell command that isn't read-only (`cc_cmd_readonly`), are denied with "Talk mode: discussion only", gate armed or not; the ledger records `by: "talk"`.
- Worktree fence (`gate.fence`, on in `defaults/`): a session can't edit a sibling worktree of its repo, or run mutating git aimed at one (`-C`, `--git-dir`, `--work-tree`, `GIT_DIR=`, `GIT_WORK_TREE=`, or after `cd <sibling>`), gate armed or not; read-only git goes on, a session in the main checkout may change main, and its own approved `merge --ff-only` into main is exempt. Denials read "Worktree fence: <path> belongs to another worktree of this repo" and the ledger records `by: "fence"`; an own edit or a plain command starts no git.
- One worktree, one agent: Shepherd won't spawn or respawn a session into a linked worktree another live session is using, and a new `cc-worktree-guard.sh` hook denies EnterWorktree into one; `make setup` now adds every per-tool PreToolUse hook group an existing install lacks, not only the question hook's.
- Settings Save keeps policy bundles, attachments, `spawn.matchWindowSize` and `_`-prefixed notes instead of deleting them.

### Merging

- Merge hardening: a unit whose changes add conflict-marker lines isn't ready and `cc-merge.sh request` refuses it (`@@markers`, never whitespace errors); after the merge, `cc-merge.sh done` and Shepherd's own verify (`core.mergeVerifyCmd`) check that main is on its branch, its tracked files are clean (untracked never count), no markers came in with the merge (from the branch's own reflog entry), and the stash didn't grow since the request (a new optional `stash_count`). A verified merge stays verified. The methodology says to restore stashes by hash, never a bare pop.
- Merge checker (`verify.onMerge`, on in `defaults/`): every merge request gets red flags from the diff with no model (`core.diffRedFlags`: added conflict markers, deleted tests or lines removed from one, a new `.skip`/`.only`, stubs), then a headless read-only `claude -p` review (`FX.runHeadless`: Sonnet, hooks off, no MCP, Read/Grep/Glob and read-only git, `verify.maxBudgetUsd` default $1), one per repo at a time, once per request per commit. The verdict (pass / fail / couldn't run) sits in `~/.claude/cc-merge/<key>.checker.json` and shows in the review; a batch unit merges on the grant only after a pass, a couldn't-run is retried once and then waits for Adam, and Adam's own Merge click never reads it. 🔎 Verify runs the same review for any session.
- Red-first proof (a `redFirstCommand` on a `merge.gates` entry, `{files}` = the changed tests): once the pre-merge gate passes, Shepherd applies the unit's changed test files (an uncapped `--diff-filter=AMR` list, its own git) onto a detached scratch worktree at the merge-base in `~/.claude/cc-scratch/`, runs the command there in the repo's gate lane and removes the worktree; the same files that exist on the base tip run there too (cached per tip) so failures main already has are split out. The review shows `v.redFirst`: proved red, not red (which files) or couldn't run, which never counts as red; nothing blocks on it. `tests/run.sh` takes file arguments (`bash tests/run.sh tests/a.test.lua …`), each file under a `== <path> ==` header, and a file that crashes before a FAIL line gets one.
- Repo-declared merge gate (`merge.repoGate`, off by default): a request no `merge.gates` entry matches runs the base branch's `.worktree-check` as its gate, read with Shepherd's own git from `refs/heads/<base>` (never the worktree's copy, so a unit can't rewrite its own gate) into a scratch file and run with the worktree as cwd (a shell script sees `$0` as the checkout's own `.worktree-check`), in the same one-lane-per-repo queue; no file on the base means no gate. The review labels it "repo-declared gate" and warns when a diff edits `.worktree-check`.
- Requirement ids and merge receipts: a Requirements detail tab (id `reqs`, gated on the session being in a git repo) lists and adds the repo's `REQ-NNN` ids, which Shepherd mints per repo, never reused, in `~/.claude/cc-reqs.json` (the only writer: `core.reqsMint` re-reads, writes a temp file, re-reads again and `mv`s; a changed list refuses the add, a corrupt file is never overwritten). Every merge review carries `v.receipt` (`core.mergeReceipt`): the source (batch unit / REQ ids the request names / first prompt), the requester's words (the driver's brief or `FX.sessionFirstPrompt`), changed tests by layer, gate / red-first / checker evidence, and known issues from a new optional `cc-merge.sh request --known-issues`. Display only: readiness and the delegated merge never read it. `--purge` removes `cc-reqs.json`.

### Batches and worktrees

- Batch relay: the driver follows its units with `cc-fleet.sh wait --batch <id> [--after N] [--wait-max S]` in the background instead of stitching idle notices, messages and status polls together. Each tick after the needs-you stamp, Shepherd turns every unit's live state into events, once each (`core.unitEvent`: tab opened, asked a question, turn finished, merge requested, gate red, checker fail, merged, blocked, session ended), and appends them, numbered, to `~/.claude/cc-fleet/<id>.events.jsonl`; a unit is found by its session id, else its process (a `/clear`), and a reload re-reads the file instead of re-telling. `wait` prints the events after `--after` and the next `--after` to use (exit 0), 4 at `--wait-max`, 5 once the batch stopped, 6 when Shepherd is down; driver only. A batch stopped or denied over a week ago is pruned, every file of it including its events (`FX.removeBatch` in the tick, `cc_fleet_remove_batch` when a driver proposes).
- Overlap radar and unit order: a background scan per repo (`FX.refreshRadar` on its own 30s timer, `radar.refreshSeconds` default 120, never the tick) collects each linked worktree's branch diff, dirty and untracked files and runs `git merge-tree --write-tree --name-only` per pair (`core.RADAR_SH`, parsed by `core.parseRadarScan`); overlapping pairs and a merge-order hint (a requested merge first, then the smaller change) show on the cards, Instances and the merge review, all escaped, and gate nothing (`radar.enabled`). Batch units take optional `blockedBy`, `covers` and `packet` (cc-fleet.sh's check and projection, `core.parseBatch`, `core.batchView`, `core.fleetUnitMessage`): an unknown slug or a circle is refused, a waiting unit's tab answers "waits for X" (`cc-fleet.sh tab` exits 7) and its merge isn't ready until its blockers merge, and a unit behind a blocked one is "blocked by a blocked unit" so the batch can finish. Old batch files parse as before.
- Coverage index: a batch may carry the issue list it was built from (`issues[{id,title}]`) and `triage[{id,as,note}]` (as = dup / wontfix / later / covered-elsewhere, a note required) beside its units' `covers` (cc-fleet.sh's check and projection, `core.parseBatch`, `core.batchView`); a covers or triage id not on the list is refused, and `cc-fleet.sh propose` refuses a batch that leaves an issue neither covered nor triaged, printing each uncovered id and title. `core.batchView` lists uncovered issues and marks the proposal not approvable (the review shows them as text and disables Approve), and `FX.batchApprove` re-checks coverage from the file on disk (`core.batchApproveProblem`), never the rendered view. Old batch files parse as before.
- Worktree leases (`lease.*`, on in `defaults/`): a New worktree tab, a batch unit's tab (`FX.fleetTabPoll`) and Instances Open lease the worktree its own port, the lowest in `lease.portFrom`–`portTo` (4100–4199) that no lease of any repo holds (`core.leaseMint`), and a database path `<lease.dbDir>/<repo>-<unit>-<port>.db`, in `~/.claude/cc-lease/<encoded main checkout>.json` (Shepherd the only writer, temp + rename). The session learns it from its prompt (`core.leasePromptLine` in `core.worktreeTabPrompt`, `core.enterWorktreePrompt` and `core.fleetUnitMessage`), from a `[Shepherd: lease]` part of `cc_session_context` at every start, `/clear` and compaction inside the worktree, and from `$(git rev-parse --git-dir)/shepherd-lease.env` (`PORT=`, `DB_PATH=`). The card shows `:PORT` (escaped). A sweep on the commits timer (`FX.sweepLeases`, never the tick) frees a lease once its worktree is gone, or a day after it was minted if the worktree never appeared, and deletes the database file it named plus SQLite's sidecars when they sit directly in `lease.dbDir`. Both removers drop lease files that name no main checkout, and torn writes (`FX.pruneLeaseFiles`, `cc_lease_prune`). `--purge` removes `cc-lease/`.

### My List and what a project knows

- Needs a live run: `core.parseTodoFile` accepts `- [~] text` (a check only a live run proves; never done) and a `(needs live run)` / `(live check)` marker in any case on a `[ ]` or `[x]` line; each sets `liveRun`, OR'd across duplicates and worktree copies like the `[x]` claim, and the text keeps the marker so flipping only the checkbox keeps one item. My List shows a **▶ live run** chip on those rows (beside a marked `[x]`'s ✓ auto) and a **▶ live run** toggle beside the filter box that keeps only them on a project tab or MASTER (the Done drawer and the Archive are never filtered; ✓ Mark all steps aside while it is on). The methodology gains the TODO.md contract, `[~]` included.
- On purpose: a repo's `DECISIONS.md` (one `## <what>` per deliberate choice, with `Why:` and `Date:` lines) shows in a new **On purpose** detail tab (id `onpurpose`), offered to any local session in a git repo; its form adds an entry at the end of `FX.gitRoot(cwd)/DECISIONS.md` (creating it with a header the first time) through the stories-save guard: re-read, refused if the file changed since the tab read it (a missing file has its own hash, `core.decisionsSaveDecision`), written atomically. Every field is escaped. A session in such a repo gets one `[Shepherd: onpurpose]` line at every start, `/clear` and compaction (`cc_session_context`); the merge checker reads the base branch's copy (`git show <base>:DECISIONS.md`) and doesn't flag what it lists, while an entry the change adds is reviewed with it; handoff notes name the file; the methodology says to read it before changing anything it lists.
- Find-only audit: a built-in **🔍 Audit (find-only)** chip in the New session dialog spawns an auditor that reads the code and drives the running app in headless, isolated Playwright (1280×800), with `--permission-mode dontAsk --allowedTools=Read Grep Glob mcp__playwright__* Edit(//<findings>)`, strict MCP, and a `--settings` file that denies `Bash`, `NotebookEdit`, `browser_run_code_unsafe` and every edit in the audited folder and its repo root (a deny beats a hook's "allow"; `dontAsk` doesn't) and holds a hook that denies any Playwright call naming a file (Claude Code roots MCP servers at its cwd). `core.spawnExtraFlags` gains `allowedTools` (one `--allowedTools=` element: the flag is variadic and would eat the task) and `settings`. Findings go to `~/.cc-audit/<project>/AUDIT-FINDINGS.md` (Claude Code refuses writes into a `.claude` folder under `dontAsk`); the launch files to `~/.claude/cc-audit/<project>/`. `- [ ] [SEV] AUD-NNN` lines import into My List with `TODO.md` (`core.parseAuditFindings`), tagged with a 🔍 severity chip and never done; `--purge` removes `cc-audit/`.

### Health checks

- Each new Claude Code version is checked once, in the background, against what Shepherd relies on (the hook events it wires, the env vars it uses, the session files' fields, and `message.usage`, `origin.kind`, `last-prompt` and the interrupt marker in transcripts): Diagnostics shows a Claude Code compatibility section, and a failure raises a toast and a phone push once per version.
- The Claude Code compatibility check finishes again when a version's transcript tails pass 64KB: its output goes to a scratch file instead of the task's pipe, which Hammerspoon reads only when the task exits.

### Install, docs and tests

- One list of shipped files (`SHIPPED`) that install.sh, uninstall.sh, `make install` and the tests all read, and `make setup` wires every hook a new release adds to an existing install: a new script on an event Shepherd already uses, and a new matcher group on any event (not only PreToolUse). A re-run changes nothing, and uninstall removes exactly what install added.
- The README is a ~280-line front page; the reference detail moved to eleven pages under `docs/`, and `tests/readme.test.sh` keeps the feature tour in step with `core.FEATURES`.
- The final docs pass: the README tour, the docs index and the reference pages say what the app does today (the ☰ menu, the detail panel's tabs and buttons, Diagnostics' rows, what a fresh install turns on), `docs/configuration.md` lists every config block the code reads with its default and every file `--purge` removes, the screenshots are regenerated from fixtures, and `tests/readme.test.sh` checks each of those against the code.
- The test suites no longer write fake events into the real audit ledger; `tools/ledger-quarantine.sh` moves the ones already there to `cc-ledger/quarantine/`, and fleet search skips that folder.
- Parallel units' CHANGELOG lines and fixture vocabulary merge without conflicts (`.gitattributes` union), and a stray `deno.lock` is ignored.
- A labelled scenario corpus (`tests/scenario-replay.test.lua`) replays 12 moments of real, scrubbed transcripts through the six transcript detectors (turn label, resumed, awaiting a tool, interrupted, error, looping) and prints each one's accuracy; it found two misses, pinned as known: a TODO line flipped with `sed -i` doesn't make a turn *done*, and three different edits of one file read as a loop. **Capture as scenario** (detail panel and card menu) saves a card's scrubbed 64KB window to `~/.claude/cc-scenarios/` with a label to fill in, and `--captures` replays your labelled ones. The scrubber moved to `cc-scrub.js` (shipped) and now keeps `attributionSkill`, tool-input key names, the denial words and `git commit`.

### Bug sweeps

- Fleet, merge and spawn sweep (twelve fixes): an automation rule's `provider` match works (every tile carries its provider id, `core.stampProviders`); `score.weights` reaches the Score button, its trend and the A/B compare (`core.scoreOpts`); `cc-fleet.sh tab` waits 240s, above Shepherd's own 225s (`core.fleetTabMaxSeconds`), and a retry prints the answer an earlier wait missed instead of "already has its tab"; a batch's proposal is read again only when its file changed, and one folder listing replaces a failed open per unit per tick (`FX.readFleet`); Find in fleet skips `cc-ledger/exports/`; a mid-session `/model` switch to or from `[1m]` moves the context window (`core.modelSwitchOf`, carried in the usage state, version 2); a merge-checker run cut by a Hammerspoon reload starts again as the same attempt (`core.checkerNextAttempt`), and a run with no verdict says claude's exit code and keeps the end of its output on its record (`core.checkerKept`); a saved agent with MCP servers or knowledge folders keeps its seed prompt (`--mcp-config=` and `--add-dir=`, one word each: both flags are variadic); a ticket whose file another writer puts back between a reader's two looks is never "no ticket" (`cc_ticket_there`, the cause of the six-way take telling only 4 of 5 losers it was held); a handoff note's **Next** lists the session's own TODO lines, never the first lines of the main checkout's whole list (`core.handoffTodos`); and a unit tab opened in a window whose tab bridge is older than 0.6.0 warns the driver and raises one toast (`core.fleetBridgeWarning`).
- Panel text and card detector sweep (eleven fixes): the Features list counts the themes Appearance offers (50, not "14") and says the grid is rebuilt only when a card changed, not tile by tile; the Routines banner names `schedules.enabled` in `~/.claude/cc-config.json` instead of a Settings control that doesn't exist; a card says **Retrying** only for a fault the session is retrying (`it.retrying`, `core.needsYouKind`'s fourth value), so an error you stopped yourself or one on an exited session reads **Heads-up**; the Observability help no longer says an auto-approve banner lags ~30s; `cc-config.example.json`'s attachment example matches `*secure-*`, as an encoded project key needs; `make uninstall PURGE=1` removes `cc-worklist-archive.json`; a turn that ticks its TODO lines with `sed -i`, or ends on `cc-merge.sh done --result merged`, reads **done** (`core.bashTodoTicks`, `core.bashMerged`); three different edits of one file no longer read as a loop, since an edit is signed by its whole input (`core.inputSig`); a usage-limited card with a resume scheduled is a heads-up until the reset passes; and an http(s) link with a multi-parameter query (`?a=1&b=2`) can be pinned (`&` stays refused in a file's path).
- Leftover sweep (four fixes): `make uninstall PURGE=1` removes the captured scenarios (`~/.claude/cc-scenarios/`), which were missing from the purge list; the batch relay tells a driver about one question once, by the question's own words (`core.unitAskKey`), instead of again each time its hold times out to the tab's picker or its card is published anew, across a reload too; the same words asked again after an answer are a new event. One file read in three chunks no longer reads as a loop: a Read is signed by its file and its `offset`, `limit` and `pages` (`core.toolCallSig`). And the scrubber (`cc-scrub.js`) keeps the words of an in-place `sed` of `TODO.md` and of `cc-merge.sh done --result merged`, and a Read's `offset` / `limit` / `pages` keys, so a scrubbed window or capture reads what the real turn read; `tail-turn-prompt-out-of-reach.jsonl` was cut again from its raw transcript and reads **done**, the corpus gained a chunked-read window, and no detector has a pinned miss left.

## 2026-09-25 — Merged unit tabs close again, and Instances can clear the rest

### Fixed — a batch unit's tab never closed after its merge

wgsUltra's card counted 37 sessions: 34 merged batch-unit tabs, each still running `claude`, all
refused with *no tab in its window is tagged as unit …* and re-logged every five minutes for two
days. The tab bridge did tag each tab as it opened, but it kept the tags in a `WeakMap` keyed by
VS Code's `Tab` objects. VS Code 1.104 rebuilds every one of those objects on a tab switch
(`EDITORS_SELECTION` falls through to a full `$acceptEditorTabModel`), and on every close, and
reports the rebuild only through `onDidChangeTabGroups`. So a tag lived until the first click.
The 2026-09-22 note blamed a window reload, but that extension host had been up for days.

Bridge 0.6.0 remembers the Claude tabs it last saw. When every tab object is new but the tabs are
the same ones in the same places, it carries each tag, and each tab's open time, over to the new
objects (`lib.carryTags`). It never guesses when the list changed too. The open time fixes
`expect`'s early path, which had left some units untagged from the start. The bridge now reads its
inbox in name order, which the empty-chat countdown relies on, and accepts a count of up to 99.
Shepherd no longer re-asks a close that can never succeed every five minutes; it waits for that
window's tabs to change. Windows pick up 0.6.0 after **Developer: Reload Window**.

### Added — Close selected in Instances, and "N finished" on the card

Every Instances row has a checkbox. **Select finished** checks the sessions whose merge landed and
those finished longer than `cleanup.idleHours` (Settings → Tile cleanup, default 12);
**Select all** checks every row that can be closed, so you uncheck only what you want to keep.
**Close selected** asks first, then Lua re-checks each key (`core.cleanupVerdict`: never working,
holding a question, mid-merge or gating, running background agents, or driving a batch). It then
closes each tab through the bridge (`core.cleanupPlan`): by its unit tag, by its name, or, for a
window's unnamed "Claude Code" tabs, all together by count. That count close is the empty-chat
rule widened: it runs only when every unnamed session in the window is selected, and the window
shows exactly that many untagged "Claude Code" tabs, so a restored old chat still stops it. A card
with two or more finished sessions shows **🧹 N finished**, which opens Instances with them checked.
Nothing closes on its own.

## 2026-09-24 — The lock screen shows what's ready to merge

### Fixed — a ready-to-merge read "All quiet" on the lock screen

The lock decided what wanted you from the session's raw status. A merge request sits on a session
whose turn has ended (status `done`), so Chargeback Sentinel's card read "Needs you · ⇡ ready to
merge fix/health-filing-gaps → master" while the lock said "All quiet". The lock now reads the same
Needs-you verdict as the cards (`core.needsYouKind`, stamped by `FX.annotateNeedsYou`) through a new
pure `core.lockState`. A merge you can press gets its own teal ring, the card's merge colour, and
the summary line says "1 ready to merge". Rings rank needs you, then ready to merge, then errored,
then working.

Using the one verdict also fixes the rest of that gap in both directions. A held question or a
batch proposal on a finished session now rings amber. A prompt the card calls a heads-up (nothing
Shepherd can press), or an error still in its grace window, no longer counts as needing you. A
merge whose test gate is still running draws no ring until there's something to press.

## 2026-09-22 — My List gets a filter, the detail panel can go quiet, merges say what they're doing

### Added — a filter box on My List, one per tab

The Archive tab holds 442 rows and gains about 440 every ten days, and My List had no search at all.
One box under the tab chips now filters whichever tab is selected: a project tab, MASTER (filtered
before the bucket headers are built, so a header only shows where a row survived), or the Archive.
It is token-AND and case-insensitive like the tile bar, and it matches the subject, the details, the
expected date and the project label — details never reach the screen, so a filter finds the note an
item was actually written for, and `2026-09` filters a month. The query survives every render and
carries across a tab switch, because the input sits outside the nodes the list rewrites.

Two things stay as they were on purpose. Done drawers aren't filtered: they're built only when
expanded, and filtering them would build 614 hidden rows per keystroke on the Chargeback tab. And
"Mark all N done" hides while the box has text, because it counts the unfiltered list — beside three
matching rows it would read "Mark all 442 done", and do it. A "Mark all N shown done" is a
follow-up. Pure halves in `core.worklistSearchTokens` / `worklistMatches` / `filterWorklist`; a new
`worklist-search.browser.test.js` drives it in headless Chromium.

### Added — Appearance › "Hide the detail panel's controls"

Off by default. On, it takes away the detail panel's buttons, nudge box and template menu. Hiding
them outright would remove the only Deny, so the chrome brings back exactly what's needed and no
more: a session waiting on the gate shows Approve, Deny, the deny reason and Stop until the gate is
answered; an errored session shows the Approve button alone (it reads Continue). A waiting gate
outranks an error. Held questions and the plan box are content, not chrome, and stay. CSS only —
`core.detailChromeMode` is the predicate — and the setting is never carried by an exported or
imported theme, so a palette you share can't change which buttons someone sees.

### Fixed — a merge still in its test gate pulsed red "Needs you"

With two units asking to merge, the one whose readiness gate was still running ranked red above
every working session with a disabled Merge button — nothing to press, and it read as Shepherd
re-asking a merge that was already under way. `needsYouKind` now makes it a heads-up with the reason
on the card; it goes red on its own the tick the gate finishes.

### Fixed — a merge whose gate is queued said "checking"

Only one test gate runs per repo, so the rest queue — and the panel told three stories about the same
request: the card said "checking", the Needs-you reason said the gate was running (it hadn't
started), and the review said "queued behind another run". Adam watched one sit like that for eleven
minutes. `core.mergeGateReleases` now reports who is waiting and where in the lane, readiness carries
`gateQueued` / `gateLane`, and the card, the reason and the review all say which of the two it is. A
queued gate still blocks the merge. The same collapse on a post-merge gate ("running make test on
main first" while it was only waiting) is fixed too.

### Fixed — Close tab was offered where no press could close the tab

A merged batch unit's tab couldn't be closed — the window had been reloaded, so the tab bridge had
forgotten its tag, and unit tabs never get a name — yet the review kept offering Close tab, which
re-ran the same refusal on every press. The button was drawn whenever a close note existed, and four
of a close note's five sources are guards deliberately holding the tab open (a post-merge gate
running or queued, main red after the merge, a merge Shepherd couldn't verify). `core.tabCloseVerdict`
now decides in one place whether a refusal can ever heal, and the button shows only where it can.

### Fixed — the shared-window banner sat on top of the merge review

"Shares its VS Code window with N other Claude sessions — Shepherd won't type into it" was marked up
right under the header, so it rendered above the ready-to-merge review and read as a warning about
the Merge button. Merge decisions are files and work regardless of window sharing; the banner is
about keystroke controls only, and it now heads those. Markup move only.

### Fixed — the Contrast layout theme stretched the background-agents pill across the card

In `body.theme-contrast` the badges wrapper was `display: contents`, so the badges became loose items
of the tile's `auto 1fr` grid and whichever landed in the 1fr column stretched to 74% of the card. The
wrapper is now laid out the way the Cards theme already does it, pinned to the title's column; the
pill measures 29px. Bar and Dots were measured too and were already fine.

### Fixed — a flaky `merge.test.sh` assertion

"A stranger's answer is put back, never deleted" slept 0.6s and sampled the decision file once — but
`cc-merge.sh` claims the file with `mv` and restores a foreign one with `ln`, and between the two
the file doesn't exist (5.5% of samples). About 1 run in 8 went red on a busy machine. The test now
lets the waiter exit before asserting anything, as `gate.test.sh` already does for the same pattern in
`cc-approve.sh`, and checks more: the waiter's own exit 4, the same inode, and no leftover claim
file. 0/30 red loaded and idle, against 1/30 before.

## 2026-09-22 — A session can ask whether Shepherd is running

### Added — `cc-fleet.sh alive`, and the rule that stops the wrong question being asked

A session ran `pgrep -fl -i shepherd`, found nothing, and told Adam *"Shepherd isn't running and
the repo has no worktree setup. How do you want this run?"* — in a question he was at that moment
reading **on its card in Shepherd**. The card was the disproof: `cc-ask.sh` holds a question only
while the panel heartbeat is 5s old or less, so Shepherd was provably alive at the instant the
session said otherwise.

**There is no process called Shepherd.** `claude-dashboard.lua` is `dofile`'d by
`~/.hammerspoon/init.lua`, so the process is **Hammerspoon**, and `~/Applications/Shepherd.app` is
only a launcher. `pgrep` finds nothing whether the panel is up or down. The one true signal is the
panel heartbeat `~/.claude/cc-status/.panel-alive`, which every script here already reads through
`shepherd_alive()` — cc-fleet.sh and cc-merge.sh at 30s, cc-ask.sh at 5s.

So this was a documentation gap, not a broken check: nothing told a session how to ask, and left to
improvise it reached for the one test that cannot work. `cc-fleet.sh alive` now answers outright —
exit 0 with the heartbeat's age, exit 6 with why not and what starts it. It is deliberately the one
subcommand exempt from the `CLAUDE_CODE_SESSION_ID` guard, because a caller that cannot run the
others is exactly the one that needs to know why. A missing or garbled heartbeat reads as down,
never as a pass or a crash.

The methodology carries the rest, since that is what reaches every session on every machine: don't
pre-check at all — run the command you actually want and let its exit 6 answer; if you must ask
outright, ask this. Nine fixtures in `tests/fleet.test.sh` cover fresh, stale, absent and garbled
heartbeats.

## 2026-09-21 — My List stops costing half a second a click

### Fixed — a check-off decoded the whole store twice, and built 614 rows nobody was looking at

"Big delays between clicking it and it being marked as done." Adam's `cc-worklist.json` had reached
**778KB / 1,065 items**, and every tick of a checkbox froze the entire panel — Hammerspoon is
single-threaded, so this was the whole app, not just the list.

Measured in the live VM before assuming anything: `FX.readWorklist()` cost **266ms**, 257ms of it
decoding the store; the JS render was **8ms**; nothing on the path shelled out. The cost was simply
that a check-off decoded the store **twice** — once in the handler to mutate it, then again inside
`FX.worklistPayload` to build the push. Twenty clicks, forty decodes of every project's items.

The read is now cached against the file's mtime and size, and `FX.writeWorklist` seeds that cache
from what it just wrote, so the read that always follows a mutation costs a copy instead of a
decode. Callers mutate what they get back, so the cache keeps its own copy and hands out a deep one
— **1.7ms against 231ms** for a fresh read, and a caller that mutates without writing cannot
corrupt it. Edits made outside the panel still win, since mtime+size are checked on every read.
Live, after: a cached read is **3.1ms** and a payload build **4.7ms**.

The list also stopped waiting for any of it: the panel already holds the items, so it flips the one
you ticked itself, re-renders, and then tells Lua — whose push still replaces that guess when it
lands. And `renderWorklist` no longer sorts and builds every Done row while the drawer is collapsed
(614 hidden rows per click on the Chargeback tab); the header's count reads `done.length` either
way.

### Added — Mark all done, and a daily archive

**✓ Mark all N done** ticks off everything still open on a tab in one operation. It asks first with
the count in the question, is labelled with that count, and hides itself when there is nothing left
to mark. On **MASTER** it marks every project's open items — each in its own list — and says so in
the question. An item already done keeps the `doneTs` it had, since the Done drawer is ordered by
that stamp.

**🗄 Archive:** once a day, work finished more than `worklist.archiveAfterDays` (default 10) ago
moves out of the live store into `cc-worklist-archive.json`. Nothing is deleted — the Archive tab
shows it newest-first, each row tagged with the project it came from, read-only. It is a separate
file *on purpose*: the store is re-read on every check-off, so what it carries is what a click
costs, and the archive is fetched only when its tab is opened. The first sweep moved **442 items**
and took Adam's live store from 778KB to 522KB. `worklist.archive: false` turns it off.

## 2026-09-19 — An older install upgrades cleanly

### Fixed — nine things between `git pull` and a working panel

Handing Shepherd to a coworker who already had an older install: the pull was safe, but an
*upgrade* was gappier than a fresh install.

`install.sh` skipped an existing `~/.claude/cc-config.json` whole, so a machine that installed
before a feature shipped never saw its default — and three of ours contradict the in-code fallback
(`spawn.editor`, `spawn.live`, `ledger.enabled`), so sessions launched into a terminal that never
really started. It now fills only the keys the user has no value of their own for, as step 3b
already did for the Claude Code settings. Both walks also stopped using `paths(scalars)`: jq's
`scalars` emits the value, so a shipped `false` is falsy and was silently skipped — every
off-by-default setting we ship would have been left out of an upgraded config.

The README gained an **Upgrading** section, because the only "after a change" command anywhere was
`make install`, which copies files and nothing else — a release that adds a *hook* landed on disk
and was wired into nothing. `git pull && make setup`, then Reload Config and *Developer: Reload
Window*.

Also: a parked merge answer (`<key>.decision.parked.<pid>`, cc-merge.sh's `ln` fallback) and every
write temp are now reaped with their session — neither remover knew those shapes, and session keys
are UUIDs, so nothing ever matched them again. `make install` swaps the two Lua files into
`~/.hammerspoon` by rename rather than truncating them in place. The ledger's redact button stopped
interpolating `e.id` into an `onclick` (a JS string inside an HTML attribute, neither escaped), and
the escaping tripwire gained a per-**sink** rule alongside its per-field deny-list, which could only
ever see prefixes someone had remembered to add. A notification click builds its window target with
`FX.targetFor`, so `key` and `shared` are no longer dropped. And the hygiene suite skips its
git-index assertions outside a checkout — the README offers a ZIP download, and `install.sh` gates
on the suite, so an unzipped copy used to abort its own install.

## 2026-09-18 — A batch's results are grouped by outcome

### Added — merged / blocked / working / unopened, in the review and in `cc-fleet.sh status`

`cc-fleet.sh status` printed four scalars and Shepherd's entire raw state file; the batch review
listed units with no outcome at all (`core.batchView` left `result` out), and `core.batchFinished`
counted merged and blocked units only to throw the counts away as a string. The unit of analysis is
now the outcome (the idea is mini-swe-agent's batch view): `core.batchOutcomes(batch, state)` returns
four slug lists in the batch's own unit order — *merged* (merged-dirty counts), *blocked*, *working*
(its session exists, no result yet) and *unopened* (no session; a tab still opening has none).
`batchFinished` counts through it and returns exactly what it did. `batchView` gives every unit its
`result` and `outcome`, an `outcomes` roll-up, and — once the batch is approved — `summary` lines
(`core.batchOutcomeLines`), which the review shows in `#db-summary` through `textContent` only; a
proposal shows none, since "every unit unopened" says nothing. `status` prints `counts`, `outcomes`,
a shaped `units` list and the recorded `grant` instead of the dump (no pids, no `before` snapshot),
still valid JSON, and reads a missing or torn state file as "every unit unopened".

## 2026-09-18 — A leftover stuck at Working no longer outranks the session you're using

### Changed — auto-end now covers a leftover whose turn was interrupted (a requirement change)

Voice-Agent's card read "2h Working" for a tab-less leftover (pid 97175, alive, status `working`,
last written 2h35m earlier) and buried the session Adam was using under "also: 1 ready for you".
Its transcript showed why: the turn had been **interrupted**, and an interrupt fires no Stop hook,
so the status file stayed `working` for good. Auto-end skipped every working session — on purpose,
and the README said so — which made the one case it exists for the one case it could never reach.

What made this delicate: **a status file is written only on hook events; there is no per-session
heartbeat.** A session inside one 15-minute build is exactly as quiet as an orphan, so staleness
cannot tell them apart, and ending a busy session would be far worse than the bug. The rule
therefore asks for positive proof. A Working leftover is ended only when the newest conversational
record in its transcript is Claude Code's own `[Request interrupted by user…]` marker
(`core.transcriptInterrupted`, stamped as `it.interruptedAt` from the tail the tick already reads),
and the marker, the status file and the missing tab are all older than `tabless.autoEndMinutes` —
on top of every guard from before: tab-less, not remote, no background agents, one attempt, and
`FX.endSession`'s `ps` check. No marker → never ended, however stale.

### Fixed — a tab-less session gone quiet at Working led its project's card

`core.instanceTier` ranked every `working` status as running. A session that is tab-less **and**
stale (`core.tablessStalled`) no longer does, and the card's "also:" line doesn't count it as
working. Ranking only — nothing is ended on staleness. A quiet session *with* a tab keeps its rank
(that is what a long build looks like), as does one whose background agents run.

Fixtures: the live transcript tail and status values in tests/core.test.lua (including the two
no-vacuous-pass cases: Working and written 30 s ago; Working, quiet for 2h35m, *not* interrupted)
and the end-to-end case in tests/tabless.test.lua. Not covered here: an interrupted session that
still HAS a tab also reads Working until its next prompt — a separate unit.

## 2026-09-18 — The panel was freezing, and it was not the feature anyone suspected

### Fixed — a quadratic transcript parse stalled the whole panel

Answering a question on a card felt so bad that removing the feature was on the table. Measuring
the running VM found the cause somewhere else entirely: `core.firstPromptFromTranscript` matched
whole lines with `("([^\n]*)\n")`, which backtracks quadratically over the torn last line of its
fixed-size 16KB read — 4KB 65ms, 8KB 264ms, **16KB 1018ms**. It ran uncached every tick for each
finished merge whose tab stayed open, and every 30s per VS Code session. The refresh tick was
**544ms average, 942ms peak**, with 475ms of it in `FX.annotateMerges`. The whole panel froze;
questions were simply what you happened to be doing when you noticed.

The pattern came from f1252be, itself a fix — for LuaSkin logging JSON errors on torn lines. A
plain `find`-based line walk gives identical results in **0.016ms**. Tick is now **70ms average**
and `annotateMerges` **8.2ms**.

- **Questions arrive in ~20ms instead of ~830ms.** FSEvents defers events in a directory written
  constantly, and the heartbeat makes the status dir exactly that (12–1443ms to deliver). The hook
  now touches a quiet `cc-ask/.poke` once its question is published, and Shepherd watches that.
- **Click-to-resume 226ms → ~99ms**, with the hook poll at 0.1s on a real deadline and the let-go
  a single write.
- **Options are readable.** Each option's `description` was only a `title` tooltip, so you chose
  blind between labels. It is wrapped text under the label now — the actual reason answering in
  Shepherd had been worse than answering in the tab.

### Changed — answering in Shepherd is on by default, with a switch

It was made opt-in while the above was unexplained, then put back on once it was fixed: the
reasons to avoid it were gone. **⚙ Settings → Approvals → "Answer questions in Shepherd"** stays,
so it can be turned off without editing JSON. The hook and the Settings form are pinned to the
same default, so opening Settings and pressing Save cannot silently flip it.

### Changed — the model controls are opt-in, and off by default

Every detail panel carried Effort, Mode, Model, Gate, Policy and Auto-model whether or not anyone
used them. They now live behind **⚙ Settings → Appearance → "Model controls"**, default off.
Hidden is the CSS default, so the conditional rule is the one that *shows* the row, and the boot
class list is seeded from the saved setting so it cannot flash on open. Deliberately not a theme
attribute: importing someone else's palette must not change which controls you see.

### Known — the tick is fast, not clean

28 of 473 ticks still exceed 200ms, from unrelated work: `command -v kitty` through the login
shell (649ms avg) and `sessionTabCandidates` (a sync grep plus a 128KB tail parse, max 307ms).

## 2026-09-17 — Shepherd runs the test gate itself

### Added — the merge review stops taking the session's word for the tests

Every other fact in a merge review was checked with Shepherd's own git; the test result was free
text the session typed into `cc-merge.sh --tests`. Now, with a gate configured, Shepherd runs the
project's own suite in the unit's worktree before the request is ready, and again in the main
checkout after the merge.

- `merge.gates` — `{ match: { project: "<glob>" }, command: "make lint && make test",
  timeoutSeconds: 900 }`, matched like `policies.attachments`, first entry wins. **With no gate
  listed nothing runs and the flow is exactly as before.**
- While it runs the card says *checking*; a red or timed-out run blocks Merge (and a batch unit's
  merge on your grant) and the review shows the command, the exit code and the failing lines from
  the log, with the full log's path. The session's own test line stays, labelled advisory.
- A red gate on `main` after a merge keeps the unit's tab open and says so.
- One gate per repo at a time; a gate only runs post-merge for a request whose own pre-merge gate
  ran; "couldn't run" (lock held, worktree gone, command missing) is distinguished from "failed",
  is not red, and retries after 90s. `tests/run.sh` takes a per-checkout lock and refuses a second
  run — the suite is not concurrency-safe in one checkout, and a hand-run must not wedge a gate.

## 2026-09-17 — The suite runs on Linux, and CI runs the suite

### Added — GitHub Actions on push and pull request

`make lint` + `make test` on `ubuntu-latest`. No LLM anywhere in it. Running the suite on another
platform for the first time found more than it cost:

- **A production bug.** `stat -f %m f || stat -c %Y f` was a "BSD first, GNU second" probe — but on
  GNU coreutils `-f` means *filesystem* status and **succeeds**, so the fallback never ran and the
  mtime was a mount point. In `cc-approve.sh` that judged every legacy pre-nonce decision stale and
  silently discarded the click. Flipped to GNU-first: BSD `stat` rejects `-c` outright.
- **Five assertions that proved nothing.** Tests faked "tool is missing" with
  `PATH="$STUBS:/usr/bin:/bin"` on the premise that lua and node are never system tools — true on
  macOS with Homebrew, false on Linux, where apt puts them in `/usr/bin`. They had been passing for
  the wrong reason, and one then reached the real `make test` from inside the suite and recursed.
  `sysbin_without` in `tests/lib.sh` makes "absent" mean absent on both.
- **~15 minutes of dead wait per run, on every platform.** The `make reload` fake `hs` was
  `#!/bin/sh` + `sleep 300` with no `exec`, so the kill hit the wrapper and orphaned the sleep;
  the test captured output with `$( )`, which stays open until every descendant closes the write
  end. Three copies run per `make test`. **8m36s → 2m07s on macOS.**

## 2026-09-17 — The shipped settings deny the secrets paths

### Added — deny-by-design in the defaults

`defaults/claude-settings.json` ships `permissions.deny` for `git add -f`, `git add --force` and
writing any `.env.example` / `.env.sample` / `.env.template`. The global CLAUDE.md stated these
rules in prose; nothing enforced them.

### Fixed — a user's own deny list was being shadowed

`install.sh` merged the defaults with `reduce ($d | paths(scalars))`, which for an array is
**positional**: a user with their own `permissions.deny[0]` kept theirs and never received ours,
and an overlapping rule produced a duplicate. `permissions.deny` is now a union — every entry the
user has is kept, in place, and ours are appended only where absent.

## 2026-09-17 — "Needs you" only when you can actually do something

### Fixed — two cards pulsed red for hours over merges that were already done

`merge.gates` was configured at 15:58. Two units that had merged **hours earlier** each got a
post-merge test gate started retroactively at that moment; both ran `make lint && make test` in
the **same main checkout at once** — `install.test.sh` shells out to the real `make` there and the
reload test kills `hs` processes — so they killed each other and both reported `exited 2`. Main was
green the whole time. The two cards then pulsed a red **Needs you** for hours, on work nobody was
still doing, where the only affordance was *Dismiss*. That trains you to dismiss reds, which
destroys the gate's whole purpose.

- **One rule, one predicate.** All five needs-you sources — a held question, a merge, a batch
  proposal, a permission prompt, an error — now go through `core.needsYouKind`. A card ranks as
  needing you only if **(a)** a live counterpart will actually receive your answer and **(b)** the
  card offers an affordance that *changes* something. Acknowledge-only never counts. Liveness is a
  single batched `ps` in `FX.probeAlive` (Shepherd's own pid rides along as a control, so a probe
  that can't be trusted degrades to "assume alive" and never hides a real question); the decision
  itself is pure.
- **A new Heads-up state.** Anything failing either half — a merge request whose `cc-merge.sh` has
  gone, a question or proposal whose session exited, a merged unit whose post-merge gate went red
  hours ago with its worktree already removed, a stale error on a session that has exited — is on
  the card with a line saying why, dismissible, and ranked **below** working sessions
  (`core.TIER_FYI`). Not red, no pulse. A unit that came back **blocked** is *not* one of these:
  the affordance there isn't the Dismiss button, it's the stalled tab and the branch, and a
  blocked unit going quiet is how parallel work gets silently lost.
- **Transient API errors stop crying wolf.** Starting a VPN turned a card red with
  `[runtime error] Connectio…`; the fault healed itself and the session was back to *working* 40s
  later. A connection error, timeout or overloaded model on a live session now reads **Retrying**
  for a 75-second grace window and escalates only if it persists past it, flaps three times in ten
  minutes, or the session is dead or frozen. A usage limit (`budget_exceeded`) is unchanged — that
  is genuinely yours to act on — and one you cancelled yourself never pulses.

### Fixed — the test gate itself

- **Never retroactive.** Only a request whose own pre-merge gate ran in this Shepherd session gets
  a post-merge gate (`core.postMergeGateDue`).
- **One gate per repo at a time**, pre- and post-merge sharing the lane
  (`core.mergeGateReleases`, the shape `core.mergeQueue` already uses). A queued gate reads as
  *checking*, never as "no gate configured".
- **`tests/run.sh` refuses a second concurrent run in the same checkout** — exit 9 and a machine
  token, because `make` masks a recipe's exit code as 2. This also protects your own hand-run.
- **Couldn't-run is not failed.** A suite that never started (that lock, a missing command, a
  worktree that has gone) says nothing about the code: it still holds the merge and still refuses
  a delegated batch merge, but it isn't red, and it is retried after 90 seconds.
- **A red gate is actionable.** The review leads with the *failing* lines (`FAIL`, `not ok`,
  `N run, M failed` with M > 0) instead of the last 15 lines of whatever ran afterwards, and names
  the full log's path.

## 2026-09-17 — Project cards read as one column again

### Fixed — a sparse card's rows spread apart, its branch chip wrapped, and quiet cards looked dead

Three things about the FLEET grid's cards theme, from a screenshot:

- **Dead gaps.** `#grid` stretches every tile to its row's tallest, and `.tile` was itself a
  grid whose implicit auto rows (badges, "also", context bar) shared that surplus height — so a
  sparse card's few rows drifted apart. `.tile` is a **flex column** now, with `.ctx-bar`
  carrying `margin-top:auto`: content stays packed at the top and the context bars line up along
  the row's bottom edge.
- **The indented status line.** `.label` sat in grid column 2, so the age, status words and
  branch chip started right of the title's left edge — and with no `nowrap` on `.label` and a
  `max-width:9em` chip, a long status line wrapped the chip onto a second line. The status dot
  now leads a one-line status row (`.srow`), the chip ellipsises in place, and title, status row,
  badges, speech-bubble line and bar all share one left edge. Risk, PR and background-agent
  badges are one `.badges` row, emitted only when at least one exists.
- **Dimmed while waiting.** `.tile.stale` faded every card whose status file was over 90s old,
  so a quiet "Ready for you" (and a card waiting on Adam) read as dead. Only a genuinely idle
  card dims now (`staleDim`), and at `.6` rather than `.45`.

`.srow` and `.badges` are `display:contents` outside the cards theme, so the bar, dots and
contrast themes place `.dot`, `.label` and the badges exactly as before (the dot takes
`order:-1` in bar/dots, where the markup move would otherwise have put it after the name).
`tests/card-layout.browser.test.js` measures all of it as geometry in a real browser.

## 2026-09-17 — A clone has everything the install reads

### Fixed — a coworker's clone had no default settings, and its install stopped in the test gate

`defaults/cc-config.json` was never committed: the `.gitignore` rule that keeps personal
`cc-config.json` files out of the repo also matched it, so `git add` skipped it without a word.
A clone installed without Adam's settings, and the uninstall suite (which checks those settings
survive) failed the installer's test gate. The file now ships (`!/defaults/cc-config.json`);
tests/worktree-hygiene.test.sh checks every file the installers read is tracked, and the install
test no longer passes by comparing two missing files. Found by running the suite in a fresh clone
with a fresh HOME, no git identity, Lua 5.5.1, Node 26, macOS's jq and no deno/hs/luacheck.

### Changed — a failed test gate says what failed

The abort now lists the failing tests and the path of the full test log
(`$TMPDIR/shepherd-install-tests.log`), instead of only "SOME TESTS FAILED" thousands of lines
below the failure.

## 2026-09-17 — Installs with Homebrew's Lua 5.5

### Fixed — a fresh install stopped in its test gate: "attempt to assign to const variable 'line'"

A coworker's double-click install got Homebrew's current `lua`, 5.5, where a for-loop variable is
read-only. `cc-core.lua` assigned to one in eight places (`queueSplitLines`, `parseTodoFile`,
`parseDirList`, the kitty.conf rewrite, the cron field matcher, the keyword matcher), so the file
didn't compile, every suite that loads it failed, and the installer aborted before installing. Each
loop now copies its variable into a local. Checked by compiling every Lua file with Lua 5.5 and
running the whole suite under it. Fixture: tests/loopvar.test.lua scans every tracked Lua file for an
assignment to a for-loop variable, so the rule holds on Lua 5.4 machines too.

## 2026-09-17 — Install by double-click, with Adam's setup as the default

### Added — "Install Shepherd.command" and "Uninstall Shepherd.command"

Handing Shepherd to a coworker meant a list of Homebrew commands on a Mac that might not even have
Homebrew. Double-clicking **Install Shepherd.command** now installs whatever is missing — the Xcode
command-line tools, Homebrew, jq / lua / node (and ripgrep / fd), Hammerspoon, VS Code, Claude Code
and its VS Code extension — then Shepherd, restarts Hammerspoon and opens the Accessibility pane.
Anything already installed is skipped; a required piece that fails stops before your settings are
touched. **Uninstall Shepherd.command** (or `make uninstall`, `PURGE=1` for settings and history)
removes Shepherd's hooks, scripts, dashboard, init.lua line, app, tab bridge and methodology block,
keeping your own hooks and text. Fixtures: tests/bootstrap.test.sh (stub tools on a bare and a ready
fake Mac), tests/uninstall.test.sh.

### Added — a fresh install works like Adam's machine

The installer now writes Adam's Shepherd settings (`defaults/cc-config.json`) when you have none,
fills in the Claude Code settings the worktree flow relies on (worktrees from HEAD, Remote Control at
startup, push notifications, effort high) where you haven't set them, and adds the methodology —
worktrees, ready-to-merge, batches, tests first with fixtures (`methodology/CLAUDE.md`) — to
`~/.claude/CLAUDE.md` in a marked block. Fixtures: the defaults cases in tests/install.test.sh. The
README's install section now covers the double-click path, node as a prerequisite, and uninstalling.

## 2026-09-17 — The public repo ships only what an install runs on

### Removed — internal files from the repo

The repo is public and tracked 31 `Scratch-pad/` files (Chargeback portal pages, design mockups,
Playwright snapshots from other work) plus notes only our own work on Shepherd used:
`docs/feature-mining/`, `docs/orchestrator-next.md`, `docs/hardware-verification.md` and an empty
`todos.md`. They are untracked and gitignored (they stay on disk and in git history). What a fresh
install runs on — code, README, CLAUDE.md, context.md, spec, demo — stays. Fixture:
tests/worktree-hygiene.test.sh checks none of them is tracked and each is ignored.

## 2026-09-17 — A batch unit's tab can be closed again

### Fixed — no batch unit's tab ever closed after its merge

In both ChargebackSentinel batches on 2026-09-15, every unit merged but its tab stayed open:
*no tab in its window is tagged as unit …*. That window had loaded tab bridge 0.1.0 before the bridge
learned `expect` (0.3.0), so it refused every unit's tag as "unknown op" — the answers were still on
disk, never read — and Shepherd answered the tab request ok anyway. Now:
- a unit's tab is refused up front when its window's bridge is too old to tag it, with
  *Developer: Reload Window there, then ask again* (`core.tabBridgeSupports`);
- Shepherd reads the bridge's answer to every expect and toasts when a tag is refused or unanswered;
- the bridge (0.5.0) also tags a unit's tab that opened a moment before the expect was read (a window
  just starting reads its inbox late), when it is the only untagged Claude tab that just opened.

Fixtures: the out-of-date-bridge block in tests/fleet.test.lua, `tabBridgeSupports` in
tests/core.test.lua, the early-tab cases in tests/bridge.test.js. Requirement change: the fleet
suite's healthy window now reports bridge 0.4.0 (it said 0.2.0, which can't tag a unit's tab).

## 2026-09-17 — A quiet Hammerspoon console

### Fixed — "LuaSkin: Error deserialising JSON" every 30 seconds

Since 2026-09-11 the Shepherd log gained that error about every 30 seconds (over 18,000 lines). To name a
tab after its chat's first prompt, Shepherd reads the first 16 KB of the transcript. When the first user
record is longer than that (a pasted image: one ChargebackSentinel session's is 468 KB), the read ends
mid-line, and decoding the torn line made LuaSkin log the error even inside `pcall`; the 30s tab-name
cache repeated it forever. Only whole lines are decoded now. Fixture: the torn-head case in
tests/core.test.lua, which spies on the decoder.

## 2026-09-15 — A project at work never reads Ready for you

### Fixed — a card read "Ready for you" while one of its sessions was still working

Chargeback Sentinel's card read **36s Ready for you** while the driver in that window was still
working: two finished, never-looked-at tabs ranked above the running session, so one of them led the
card. A running instance (or one whose background agents still run) now ranks above a finished one,
with a batch's driver ahead of its units; blocked instances still come first. The card, its
double-click jump and its "also:" line all follow the same order, so the card reads **Working** and the
finished tabs show as "also: 2 ready". Fixture: the live status snapshot in tests/core.test.lua
(requirement change to three older lead-order pins).

## 2026-09-15 — A leftover tab after a merge is housekeeping

### Fixed — a merged unit's unclosable tab made its card red "Needs you"

A batch unit in Chargeback Sentinel merged `feat/api-call-meter`, but that window still runs the old
tab bridge (0.1.0, no unit tags) and the unit's tab had no name, so Shepherd couldn't close it. The
card turned red **Needs you** and outranked the working driver and units, though nothing waited on
Adam. Only a merge waiting for his click, or a unit that came back blocked, now reads Needs you; a
merged unit whose tab is still open (or a merge with leftovers) is a quiet line on the card, with
**Close tab** and **Dismiss** still in its review. Fixtures: `core.mergeNeedsYou` and `mergeView` in
tests/core.test.lua, the unclosable-tab case in tests/merge-request.test.lua, the review's buttons in
tests/needs-you.test.js.

## 2026-09-15 — No more surprise /deep-research

### Fixed — Shepherd's Remote Control sweep ran /deep-research in VS Code tabs

Every time Hammerspoon reloaded (each `make deploy`, every restart), the Remote Control startup sweep
typed `/rc` + Return into idle chats. The VS Code / Cursor extension has no `/rc`: its slash menu
fuzzy-matched "rc" to **/deep-r**esear**c**h, and the paste path's autocomplete Return ran it — 11
times across five sessions since 2026-09-08 (and twice it appended to itself as `/rc/rc`). The sweep
now types `/rc` only into **terminal** sessions (kitty / terminal), where it's a real command;
extension tabs get Remote Control from their launch flags. Found by matching the audit ledger's
`/deep-research` prompts to Shepherd's `[cc-rc] startup sweep` log lines, two seconds apart.
Fixture: `rcsweep` in tests/core.test.lua (VS Code, Cursor and unknown-editor sessions are skipped).

## 2026-09-15 — A driving session says it's driving

### Fixed — a batch's driver read "Ready for you" while its units worked

The Chargeback Sentinel driver handed its two units their tasks and ended its turn, as drivers do;
its card then read a green **Ready for you** while both units were working, and flipped to a unit
only after Adam had looked at it. While its batch runs, a driver now reads **Driving 2 units** in
the working colour and keeps its card ahead of the working units (`core.isDriving`, rank 4.5) — so
nothing flips once seen. A unit that needs Adam, or finished and hasn't been looked at, still comes
first; once the batch ends, the driver is an ordinary session again. Fixtures: tests/core.test.lua
(rank and card order) and tests/needs-you.test.js (colour and words).

## 2026-09-14 — A merge never closes your main chat

### Fixed — Shepherd closed the chat Adam was working in after its merge

The main Chargeback Sentinel chat did a unit itself in a worktree, asked to merge, merged and pushed —
and Shepherd then closed its tab, as it does for every session whose merge it has verified, taking
the conversation Adam was working in with it (it could be resumed, but the tab was gone). After a
merge Shepherd now closes only a tab it opened for that one job: a batch unit's tab (known by its
tag), or one opened with its own prompt — **New worktree tab** or a resumed worktree
(`core.isUnitTabPrompt`). Any other chat stays open; its finished request is cleared and a toast says
"✓ Merged … — its chat stays open". `cc-merge.sh done` and the global CLAUDE.md say so too.
Fixtures: `core.mergeClosesTab` (tests/core.test.lua) and the live case in
tests/merge-request.test.lua (a main chat's merge sends no close).

## 2026-09-14 — Leftover processes end themselves

### Fixed — a leftover claude process kept a real tab "sharing its window" for days

Starting a new conversation in the Chargeback Sentinel tab left the Sept 11 conversation's claude
process running for three days. Shepherd marked it "⊘ no tab" with End session, but until someone
clicked it the real tab counted as sharing its window, so nudges and queued tasks were refused.
Shepherd now ends such a leftover by itself once it has been tab-less **and** idle for
`tabless.autoEndMinutes` (default 10; 0 = off). It re-checks with `ps` first, never touches a
session that's working, waiting on Adam or running agents, tries each session once, and says so in
a toast. The chat stays saved. Fixtures: `core.tablessAutoEndDue` (tests/core.test.lua) and the live
case in tests/tabless.test.lua.

## 2026-09-12 — The worktree demo

### Added — a repeatable, end-to-end demo of the parallel worktree flow

`deno task demo` (or `make demo`) checks the prerequisites (Shepherd running, `cc-fleet.sh` /
`cc-merge.sh` / `cc-ask.sh`, tab bridge ≥ 0.4.0, VS Code's CLI), moves old runs whose window is closed
to the Trash, creates a **fresh** little Deno app per run (a new path, so VS Code restores no old
tabs), commits it with its tests green, and opens it in a new VS Code window. Saying **run the
worktree demo** there hands over to a project skill that drives a 2-unit batch — feat/shout and
feat/whisper, both appending to the same file — through one batch approval, two Merge clicks and a
merge conflict settled by the tests; the unit tabs close themselves and `deno task check` proves the
result. Docs: `demo/GUIDE.md` (plain language) and `demo/HOW-IT-WORKS.md` (mechanics,
troubleshooting). Tests: `demo/setup_test.ts` (`deno task demo:test`, also run by `make test`).

## 2026-09-11 — ⌘V pastes into the field you're in

### Fixed — a paste into a question's Other box landed in the nudge box

Hammerspoon's ⌘V tap swallows the keystroke for the whole panel (so an image can be pasted) and
handed every text paste to the nudge box at the bottom; only the worklist editor had an exception.
Text now goes to whichever text field has focus, at its caret, with an input event so the field's
own handlers see it (the answer form enables Send). With no text field focused it still goes to the
nudge box. Fixture: `tests/paste-target.test.js`.

## 2026-09-11 — Close empty chats

### Added — never-used "Claude Code" chats can be closed from the card

Two never-used chats in Shepherd's own window kept "also: 2 idle" and the shared-window banner on its
card, and nothing could close them: they both read "Claude Code", and the tab bridge closes only a
unique name. They're interchangeable, so the bridge (0.4.0) now also closes ANY untagged "Claude
Code" tab — only when told how many such tabs Shepherd expects, and only while that still equals the
window's empty sessions (a restored old chat reads "Claude Code" too but has no session, so it makes
the numbers differ and nothing closes). The card says *🧹 2 empty chats in this window* with
**Close them**; each empty chat gets **Close** in Instances. Windows need **Developer: Reload
Window** once to run bridge 0.4.0. Fixtures: `tests/bridge.test.js`, `tests/core.test.lua`
(`core.emptyChatsVerdict`), `tests/shared-window.test.lua`.

## 2026-09-11 — A batch ends itself

### Fixed — a finished batch stayed on the driver's card

Both units of a batch had merged, but its driver never ran `cc-fleet.sh stop`, so "⇉ driving 2
units" stayed on the card for hours. Shepherd now records each unit's outcome from its merge request
(merged, blocked) and ends the batch once every unit has one, or once its repo is gone. It says
"batch finished: … (2 merged)" once, and the panel leaves the card. Fixtures: `tests/core.test.lua`
(`core.batchFinished`, `core.fleetUnitOfRequest`) and `tests/fleet.test.lua`.

## 2026-09-11 — Messages stay inside Shepherd's panel

### Changed — no more centre-screen overlays

Shepherd's messages ("wave asks: …", "Merging feat/wave…", refusals) used Hammerspoon's big
centre-screen alert, which covered every window. They now go through one function, `FX.alert`,
which shows a small toast at the bottom of Shepherd's own panel (up to three, fading after ~5 s,
click to dismiss) and logs to the console. `"alerts": { "onScreen": true }` brings the overlay back.
Tests: a source pin that `hs.alert.show` has exactly one caller, and the stubbed-panel suites now
read the toasts.

### Fixed — a finished merge made the card red with nothing to press

"merged — close its tab yourself" (a restored tab with no unit tag, named "/clear") needed Adam but
offered no button. Closing a unit's tab now falls back to the tab's name (a tab that starts with a
slash command is named after it, as the extension does), and a finished merge that needs Adam has
**Close tab** and **Dismiss** in its review. Fixtures in `tests/core.test.lua`, `tests/fleet.test.lua`,
`tests/merge-request.test.lua` and `tests/needs-you.test.js`.

### Fixed — a batch unit's session was taken from a restored tab

When Shepherd had to open the repo's window first, VS Code restored its old Claude tabs and one that
resumed was recorded as the unit's, although the unit's tab never opened. The unit's session is now
accepted only after Shepherd confirms it opened the tab (`FX.openClaudeTab`'s `beforeOpen`/`onDone`).

### Fixed — a card waiting on Adam read a green "Ready for you"

A driver's batch waited for Adam's approval, but the driver had finished its turn, so the card said
"Ready for you" in green with only a thin ring. Any card waiting on Adam — a batch to approve, a
merge to click, a held question — now reads **Needs you** with the red dot, a pulsing red ring and
its action line in bold red, like a permission prompt. Fixture: `tests/needs-you.test.js`.

### Fixed — a question hid behind merged units on its project card

A unit's held question sat under "also: 2 needing you" because two older merged units ("close its
tab yourself") ranked the same and the longest-waiting one led the card. A held question now leads.

## 2026-09-11 — Answer a session's question from Shepherd

### Added — questions flash on the card and are answered with buttons there

In the first batch run a unit waited on Adam's word; its card flashed, but Focus only brought him
to the tab, and nothing in Shepherd could answer it. Nothing outside the VS Code webview can click
Claude's picker, so the question is now caught before it is shown: a new PreToolUse hook,
`cc-ask.sh` (matcher AskUserQuestion, wired by `make setup`), holds it while Shepherd runs. The card
pulses with *❓ asks you: …* and alerts once; the answers are buttons in its detail panel and on its
Instances row (one click for a single-choice question; pick per part, free text, **Send answers**
otherwise). The click writes `~/.claude/cc-ask/<key>.answer`, bound to the question's nonce, and the
hook hands it to Claude as the tool's own answer (`updatedInput.answers` — spiked in the CLI and a
VS Code tab). **Answer in the tab instead**, `ask.waitSeconds` (default 900) or a panel that isn't
running all fall back to the tab's picker. Approve / Deny / Approve all skip a held question.
Tests: `tests/ask-hold.test.sh` (the hook), `tests/ask.test.lua` (the real panel under a stubbed hs),
`tests/ask-form.test.js` (the form), core and install cases, the escaping tripwire.

## 2026-09-11 — A batch unit's tab is known without a name

### Fixed — tabs opened for batch units could never be closed or focused

In the first batch run, cheer merged on its grant but its tab stayed open: every tab Shepherd opened
for a unit read "Claude Code", because a unit's task arrives by message and such a chat never gets a
title — and the tab bridge closes by name, on a single match only. The bridge (0.3.0) takes a third
command, `expect`: Shepherd sends it (with the unit's tag, `<batch>:<slug>`) right before opening a
unit's tab, and the bridge tags the next Claude tab it sees open. The registry reports the tag;
close and select for a unit's session target the tag instead of a name; the tab-less check counts a
tagged tab as its unit's. A window reload forgets the tags (Close then falls back to the name).
Also: a refused auto-close re-logged every 15 s (each bridge heartbeat) — it now retries only when the
window's tabs change, or every 5 minutes. Fixtures: `tests/bridge.test.js` (expect tags only the
next tab; select and close by unit though three tabs share a name), `tests/core.test.lua` and
`tests/fleet.test.lua` (expect sent before the tab opens; close by tag) — red before.

## 2026-09-11 — A unit asks to merge from outside its worktree

### Fixed — Claude Code's worktree guard refused the merge request inside a fenced tab

In the first batch run, both unit tabs finished and committed, then Claude Code's worktree-isolation
guard refused `~/.claude/cc-merge.sh request` twice in each ("cannot be shown not to be git"): it
judges the script, which runs git. The units rightly stopped instead of working around it. A fenced
tab now leaves its worktree first and asks from the main checkout with `--worktree <path>` —
nothing runs inside the guard — and the approval's steps start with `EnterWorktree` back into the
worktree to rebase. `--worktree` refuses the main checkout, a folder outside any repo, and another
repo's worktree. Requirement change: Shepherd's readiness no longer flags "the session has left that
worktree" (asking from the main checkout is now the normal case; the worktree itself is still
checked — listed, on its branch, clean, ahead). Fixtures: `tests/merge.test.sh` (asking from the
main checkout; the refusals — red before: `--worktree` was an unknown option) and
`tests/core.test.lua`.

## 2026-09-11 — Claude drives a batch

### Added — worktree units on one approval

A Claude session can now drive several worktree units itself, with Adam's permission given once
per batch. `~/.claude/cc-fleet.sh propose` (run in the background) validates the batch — 1-8 units,
types, names, tasks, no existing branch or worktree — and writes a proposal Shepherd shows on the
driver's card, with a review and a "Claude may merge these when green" checkbox. Adam's answer is a
decision bound to the proposal's nonce, and the grant is kept in Shepherd's own state. Approved,
`cc-fleet.sh tab` has Shepherd open an empty Claude tab in the repo's window and identify its new
session (the one new `~/.claude/sessions` entry in the repo root under that window's host, one
opening per repo at a time); the driver hands the unit its task with SendMessage and hears back when
it's idle. With merge permission, a unit's own ready merge request is approved on the grant (its own
session, its own branch, Shepherd's readiness check, the per-repo queue); without it, units wait for
Adam's Merge. Stop batch revokes everything. Fixtures: `tests/fleet.test.sh` (the CLI),
`tests/core.test.lua` (proposal parsing, grant verdicts, new-tab identification, delegated merges,
the card) and the behavioral `tests/fleet.test.lua` (one alert, nonce-bound approval, a tab answered
with its session, a delegated merge for the unit only, Stop).

## 2026-09-11 — Jump lands on the session's own tab

### Added — the tab bridge brings a tab to the front

With two Claude tabs in one window, Focus on the second one landed on the first one's chat: Jump
only brought the window forward. The tab bridge (now 0.2.0) takes a second command, `select`: by
name, single match only, it focuses the tab's editor group and opens the tab at its index — tab
switching through VS Code's own commands, never the Claude URI (so D-14's duplicate-session risk
doesn't apply). After a Jump, double-click or Instances Focus lands on the window, Shepherd asks for
the first of the session's names (custom title, AI title, first prompt) that picks out exactly one
tab; a refusal is only logged. Doctor lists windows still running an older bridge (a reload picks
up the new one). Fixtures: `tests/bridge.test.js` (the select commands, group and index, refusals,
version), `tests/core.test.lua` and `tests/shared-window.test.lua` (Jump sends select after the
window lands, no keystroke).

### Fixed — Instances offered to Open the window the tabs live in

Once every tab had entered a worktree, Instances listed the main checkout under "Worktrees with no
session" with an Open button — for the window those tabs are in. It's left out now while any
session lives in the main checkout's window; with every session in a sibling window it can still be
opened. Fixture: `tests/core.test.lua` (red before).

## 2026-09-11 — A tab showing its first prompt is not "no tab"

### Fixed — the tab-less marker flagged a real, open tab

Minutes after shipping, wgsUltra's one open tab was about to be marked *no tab* (with End session
on it): its tab showed the chat's first prompt ("from your printed guide …") while Shepherd compared
only the transcript's AI title ("Project onboarding"). Two fixes: every name a tab can show is
compared (custom title, AI title, first prompt, last prompt), and — the real guard — a window can
only have a tab-less session when it has **more sessions than Claude tabs**; only unmatched sessions
that are exactly that surplus are marked, and an unnamed session makes the window unjudgeable. The
marker was paused on the live panel until this shipped. Fixtures: `tests/core.test.lua` (the
wgsUltra case, red before: one session, one tab, different names was flagged) and
`tests/tabless.test.lua`.

## 2026-09-11 — Sessions with no tab

### Fixed — a leftover claude process passed for a second tab in its window

Starting a new conversation in a Chargeback Sentinel tab left the old session's `claude` process
(Nexio rematch) running with no tab. Shepherd counted it: the card showed 2 instances, and the one
real tab was refused keystrokes as "sharing its window". Now, where the tab bridge reports a window's
Claude tabs, a session whose tab name has matched none of them for 20 s is marked *no tab* on its
card, in Instances and in the detail panel, with **End session**: after a confirm, and only if `ps`
still shows a `claude` process under that window's extension host, it stops the process and drops
the card. It still counts toward the shared window until then (it could be the Claude sidebar).
Fixtures: `tests/core.test.lua` (the real case: host 1051, one tab named "Chargeback Sentinel hand…")
and the behavioral `tests/tabless.test.lua` (End refuses a tabbed session and a foreign pid; ending
the leftover frees the real tab) — both red before the fix.

## 2026-09-11 — A merged unit's tab closes itself

### Added — close the tab after a verified merge

When a tab reports `cc-merge.sh done --result merged`, Shepherd re-checks with its own git that
the merged commit is in the base and the worktree is gone, waits until the session's last turn has
ended (finished or idle a few seconds, no background agents), and asks the tab bridge in that
window to close the session's tab — once. A refused close (no bridge yet, an ambiguous tab name, a
terminal session) is retried when that window's bridge reports again, and the card says *merged —
close its tab yourself* with the reason; an unverified merge never closes anything.
`merge.closeTab` switches it off. Fixtures: `tests/core.test.lua` (the verify command and
verdict, when a close is due, the card line) and `tests/merge-request.test.lua` (one close command
for a verified merge, the card goes on the bridge's confirmation, an unverified merge keeps its
tab).

## 2026-09-11 — Ready to merge

### Added — a worktree tab asks for a merge; you review and approve it in Shepherd

A finished unit used to mean someone rebasing, merging and cleaning up by hand. Now the tab runs
`~/.claude/cc-merge.sh request` in the background (Claude Code wakes it when the script exits),
which refuses from the main checkout, a detached HEAD, a dirty worktree or a branch with nothing
to merge, and otherwise writes a request to `~/.claude/cc-merge/<key>.json`. Shepherd reads it
with its own git (listed worktree, on the branch, clean, ahead of main), puts *ready to merge* on
the card with a review in the detail panel — summary, test claim, commits, files, full diff — and
answers through a decision file bound to the request's nonce (the approval gate's claim-by-`mv`
pattern, so an answer meant for another request is never consumed). **Merge** releases one merge
per repo at a time in click order; **Not yet** sends a note back. The session then rebases, tests,
fast-forwards main and runs `cc-merge.sh done`, which removes the worktree and branch only once
the branch is in main and never forces either. Fixtures: `tests/merge.test.sh` (the script),
`tests/core.test.lua` (request parsing, readiness, the queue, the card line) and the behavioral
`tests/merge-request.test.lua` (the real dashboard: one alert per request, nonce-bound decisions,
the per-repo queue, no keystrokes).

### Fixed — `make reload` could block a deploy for good

The reload drops Hammerspoon's IPC port; an `hs -c` client caught mid-reply then waited forever
(a deploy sat 10 minutes on it — `hs -t` doesn't cover it). The reload is already scheduled by
the time the client would answer, so `make reload` now waits about 10 s and then stops a hung
client, saying so. Fixture: `tests/install.test.sh` with a fake `hs` that hangs (red before: the
recipe blocked for the fake's full 300 s), one that succeeds and one that fails.

### Fixed — `make install` rewrote running hook scripts in place

`make install` copied the hook scripts with `cp`, which rewrites a file in place — and bash reads
a script lazily from its open fd, so a hook running at that moment (a gate waiter) resumed inside
the new file's bytes. `install.sh` already swapped files in with a rename; `make install` now does
too. Fixture: `tests/install.test.sh` holds the old file open across `make install` (red before:
the reader saw the new bytes).

## 2026-09-11 — The tab bridge's switch is its own key

### Fixed — Close-by-tab was off for anyone with the SSH remote bridge off

The tab bridge's on/off switch read `bridge.enabled` — a key that already belongs to the SSH
remote bridge (`FX.bridgeSync`, `bridge.intervalSeconds`), which is off by default. So on a real
config Close on a shared-window session said "the Shepherd bridge is switched off" and Doctor
hid the bridge line, and the example config grew a second top-level `"bridge"`. The switch is now
`tabBridge.enabled`, and the tab bridge's functions, alerts and make target (`make tab-bridge`) say
"tab bridge", so the two can't be confused again. Fixtures: `tests/shared-window.test.lua` now
runs with Adam's config (remote bridge off) and `tests/ui.test.lua` pins one `"bridge"` in the
example config and `tabBridge.enabled` in Close and Doctor — both red before the fix.

## 2026-09-11 — The Shepherd tab bridge: close one exact Claude tab

### Added — a companion VS Code extension, and Close for sessions that share a window

Shepherd types into a window, not a tab, so since the shared-window guard it refused Close on a
session whose window hosts other Claude tabs (⌘⇧W would close them all) — and nothing outside
VS Code could close just one: ⌘W hits whichever tab is in front, and the Claude extension's URI
handler has no close. `vscode-bridge/` is a small extension that runs in every VS Code window's
extension host — the same process as that window's Claude tabs, so its pid is the session's
`host_window`. It lists the window's Claude tabs by name in `~/.claude/cc-bridge/<pid>.json` and
takes one command, close-by-name, through VS Code's tab API. Shepherd names the tab exactly as the
Claude extension does (custom title, else AI title, cut to 24 UTF-16 units plus "…"; a fresh
"Claude Code" tab has no name yet) and the bridge acts only when exactly one Claude tab matches.
Close on a shared-window session now goes there; with no bridge, no name or two tabs sharing it,
Close stays refused and the alert says why. The card goes once the bridge confirms; an unanswered
close is withdrawn after 10 s. `make install` builds the `.vsix` with plain `zip` and installs it
with VS Code's own CLI only on a version bump. Doctor lists windows without the bridge. Fixtures:
`tests/bridge.test.js` (the real extension against a fake `vscode`), `tests/bridge-build.test.sh`
(package shape; install through a fake CLI), `tests/core.test.lua` (the label, including the real
"Claude tabs workflow int…" case) and `tests/shared-window.test.lua` (Close through the bridge, no
focus, no keystroke).

## 2026-09-10 — Jump stays window-level (spike: exact-tab reveal dropped)

A spike tried bringing a session's own Claude tab to the front on Jump with the extension's
`vscode://anthropic.claude-code/open?session=<id>`. It works for an editor tab in the window the
URI reaches — verified live: the active tab switched, no second panel, no second launch — and it
follows `/clear`. It was dropped anyway: for a session held anywhere else (the Claude sidebar, or a
different window after a focus race) the extension opens a new tab that resumes the session and
starts a second Claude process on it, and Shepherd can't tell a sidebar session from an editor tab.
No code shipped; the reasoning is decision D-14 in `spec/product/spec.md`.

## 2026-09-10 — A new session in an open project gets its own tab

### Fixed — spawning into a window that already had a Claude tab typed into that tab

When a project's VS Code window was already open, the spawn ladder pressed ⌘Esc to open the
Claude panel, then pasted the task and pressed Return. But ⌘Esc is `claude-vscode.focus`: with a
Claude tab already in the window it focuses *that* tab — so "start a new session here" pasted the
task into the session already running there and sent it. Now, when the window already holds a live
Claude session (a tile that started in that folder whose process is still alive — one `ps` over
their pids, so a crashed session's leftover tile doesn't count), the spawn opens a new Claude tab
through the extension's URI instead, with the task typed in and waiting for Return, like New
worktree tab. A window with no live session, and a cold start, take the usual ladder. Fixtures:
`tests/core.test.lua` and the behavioral `tests/spawn-open-window.test.lua` (red before the fix:
the keys went `escape, v, return`).

## 2026-09-10 — New worktree tab

### Added — start a unit as a new Claude tab in its own worktree

Parallel units now run as Claude tabs in the repo's one VS Code window, each in its own
`.claude/worktrees/<slug>` (entering one there needs no approval click). The Instances view has a
**＋ New worktree tab** button — also on a card's right-click menu — with a small form: type
(feat/fix/ui/docs), a name, and an optional task. Lua checks the name against git's branches and
worktrees (`core.newWorktreeTabRequest`: the unit's `<type>/<slug>` branch, the `worktree-<slug>`
branch EnterWorktree would create, a listed worktree or a folder already there), then
`FX.openClaudeTab` brings the repo's own window to the front and opens the Claude extension's
`vscode://anthropic.claude-code/open?prompt=…` URI: a new Claude tab in that window with the
prompt *typed in, never sent* — EnterWorktree with the name, `git branch -m <type>/<slug>`, then
the task. The URI runs in whichever editor window is active, so the window match is re-checked
right before it goes out and anything else opens nothing; with no window for the repo, the folder
is opened and its window awaited like a cold spawn. No keystroke is ever sent. **Open** on an idle
`.claude/worktrees/` worktree now does the same — a new tab whose prompt re-enters it by path —
instead of opening the nested folder as a window of its own. Tests: `tests/core.test.lua`, the
behavioral `tests/new-worktree-tab.test.lua` (a fake VS Code window; captured URIs; zero
keystrokes), `tests/new-tab-form.test.js` and source pins.

## 2026-09-10 — No keystrokes into a window shared by several sessions

### Added — the shared-window guard

With several Claude tabs in one VS Code window (the default way to run parallel worktrees now),
Shepherd could no longer be sure where its keys went: it focuses the session's **window**, then
⌘1/⌘Esc into whichever Claude tab the extension last used. A nudge, a queued task, "continue",
a `/clear` or a Stop meant for one tab could land in another, and Close (⌘⇧W) would close every
session in the window. Now each tick counts the sessions on every window (`host_window`, the
window's extension host — the whole local list, hidden sessions included) and a session whose
window hosts others gets no keystroke action: `core.handleAction` refuses it before any effect,
the effect chokepoints (`sendToWindow`, `pasteIntoWindow`, `sendKeys`) refuse it for the direct
paths, and the automatic senders — auto-feed, the queue router, auto-continue, self-summary and
the `/rc` startup sweep — skip it up front instead of retrying every tick. Jump, hands-free gate
approvals, Queue add, Gate and Policy keep working; kitty is unaffected. Each refusal is logged,
with an alert at most once a minute per session, and the detail panel greys the keystroke
controls with a one-line explanation. `keystrokes.refuseSharedWindow: false` turns it off.
Fixtures: `tests/core.test.lua`, source pins in `tests/ui.test.lua`, and the new behavioral
`tests/shared-window.test.lua` (a fake VS Code window per folder; no focus and no keystroke for
the pair, the lone session still typed into).

### Fixed — Improve and A/B keep missed the window a session started in

Both built their window target inline, without the origin folder the other keystroke paths use
to find a session that EnterWorktree'd away from its launch folder. Every target now comes from
one builder, `FX.targetFor`, which also carries the shared-window count.

## 2026-09-10 — A tab in a worktree shows that worktree

### Fixed — a tab working in .claude/worktrees/<slug> looked like the main checkout

A Claude tab starts in the repo's main checkout and moves into its own worktree with
`EnterWorktree`. It keeps its launch folder's project key, and stack identity came only from the
launch folder — so the tab's card and Instances row said **`main`**, Instances listed the tab's
worktree under "Worktrees with no session" (and **Open** on it would have started a second
session in a worktree a tab was already editing), and My List never read that worktree's
`TODO.md`. A session that entered a *sibling* worktree folder fared worse: its cwd isn't under
its launch folder at all, so it got a card of its own. Now each session's current worktree (the
first folder holding a `.git` from its cwd up, probed once and cached) supplies its root, branch
and main-checkout flag whenever it belongs to the same repo, while the card stays the repo's; and
the launch folder falls back to the folder the session started in (its transcript's first cwd).
Fixtures: `tests/core.test.lua` and the new behavioral `tests/tab-worktree.test.lua` (both red
before the fix — the latter caught Open about to spawn into the tab's worktree).

## 2026-09-10 — A finished Claude tab stays on the panel

### Fixed — a resting tab was pruned as a /clear ghost while a sibling tab worked

Several Claude tabs in one VS Code window all share `host_window` — the pid of that window's
extension host. The /clear-ghost reaper (`core.staleDuplicateKeys`) treated "same project, same
`host_window`, one tile stale" as proof that the stale tile was a session retired by `/clear`, so
a tab that finished its turn was deleted about 90 seconds later whenever another tab in the same
window was still working — its result, its "done" badge and its place on the project card gone
until you happened to send it something. The test suite recorded this as an accepted, self-healing
trade-off, on the belief that `/clear` starts a new process; c16cd0c showed it doesn't. VS Code
tiles now pair on `host_window` **and** `session_pid`: a `/clear` keeps the process, so it still
pairs and its retired tile is still reaped, while two tabs are two processes and never pair. A tile
written before `session_pid` was recorded keeps the old rule against other pid-less tiles only.
New fixtures in `tests/ui.test.lua` (red before the fix).

## 2026-09-10 — A worktree without a TODO.md can't crash My List

### Fixed — the repo import (and the auto-sync tick) threw on a missing TODO.md

Caught in the live check of one-tab-per-project, before it reached a normal tick: `hs.fs.attributes`
on a **missing** file returns `nil` **plus an error message**, and `tonumber(nil, "<message>")`
throws ("bad argument #2 to 'tonumber'"). A repo tab reads — and records — every worktree root,
and a worktree with no `TODO.md` is normal, so the import threw; and once such a root was
recorded, the auto-sync tick would have thrown on it **every second**, stalling the refresh (the
single-folder sync had the same latent crash for a `TODO.md` that vanished). Every stat that feeds
`tonumber` now keeps only the value. `tests/worklist-worktrees.test.lua` now stubs the real
two-value return and includes a worktree with no `TODO.md` (red before the fix, including a
second auto-sync tick), and `worklist-ui.test.sh` forbids the un-truncated pattern.

## 2026-09-10 — My List: one tab per project across worktrees

### Added — a repo's worktrees share one My List tab, fed by every worktree's TODO.md

With project cards, a repo's main checkout and its worktrees are one project on the grid — but
My List still gave each worktree folder its own tab, and in a repo that **commits** TODO.md every
worktree carries a full copy of main's list, so each worktree tab would have re-imported all of
main's items as duplicates to verify.

Now a repo's sessions all land in **one tab** (the main checkout's existing list keeps its items),
and its import reads **every worktree's** `TODO.md` — main's first — as one union:

- a line present in several copies imports **once**; any copy's `[x]` lights the **✓ auto**
  badge (still never your checkmark);
- a line that exists only on a branch carries a **⎇ branch** chip until it reaches main's copy;
- a line is flagged missing only when it vanished from a worktree that still exists — a removed
  worktree took its file with it, so its items simply stay;
- tombstones cover every worktree, so an item you cleared never comes back from a worktree's copy.

The tab records each root it reads (`todoMeta[key].roots` + per-root `mtimes`), so auto-sync
watches every worktree's file and an offline tab re-reads its recorded roots; a worktree of an
enrolled tab that gains a TODO.md is picked up on its own. Roots are always derived in Lua (live
sessions, `git worktree list` on an explicit import, recorded roots) — never from the panel.

*Tests:* the union rules are pure fixtures in `core.test.lua` (the old single-root import is now a
one-root wrapper, so every earlier TODO.md fixture passes unchanged); `tests/worklist-worktrees.test.lua`
loads the real dashboard with a stubbed `git` answering for a main checkout + a linked worktree and
checks the pushed My List end to end; `worklist-ui.test.sh` pins the wiring.

## 2026-09-10 — Jumping to a session that entered a worktree lands on its window

### Fixed — a session moved by EnterWorktree could not be jumped to

Found live, minutes after project cards shipped: double-clicking the Shepherd card picked the
session that had `EnterWorktree`'d into `../claude-instance-manager-project-instances`, and the
jump just activated VS Code. After `EnterWorktree` a session's status file names the *worktree*
folder — but a VS Code session never changes windows; it still lives in the window opened on
the folder it started in, so no window title matched.

Every window lookup (Jump, the notification click, and the keystroke paths) now tries the
session's **origin** folder first — the first `cwd` in its transcript, read once per session.
For a session still in its own folder the origin is that folder, so nothing changes. Fixtures
in `core.test.lua` (red before the fix); verified live on the session that hit it.

## 2026-09-10 — One card per project: worktrees fold together, double-click finds who needs you

### Added — project cards, the Instances view (`stacks.enabled`, on by default)

For the parallel-worktree workflow — one unit of work = one branch = one sibling worktree
folder = one VS Code window = one Claude session — a repo with three worktrees used to show
as three unrelated tiles. Now a repo's main checkout and its linked worktrees (and two
sessions in one folder) fold into **one card**:

- **Identity from git, never names.** A session joins a repo's card only when its *launch
  folder* is a worktree top-level (`git rev-parse --show-toplevel --git-common-dir`, cached per
  launch folder; the launch folder comes from the transcript's project key, so a `cd` never
  moves a session between cards). `canna-fresh` joins `Canna-better`; a scratch folder nested
  inside a repo keeps its own card; A/B variants keep theirs.
- **The card shows the instance that most needs you** — approval/question, then error, then
  stalled (longest-waiting first), then a finished one you haven't jumped to (newest first),
  else the most recently active, with a 30s hold so two busy instances don't swap the card on
  every hook event. Branch chip and an "also: …" line summarise the rest.
- **Double-click** jumps to that instance (`focus-group`, picked from fresh state among the
  card's visible members). A jump that lands marks the instance seen — persisted, and seeded
  on first run so yesterday's finished sessions don't all light up.
- **The corner button** on every card opens the **Instances view**: each instance's folder,
  branch, status, age and pending ask with Focus / Details, hidden instances with Unhide, and
  the repo's worktrees with no session with **Open** — which only ever spawns into a worktree
  the repo itself lists (a crafted path is refused).
- Selection stays on the session (the card gets a dashed outline if it draws another), relabel
  on a card names the repo, search matches branches and chat titles, bulk actions still act
  only on matched sessions, the lock screen draws one ring per repo, and the Stream Deck stays
  per-session. Right-click → **Instances…** is the reliable native path.

*Tests:* identity, ranking, worktree parsing, the open verdict and the payload are pure and
fixture-tested in `core.test.lua` (using real `rev-parse` / `worktree list` output shapes);
`tests/stack-fold.test.js` runs the shipped fold, search and card extras; the press tests now
cover stack pairing; `escaping.test.sh` covers the new user-controlled fields. Requirement
changes, called out: chat titles are now per card (two ui pins), and the new-features count
went 7 → 8.

## 2026-09-10 — My List auto-sync keeps a renamed project's tab name

### Fixed — auto-sync reverting relabelled tabs to folder names

Whenever an enrolled project's `TODO.md` changed while My List was open, the auto-sync push
renamed that project's tab (and every other live tab) back to its folder name until the next
full refresh of the list. The sweep ran — and pushed the My List payload — right after the
tick's session list was built, *before* relabels were applied, and a tab's label reads the
session's relabel first and its folder name second.

Auto-sync now runs after relabels, auto-titles and chat titles are applied (still on every
tick, panel shown or hidden). `tests/worklist-autosync.test.lua` loads the real dashboard with
a relabelled, enrolled project whose `TODO.md` just changed and checks the pushed tab name —
red before the move, green after. The old source pin that fixed the call "right after
`lastRenderList` is set" pinned the bug's position and was rewritten as a dated requirement
change.

## 2026-09-10 — Double-click (and select) land even while the grid re-renders

### Fixed — tile presses dropped by a grid rebuild mid-press

The README admitted it: "double-click on a tile isn't always reliable". Reproduced in a real
browser with the shipped panel: `renderGrid` rebuilds the grid whenever any tile's data
changes — several times a second while a session works — and when that rebuild lands between
a press's mousedown and mouseup, the pressed tile is detached, so neither `click` nor
`dblclick` reaches it. The jump (second press) and the select (first press) were silently
dropped. A rebuild *between* presses was always harmless.

Presses are now decided at **mousedown**, which reaches the live node: one listener on the
persistent `#grid` reads the tile's key there, selects on the first press, and jumps on the
second (the OS click count decides — a triple-click jumps once; a press pair spanning two
different tiles, or starting on the PR badge, never jumps). The native right-click "Jump to
window" stays as a second path.

*Tests:* `tests/tile-dblclick.test.js` runs the shipped press logic against fake presses;
`tests/tile-press.browser.test.js` replays the captured panel in headless Chromium and presses
tiles while the grid rebuilds (red on the old markup for both the jump and the select). It
prints an explicit skip where Playwright isn't installed.

## 2026-09-10 — Windows, keystrokes and spawns never land in a sibling's window

### Fixed — prefix-named siblings (and worktrees) stealing a project's window

Window matching accepted a folder segment that merely **contained** the project's name, then
fell back to the name as a substring **anywhere** in a window title. Prefix-named siblings got
hit whenever the project's own title wasn't an exact match — the log shows a `/rc` paste meant
for `Dialer-info-unify` landing in `Dialer-info-Five9` (via the ancestor name `dialer`), and
Jumps to `Dialer-info` focusing `-Five9`. The parallel-worktree workflow (`../repo-fix-y`) makes
prefix siblings the norm, and every keystroke path shares this matcher, so approvals, nudges,
`/clear` and ⌘⇧W could reach the wrong session.

- A folder segment now matches only **exactly**, or as the name plus a decoration —
  `myapp (Workspace)`, `myapp [SSH: box]` — never `myapp-fix-y`, `old-myapp` or `myapp 2`.
- The fallback matches the raw name only at the editor's folder position (the last segment;
  any segment, exact, for Terminal.app, which leads with the folder). A folder named `project`
  no longer matches `project-fix-y`, a home-launched `adam` session no longer matches
  `adam-settings`, and no project matches a window because a file or chat title mentions it.
- A spawn never accepts its parent folder's window while waiting for its own (ancestors are
  skipped on the spawn ladder and in the "does a window exist" check).
- kitty's folder fallback is anchored and quoted (`cwd:"^/path$"`); a folder kitty's match
  syntax can't express exactly is untargetable rather than loosely matched.
- Deck Voice inherits the stricter rank, so dictation never routes to a prefix sibling.

A matching miss now fails closed: Jump activates the editor, keystroke paths skip. Titles that
relied on the loose match — a `<folder>-something (Workspace)` workspace, VS Code profile
suffixes — no longer match their folder.

*Implementation note:* `focusProject` and `FX.hasEditorWindowFor` now share one pure matcher,
`core.pickWindow`, fixture-tested with the logged field cases. Two tests that pinned the old
contains tier, and the bare kitty `cwd:` selector, were rewritten as dated requirement changes.

## 2026-08-21 — A spawned editor window inherits the size you already use

### Added — `spawn.matchWindowSize` (on by default)

macOS `open` gives a brand-new VS Code/Cursor window a **full-width** frame. With the Shepherd
panel docked to the right, every spawn therefore landed *underneath* the panel and had to be
dragged back by hand.

A spawn now takes the frame of the editor window you already have open — which already encodes
however you've arranged your screen. The frame is captured **before** `open` runs, because once
the new window exists it is the frontmost one and we'd copy its full-width frame onto itself.

With no window to copy (the first one of the day), it falls back to `core.frameBesidePanel`:
the larger free band beside the panel, full height, with an 8px gap. That handles a left- or
right-docked panel without being told which. A panel floating mid-screen leaves only slivers,
and a band narrower than 480px is refused — the window is left alone rather than crammed, and
the same goes for a panel that isn't on this screen at all.

**The gate is "will this spawn create a window", not "is it a cold start".** `open` reuses a
window that already has the project — moving that would be a surprise — and creates one
otherwise. Crucially that includes **reopening a project you just closed**, which is *not*
`spec.coldStart` (that flag only marks a brand-new project) and runs the warm ladder. Gating on
`coldStart` therefore missed the single most common case; the check is now a non-focusing twin of
`focusProject`'s matcher, run before `open` while the answer still exists.

Sizing is best-effort and wrapped, so a window that refuses the frame can never break the spawn
ladder's remaining beats (extension open, task delivery), and it is attempted twice on the warm
path — folded into existing beats, so the task timing is unchanged. Set
`spawn.matchWindowSize: false` for stock macOS placement.

*Implementation note:* the two helpers hang off `FX` rather than becoming top-level locals —
the main chunk is at Lua's 200-local ceiling — and `panelVisible` is now forward-declared beside
`wv`, since its assignment sits ~10k lines below this use and would otherwise compile to a nil
global, silently disabling the fallback.

## 2026-08-21 — Hide a session without closing it

### Added — "Hide tile (keep session running)"

"Forget tile" removed a tile and it came straight back. That was working as designed and
the design was the problem: the tile is a **projection** of `~/.claude/cc-status/<key>.json`,
and eight Claude Code hooks (`SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`,
`PermissionRequest`, `Notification`, `Stop`, `SessionEnd`) rewrite that file constantly.
Deleting it only sticks when nothing is left to rewrite it — fine for a stale orphan, useless
for a live session. "Forget" was carrying two intents and only serving one.

**Hide** serves the other. It takes a session off the grid and changes nothing else: it keeps
running, and every automation pass still sees it — gate decisions, autofeed, escalation,
policies, auto-respawn. Filtering happens at the **render payload**, not in `refreshList`, so
hiding is a display decision and nothing more. The Stream Deck honours it too, so a hidden
session doesn't hold a physical key.

The mark is keyed on the tile key, which is the sanitized **`session_id`**. That is what makes
"hidden until I reopen the project" fall out for free — the same session stays hidden for its
whole life, while reopening the project produces a new `session_id`, a new key, and a normal
visible tile. No expiry logic, nothing to tune.

Marks are swept once their session ends (the tile disappears, so the mark can never match
again), which keeps `~/.claude/cc-hidden.json` from growing without bound.

### Added — ☰ → 🙈 Hidden sessions

The way back. The row appears with a count only when something is hidden, and each entry shows
the session's **live status** — so hiding one that later blocks on approval leaves it plainly
findable rather than lost. Restore one at a time, or all at once.

"Forget tile (no close)" is now **"Forget tile (stale orphan only)"**, named for the case it
actually handles.

## 2026-08-21 — Plan-limit alerts fire once per window again, and say something

### Fixed — a warning every 3 minutes instead of once per window

The plan-limit guard promised "one alert per usage window". It was firing on **every**
180-second usage poll: 77 macOS banners and 77 ledger rows in a single evening, all for one
weekly window sitting at 98%.

The dedupe logic was correct; the key it deduped on was not. A window was identified by the
raw `resets_at` string from the usage API, and that timestamp is recomputed per request at
microsecond precision, wobbling either side of the true boundary. One live memo held **77
distinct strings for a single window**, spanning `06:59:59.534520` to `07:00:00.587257`. Every
poll therefore looked like a brand-new window, re-armed the guard, and fired again — while
the memo grew one permanent entry per poll, forever.

`core.usageWindowId` now parses `resets_at`, normalizes the UTC offset, and **rounds** to a
60-second bucket. Rounding rather than truncating is the point: the observed jitter straddles
a minute edge, which a floor would still split in two.

Stale windows are pruned, but only ones **provably** older. An unparseable `resets_at` has no
ordering, and dropping the alternate representation of the current window on each poll would
re-fire forever — the exact bug the set-based memo was built to stop. Windows that can't be
ordered are bounded by count instead, and the current window is never what gets evicted.

Entries written by the older build are swept once at load (a live memo went from 93 to 1).

### Added — one warning per whole percentage point

Once-per-window alone under-warns: cross 90% early in the week and you hear nothing more
while sailing into the cap. Alerts are now keyed per **percentage point** — 90%, then 91%,
then 92%, up to 100% — so a climbing bar keeps you posted as it gets worse, while drift inside
a single point (90.1% → 90.7%) stays quiet. The rung is the floor of the percentage, so a jump
never backfills: straight from 90% to 95% warns once, for 95%, not five times for the points it
skipped. A window tops out at 11 alerts and re-arms when it resets.

### Fixed — the Alerts row showed none of what it had collected

`usage_limit` was never given a `NARRATE` entry or an `evDesc` branch, so the panel drew a
bare `• usage_limit` while the event carried the window, the percentage and the threshold.
It now reads **`🪫 approaching plan limit: Weekly · Fable at 98% (warns at 90%)`**, derived
from one shared label helper — so an event written before the row carried a label renders
identically.

The name column showed `?` for plan-limit events, which reads as missing data; account-wide
events now show an em dash. And **audit rows of every type expand on click** to show the
fields the event actually carries — previously no row in the panel was clickable at all, and
types with no redactable content had no affordance whatsoever.

## 2026-08-13 — The installer verifies itself before touching your config

### Added — a pre-flight test gate in `install.sh`

`make setup` now runs the full test suite **between** the file copy and the hook merge. If
the suite is red, the install aborts before `settings.json` or `init.lua` is modified —
you're left with only the copied files, never a half-wired config. A missing `lua` is
treated the same way ("cannot verify" ⇒ don't touch anything) rather than silently
skipping verification.

Bypass with `bash install.sh --skip-tests` or `CC_INSTALL_SKIP_TESTS=1`.
`tests/install.test.sh` exports the latter so its own 14 `install.sh` calls don't recurse
back into `make test`; the gate's behavior is covered by tests that clear it per-call.

**Perf note:** every `install.sh` run now runs the suite (~35s on this machine). Modest,
but real — `--skip-tests` is there for tight loops.

### Added — `tooling_check` reports `lua` and Hammerspoon.app

The check previously only knew about `jq` (required) and the `rg`/`fd` accelerators. It now
also reports `lua` (required to run the tests) and probes for **Hammerspoon.app** on disk,
offering `brew install --cask hammerspoon` on the same interactive prompt the accelerators
use. The brew-prompt body is now one shared `offer_brew_install` helper instead of a
copy-pasted fork. `--tools-only` / `make doctor` stays read-only and never hard-fails.
`CC_INSTALL_HAMMERSPOON_APP` redirects the app probe (tests use it).

## 2026-08-13 — Session tiles persist indefinitely by default (configurable auto-cleanup)

### Changed — tiles no longer auto-delete after 24 hours

The hardcoded 24-hour ghost-prune backstop (distinct from display staleness and `/clear`
dedup) has been replaced with a configurable `prune.hours` setting (⚙ Settings → Tile
cleanup). Default is 0 = never, so tiles now persist indefinitely. Orphan tiles with no
`session_id` (from a botched hook fire) are still always cleaned up.

**Upgrade note:** if you relied on the old implicit 24-hour auto-cleanup, set
`prune.hours` to `24` in `cc-config.json` or via Settings.

## 2026-07-29 — The ⌘V paste bug, root-caused at last (+ both dates on every Done row)

### Fixed — pasting into the item modal: it was an eventtap all along

Three previous attempts failed because they all fixed the wrong layer. The panel runs a
Hammerspoon **eventtap** (`M.pasteTap`) that grabs ⌘V whenever the panel is focused, calls
`handlePanelPaste()`, and **returns `true` to swallow the keystroke** — and that handler
unconditionally did `insertIntoNudge(text)`. So the keystroke was intercepted at the OS
level and force-fed to the nudge box **before the webview ever saw it**: no DOM `paste`
listener, no `keydown` listener, no focus or `readOnly` trick could possibly have worked,
because the page was never given the event. (Earlier notes in this file blaming WKWebView
paste routing were wrong; Shepherd was doing it to itself.)

`handlePanelPaste` now checks a flag first: while the worklist item modal is open it routes
the clipboard to `window.wlReceiveClipboard(...)`, which inserts at the caret of the focused
modal field (subject / details / a checklist step). Image pastes and ordinary nudge pastes
are unchanged when the modal is closed. The JS sets the flag via
`send("worklist-modal", "open"/"close")`, and the receiver resolves its own target field
(`document.activeElement` → last-touched field → subject) since there's no DOM event to read
one from. A `keydown` fallback that asks Lua for the clipboard remains for the case where the
OS watchdog has disabled the tap.

### Added — every Done row shows the expected date AND the completion date

The ✓ completion stamp was MASTER-only. Now every scope's **Done** drawer shows the same
pairing as MASTER's Recently-completed: the (dimmed, untinted) expected-date chip plus a
`✓ Jul 29` stamp, both rendered through one shared `wlDoneChip` helper so the two surfaces
can't drift. An item completed before completion times were recorded has no timestamp, so it
renders no stamp rather than a bogus date.

## 2026-07-27 — My List: persistent project tabs, Recently completed, the paste attempt that missed

### Fixed — project tabs and MASTER now persist regardless of session state

A project's worklist tab (and its rows in MASTER) vanished the moment its session went
idle/closed — the payload only ever listed projects with a **live** tile, even though the
items were safe in `cc-worklist.json`. So an idle ChargebackSentinel dropped off the scope
row and MASTER showed "Nothing open" until you typed into that session to wake it. Now
`FX.worklistPayload` includes **every project that owns a non-empty list**, live or not:
live projects first (render order, live label), then offline ones sorted by label and named
from their persisted relabel / auto-title (both keyed by the same stable `projectKey`) or a
derived folder name (`core.projectKeyLabel`, e.g. `-Users-adam-Programming-Foo` → `Foo`).
A project's to-dos no longer disappear when you close its window.

### Added — MASTER "Recently completed" + due-date-ordered Done

- **Recently completed drawer on MASTER** — a collapsed drawer that reveals every item
  finished in the **last 7 days** across all lists, most-recent first, tagged with its list and
  stamped with a ✓ completion date. Unchecking a row reopens it in its own scope.
- Marking an item done now stamps a **completion time** (`doneTs`, epoch seconds) so the
  window can be computed; unchecking clears it. Items completed *before* this change have no
  stamp and won't appear until re-completed.
- Each scope's **Done** area is now **ordered by due date** (newest first) instead of
  insertion order.

### Fixed — pasting into a modal field, for real this time (it wasn't — see 2026-07-29)

The 2026-07-23 "paste fix" did not hold: that change moved the redirect onto a
`document`-capture paste listener and **removed it from the nudge box's own handler** — but
WKWebView keeps the nudge box as its native paste target and fires ⌘V on *that element's*
listener, not reliably on document-capture, so the one handler that actually runs was the one
I deleted, and pastes kept landing in the nudge box. The redirect is back on the nudge
element's own paste handler (guarded by the plain `wlModalIsOpen` boolean), inserting the
text into the last modal field you touched (subject / details / a step) at the caret; the
document-capture listener stays as a backstop and a one-tick guard prevents any double-insert.

## 2026-07-23 — My List polish: date defaults, reset/clear split, paste fix

Follow-ups to the item modal from the day before:

- **Date controls split into ↻ reset and Clear.** The single **✕** on the EXPECTED DATE
  row became **↻** (reset the field back to today) and a separate **Clear** button that
  empties it. Saving already tolerated an empty date, so Clear is the deliberate "no date"
  path.
- **New items default to today.** Opening the modal for a *new* item pre-fills the expected
  date with today (Clear drops it); an existing item still shows exactly what it was saved
  with, empty date included.
- **Paste into the modal actually works.** Pasting a subject was landing in the **nudge box
  below** instead of the modal field. Root cause: the modal called `.focus()` the same tick
  it flipped from `display:none`, and WebKit drops a focus call mid-paint — so focus (and
  ⌘V) stayed on nudge. Focus now runs inside `requestAnimationFrame`, after the overlay
  paints. Belt-and-suspenders: the nudge paste handler, when the modal is open, redirects a
  misrouted paste into the last modal field the user touched (subject / details / a step) at
  the caret and swallows the event so nothing leaks into nudge.

## 2026-07-22 — My List grows up: item modal, checklists, dates, MASTER rollup

### Changed — the FLEET row is one line, and bulk nudge is gone

**Nudge all** is removed: broadcasting one message to every visible session was noise, not a
fix (the per-tile nudge and the queue cover the real cases). The row no longer wraps either —
`#bulkbar` is a **size container** and the label/buttons scale with `cqw`
(`clamp(9px,2.6cqw,12px)`), so **Approve all** / **Stop all** / **My List** shrink together
instead of spilling onto a second row in a narrow panel.

### Added — one modal per item: subject, details, checklist, expected date

Adding is no longer an inline textarea. **＋ Add an item…** — and clicking any row — opens a
single editor:

- **Subject** (Enter saves) is the one line the list shows; **Details** is free-form context.
- **Checklist**: sub-steps with their own checkboxes (**＋ Step**, Enter for the next, **✕** to
  drop). Ticking a step **flushes the whole form immediately** so mid-work progress survives an
  Esc — with a guard that an auto-flush only ever *updates*, so ticking inside a never-saved new
  item can't sneak a phantom onto the list. Typing stays local (no re-render) so the caret never
  jumps.
- **Expected date**: the native picker plus **◀ ▶** to nudge a day at a time and **✕** to clear;
  with no date set the first nudge lands on today.

Rows now read *subject + 📝 + `2/5` progress + date chip* (dim / amber **Today**–**Tomorrow** /
red **overdue**, and the progress chip greens at 100%). Esc or a backdrop click discards; the
old double-click inline text editor is gone, replaced by the modal.

Storage: items gained `details`, `due`, and `steps[]` in `cc-worklist.json`. `core.worklistAdd`
/ `worklistEdit` take an `extra` table and **only write the keys present**, so an old
subject-only item still loads and a caller that knows nothing about the new fields can't wipe
them; new pure helpers `core.worklistSteps` (trim, drop blanks/junk) and
`core.worklistStepProgress` back the chip.

### Added — MASTER: every open item, by date priority

A purple **MASTER** chip leads the scope row: a read-only rollup of every **open** item across
Generic *and* every project, sorted soonest-first (undated last) and grouped **Overdue / Today /
Next 7 days / Later / No date**, each row tagged with the list it came from. Ticking a row marks
it done **in its own scope** (not the visible tab — master is a rollup), and clicking one
switches to that tab with the item open. No add row on MASTER by design: non-project to-dos
belong in Generic.

### Changed — the worklist scales to the panel's real width

`#worklist` became a size container: scope chips, list tags, subjects, and date/progress chips
all step down with `cqw`, and master rows are a 4-column grid (tick · list · subject · chips) so
columns line up and a long subject clamps to two lines instead of shoving the date chip onto a
row of its own. Padding and gaps tightened throughout — roughly a third more list per screen at
the width the panel actually lives at.

### Tests

`core.test.lua` covers details/due round-trips, present-key-only edits, and step
sanitizing/progress; `worklist-ui.test.sh` (31 assertions) re-pins the wiring end-to-end —
modal fields → bridge payload → core, the master rollup's sort/hidden-add-row/scope-jump, and
that a master tick writes to its home scope; `ui.test.lua` pins the modal-only editor (and that
the inline dblclick editor is gone). Suite green.

## 2026-07-17 — Kill the "blocked prompt shows Working" bug for real (VS Code buffering)

A session blocked on a live VS Code **"Allow this bash command?"** prompt kept reading as
**"Working"** instead of **"Needs you"** — the fourth encounter with this bug. Root-caused
against a live session this time: **the VS Code extension BUFFERS the assistant message and
only flushes it to the transcript `.jsonl` AFTER the tool runs.** So a VS Code session
blocked on a permission dialog writes **no dangling `tool_use`** — its newest assistant
line reads `end_turn`. `core.transcriptAwaitingTool` therefore returns false (identical to
a finished tool), and `core.approvalHealable` — which healed a `status=approval` tile to
`working` whenever `awaiting==false` — hid the real prompt. Every prior fix keyed on the
dangling `tool_use`, which **never exists in VS Code**. (Proven: the live `git diff` /
`cp` prompts appeared **zero** times as written tool_use entries; the status file correctly
said `approval` armed at 17:57:28 while the transcript was frozen at 17:45:17.)

The fix makes the heal require **two** signals, not one: `awaiting==false` **and**
`progressed==true`, where `progressed = core.transcriptResumed(tail, it.since)` — the
transcript has a real assistant/human-user line timestamped **after the approval was
armed**. A genuinely-blocked session is frozen *before* the arm time (`progressed=false` →
stays "Needs you"); a stale/stuck pending has moved on (`progressed=true` → heals). This is
surface-agnostic (works for terminal *and* VS Code) and keeps the terminal dangling-tool
case ("needs you") intact. Verified on the captured live data: old rule → `WORKING` (the
bug), new rule → `NEEDS YOU`.

An adversarial multi-agent review of the fix surfaced two real edges, both fixed:

- **Back-to-back approvals (approval→approval).** `cc-status.sh` advanced `since` only on a
  status *change*, so a NEW `PermissionRequest` arriving while a *stuck* earlier approval
  still read `approval` kept the old arm time — letting `progressed` heal the live newer
  prompt (the same hide-a-prompt failure). `since` now also resets whenever a fresh pending
  is armed (`SET_PENDING`), so it always tracks the current prompt's arm time. Background-
  agent sibling merges never set `SET_PENDING` (they're `NATIVE_GUARDED`), so the R3-15
  escalation clock is undisturbed.
- **Transient heal snap-back.** The `FX._healedApproval` latch only carried a prior heal on
  a *no-tail* tick, so a >64KB final tool_result that pushed the qualifying line out of the
  tail window could flash an already-healed tile back to "Needs you". The latch now also
  carries across a transient `progressed` dip (`awaiting ~= true`) — provably safe, since a
  genuinely-blocked prompt is never healed at its own `it.updated`, so the latch key can't
  match it.

Added a `core.test` regression test (`VS Code live prompt (not awaiting, not progressed) ->
keep`) and a `status.test.sh` test that a back-to-back `PermissionRequest` advances `since`.

## 2026-07-17 — Organize the theme picker into groups + add 18 video-game themes

The Appearance > Theme picker had grown to 32 themes rendered as one flat wall of
chips **in hash order** — `renderThemeChips` iterated `Object.keys(APPEARANCE.themes)`,
whose order is whatever `hs.json.encode` emits for a Lua hash table, so the tidy
source-code grouping never reached the UI. Introduced `core.APPEARANCE_THEME_GROUPS`,
an **ordered array of `{ id, label, themes[] }`** that is now the single source of both
the picker's chip order and its section headers (injected alongside the themes; the JS
twin walks it and renders a labeled section per group, sweeping any un-grouped key into
a trailing **More** section so a theme can never go missing). The 32 existing themes are
sorted into **Essentials · Light · Editor Classics · Dark & Moody · Neon**.

Added a sixth group, **Video Games** — 18 themes whose palettes are drawn from famous
franchises: Super Mario, Legend of Zelda, Sonic, Pokémon, Minecraft, Splatoon, Stardew
Valley, Halo, Portal, DOOM, Fallout (Pip-Boy phosphor green), Mass Effect (N7), BioShock,
Persona 5, Hollow Knight, Celeste, Elden Ring, God of War. Each maps the franchise's
signature colors onto the full 26-token palette and was checked for WCAG text/bg contrast
(all ≥ 14:1), a monotonic surface ladder, and status-color legibility (working/done/
approval/error stay hue-distinct rather than collapsing toward the accent). **50 built-in
themes total.** A new core.test invariant pins that every theme belongs to exactly one
group (no orphans, no duplicates), so a future theme can't silently fall out of the picker.

## 2026-07-16 — Never show a real permission prompt as "Working" (revert the guess)

The prior "auto-running tool reads Working" heuristic guessed from `permission_mode`:
`acceptEdits` was treated as "Bash auto-runs." That's wrong for a real VS Code session —
`acceptEdits` auto-accepts *edits*, but Bash still raises the **"Allow this bash
command?"** dialog — so genuine, blocking prompts read as "Working" (three reports with
the dialog visible). It only auto-ran in the agent/harness session, which mislead the fix.

The honest finding: a genuine dialog and a merely-running tool are **indistinguishable
from the hook events** — a VS Code permission prompt fires only a `PermissionRequest` (no
`Notification`), same as an auto-run. So `core.approvalHealable` is now **conservative**:
a **dangling** tool call (the transcript's newest event is an unanswered `tool_use`) always
stays **"Needs you"** — running *or* blocked, we don't hide it; it flips to **Working**
only once the transcript proves the tool **finished** (which still heals the stuck-pending
case). `permission_mode` no longer changes the outcome. Trade-off owned honestly: a tool
that's *merely running* also reads "Needs you" until its result lands (cosmetic, and clears
itself) — the safe side, since hiding a real prompt blocks a session unseen.

Also added a **hook-event tracer** to settle this empirically instead of by inference:
`cc_debug` now enables via a `~/.claude/.debug-hooks` flag file (not just the
`CC_STATUS_DEBUG` env var), so raw hook payloads from a GUI-editor session can be captured
to `~/.claude/.debug.log` — to confirm exactly which events fire for a prompt and whether
any field distinguishes blocked-vs-running. (`pending.prompt`, set when a permission
`Notification` *does* fire — terminal sessions — still short-circuits to "Needs you".)

## 2026-07-16 — Don't hide a REAL permission prompt as "Working" (fix the over-heal)

Same-day follow-up to the "stop "Needs you" flashing" change, which over-corrected: it
assumed a native Bash approval in a permissive mode was always an auto-running tool and
healed it to **Working** — but `acceptEdits` does *not* auto-run every Bash (compound
commands still pop the **"Allow this bash command?"** dialog), so a genuine, blocking
prompt read as "Working."

The real distinguisher is the hook Claude Code fires: a genuine prompt raises a
**Notification** (the dialog), while an auto-running tool only fires a **PermissionRequest**
(a permission check). `cc-status.sh` now marks the pending **`prompt: true`** when a
permission/elicitation Notification arrives (or a bare notification) — including onto a
pending a PermissionRequest already recorded, via the recursive merge — and
`core.approvalHealable` treats a `prompt` pending like an AskUserQuestion / gate approval:
it stays **"Needs you"** until the transcript shows it resolved. A native approval with no
`prompt` flag (an auto-running Bash) still reads **Working**. Behavior-tested (dialog-up
stays / resolved heals / auto-run heals), mutation-verified, plus `cc-status.sh` tests
that a Notification sets the flag and a PermissionRequest alone does not.

## 2026-07-16 — "Needs you" no longer flashes for a tool that's just running

The previous stale-approval heal only fired once the transcript showed a tool had
*completed* — so while a Bash command was auto-running (its `tool_use` still dangling,
no result yet), the tile flashed **"Needs you"** for the whole command. Under
`acceptEdits`/`auto`/`bypassPermissions`, where every tool auto-runs, that's a false
alarm on essentially every Bash.

The heal decision moved into pure `core.approvalHealable(it, awaiting)`: a **native**
(non-gate) permission approval for a non-interactive tool in a permissive mode is a tool
**running → working**, healed immediately (it doesn't need you). Genuine interaction is
untouched — an **AskUserQuestion** and a **gate-armed** approval (`gate == "waiting"`)
still show "Needs you" until the transcript shows they're resolved, and **default** mode
stays conservative (a native prompt there can truly block, so it heals only once the tool
completes). Behavior-tested (11 cases incl. the exact acceptEdits-Bash case) and
mutation-verified.

## 2026-07-16 — Ten more neon themes (Cyberpunk family; 32 total)

More in the Cyberpunk vein (near-black base + high-contrast neon accents), weighted to
reds and greens as requested:

- **Reds** — **Redline** (neon red + cyan), **Magma** (orange-red + gold), **Plasma**
  (crimson-pink + cyan).
- **Greens** — **Acid** (lime + magenta), **Toxic** (chartreuse + cyan), **Spearmint**
  (mint + magenta).
- **More** — **Tron** (cyan + orange), **Hotline** (hot magenta + cyan), **Voltage**
  (electric purple + lime), **Laser** (electric blue + magenta).

Status colors stay semantically distinct in each (done = green, "needs you" = red,
working = amber, error = magenta). Covered by the same all-themes structural validator.

## 2026-07-15 — Six new Appearance themes (22 total)

Added to Settings → Appearance (each a token delta over Refined Midnight, live-previewed):

- **Ember** & **Blood Moon** — dark reds on near-black (warm ember-orange / cool crimson).
- **Matrix** & **Emerald Night** — dark greens on black (phosphor-green terminal / jewel-toned teal-emerald).
- **Synthwave** & **Cyberpunk** — bright neons (magenta+cyan on deep indigo / yellow+cyan on near-black).

Status colors stay semantically distinct in every palette (done = green, "needs you" =
red, working = amber/yellow, error = magenta). A new test validates that **every** theme
(all 22) is structurally sound — required `label`/`scheme`/`look` and all token values a
valid `#rrggbb` — so a typo in a palette fails CI instead of shipping a broken swatch.

## 2026-07-13 — Self-heal a tile stuck on "Needs you" while it's actually working

A generalization of the earlier AskUserQuestion fix. A session can sit on
**"Needs you" / approval** for minutes while it's plainly working (seen live on
`ChargebackSentinel`, running Bash after Bash under `acceptEdits`). The native-prompt
guard holds `status=approval` until it sees a *matching* resolution event, but that
event can be missed — a Bash whose PostToolUse summary never re-matches the pending
(rapid/parallel tool calls), or any other summary drift — so the tile lies while
`updated` keeps flowing (the guard lets it through, so it even looks fresh).

cc-status.sh can't fix this at the per-event level without breaking the guard that
protects a genuine approval from a *parallel subagent's* tool completing. So the
dashboard now **self-heals a stale approval from the transcript**, mirroring the
stale-"done" heal: a genuinely blocked session's newest transcript event is a **dangling
assistant `tool_use`** (awaiting its result); a working one has a completed
**`tool_result`**. New pure `core.transcriptAwaitingTool(tail)` makes that call, and a
**tool-scoped** approval (`it.pending.tool` set — a bare-notification "needs you" is
never hidden) whose transcript is *not* awaiting a tool is healed to **working**, latched
like the done heal so a display-stale tick carries it. Behavior-tested (incl. against the
live stuck transcript) and mutation-verified.

## 2026-07-13 — Fix: a tile stuck on "Needs you" (AskUserQuestion) while it works

A session that asked an **AskUserQuestion**, got answered, and kept working could stay
pinned on **"Needs you" / approval** forever (observed live on `canary`). Root cause was
an asymmetry in `cc-status.sh`: when the ask was armed via a **PermissionRequest** (not a
PreToolUse), `summarize_tool` — which has no AskUserQuestion arm — recorded
`pending.summary` as the bare tool name `"AskUserQuestion"`. But the native-prompt guard's
resolve cleared the pending **only if the answer's question text equaled that summary**, so
`"<real question>" ≠ "AskUserQuestion"` → the ask's own PostToolUse never cleared it, and
the guard then shielded `status:approval` against every subsequent working write (only
`updated` flowed through, so the tile looked fresh while stuck). This was a regression from
the native-prompt shielding fix.

Two fixes: the resolve now clears an AskUserQuestion pending on a **tool-name match** (it's
answered sequentially, so its own PostToolUse *is* the resolution) while keeping the
summary check for every other tool; and the **PermissionRequest path now captures the
question + options** (like PreToolUse), so the summary is the question and the panel can
render the choices. Regression-tested (incl. the exact stuck-shape on disk), and the
resolve fix is mutation-verified.

## 2026-07-13 — A/B fork-to-compare is now a per-project action

The **⚖ A/B** entry moved off the global header (next to **New**) into the **tile
right-click context menu**, where it belongs — A/B forks a specific project's repo, so
it's a per-project action, not a fleet-wide one. Right-click a tile → **⚖ A/B
fork-to-compare…** opens the A/B panel **pre-filled with that tile's folder** (the repo
field stays editable, so you can still retarget or A/B any repo). The header button, its
`#b-ab` styling, and the stale `onclick="openAb()"` test pin are gone; `openAb(repo)` now
takes the pre-fill and the `open-ab` bridge / worktree-launch / judge flow are unchanged.

## 2026-07-13 — Multi-agent bug sweep #4: 36 confirmed fixes across every flow

A find → adversarially-verify → fix → regression-test sweep over all ten key flows
(plus a dedicated finder for the newest code). **36 findings** survived a three-lens
adversarial pass; each is fixed and pinned by a `#<id>-pin` regression test. The sweep
was interrupted twice by usage limits — its own independent fix-validation stage never
ran — so an **adversarial validation pass** re-checked all 36 applied fixes afterward:
**35 were sound, and it caught one (#4) that was a plausible-but-wrong patch**, now
corrected below.

### Fixed — highlights

- **CRITICAL — kitty "jump" bypassed the serialized injection tail.** `actionIsHeadless`
  classed a kitty `focus` (and multi-question `answer`) as headless, so `kitty @
  focus-window` stole OS focus mid-chain and pending keystrokes landed in the wrong
  session. Both now reserve a slot on the shared tail.
- **MAJOR — `audit-review` had no remote-tile guard**, so "Review activity" pasted its
  prompt into a *local* window matching a remote session's name; now refused for remote
  tiles like clear/compact.
- **MAJOR — background-aware status died once a tile went display-stale** (`bg_active`
  was gated on `not it.stale`); a long-running background agent now still reports.
- **MAJOR — subagent transcript search hits mis-annotated** (wrong session id, no
  project): `annotateSearchHits` now folds a subagent path to its parent transcript.
- **MAJOR (corrected here) — auto-respawn retry budget never bound.** The sweep's own
  #4 patch was **wrong** — it wrote the relaunch-gap "hold" and then wiped it on the
  same tick (the just-removed dead tile lingers one tick in the refresh `list`, and the
  reap cleared the hold for any tile-backed key), so the budget was reaped during the
  gap and `maxRetries` never capped an unbounded respawn loop. The reap decision moved
  into a pure, unit-tested `core.liveBudgetKeys` that expires the hold **by deadline
  only**; a multi-tick test walks the T / T+1 / expiry timeline (mutation-verified).
- Plus: plan-limit alert memo now survives `hs.reload` (persisted via `hs.settings`);
  a startup sweep prunes orphaned `~/.claude/cc-scratch` files; kitty `sendKeys` gets a
  liveness probe before it reports delivery / re-bases the mode; effort selector no
  longer snaps back after a live change; `cc-status.sh` self-heals a corrupt `<key>.json`
  like `cc_merge`; the gate's arming write fully replaces a stale `pending.ask`; Stream
  Deck shows a distinct magenta key for a frozen-on-error session; `usage_limit` alerts
  reach the notification history/badge; search enforces a real per-*file* hit cap.

### Fixed — a misleading gate glyph (from the "what are these alerts" question)

A `fallback` decision (the gate timed out / had no rule and **handed off to Claude
Code's native prompt**) rendered with the allow **`✅`** in the audit **Alerts** tab —
reading as "the gate approved it," which it did not. All three decision renderers
(`core.narrateEvent`, the audit **Rows** view, and the Alerts-tab `evDesc` twin) now show
**`⚠`** for a fallback. `deny → ⛔`, `fallback → ⚠`, `allow → ✅`.

## 2026-07-07 — Triage the q90 review of the Fable-usage feature

Verified all five findings against the code; incorporated all of them (none discarded).

### Fixed — a versioned Sonnet name would draw a duplicate weekly row

The webview de-dup that stops a scoped `Weekly · Sonnet` row from duplicating the legacy
`seven_day_sonnet` line matched the display_name **exactly** (`=== "sonnet"`). If Anthropic
scopes Sonnet as e.g. `"Sonnet 4.6"`, the exact match fails and **both** rows draw. Fixed
with a case-insensitive **prefix** match.

### Changed — the show-gate + de-dup decision now lives in pure, tested core

Rather than fix the bug in un-unit-testable webview JS, the whole decision moved into a new
pure `core.modelLimitRowsToShow(official)` — it returns the render-ready rows (show-filtered
**and** Sonnet-deduped, prefix-aware). The callback enriches the payload with
`j.modelRows`, and the footer JS is now a thin renderer. This makes the logic unit-testable
(and is where the prefix bug was easiest to fix).

### Hardened — the model label is HTML-escaped before `innerHTML`

`pctBarRow` now escapes its label (`&<>"`). The `Weekly · <model>` rows interpolate an
Anthropic-supplied `display_name` into `innerHTML`; escaping is defense-in-depth against an
unexpected/compromised endpoint response (the numeric args were already safe). Static-label
callers are unaffected (no special chars).

### Also

- Added tests: `modelLimitRowsToShow` show/de-dup cases incl. the **versioned-name** pin
  (mutation-verified: reverting to exact-match fails it), and an **active + nil-percent**
  case pinning that core hands the JS a genuine `nil` (the `Math.round(ml.percent||0)`
  `0`-fallback stays JS-side). Trimmed the over-long `officialModelLimits` doc comment.
- An adversarial verification pass over the diff surfaced one untested branch: the
  `seven_day_sonnet` present-but-`utilization`-nil case (legacy line doesn't render → a
  scoped Sonnet must **not** de-dup). Added a pin for it, mutation-verified (dropping the
  `~= nil` conjunct now fails).

## 2026-07-07 — Test-suite pass: mutation-verify the critical guards, de-vacuum two checks

A quality pass over the suite (now **2,743 core + 762 ui + 368 bash** checks, all green).

- **Mutation-verified** the highest-value recent guards actually catch their regressions
  (not just pass): reverting the ledger whole-line guard to its top-level-only form makes
  `#23-nested` time out and fail; a codepoint (vs byte) cap makes `#23-utf8` fail; forcing
  the Fable show-gate true makes `modelLimits: dormant → show=false` fail; deleting the
  usage-payload enrichment makes the `fable-usage` source pin fail. All four turned red on
  the mutation and green on restore.
- **Removed two vacuous `check(…, true)` assertions** that only proved "didn't crash":
  `labels-cwd` now asserts the nil-map/missing-cwd call adds **no label**, and the
  lineage test now asserts a **wider window re-includes** the pre-window session
  (`P=3`) — proving the `sinceTs` boundary actually filters rather than the count of 2
  reflecting a missing fixture row.
- Corrected the long-stale test-count line in the README (`659/104/132` → current totals)
  and documented the mutation-check / source-pin discipline.

## 2026-07-07 — Track Fable 5 plan usage (per-model weekly line, hidden when dormant)

### Added — a per-model weekly usage line (Fable 5 + any future scoped model)

The Anthropic OAuth usage endpoint (already polled for the plan-window bars) carries a
structured `limits[]` array with **model-scoped** weekly caps — a session limit, a
weekly-all limit, and a `weekly_scoped` entry whose `scope.model.display_name` names the
model (e.g. **Fable**). The footer now renders a **`Weekly · <model>`** bar for each
metered model, so Fable 5 usage is visible alongside Session/Weekly/Sonnet.

New pure `core.officialModelLimits(payload)` normalizes that array to
`{ model, percent, severity, resetsAt, active, show }` and is **model-agnostic** — Fable
today, and whatever Anthropic scopes next flows through unchanged (the endpoint already
exposes dormant future buckets). The dashboard enriches the usage payload once with it, so
both the immediate push and the 60s pass carry it.

**Hidden when unavailable, by design.** A per-model line renders **only when that model is
actually metered** — `show = is_active OR weekly percent > 0`. So a model you aren't using
(Fable currently reports `0% / inactive`), or one that isn't provisioned / drops out of the
payload, draws **no row** — the same null-guard the existing `Weekly · Sonnet` line uses,
so the footer never shows an empty `0%` line. Verified against the live endpoint: Fable is
dormant today and correctly hidden; a simulated active Fable surfaces as `Weekly · Fable`.
(Fable 5 per-session local tokens/cost already rolled up via `core.PRICING.fable`.)

Tests: `core.officialModelLimits` unit cases (dormant→hidden, active→shown, capped-usage→
shown, multi-model sort, malformed/absent→`[]` no-throw) and `fable-usage` source pins for
the enrichment + render wiring.

## 2026-07-03 — Second-pass review of the triage (q87): fix a latent ledger hang

The review of the triage commit (`d99cc2f`) caught a real bug in the whole-line ledger
guard added earlier that day, plus several test/robustness gaps. Verified each and
incorporated all of them.

### Fixed — the ledger whole-line guard could infinite-loop (hang) on a nested field

The tier-2 guard trimmed only **top-level** keys (`to_entries | max_by`) but its
termination test measured **nested** strings (`.. | strings`). A record whose over-budget
bytes live in a nested object — with only short top-level strings — would trim those to
empty, make no further progress, and spin forever. Because `cc_ledger_append` runs the
filter in a `$(…)` substitution, that hangs the calling gate/status hook, not just the
analytics line. It was latent (today's callers send only flat fields) but the code
comment advertised nested support. The guard now shaves the **globally-longest string
leaf** via `paths`/`getpath`/`setpath` — the leaf the byte count actually measures — so
it always converges; the jq is refactored into named `def`s (`longestLeaf`,
`trimLongest`, `trimLineToBytes`) that read as intent. Confirmed with a `#23-nested`
watchdog test (a background+kill guard, since macOS has no `timeout`) that fails loudly
on a hang instead of wedging CI.

### Added — tests and hardening the review asked for

- **`#23-utf8-mix`**: a mixed ASCII+multibyte field whose 200-byte boundary bisects a
  4-byte char, pinning that `capstr` drops the **whole** codepoint (→ 197 bytes) rather
  than leaving dangling bytes — the uniform-emoji case cut on a clean multiple and never
  exercised that path.
- **`scratch-pin`**: pins `FX.scratchFile`'s contract — no scan site assigns from
  `os.tmpname()`, the path is contained in the app-owned `~/.claude/cc-scratch`, and the
  per-call counter increment is present (a source-shape pin, matching the `#14`/`#15`
  pins, since the dashboard module isn't loadable under the unit harness).
- **`FX.scratchFile` symlink hardening**: if the scratch path was pre-planted as a
  symlink, `hs.fs.mkdir` would no-op and children would land in the attacker's target;
  it now drops a symlink at that path before creating the real dir (defense-in-depth —
  HOME is trusted on a single-user Mac).
- **`#13-drift` caveat**: noted inline that the target counts are a deliberately-brittle
  heuristic tripwire — a mismatch means "re-check both removers by hand," not necessarily
  a bug.

## 2026-07-03 — Review triage of the 2026-07-02 sweep (leaderboard q87)

Incorporated the reviewable findings from the code review of commit `90471a8`, after
verifying each against the code (two of the review's test-gap findings were already
covered and are noted below rather than re-added).

### Fixed — ledger line cap was by codepoints, not bytes (`cc-lib.sh`)

The 2026-07-02 `#23` cap used jq `length` / `.[:200]`, which count **codepoints**, so a
field of 200 emoji was 800 bytes and enough capped fields could still push a ledger line
past the atomic-append floor the invariant depends on — the exact corruption `#23` set
out to prevent. `cc_ledger_append` now caps in **bytes** (`utf8bytelength`, trimming
whole codepoints so no split UTF-8 byte reaches the file), via `walk` so nested string
fields are covered too, and adds a **whole-line guard** that trims the longest field
until the serialized line is ≤ 480 bytes regardless of field count. Pinned by new
`#23-utf8` / `#23-multi` tests.

### Fixed — predictable temp path in the search/scan subprocess (`claude-dashboard.lua`)

The fleet-search and folder-scan paths redirected a child's stdout to `os.tmpname()`, a
predictable name in world-writable `/tmp` that isn't created up front — a local
symlink-plant (TOCTOU) could redirect the truncating write. Both now use a new
`FX.scratchFile`, which writes into an app-owned `~/.claude/cc-scratch` directory (only
we can create entries there) with a per-process monotonic-counter suffix. (Noted in
passing: `math.random` is never seeded, so the counter — not the RNG — guarantees
uniqueness.)

### Added — cross-language drift canary for the per-key file family

`FX.removeStatus` (Lua) and `cc_remove` (shell) enumerate the same per-key sidecar files
in two languages, bound only by a "KEEP IN SYNC" comment. A new `#13-drift` test asserts
both functions reference the **same number** of per-key targets, so adding a sidecar to
one remover but not the other fails CI instead of silently leaking files.

### Not changed — verified already-covered or deliberately kept

- **`expiredLedgerFiles` boundary** and **`trimUtf8Edges` edge handling**: the review
  asked for exact-boundary / direct tests; both are already pinned by the `#8` and `#16`
  blocks (including the single-second `<=` boundary and an intact-multibyte-preserved
  case), so nothing was added.
- **Long concurrency comments**: kept. Per the README "Review tags" section these blocks
  are the authoritative record of the invariant a future edit must not "simplify" away;
  a small legibility comment was added to the `install.sh` hook-merge instead.

## 2026-07-02 — Multi-agent bug-hunt sweep: 30 confirmed fixes across every flow

A find → adversarially-verify → fix → regression-test sweep over the eight key flows
(status ingestion, gated keystroke delivery, the webview UI, the audit ledger, tile
lifecycle / ghost pruning, fleet search, the shell hooks, and cross-cutting
timers/reentrancy). Thirty findings survived a three-lens adversarial pass (a
correctness refuter, a reachability skeptic, and a test-evidence auditor; 2-of-3 to
confirm — nearly all were unanimous). **Every one of the 30 has a regression test**
that fails against the old behavior; the full suite (`make lint && make test`) is green.

### Fixed — keystrokes / approvals could reach the wrong session

- **Bulk & rule nudges never re-checked session status at fire time.** The
  approval-exclusion was evaluated when the batch was *selected*, but delivery happens
  seconds later on a stagger; a prompt that appeared in the gap could be answered by a
  nudge meant for a different state. Dispatch now re-checks at fire time.
- **Context-menu "Jump to window" and OS-notification clicks bypassed the serialized
  injection tail,** so a focus-steal could land pending keystrokes in the wrong
  session. Both now route through `dispatchSerialized`.
- **Voice dictation handed a raw status item to `typeIntoWindow`,** breaking kitty
  targeting; it now passes the resolved target.

### Fixed — gate & native-permission integrity

- The **armed gate now owns the tile's `status`/`since`/`pending` against every sibling
  writer** (parallel subagents share a `session_id`), not just pre/post-tool events — a
  concurrent `PermissionRequest`/`AskUserQuestion` could otherwise replace the pending
  block so the panel showed one request while Approve answered another.
- The **native permission prompt gets the same shielding** (the default, gate-off
  install): a sibling event could wipe a live prompt's pending, freezing the tile on
  "working" while the session was actually blocked on you.
- **`approveRepeats` signatures are now injective:** the old `tr '\n' ' '` collapsed a
  multi-line command to the single-line form, so approving `docker compose restart api`
  once auto-allowed a newline-resliced *different* command.
- The **no-`jq` fallback maps `permissionrequest` → `approval`** (was `working`), gate-
  consumed files are written atomically, and the same-event gate-guard TOCTOU is closed.

### Fixed — status ingestion no longer freezes the panel

- **`parseStatusList` now hardens `cwd`/`transcript_path`,** not just name/updated — a
  non-string value there used to crash the refresh tick on *every* poll, freezing the
  whole dashboard.
- The **stale-"done" self-heal no longer emits a phantom `working → done` edge** on a
  stale tick or a one-off transcript-read failure (which had fired drain-close, queue
  autofeed, onDone banners and done-rules into a mid-turn session). The heal is now
  latched to the file's `updated` and dropped the instant a real write lands.
- **Slash-command transcript lines** (`<command-name>…`) are no longer read as human
  prompts (they had caused a false `done → working` flip and masked frozen-on-error
  detection).
- **`item.modeCycle` is now populated** (sticky `mode_cycle` membership in the status
  file), so set-mode sizes its Shift+Tab press count to the session's real rotation
  instead of miscounting bypass-enabled sessions.
- **`cc_merge` self-heals a corrupt status file** (retry from `{}`) instead of wedging
  that tile forever.

### Fixed — fleet search

- **Search no longer deadlocks forever on a common query.** A direct-exec `hs.task`
  only drains stdout at termination, so >~64 KB of matches filled the pipe, blocked the
  child, and left the panel on "searching…" with a wedged `rg`/`grep`. Output is now
  redirected to a temp file (the folder-scan fix). The superseded-task callback also no
  longer nils the shared latch before its ownership/generation check, and byte-based
  truncation no longer splits multibyte characters into `` garbage.

### Fixed — audit ledger & analytics

- **Retention no longer deletes day files that still hold in-window events** (it could
  purge up to 24 h early).
- The **ledger "changed" edge is no longer consumed by non-refresh callers,** which had
  left the notification badge and lineage map stale.
- Large events are capped so ledger appends stay under `PIPE_BUF` (atomic), session-less
  events no longer inflate aggregates as a phantom `?` session, and a task with one
  long (>90 s) tool call no longer loses its `task_done` record.

### Fixed — install / hooks & tile lifecycle

- **`install.sh` hook-merge could never add a newly-shipped hook** to an event group
  that already contained one of our scripts, so upgrades silently left `cc-popup`
  unwired; the merge is now per-script. Hook scripts are also copied via a temp+rename
  so a running `bash` isn't reading a truncated inode.
- **Inherited `KITTY_*` env no longer forges a shared per-window identity.** A VS Code /
  Cursor window cold-started from a kitty shell (`code .`) had handed every session it
  hosts the launching kitty window's id — cross-window false prunes of live tiles and
  misrouted keystrokes. Identity is now decided by the editor *detector*, and panel-side
  prune sweeps a ghost's sibling files instead of orphaning them.
- **Voice recording uses a per-recording wav path** and transcribes from ffmpeg's exit
  callback, so a quick re-record or a slow finalize can't race a stale file.

## 2026-06-30 — Reverse-engineered product spec + user stories, and a how-to handoff

### Added — `spec/product/{spec.md, user-stories.md}` for Shepherd itself

Shepherd now carries its own `spec/product/spec.md` (the canonical rune:scope format,
reverse-engineered from the shipped app) and `spec/product/user-stories.md` (**125 stories
across 20 capability areas**, each in canonical "As a … I want … so that …" form). This also
lights up Shepherd's own **User Stories** detail tab, which is gated on that file existing. The
stories round-trip byte-for-byte through the parser with zero ⚠.

### Added — `docs/reverse-engineering-user-stories.md`

A project-portable playbook for generating `user-stories.md` + `spec.md` from an existing
codebase — especially a **rune** project. Covers the canonical format, the parser/tab gotchas
(only `## ` is an area; any `- ` line is a story, so intro/role lists must be prose), the rune
mapping (`[MOD]` → area, `[REQ]`/`[ENT]` → one story, `[DTO]`/`[SRV]` folded in), the
cake-as-fidelity-oracle for a scope ⇄ code round-trip, and a copy-paste verification snippet.
Linked from the README's User Stories tab section.

## 2026-06-30 — Status self-heal now covers a freshly typed prompt (VS Code / Auto mode)

### Fixed — a tile stuck on "Ready for you" while actually working

The stale-"done" self-heal only flipped a tile back to `working` when it saw a new
**assistant** line in the transcript. In the VS Code extension (and Auto mode), a freshly
submitted prompt lands in the transcript as a **user** line — before any assistant output is
flushed — and no `UserPromptSubmit`/tool hook reaches Shepherd, so the tile kept showing "Ready
for you" through the start of the new turn.

`transcriptResumed` now also resumes on a **genuine human-typed `user` prompt** newer than the
recorded "done" (bounded by `status.resumeSlack`, default 2s), not just a new assistant line —
so a tile flips to **Working** within ~1s of you hitting send.

To preserve the existing guard against the IDE's spurious `user` lines (a bare file-open writes
an `<ide_opened_file>…</ide_opened_file>` user line with no prompt), the shared
`userHasHumanText` discriminator now strips `<ide_*>` context wrappers (`ide_opened_file` /
`ide_diagnostics` / `ide_selection`) and counts a line as human only if real text remains. A
real IDE submit (an `<ide_opened_file>` block alongside the prompt) still resumes; a bare
file-open still doesn't. This also stops the Transcript tab rendering bare IDE file-open lines
as fake user turns.

Verified against real transcripts on disk; added **17 unit tests** (the screenshot case, the
IDE-paired prompt, bare `ide_opened_file` / `ide_diagnostics` lines — in both string and
array-content form — ignored end-to-end through `transcriptResumed`, within-slack, and the
`userHasHumanText` matrix). Pre-existing IDE-injection guards still pass.

## 2026-06-29 — Project-aware "User Stories" detail tab

### Added — view / add / edit a project's spec/product/user-stories.md

A **User Stories** detail tab appears **only when** the opened project carries
`spec/product/user-stories.md`. It shows the file's stories grouped by capability area (the
`##` headings), with **+ Add story** per area, **double-click** to edit a story inline, a ✕ to
delete, and an explicit **Save** (staged edits, an "● unsaved" indicator, re-render on save).
A soft ⚠ hint flags any story missing the mandatory "so that".

The parser keeps every non-story line (title, intro, `##` headings, prose, blanks, fenced
code) **verbatim**, so an unedited `\n`-terminated file round-trips byte-for-byte. Because it's
the user's source file, saves are guarded: atomic temp+rename write, a content-hash guard that
refuses to clobber an external edit, a refuse-to-write-empty guard, and newline-collapse +
leading-marker strip so an edit can't inject fake structure. Per-file line endings (CRLF/LF)
are preserved.

### Adversarially verified

Built test-first, then hardened by two multi-agent adversarial sweeps (44 agents). The first
confirmed 21 findings; the data-safety ones were fixed: `- ` lines inside ` ``` ` fences are
kept raw (deleting them no longer corrupts the fence); appending to a file with no final
newline no longer glues onto the last line (silent corruption); new stories land under the
exact capability area (heading-anchored, not substring-matched); CRLF files keep their endings;
`*` markers are preserved. A re-verification sweep confirmed the fixes hold with **no
regressions** (0 high/med) and added 2 polish fixes (no doubled marker on a pasted "- "; a
human-readable "refusing to write an empty file" message). Accepted/documented LOW edges:
duplicate same-name headings merge in the UI, and an indented fence written *inside* a bullet
folds into that bullet's text — both round-trip-safe.

## 2026-06-26 — Edit a worklist item in place

### Added — double-click a My List item to edit it

Double-click any worklist row to edit its text inline (the text span swaps for a
textarea). **Enter** or clicking away commits; **Escape** cancels; a blank or unchanged
value just restores the row (`worklistEdit` ignores blanks, so an item can't be erased by
an accidental empty save). Double-clicking the checkbox or ✕ delete is ignored. Wired as a
`worklist-edit` action (carries scope + id + new text) and `core.worklistEdit`; the done
flag is preserved across an edit.

## 2026-06-25 — Auto-prune VS Code `/clear` ghost tiles

A `/clear` (or restart) mints a new `session_id` — a new tile — while the old session's
status file lingers with no `SessionEnd`. The panel already auto-pruned these ghosts, but
only when the old and new tiles shared a **kitty** window id; VS Code/Cursor sessions
carry none, so the ghost survived until the 24h backstop — leaving a visible duplicate
tile (e.g. two ChargebackSentinel tiles).

### Fixed — duplicate tiles after `/clear` in VS Code/Cursor

- Non-kitty sessions now get a stable per-window id, mirroring kitty's model: a `/clear`
  spawns a fresh `claude` process under the **same editor window**, so the claude
  process's parent pid is stable across `/clear` and distinct per window — the VS Code
  equivalent of the kitty window id that was missing.
- `cc-lib.sh` `cc_window_host()` walks the hook's ancestry to the editor-integrated
  `claude` process and returns its parent pid; `cc_host_window()` caches it (compute once
  per session, reuse the stored value otherwise, so the hot hook path never re-walks).
  `cc-status.sh` records it as `host_window`. `staleDuplicateKeys` then prunes a stale
  VS Code ghost whose live twin shares the same `host_window` (namespaced `kitty:`/`host:`
  so a window number can't collide with a pid).
- Safe by construction: no id → never prunes (24h backstop owns it); a false-prune (two
  real windows on one project) self-heals — the tile reappears on the session's next hook
  event. The walk can never abort the hook (always exits 0).

### Tests

- `ui`: VS Code `/clear` ghost pruned; parallel windows (distinct `host_window`) kept;
  both-stale (no live twin) and half-present-id cases prune nothing; kitty/host ids don't
  cross-match.
- `lib`: `cc_window_host` safe invariants (empty + exit 0 under kitty; never errors) and
  the `cc_host_window` once-per-session contract (reuse stored id without walking; walk
  only when absent).

## 2026-06-24 — Background-aware tile status + Agents-tab Workflow grouping

A session that fires a background Workflow (or delegates to subagents) ends its main turn and
goes `done`, so its tile read **"Ready for you"** while a fan-out of agents was still running
underneath — easy to mistake for "your move." Two display fixes, plus the Agents tab now
reflects Workflow structure. Pure logic stays in `cc-core` under unit test; the panel JS keeps
its source-level tripwires.

### Changed — background-aware tile status

- A `done`/`idle` session with live background agents (`it.bg_active`) now reports **"Running N
  agents"** with the working dot — on both the tile and the detail header — instead of "Ready
  for you". The "stale" suffix/dimming is suppressed while background work runs.
- **Display-only**: the real `it.status` is untouched, so Stop hooks, auto-continue,
  notifications, and queue auto-feed are unaffected. Single-sourced JS helpers
  `bgRunning`/`effStatus`/`statusWords` drive both sinks so the dot colour and the words can't
  drift.

### Changed — Agents tab groups by Workflow, labels by prompt

- Subagent rows are grouped **under a per-Workflow header** with a running/total rollup
  (`⚙ Workflow wf_… · N agents · M running`), instead of a flat list repeating the same
  workflow badge on every row.
- Each row is labeled by the agent's **actual first prompt** (e.g. "Review auth.ts") rather
  than the random fleet slug ("…prancy-hippo"): `core.subagentMeta` now pulls the first user
  message and `core.subagentLabel` prefers it (collapsed + truncated to one line).

### Tests

- `core`: subagent prompt/label extraction + tree labeling; the F9 Features list's first-seen
  category order is now pinned against `FEATURE_CATEGORIES` (a render-order contract `ccFeatures`
  relies on, surfaced in the f6feb37 review).
- `ui`: the background-status helpers + Agents-tab grouping; the status XSS escaping tripwire
  refreshed for the refactor.

## 2026-06-19 — Appearance system (themeable UI) + new-project cold-start fix

A full visual refresh built on a new design-token layer, plus a fix for a field-reported
new-project spawn bug. Pure logic in `cc-core` under unit test; the panel JS gets source-level
wiring tripwires and a headless-browser render check.

### Added — Appearance tab (themeable UI)

The ~800-line panel stylesheet was converted to a **`:root` design-token layer** (`--bg`/`--surface`/
`--border`/`--text…`, status `--st-*`, `--accent*`, sizing `--ui-scale`/`--tile-min`/`--gap`/`--pad`/
`--font`); the Refined-Midnight defaults are byte-identical to the old hand-tuned palette. A new
**Appearance tab** in a **tabbed** Settings overlay lets you customize it live:

- **16 built-in themes** — Refined Midnight, Modern Slate, Minimal Flat, Nord, High Contrast, Light,
  Dracula, Tokyo Night, Gruvbox, Solarized Dark, Solarized Light, Rosé Pine, Catppuccin, Gruvbox Light,
  Monokai, OLED Black. Each is a token delta over the defaults; Slate/Flat also change tile *shape*.
- **Accent quick-swatches** (10 presets + custom), **custom palette** (bg/surface/border/text/muted),
  **custom status colors** (the tile dots), **font** (System/Rounded/Mono/Serif), **sizing** (UI scale,
  tile width, compact density), and a **reduce-motion** toggle.
- **Live preview** (changes apply instantly via the JS `applyAppearance` twin of `core.resolveAppearance`/
  `appearanceCss`), **Save** persists to `cc-config.json` (`appearance` block), **Cancel** reverts, **Reset**.

Pure: `core.APPEARANCE_DEFAULTS`/`APPEARANCE_THEMES`/`APPEARANCE_VARS`/`APPEARANCE_FONTS`,
`core.resolveAppearance` (merge + validate + clamp), `core.appearanceCss` (the injected `:root` block).
Injected like `__INIT_THEME__` (a 2nd `<style id="appearance-root">`); the body carries `data-look`
(shape rules) + a density/`calm` class. Layout (cards/bar/contrast/dots) stays a separate `hs.settings`
axis. The JS `COLORS` detail-dot map is now single-sourced to the `--st-*` tokens.

### Fixed — 🐞 "Start new project" didn't open Claude (cold-start spawn)

A brand-new VS Code window takes a variable, often long time on a heavy setup to paint AND activate the
Claude extension; the old ladder fired `⌘Esc` at a fixed ~7s into the still-loading Welcome tab and
missed (logs confirmed it). The extension cold-start ladder is now **adaptive**: it polls until the
project window actually appears (`focusProject` matches a real title), waits a tunable activation buffer,
then opens the panel **once** (`⌘Esc` toggles — never double-fired) and delivers the task. Tunable +
Save-safe via `spawn.coldWindowWaitSeconds` (25) / `spawn.coldActivateSeconds` (6).

### Hardened (leaderboard-review triage of `afbd797`)

- Extracted the cold-start poll's bounded open/wait/giveup decision into pure `core.coldStartStep`
  (unit-tested with synthetic state) — the give-up path (a window that never title-matches) is now
  behaviorally tested + pinned, not just the success path.
- Added an `appearanceCss` **completeness** test: asserts every one of the 27 `APPEARANCE_VARS`
  tokens is emitted, so a token added to the list but missed in the render loop fails loudly.
- Pinned that the JS live-preview iterates the **injected** `APPEARANCE.vars` (`== core.APPEARANCE_VARS`),
  not a hand-written copy — there is no second token list to drift (clarified the cc-core comment that
  implied otherwise). Added junk-coercion cases (non-numeric `scale`/`tileMin` fall back, never crash).
- Declined: trimming the 16 themes — they're the requested feature, and each is just a token delta the
  resolver handles uniformly. Security review: clean (all injected appearance values validated/clamped).

## 2026-06-18 (panel) — worklist delete + multi-line add, CLI-tools inventory

Two follow-ups on the day-old panel surfaces. All new logic is pure `cc-core` under unit test;
the front-end legs get source-level wiring tripwires (the panel JS has no headless runtime here).

### Added — 📋 Worklist: per-item delete + multi-line add

Each worklist row now carries a **✕** that deletes it outright (active or done, any scope) via the
pure `core.worklistRemove` — delegated click + `data-`-attribute idiom, same as the checkbox; the
bridge dispatches a new `worklist-remove` action. The add field became a multi-line auto-growing
`<textarea>`: **Enter** adds, **Shift+Enter** inserts a newline, the box grows with content and
resets after add; items render their line breaks (`white-space: pre-wrap`). The ✕ resting color
clears the 3:1 contrast floor so delete stays discoverable.

### Added — 🔌 MCPs & Skills viewer: "CLI tools" section

A read-only inventory of the external binaries Shepherd shells out to — `jq` (required), `ripgrep`
+ `fd` (search/folder-scan accelerators, with the `grep`/`find` fallback shown when missing),
`rsync` (SSH bridge), and `ffmpeg` + `whisper-cli` (voice). Each row shows an **installed / missing**
chip and the resolved path, detected through the same `resolveBin` PATH/Homebrew lookup the app uses
to actually run them — so the status reflects the real binary it would pick. Pure catalog +
`core.cliToolCards` shaping; `FX.cliToolStatus` resolves on viewer open only (never on the tick).

### Internals / tests

`core.worklistRemove` + `core.cliToolCards`/`CLI_TOOLS` are unit-tested directly; new bash tripwires
(`worklist-ui.test.sh`, `mcpskills-tools.test.sh`) pin the JS↔bridge↔core wiring, and the XSS
tripwire gained the worklist item-text sink. Suite green.

## 2026-06-17 (panel) — typing-stall fix, MCPs & Skills viewer, in-app worklist

A correctness pass that traced an intermittent system-wide typing drop to Shepherd's own event
loop, plus two new panel surfaces. All new logic is pure `cc-core` under unit test.

### Fixed — intermittent "typing randomly stops"

Root cause was a coupling: the 1 Hz refresh re-parsed the **entire** audit ledger every tick
(`ledgerSnapshot` → a full `FX.readLedger` over ~10k lines), and that ~310 ms block ran on the
single Hammerspoon main thread shared by an **always-on global keyDown eventtap** — which holds each
keystroke until its callback returns, so the stall dropped keys in *every* app.

- **Incremental ledger parse:** a per-file cache keyed on size:mtime; only changed files are
  re-read+decoded (today's hot file on append), the rest reused from memory. Measured **~310 ms →
  ~2.7 ms** per tick against the live corpus. The decision is the pure `core.ledgerCachePlan`; the
  stitch (`core.assembleLedger` — concat in chronological file order, drop vanished files, global
  newest-2000 cap) is pure too. Drops the old 30 s TTL backstop — the per-file sig + atomic temp+mv
  on every redact/purge is the sole invalidation.
- **Focus-scoped ⌘V tap:** the keyDown tap now starts on panel focus and stops on blur, so it's out
  of the global keystroke path ~99% of the time, and re-arms on `tapDisabledByTimeout` so a stall
  can't leave ⌘V permanently dead.
- **No stacking/leak across reload:** idempotent teardown of the tap + repeating
  timers/pathwatcher before re-create, plus an `hs.shutdownCallback`.
- Re-enabled the ledger size cap (`ledger.maxTotalMB`) to bound cold-start cost.

### Added — 🔌 MCPs & Skills viewer (☰ drawer)

Read-only catalog of the **installed** MCP servers (parsed from `~/.claude.json` user + per-project
`mcpServers`, env values never surfaced) and skills (`~/.claude/skills` + `~/.claude/commands` +
pinned built-ins). A footer **Re-check** runs `claude mcp list` via the login shell **on demand**
(never polled) for the claude.ai connectors + live connected/failed/needs-auth health, merged onto
the config list and cached. Also fixed `parseSkillFrontmatter` to fold YAML block scalars
(`description: >-` now resolves to its text, not the `>-` indicator) — improves the Agents editor too.

### Added — 📋 In-app worklist ("My List" on the FLEET row)

Generic + per-project checklists in `cc-worklist.json`, project lists keyed by the stable
launch-folder identity so they survive close / reopen / respawn. **My List** swaps the tiles for the
worklist (the fleet bulk buttons still show only when needed); add / check / **delete** / Clear, with
checked items moving to a collapsed Done area. Add is a multi-line auto-growing textarea (**Enter**
adds, **Shift+Enter** newlines); every row carries a **✕** that deletes it via the pure
`core.worklistRemove` (delegated click, same `data-`-attribute idiom as the checkbox). Two bugs fixed
during build: the checkbox handler (an inline `JSON.stringify` double-quoted the id *inside* a
double-quoted attribute and broke it → switched to `data-` attributes + event delegation), and
`generic`/`byProject` aliasing (`hs.json.decode` interns empty `{}` into one shared table, so adding
to one list polluted the other → `core.worklistNormalize` rebuilds distinct containers on read and
self-heals already-corrupted files).

### Internals / tests

~80 new unit tests: `ledgerCachePlan` + `assembleLedger` (global-cap equivalence, vanished-file
drop, empty corpus), the MCP/skill parsers (`extractInstalledMcp` fallbacks, `parseMcpListOutput`
every status + the statusless-line contract, `mergeMcpStatus` live-only/absent branches,
folded/literal frontmatter), and worklist CRUD + `worklistNormalize` de-alias/self-heal. New viewer
state lives on the `FX` table (not main-chunk locals) to stay under Lua's 200-local cap. Suite
**2140 core + 534 ui + 183 bash + smoke**, green.

## 2026-06-16 (deck glance) — context-fill bar on session keys + ☕ caffeine key

Two Stream Deck additions from real use:

- **Context-fill bar:** every session key now draws a thin bar along its bottom edge showing how
  full that session's context window is (green < 60% < amber < 85% < red). Sourced exactly like the
  panel — the per-tick `it.context_frac`, falling back to the 60s usage aggregate
  `lastUsagePayload.perSession[key].context_frac`. The fill bucket is folded into the key's repaint
  signature, so it updates as context grows but doesn't churn the diff.
- **☕ Caffeine key (bottom-right corner):** toggles keep-awake (same `pmset` path as the panel ☕,
  so it asks for the admin password). Reserved on `sd.count` (key 32 on the XL) alongside the
  bottom-left action row. State is cached in `sd.caffeine` (read on the existing 10-tick `pmset`
  cadence) so the key never shells out per render; the key shows amber AWAKE vs dim SLEEP OK.
- Internals: a generic `sd.actionActive(name)` drives the on/off look (Voice=recording,
  Caffeine=keep-awake); kept on the `sd` table (not main-chunk locals) to stay under Lua's 200-local
  cap. Suite **2005 core + 532 ui + 183 bash + smoke**, green.

## 2026-06-16 (efficiency + safety) — voice cap, deck repaint diff, hidden-panel skip, Forget tile

A footprint pass after measuring Shepherd at ~250 MB / ~6% of one core (vs ~9.5 GB for the user's
Electron apps — Shepherd is not the cause of their typing lag, but these are real efficiency wins),
plus the promised orphan-safe tile dismiss.

- **Voice recorder safety cap (bug):** a tested recording left `ffmpeg` running **21 minutes** into a
  34 MB wav — it records with no time limit, so a missed second-tap = infinite capture. Added a hard
  `-t voice.maxSeconds` cap (default 120s) AND a reset in the task's exit callback: if ffmpeg exits
  while `sd.recording` is still true (cap hit / mic-permission denied / device error), the REC state
  is cleared and the key repainted, so it can't get stuck or run unbounded.
- **Deck repaint diffing:** `sdRender` was repainting all 32 keys every second (canvas encode + USB
  write) regardless of change. Now it computes a cheap per-key content signature (status + display
  name, plus `sd.blink` for the pulsing approval keys) and only re-renders the keys that actually
  changed — 32 repaints/sec down to ~0 at steady state. Signature cache cleared on (re)connect.
- **Hidden-panel skip:** the per-tick full-list JSON encode + `window.ccUpdate` push now only runs
  when `panelVisible`; encoding into a hidden webview was wasted work. The deck + the rest of the tick
  still run, and re-showing repopulates within a tick.
- **Forget tile (orphan-safe dismiss):** new right-click **"Forget tile (no close)"** that just
  `removeStatus`es the tile — NO window keystroke, so (unlike "Close instance", which title-matches
  the window) it can't close a live twin that shares the name. The fix for the stale-Autobottom
  hazard documented yesterday.
- Suite **2005 core + 530 ui + 183 bash + smoke**, green.

## 2026-06-16 — Stream Deck: label fix, safe "Forget tile", + a global action row (incl. local voice)

Stream Deck work, in three parts.

- **Label fix (bug):** deck keys showed the raw folder name, ignoring relabels/auto-titles. Two
  causes: `sdButtonImage` read only `item.name` (now `item.label or item.autoTitle or item.name`,
  matching the panel tile), and `sdRender` ran in the refresh tick *before* the label/auto-title
  decoration — moved it to right after the `ccUpdate` push so the deck and panel paint the SAME
  fully-decorated list.
- **Global action row (bottom-left 4 keys, on a deck with room):** reserved via pure
  `core.deckActionKeys(cols, rows, n)` (XL 8x4 → keys 25–28); sessions fill the rest via
  `core.deckLayout(count, list, reserved)`. Each key gets a custom "cool" canvas image. Left→right:
  - **🎯 JUMP** — first tap → neediest (`nextAttention`); each further tap `cycleNext`s through all;
    idle-resets to the neediest after `SD_JUMP_RESET`s.
  - **✓ APPROVE** — front-most pending approval (the ⌥⌘A action).
  - **＋ SPAWN** — `showPanel()` + the New-session folder browser.
  - **🎙 VOICE** — local push-to-talk: tap records the mic (ffmpeg avfoundation, 16k mono), tap
    again → `whisper-cli` transcribes on-device → text is routed to the session whose window is
    focused (pure `core.sessionForTitle` reverse-match) and auto-submitted (`voice.autoSend`).
    New `voice` config block (model / micDevice / autoSend / bins). Needs whisper-cpp + ffmpeg +
    a model + Hammerspoon mic permission. (The six handlers live in a `do` block to stay under
    Lua's 200-local main-chunk limit.)
- **Safe orphan cleanup:** a stale "Autobottom" tile (a session whose SessionEnd never fired)
  surfaced that "Close instance" matches the editor window by *title*, so closing a stale tile whose
  live twin shares the name closes the REAL window. Documented; the surgical clear is removing the
  orphan `cc-status/<id>.json` (no window match). (A no-window-match "Forget tile" menu action is
  the proposed follow-up.)
- Suite **2005 core + 526 ui + 183 bash + smoke**, green.

## 2026-06-15 (QoL batch) — panel restore, live model, configurable hotkeys, decisions hint

Seven QoL items from real panel use, triaged into four code fixes + three "working as designed,
just document it" (Gate / Autopilot / Policy are inert only until the gate/ledger are armed). All
behavior-additive; no existing flow changes.

- **Panel restore is state-robust.** The native yellow **minimize** button parks the window in the
  Dock without firing a `windowCallback` we can hook, so the `panelVisible` flag desynced and the
  toggle (⌘⌥B, the 🐑 menu-bar item, the Dock launcher) acted the wrong way. `togglePanel` now
  decides on the **real** window state (`panelIsOnScreen`: visible AND not minimized) and `showPanel`
  **un-minimizes** before showing — so it restores from either hidden or Dock-minimized. The 🐑
  menu-bar "Show panel" is the guaranteed path.
- **Dock launcher hardening (best-effort).** The "Shepherd is not responding" dialog came from the
  stub `.app` (`exec open …` while pinned to the Dock). The stub now drops `exec` + uses `open -g`
  (clean process lifecycle, no activation handshake), and `make app`/`make dock` strip the quarantine
  bit + re-register with LaunchServices (app-translocation is a known "not responding" trigger).
- **Model dropdown shows the live model.** It read a spawn-time `$ANTHROPIC_MODEL` snapshot (often
  empty → `(model…)`). It now syncs the model parsed from the transcript tail (already read for token
  accounting) onto the tile each tick, so the current model shows and follows an in-session `/model`.
- **Configurable global hotkeys.** The five ⌘⌥ shortcuts are now overridable in `cc-config.json`
  under `hotkeys` (`{ "mods": [...], "key": "x" }` each) via pure `core.resolveHotkeys` — which both
  the binder and the ⌨ legend read, so the shown combos can't drift. Malformed entries fall back to
  the default; empty mods are allowed only for F-keys (macOS can't bind a bare key globally). The
  block is wholly form-unmanaged, so `overlayConfig` preserves it across a Settings Save without a
  `SETTINGS_KEEP_SUBKEYS` entry.
- **Decisions empty-state** now tells you *why* it's empty: when the ledger is off it points at
  "turn on the audit ledger (⚙ Settings) + arm the gate" instead of a bare "none yet".
- Suite **1993 core + 519 ui + 183 bash + smoke**, green.

## 2026-06-15 (review rounds) — leaderboard review fixes for #6 + #7

The AI-leaderboard reviews of the #6 (`312c588`) and #7 (`54123fe`/docs `ca66146`) commits came
back; every finding was real and folded in (none discarded). Both rounds: triage → verify against
the code → fix → `make test` → live-verify the hs-integration bits → deploy → commit.

- **#6 review (`312c588`) — one real latent bug + quality/testing:** the disk read parsed
  `df -k / | tail -1`, which silently returns nil when a long filesystem device name wraps onto a
  second physical line (the data row then has no leading filesystem token and the anchored match
  fails) → disk showed "—" and pressure detection never fired. Switched to **`df -kP /`** (POSIX
  `-P` = one physical line per fs). Plus: a `clampPct` helper single-sourcing the 0–100 round+clamp;
  pure `core.insightsHostAttach` so the off-by-default omission of the host strip is behavior-tested,
  not just source-pinned; a `fleetIdleSince` timestampless-tile test; a loosened (reword-proof)
  `hungTtl` pin; trimmed comments.
- **#7 review (`ca66146`) — dedup + pure extraction + tie-break tests:** `FX.sendHistory()`
  single-sources the uncapped read + aggregate + `ccHistory` push (was duplicated across
  open-history-view and the post-delete refresh, risking divergence on the load-bearing `limit=0`);
  pure `core.sumDirBytes` (skip `.`/`..` + sizeless) and `core.matchStateFiles` (the `cc-*.json`
  filter), leaving `FX.storageEntries` a thin nil-guarded adapter, so the count/skip decisions are
  unit-tested in core; documented the deliberate `projectKey` first-write-wins (keeps the pin key
  stable across a workspace move); a `.s-btn` class for the Measure-storage button; and
  `sessionHistory` tie-break tests (the `>=` lastType rule + the active-sort secondary `lastTs` key).
- Suite **1973 core + 512 ui + 183 bash + smoke**, green.

## 2026-06-15 — L5 build-ready batch COMPLETE (#1–#7) + review-fix hardening

The seven heavier L5 detail/observability sub-items, all shipped + deployed (read-only, or
off-by-default where they automate). Each built via the loop: pure `cc-core` + unit tests → wire the
dashboard + source pins → `make test` (incl. the load-time smoke test) → an adversarial multi-agent
review → fix confirmed findings → live-verify → deploy. The AI-leaderboard reviews of the earlier #4/#5
commits were folded in as a hardening pass.

- **#1 Detail-panel tab strip** — the flat `#detail` stack became a tab strip (Activity / Timeline /
  Decisions / Usage / Changes / Queue), pin/unpin per tab, `{selectedTab, unpinned}` persisted to
  webview `localStorage` by stable projectKey; lazy inline Timeline. `core.DETAIL_TABS` single source.
- **#2 git Changes tab** — per-session `git status -z` + per-file colorized diff from the repo root,
  rename-aware; bridge-supplied diff paths validated against the session's status set.
- **#3 Export session archive** — ⤓ button + context-menu copies the transcript + a `meta.json`
  (label / provider / model / lineage / activity, no prompt bodies) under `~/.claude/cc-exports`;
  ledgers a `session_export`.
- **#4 Post-run self-summary + onAutoApproved banner** — both opt-in: a self-review prompt typed on a
  fresh `done` edge (delivery-gated; its own done can't re-fire), and a macOS banner when the newest
  automated `allow` advances.
- **#5 PR/MR status badge** — opt-in, gh-backed, status-only: a clickable "PR #N open/merged" tile
  badge; async poll in the repo root; self-gates when `gh` is absent or there's no PR/remote.
- **#6 Host stats + fleet idle-since** (off by default, `insights.hostStats`) — a read-only strip atop
  the 📊 insights overlay (CPU / memory / disk / uptime / load) + how long the fleet has been idle;
  a starvation alert notes host pressure. Pure `core.hostHealth` / `fleetIdleSince` / `fmtBytes` /
  `fmtUptime`; `FX.pollHostStats` self-gates + is 30s-throttled (each raw read pcall-guarded, verified
  live); hand-editable `insights.hostPressure.{cpu,mem,disk}` thresholds preserved across Save.
- **#7 Session-history browser + bulk history management** — a 🗂 History tab in the 📜 audit overlay:
  `core.sessionHistory` per-session records derived over the full ledger (no parallel store), fuzzy
  query, Recent/Oldest/Most-active sort, this-workspace/pinned facets, ★-pin by projectKey
  (`localStorage`). Multi-select **Delete selected** purges those sessions' events through the existing
  confirmed, scoped purge — `filterLedger` gained a `sessions` set and `purgeFilterIsScoped` treats it
  as scoped, but an **empty selection is never scoped** so a bulk delete can't escalate to delete-all.
  A ⚙ **Measure storage** readout (`core.localStorageReport`) shows ledger/queue/status/state bytes —
  never Claude Code's own transcripts.

- **Review-fix hardening (Phase A + the leaderboard reviews of #4/#5):**
  - **Hung gh PR-status poll could never retry** (caught by two independent reviews) — the in-flight
    latch was checked after the TTL, so a hung `gh` (callback never fires) latched the slot forever and
    the short retry was dead code. Extracted pure `core.prPollPlan` (skip/start + terminate-stale-task)
    with a timestamped, **data-aware** hung deadline (cold ~20s, had-data refresh ~60s, checked before
    the cache skip). `core.prCallbackOwns` drops a superseded/reaped task's late (SIGTERM'd) result so it
    can't clobber fresh data or re-populate a reaped root (the searchGen supersede pattern).
  - `core.reapUnbacked` single-sources the per-key refresh reaps; `parsePrStatus` rejects a non-numeric
    `number`; `core.isOpenableUrl` requires an http(s) scheme (case-insensitive) **plus a host**;
    `core.officialUsageStep` (replaced `officialLogDecision`) gates recovery on a decodable body.
  - **Anti-XSS:** PR badge clicks (`data-key`) and #7 history rows (`data-pk`/`data-sid`) write the key
    as an `esc()`'d data- attribute read back raw via `getAttribute` — never interpolated into an inline
    JS handler.
  - A refresh-loop `pairs(nil)` over an uninitialized state table once crashed the whole panel at load →
    **`tests/smoke.test.lua`** now loads the dashboard under a stubbed `hs` and runs the load-time
    `refresh()` in `make test`.
- Suite **~1955 core + 513 ui + 183 bash + smoke**, green.

## 2026-06-15 (deferred polish ⑥) — L5 observability batch (Settings toggles + hooks inspector)

Sixth deferred-polish build: the L5 sub-items that were config-only get UI, and the gate's
hooks become inspectable — both landing in ⚙ Settings.

- **Observability toggles:** `autoTitle.enabled` (auto-title tiles from the first prompt),
  `escalation.loop.{enabled,repeats}` (the ⟳ loop watchdog), and `notifications.banner.
  {onApproval,onDone}` (macOS banners) are now real ⚙ checkboxes (were hand-edited config). The
  written keys were verified to match the engine's read sites exactly (a mismatch = a silent
  no-op). `onAutoApproved` was deliberately NOT exposed — `notifyDecision` doesn't consume it
  (auto-approve banners would need a gate-decision firing site), so a toggle for it would do
  nothing.
- **Hooks inspector:** a read-only ⚙ Hooks section (Inspect button) flattens
  `~/.claude/settings.json` hooks into a per-event inventory (Shepherd's own highlighted) and
  WARNS if the gate hook `cc-approve.sh` is missing its required ≥130s timeout. Pure
  `core.parseHookInventory` + `core.gateHookTimeoutOk` (+13 tests); robust to a missing/malformed
  settings.json.
- **Adversarial review** (2-lens workflow + verifiers): caught a real regression — the new
  `notifications` block made Save wholesale-replace it, silently dropping the hand-edited
  `notifications.days` (the 🔔 history lookback, no UI input). Fixed by adding `notifications`
  to `SETTINGS_KEEP_SUBKEYS` (same protection as `escalation.hung`). A self-review also dropped
  the unconsumed `onAutoApproved` toggle before the review.
- Tests: +13 cc-core (+1 keep-subkey regression test), +9 dashboard pins. Suite green
  (1707 core + 430 ui + 183 bash).
- **L5 still deferred at this point (each warrants its own build):** detail-panel tab strip, export
  session archive, host stats + fleet idle-since, PR/MR status per tile, post-run self-summary, the
  session-history browser + bulk history management, and `notifications.banner.onAutoApproved`.
  *(All of these were then built — including the `onAutoApproved` banner + its Settings toggle, once #4
  wired `core.newestAutoApprove` to consume it. See the **L5 build-ready batch COMPLETE** entry above,
  later the same day.)*

## 2026-06-14 (deferred polish ⑤) — L6 rules editor + hung/loop/starved triggers + feed/continue

Fifth deferred-polish build: an ⚙️ **Automation rules** editor (☰ drawer) for `cc-rules.json`
(was hand-edited), plus the deferred engine work — three new triggers and two new processors.

- **Rules editor:** author a rule's trigger (on edge), scope match
  (project/group/sessionKey/provider globs), processor + its text/label, and the once/enabled
  flags; enable/disable from the list (a clickable dot), edit/rename, delete. A non-armed
  warning when `rules.enabled` is off (rules still list/edit, just don't fire).
- **New triggers (now wired):** `hung` (stalled watchdog), `loop` (repeating-tool watchdog),
  and `starved` (queue has work, no free session) — each fires `runRules` at its OWN detection
  site on the RISING edge (once per episode), alongside the existing done/error/approval status
  edges. (Previously a rule targeting these failed validation since nothing fired them.)
- **New processors:** `feed` (enqueue a task onto the tile's queue — the existing auto-feed
  delivers it; no direct keystroke) and `continue` (resume an errored/stuck session by typing
  `continue`, delivery-gated, same path as the manual Continue button + Auto-Continue).
- **cc-core (pure, +18 tests):** hung/loop/starved added to `RULE_TRIGGERS`, feed/continue to
  `RULE_PROCESSORS` (feed validates needing text); rule CRUD `ruleGet`/`rulePush`/`ruleRemove`/
  `ruleSetEnabled` (mirrors the agent registry). New `FX.writeRules`.
- **Adversarial review** (3-lens workflow + verifiers): caught a real **high-severity** silent
  data-loss bug — the `feed` processor keyed the queue by the RAW `it.projectKey or it.cwd`,
  but every other queue path uses the SANITIZED key (`FX.queueKeyFor`), so a fed task landed in
  a divergent (or slash-broken, silently-dropped) file the auto-feed never read. Fixed to
  resolve the key exactly as the reader does.
- Tests: +18 cc-core, +12 dashboard pins. Suite green (1692 core + 421 ui + 183 bash).
- **Deferred (unchanged):** per-rule status lifecycle (COMPLETED/ERROR) + `retryUntil`.

## 2026-06-14 (deferred polish ④) — L2 policy bundle/attachment editor

Fourth deferred-polish build: a 🛡 **Policy bundles** editor (☰ drawer) so named
`policies.bundles` and `policies.attachments` no longer have to be hand-edited in
`cc-config.json`. Unlike the other editors, these live INSIDE the config file, so the
handler reads the raw config, applies a pure op to the `policies` subtree, and writes the
whole file back — carefully, so unrelated config survives.

- **Bundle authoring:** name, **autoDeny** / **autoAllow** patterns (one per line), per-bundle
  **gateTools** (hold-for-approval list), **lockedPermMode**, soft **toolLimits** (`Tool=N`),
  and **autopilot** / **disableGlobal** toggles. One-click copy of a starter
  (read-only / no-bash / no-network from `DEFAULT_POLICY_BUNDLES`). A non-armed-gate warning
  banner (bundles only ENFORCE while headless approvals are armed).
- **Attachments** (first-match-wins): an ordered list with ▲▼ reorder, edit, delete, and an
  add form (match project/group/providerId/key globs — blank = any — → bundle dropdown).
- **cc-core (pure, +24 tests):** `validatePolicyBundle`/`policyBundleNorm` (keeps only set
  fields; `gateTools` normalized to a string like `gate.tools`; empty lists dropped; toolLimits
  coerced to numbers), `policySetBundle`/`policyRemoveBundle` (bundles is a name→bundle map),
  `validateAttachment`/`attachmentNorm`, and `policyAddAttachment`/`policySetAttachment`/
  `policyRemoveAttachment`/`policyMoveAttachment` (ordered array). Each returns a NEW policies
  subtree; `policies.patterns` + every other config key ride through untouched.
- **Config safety:** the write is gated on an actual change (opening the editor never rewrites
  the file), a malformed config is never clobbered (mutations bail with an alert), and the
  shallow-copy ops don't alias/mutate the original config tables.
- **Adversarial review** (3-lens workflow + verifiers): **0 findings** — the malformed-config
  guard, change-gated write, and 1-based index conversion preempted the config-corruption class.
- Tests: +24 cc-core, +10 dashboard pins. Suite green (1674 core + 408 ui + 183 bash).
- **Deferred (unchanged):** bundle `gateTools` auto-apply at spawn, `toolLimits` shell
  enforcement (it's a soft/ledger indicator), and free-text deny-reason enrichment.

## 2026-06-14 (deferred polish ③) — L1 agents registry editor

Third deferred-polish build (the largest): a ✦ **Agents** editor (☰ drawer + a "Manage
agents…" button in the New-session modal) so agent profiles (`cc-agents.json`) and MCP servers
(`cc-mcp.json`) no longer have to be hand-edited. The old "Save as agent" only saved the basic
fields and told you to hand-edit the JSON for skills/MCP/knowledge — that's now a real editor.

- **Full-field agent authoring:** name, category, folder, provider (dropdown), model, perm
  mode, the persona (role/goal/backstory), seed prompt, **skills** + **MCP servers** as toggle
  chips, **knowledge** / **plugin** dirs + **folder globs** as editable lists, and the L2
  **policy bundle** (dropdown). The attach chips render the UNION of available + currently
  selected, so a selection for a now-missing skill/server is never silently dropped.
- **Management:** favorite (★ toggle), fork (lineage-stamped), archive/unarchive, a sort
  dropdown (name/favorite/last-used), a "show archived" toggle, delete, and a one-click Spawn
  from a profile's saved folder.
- **MCP registry surface:** list/add/edit/delete `cc-mcp.json` servers (transport stdio/sse/
  http, command/args or url, allowed tools, auth-token ENV name) attachable to any agent.
- **cc-core (pure, +8 tests):** `agentSetFlag(state, name, flag, value)` toggles favorite/
  hidden/archived/deleted on RAW state, preserving every other field. The rest of L1
  (validate/push/fork/sort/resolve, MCP registry) was already shipped.
- **No edit data-loss:** an edit rebuilds the record from the form but the handler carries
  forward every field the form doesn't expose (modelByMode/requiredEnv/versions + the
  management flags + lineage) — verified all 26 `AGENT_FIELDS` are covered by (form ∪
  carry-forward). A rename removes the old record first (name-keyed push) and reads the prior
  from the old name; `oldName` is stripped before validate. XSS-safe (textContent throughout).
- **Adversarial review** (4-lens workflow + verifiers): one real issue — the MCP form wiped
  itself after Save without pre-validating the transport requirement, so a server-side reject
  lost the typed input (the agent form pre-checks its reject conditions; the MCP form now does
  too). Fixed.
- Tests: +8 cc-core, +14 dashboard pins. Suite green (1650 core + 398 ui + 183 bash).
- **Deferred (unchanged):** an in-editor `modelByMode` / `requiredEnv` editor (carried forward
  on edit; hand-edited in `cc-agents.json` today), agent folders tree, recently-deleted/restore.

## 2026-06-14 (deferred polish ②) — L3 templates editor (authoring + version/revert)

Second deferred-polish build: a 📝 **Templates** editor (☰ drawer + a "Manage templates…"
row in the Tpl menu) so templates no longer have to be hand-edited in `cc-templates.json`.
You can author with the **structured** fields the inline Tpl menu hides — a description +
optional "Expected output:" block — or raw text, with a live **Variables detected** readout;
view a template's **version history** and **revert** to any prior version (non-destructive);
and rename, all in-panel.

- **cc-core (pure, +10 tests):** `templateRename(state, old, new)` moves a template under a
  new name while PRESERVING its full record incl. version history (an editor rename via
  delete+re-add would have dropped it) and overwrites a same-new-name record (the UI confirms
  first). The rest of L3 (validate/compose/versioned-save/`templateVersions`/`templateRevert`)
  was already shipped — this is mostly UI.
- **dashboard:** `editorTemplates()` sends the structured fields (description/expected_output/
  text + composed body + detected vars + version count); bridge handlers `template-editor-list/
  -save/-delete`, `template-versions`, `template-revert`. A rename is atomic server-side
  (`templateRename` → `templatePushVersioned`), and an edit carries forward a hand-authored
  vars schema so the structured save can't drop it. The `#tpleditor` overlay has a list view, an
  author form (mode toggle, name-collision confirm), and a versions view with per-snapshot
  Revert. XSS-safe (every template field rendered via `textContent`).
- **Adversarial review** (3-lens workflow + verifiers): **0 findings** — the history-preserving
  rename + vars carry-forward preempted the edit/rename data-loss class.
- Tests: +10 cc-core, +11 dashboard pins. Suite green (1642 core + 384 ui + 183 bash).
- **Deferred (unchanged):** an in-editor vars-schema editor (labels/defaults are still
  hand-edited or derived from `{{var}}`).

## 2026-06-14 (deferred polish ①) — L7 routine board UI

First of the deferred-polish-queue builds: routines no longer have to be hand-edited in
`cc-schedules.json` — a ⏰ **Routines** board (☰ drawer) lists every routine with an
enabled dot, schedule/action badges, next-run time, and inline **Run · Pause/Resume · Edit ·
Delete**; an Add/Edit form has a **live cron preview** built from hour/minute/weekday pickers.
The firing ENGINE is untouched — this is purely the editor + a manual trigger.

- **cc-core (pure, +33 tests):** `cronBuild(spec)` assembles a 5-field cron from the picker
  state (minute/hour/day/week/month; clamps + sorts/dedupes weekdays; always emits a cron
  `validateSchedule` accepts) — **hand-mirrored** in the panel JS twin `cronBuildJS`.
  `schedulePush`/`scheduleRemove`/`scheduleGet`/`scheduleSetEnabled` are the board CRUD
  (mirroring the agent registry: validate → replace-in-place → cap; `setEnabled` toggles on
  RAW state to preserve every field). `scheduleBoard(list, now)` annotates each row with a
  human-readable schedule + the next-run epoch (display-only; the firing path still uses
  `dueSchedules`).
- **Run now** fires the spawn/digest effect immediately, bypassing cron/enabled, WITHOUT
  mutating schedule state — and spawns still respect `spawn.live`'s dry-run, so it's safe by
  default. A board warning banner calls out when `schedules.enabled` or `spawn.live` is off.
- **Adversarial review** (4-lens workflow + per-finding verifiers) caught real **edit
  data-loss**: rebuilding the record from form fields dropped a digest's `pushTopic` (and
  `model`/`templateRef`/`agentRef`/`tags`), and a rename dropped `lastFiredAt` (a renamed cron
  could double-fire the same minute). Fixed: an edit now carries those non-form fields forward
  from the prior board row, `pushTopic` got an in-panel input, and a name collision now
  confirms before clobbering. (A self-review also caught + fixed a cron-clobber on Edit:
  opening the form recomputed the raw cron from pickers, destroying a hand-written cron —
  split visibility from picker-driven rebuild so the raw field stays the source of truth.)
- Tests: +33 cc-core, +18 dashboard pins. Suite green (1632 core + 373 ui + 183 bash).
- **Deferred (unchanged):** import/export routines, overlap control, a launchd
  asleep-while-due backstop.

## 2026-06-14 (later still ×4) — L7 scheduled spawns / routines (backlog complete)

Seventh and final backlog build. Routines fire the NORMAL spawn/nudge effects on a schedule
(NOT a second executor). Off unless `schedules.enabled`; each routine is `enabled:false` until
explicitly turned on; scheduled spawns still respect `spawn.live` (dry-run by default) — triple opt-in.

- **Cron/schedule layer** (cc-core, pure on an injected `now`): `cronMatches` (5-field
  min/hour/dom/month/dow with `*`, `N`, `A-B`, `A,B,C`, `*/S`, `A-B/S`; dom-OR-dow when both set;
  0/7 = Sunday), `nextRunAt` (next match for the board's "next run"), `dueSchedules` (fires once per
  matching minute via `lastFiredAt`; oneShots when `at` passes), `humanizeCron`, `validateSchedule` /
  `scheduleLoad` (fail-safe, mirrors the L1 registry), `scheduleMarkFired` (stamp / self-delete a
  oneShot), `scheduleBackpressure`.
- **Firing engine** — `cc-schedules.json` routines `{name, kind: cron|oneShot, cron|at, folder,
  editor?, provider?, model?, permMode?, prompt?, action: spawn|digest, enabled}`. A guarded pass in
  the refresh loop fires due routines through `FX.spawnSession` (respecting `spawn.live`), stamps
  `lastFiredAt`, self-deletes one-shots, and defers under `schedules.maxConcurrent` backpressure.
  Missed crons don't flood (only the current minute matches); a missed oneShot fires on next startup.
- **Periodic digest** (`action: "digest"`) — a cron routine that pushes a `fleetStandup` shift report
  over a window via `FX.push` (the first concrete consumer of the scheduling primitive). Needs no folder.
- Review-fix pass over today's commits (kept only what mattered): `classifyError` no longer mis-buckets
  "insufficient permissions" / "connection aborted"; `isLooping` ignores arg-less signatures (no false
  ⟳ on repeated TodoWrite); L6 header comment corrected (runs ALL matching rules, not the first); +
  locking pins (classifyError precedence, newest-ExitPlanMode, plan-text esc()).
- Tests: +42 cc-core checks, +11 dashboard pins. Suite green (1599 core + 355 ui + 183 bash).
- **Deferred:** the routine **board UI** (Add-Routine modal, run-now, pause/resume, live cron preview —
  routines are hand-edited in `cc-schedules.json` for now), import/export, overlap control, and a launchd
  asleep-while-due backstop.

**Backlog complete:** L1–L7 of the cross-project feature-mining backlog are all shipped. Remaining work
is the deferred polish queue (editor UIs, L4 UX-gated routing pieces, heavier L5 sub-items, L6 extra
triggers, the L7 board UI) — see todos.md.

## 2026-06-14 (later still ×3) — L6 event-callback rule engine

Sixth backlog build. Declarative, OPT-IN rules that react to a session edge with a safe effect —
generalizing the hard-coded auto-respawn/continue/escalation onto the existing level-triggered
dispatcher (not a new event bus). Off unless `rules.enabled`.

- **Rule engine** (`cc-rules.json`) — a rule is `{name, enabled, trigger:{kind, match?}, processor:
  {kind, text?, label?}, once?}`. cc-core: `validateRule` / `ruleLoad` (fail-safe, dedupe, mirrors
  the L1 registry) / `ruleList`; `ruleScopeMatch` (wildcard glob on project/group/sessionKey/provider);
  `ruleFires` / `rulesForEdge`. The dashboard loads the rule set once per refresh and runs matching
  rules on a **fresh status edge** (v1 triggers: `done` / `error` / `approval`). Processors map onto
  existing SAFE effects: `log` → a `by:"rule"` ledger event, `relabel` → `setLabel`, `nudge` → the
  delivery-gated nudge path. `once` rules fire at most once per (rule, tile) via a marker that's reaped
  when the tile vanishes. Edge-triggered (a reload's `pv==nil` never fires).
- **Automation result ledger** — automation events now carry an `outcome`: `auto_respawn` →
  `outcome="ok"`; the previously **silent** would-respawn-but-can't branch now ledgers
  `auto_respawn_blocked {outcome="skipped", reason}`; `auto_continue` ledgers **inside** the serialized
  closure with the outcome from actual delivery. `handleAction("continue")` is now delivery-gated
  (returns nil on a no-window-match skip), and the **manual** Continue path was moved to a
  post-dispatch, delivery-gated ledger to match (review-caught: the eager pre-dispatch log would have
  recorded a skipped resume as a success).
- Reviewed adversarially (5 reported, 3 confirmed — all the one manual-continue audit-fidelity issue,
  fixed). Tests: +33 cc-core checks, +15 dashboard pins. Suite green (1548 core + 344 ui + 183 bash).
- **Deferred:** the `hung` / `loop` / `starved` rule triggers (v1 fires on the three status edges;
  those edges fire at different sites), the `feed` / `continue` processors, per-rule status lifecycle
  (COMPLETED/ERROR), and a rules editor UI (`cc-rules.json` is hand-edited).

## 2026-06-14 (later still ×2) — L5 richer session observability

Fifth build from the feature-mining backlog. Pure-core derivations off the transcript Shepherd
already tails + local reads — no executor, no sandbox, no server. Each automatic piece is off by
default.

- **Error-reason taxonomy** — `core.classifyError(msg)` maps an API error to a coarse cause
  (`budget_exceeded` / `timeout` / `runtime_error` / `model_error` / `user_cancelled` / `unknown`);
  `transcriptError` now returns `{message, reason}`. Error tiles show a cause badge
  (`[budget exceeded] …`), and the cause is ledgered once on the fresh transition into error (an
  errors-by-cause facet in the audit timeline + search).
- **Plan / TODO on the detail panel** — `core.planFromTranscript(tail)` surfaces the agent's latest
  `TodoWrite` todos and/or `ExitPlanMode` plan; loaded **on selection** (a `plan` bridge action,
  never the 1s tick), rendered in a `#d-plan` section with `esc()` at the sink.
- **Auto-title tiles** (config `autoTitle.enabled`, default **off**) — `core.deriveAutoTitle(seed)`
  names an unlabeled tile from its first prompt; cached once per `projectKey` in `cc-autotitles.json`.
  Precedence: manual relabel > auto-title > folder basename.
- **Loop-detection watchdog** (config `escalation.loop.enabled`, default **off**) —
  `core.toolCallSig`/`transcriptToolSigs`/`isLooping` flag a working session repeating the same tool
  call (re-running a failing command, re-reading a file); a ⟳ tile badge + one `loop` ledger event
  per episode. Reuses the tail already read for working tiles; detection only (no auto-nudge).
- **OS-native desktop banners** (config `notifications.banner.{onApproval,onDone}`, default **off**) —
  `core.notifyDecision` fires on a fresh rising edge into approval/done; `FX.notify` wraps `hs.notify`
  and the click jumps to the session. Local-only, no network.
- Reviewed adversarially (2 reported, 0 confirmed). State-lifecycle care from the L4 lesson:
  `loopAlerted` is reaped when a key vanishes; `autoTitles` is written only when a new title is
  computed. Tests: +56 cc-core checks, +21 dashboard pins. Suite green (1528 core + 330 ui + 183 bash).
- **Deferred L5 sub-items** (the phase is large): detail-panel tab strip, export session archive, host
  stats + fleet idle-since, PR/MR status per tile, post-run self-summary, hooks inspector, the
  session-history browser, and a Settings UI toggle for auto-title/loop/banners (config-only for now).

## 2026-06-14 (even later) — L4 declarative routing & orchestration

Fourth build from the feature-mining backlog. Extends the shipped Project Routing v1 dispatcher
with conditional routing, process modes, join barriers, and per-task timing. All off unless
`queue.routing.enabled` + a project is armed; a queue with no routing syntax is byte-unchanged.

- **Conditional routing by `@role:`** (the DECIDED affinity source): a queued task prefixed
  `@review: …` routes only to a free session whose GROUP is `review`. cc-core `taskRoute`
  (parse/strip), `memberRole` (group = the match axis), `routePick` role filter; `routeTask`/
  `queueStarved` derive the FIFO head's role. `renderFeed` strips the prefix so the session never
  sees the scaffolding. (Review-caught + fixed: `applyGroups` must run before the dispatcher or
  `.group` is nil at route time and labeled tasks starve.)
- **Process modes — `seq` toggle** (`queueRouteMode`/`queueSetMode`, rides the queue file like the
  arm flag): *distribute* (default) fans across whichever member is free; *sequential* runs the
  queue ONE routed task at a time (`projectBusy` holds the next until the current finishes).
- **Join barriers `@all:` / `@any:`** (`taskBarrier`/`routeBarrierMet`): a task prefixed `@all:`
  waits until every project member is settled (done, not stale/remote), `@any:` until one is, before
  it routes. Composes with a role (`@all: @review: x`). `queueStarved` treats a waiting barrier as
  waiting, not starved.
- **Per-task timing** (`stepTaskDone` + a `taskStart` map): a fed queue task is timed from feed to
  its first done edge; a `task_done` ledger event records `{durationS, role, by}`, and `fleetStandup`
  rolls it into the Shift report (tasks completed · avg · total). Stamped only on a *delivered* feed;
  the raw queued task is still what's popped/persisted. (Review-caught + fixed: the timer map is
  abandoned when a session goes stale and reaped when a session vanishes, so it can't leak or ledger
  a bogus duration after a long stall.)
- Reviewed adversarially across two passes (round 1 caught the `applyGroups` ordering bug; round 2
  over modes/barriers/timing reported 8, confirmed 5 — all the one `taskStart`-GC issue, fixed).
  Tests: +66 cc-core checks, +13 dashboard pins. Suite green (1481 core + 308 ui + 183 bash).
- **Deferred (still UX-gated, by design):** the routing topology view, role-addressed delegation/
  handoff, idle-as-routing-target, and auto-spawn on starvation — each needs a design call first.

## 2026-06-14 (later still) — L3 parameterized + versioned prompt templates

Third build from the feature-mining backlog. Turns saved task templates from flat `{name, text}`
strings into **parameterized, structured, versioned** records — the local "agent-definition"
layer that feeds the input, the New-Session spawn, and the autonomous queue. Back-compat is
preserved end to end (a legacy `{name, text}` round-trips byte-identically; the old
`templatePush/templateGet/templateRemove` API and the existing Tpl-menu flow are unchanged).

- **cc-core (pure, deterministic — clock injected via `opts.now`; mirrors the L1 validator family):**
  `validateTemplate`/`templateLoad`/`templateList` (fail-safe per-entry load: keep valid, drop bad
  with reasons, dedupe-first-wins; known-fields allowlist), `composeTemplate` (structured body =
  description + an "Expected output:" block, else legacy text), `templateVars`/`renderTemplate`
  (`{{name}}` required / `{{name?}}` optional + the built-ins `date`/`today`/`now`/`prev_output`;
  a missing required var REFUSES the render — or, with `keepMissing`, is left verbatim and never
  refuses), `effectiveVars`/`fillDefaults`, `templatePushVersioned`/`templateVersions`/
  `templateRevert` (duplicate-on-edit: snapshot the prior head into a capped history + bump; the
  change detector signs on the COMPOSED body so a shadowed-field edit doesn't spuriously bump),
  and `parsePromptFile`/`promptImport` (definition source).
- **Variables in the Tpl menu:** picking a template with vars opens an inline fill-in form (required
  vars gate Insert); cc-core renders it — `{{prev_output}}` = the selected tile's latest output —
  and the result drops into the input, **never auto-sent**. cc-core is the authoritative renderer
  (no JS render twin to drift). A `{{ }}` badge + version chip mark templated/edited entries.
- **Render-before-spawn:** a Templates picker in the New-Session modal seeds the Initial-task field;
  a template with vars is filled in first (required vars gate "Use") and rendered into the task — so
  the spawn task is fully resolved BEFORE spawn.
- **Render-before-feed (queue):** every queued task is rendered just before it's typed in (manual,
  autofeed, router) — `{{prev_output}}` (the just-finished turn's output) + date built-ins resolve;
  user `{{vars}}` that can't be auto-filled are left verbatim, and a task with no placeholders is
  byte-unaffected. The raw queued task is still what's popped/persisted/ledgered.
- **Versioned saves:** re-saving a template snapshots the prior body and bumps the version
  (`templatePushVersioned`); an identical save is a no-op.
- **Definition source / import:** `⤓ Import from prompts folder…` imports `*.prompt` / `*.md`
  files (front-matter `name` + body, no YAML/Jinja) from a local dir (`templates.sourceDir`, default
  `~/.claude/cc-prompts`) into the store, versioned. Strictly local-disk — no network.
- **Robustness (from an adversarial-review pass):** the version-change detector signs on the
  composed body (no spurious bumps from shadowed fields); corrupt/hand-edited records are surfaced
  to the console on load instead of being silently reaped on the next save/delete. A second review
  pass over the modal/queue/import surfaces reported 30 candidates, 0 confirmed.
- **Deferred follow-up** (cc-core already supports it): the full structured-template authoring editor
  (description/expected_output fields) + the version/revert VIEW UI — today those structured fields
  are hand-edited in `cc-templates.json` or imported. (Same "defer the editor" posture as L1/L2.)
- Suite: **1425 core + 293 ui + 183 bash**, all green.

## 2026-06-14 (later) — L2 named policy / guardrail bundles + attachments

Second build from the feature-mining backlog. Turns the flat fleet policy
(`policies.patterns.autoAllow/autoDeny`) into NAMED, reusable bundles you attach per-session
or fleet-wide.

- **cc-core (pure, tested):** `resolvePolicy` (precedence session-override > attached bundle >
  fleet; unions bundle+fleet lists, or drops the fleet when `disableGlobal`), `matchAttachment`
  (project/group/provider/key glob matching), `globEq`, `policyBundles`/`policyBundle`,
  `overToolLimit`, and `DEFAULT_POLICY_BUNDLES` (read-only / no-bash / no-network starters).
- **The gate (`cc-approve.sh`):** `match_patterns` reads a per-session `cc-policy/<key>` file when
  present — **authoritative + opt-in** (applies even if `policies.patterns.enabled` is false; the
  bundle name lands in the ledger `by`). Absent file → the old fleet behavior, byte-identical.
- **Dashboard:** resolves each session every tick (attachments fleet-wide, the detail-panel
  **Policy dropdown** override wins) and change-gated-writes the gate's per-session file; a
  **decoupled orphan sweep** tears down any resolved file not re-written that tick, so removing an
  attachment (or a session ending) can never leave a stale, still-enforcing policy.
- **Config:** `policies.bundles` + `policies.attachments` documented in the example.
- **Lifecycle:** `cc_remove` (SessionEnd) now reaps `cc-policy`/`cc-policy-override`;
  `writeResolvedPolicy` is atomic (temp+rename) so the gate never reads a torn file.

Built with an **adversarial review pass** (5 dimensions → skeptic-verify) before deploy, which
caught the orphaned-file enforcement bug, the SessionEnd leak, and the non-atomic write — all
fixed + regression-tested here. Suite **1346 core + 260 ui + 183 bash**, all green; deployed
(`make setup`) + live-verified (the deployed gate denies under a read-only bundle file).
Deferred follow-up: the bundle/attachment EDITOR UI (today they're hand-edited config), bundle
`gateTools` auto-apply, and `toolLimits` enforcement in the shell.

## 2026-06-14 — L1 Agent Profiles ("spawn from a saved agent") + Phase 0 foundation

First build from the cross-project feature-mining backlog (5 sources mined → L1–L7 in todos.md;
reports in `docs/feature-mining/`). Shipped **L1 — Agent Profiles**, the user's #1 stated interest
("pre-configured agents we hand work off to, saved into a directory; same with skills and MCPs").

**Phase 0 foundation (pure `cc-core`, fully unit-tested):**
- **Registries:** `cc-agents.json` (`agentList/agentLoad/agentPush/agentRemove/agentGet/agentFork/agentSort`)
  and `cc-mcp.json` (`mcpList/mcpLoad/mcpPush/mcpRemove/mcpGet`) — with a **fail-safe load** discipline
  (validate each record, keep the valid, drop only the bad, return the dropped names+reasons).
- **Pre-flight validator:** `validateAgent`/`validateMcp` (required fields, absolute-folder shape, array
  types, unknown-field flagging, and cross-ref checks for provider/policyBundle/skill/MCP).
- **Spawn-from-agent plumbing:** `resolveAgent` (profile → concrete spawn intent), `personaPrompt`
  (role/goal/backstory → `--append-system-prompt`), `mcpConfig` (→ `--mcp-config` JSON; secrets as
  `${VAR}` refs, never stored), `spawnExtraFlags` (threads `--mcp-config`/`--append-system-prompt`/
  `--agent`/`--add-dir`/`--plugin-dir` into `spawnSpec`), plus `missingEnv` and `profilesForFolder`
  (folder-scoped auto-attach). New `shArg` helper quotes value-bearing flags in the shell sinks while
  keeping kitty argv raw and existing no-space flags **byte-identical** (no spawn/editor regression).
- **Skills card:** `parseSkillFrontmatter` + `skillCommand` (dual-shape `SKILL.md` / flat `*.md`).

**Dashboard wiring (`claude-dashboard.lua`):**
- FX: `readAgents/writeAgents`, `readMcp/writeMcp`, `listSkills` (enumerates `~/.claude/skills`),
  `writeMcpConfig`.
- `handleAction`: agent CRUD (`agent-save`/`-delete`/`-fork`), MCP CRUD (`mcp-save`/`-delete`), and
  **spawn-from-agent** (resolve profile → write its `--mcp-config` → spawn with the extra flags; selected
  skills ride the appended system prompt; `seedPrompt` seeds the task; `lastSpawnedAt` stamped; a
  `spawn_agent` ledger event). The New-Session modal is fed agents/MCP/skills.
- New-Session modal UI: an **Agents** chip row (one-click "spawn from this agent" + ✕ delete), a
  **Save as agent** button (name/role/folder/editor/mode/provider/seed), and a read-only **Skills card**
  (the `/command` + description for every skill in `~/.claude/skills`).

Real spawning stays gated by `spawn.live` (dry-run by default); secrets are never stored (env-var NAMES
only, expanded by the spawned login shell). **Deferred follow-up** (cc-core already supports it): the
richer registry-management UI — folders/favorites/hide/archive/fork buttons, a sort dropdown, an in-panel
skills/MCP/knowledge attach editor, and an MCP-registry management surface (today: edit `cc-agents.json` /
`cc-mcp.json` arrays by hand). Suite **1322 core + 238 ui + 177 bash**, all green; deployed + live-verified.

## 2026-06-13 (later 3) — pad-mirror batch: priority jump + ⌨ legend + shift report + lineage

Crawled the `pad` project (a local-first agent-era task manager) for ideas worth mirroring,
ran an adversarial pass per candidate, and shipped the four that survived — each a *widening
of an existing Shepherd primitive*, not a new parallel system. (The tempting ones — playbooks,
durable conventions/notes, a task backlog — were declined as domain creep / duplicates of
CLAUDE.md + the gate.)

### Added
- **Jump-to-priority global hotkey (1.1a)**: **⌘⌥J** now targets `core.nextAttention`
  (a pending **approval** › a frozen **error** › a watchdog-**stalled** session) instead of
  approvals-only, and reads the fully-annotated render list (so the error/stalled tiers
  actually fire) — focusing the right window **from any app**, panel open or not. Generalizes
  the old jump-needy key; no new binding. Pure `core.nextAttention`, falls back to the front
  session when nothing's wedged.
- **⌨ Hotkey legend (1.1b)**: a subtle **bottom-right** button whose popup opens **upward**
  with every shortcut + what it does. Built in Lua from the real `HOTKEY_*` bindings via pure
  `core.hotkeyLegend` / `core.fmtHotkey` (macOS-canonical ⌃⌥⇧⌘ order) and injected as
  `__HOTKEY_LEGEND__`, so the displayed combos **can't drift** from what's actually bound.
- **📋 Fleet shift report (1.3)**: a **📋 Shift** tab in the audit overlay (and ☰ drawer) that
  summarizes **what the fleet did** over a window — **Since opened** / **Last 8h** / **Last
  24h** — sessions, prompts, approvals (allow/deny + who decided), auto-actions
  (respawn/continue/drain/routed), escalations/stalls, time blocked on you, and a per-project
  rollup, with a **Copy** button. Pure `core.fleetStandup` + `core.standupMarkdown` (one source
  for the `<pre>` body and the copied text). **Ops only — no "what shipped" changelog** (a
  prompt is an instruction, not an outcome; Shepherd has no git/CI ground truth).
- **♻️ Session lineage (1.6)**: the normally-invisible respawn/`/clear`/continue churn for a
  project (each mints a new session id) is now legible — a detail-panel one-liner ("3rd session
  today · 2 auto-respawns · 1 clear") since local midnight, plus a tile **♻️N** badge once the
  churn adds up. One ledger pass per tick via pure `core.lineageByProject` (cached on ledger
  change / day roll, like the 🔔 badge); `core.lineageSummary` formats it. Pure read — **nothing
  new is stored**, and it degrades to nothing when the ledger is off.

### Changed
- `core.filterLedger` gained a `projectKey` filter (a project's whole lineage spans the session
  ids a respawn/clear mints); `core.projectLineage` now delegates to `core.lineageByProject` so
  the per-tick map and any per-session read can't disagree.

### Tests
- **+47 core** (`nextAttention`, `fmtHotkey`/`hotkeyLegend`, `filterLedger` projectKey,
  `projectLineage`/`lineageByProject`/`lineageSummary`, `fleetStandup`/`standupMarkdown`) and
  **+13 ui** source-pins for the webview wiring (incl. a guard that the `__HOTKEY_LEGEND__`
  placeholder is always substituted — an unsubstituted one would take the panel script down).
  Suite **1260 core + 205 ui + bash**, all green.

## 2026-06-13 (later 2) — CLI accelerators (fd/rg) wired + folder-scan deadlock fix

The "better grep" was set up but looked unused. Audit (verified live): `rg` was already
installed and powering fleet search; `fd` was simply not installed (folder scan silently used
`find`); `jq` (the only hard dep) was fine. Three things came out of it:

### Fixed
- **Folder scan deadlocked over a large tree** (pre-existing; hit `find` too, not fd-specific).
  `FX.scanFolders` direct-exec'd the scanner via `hs.task`, which **stalls once the child's
  stdout exceeds the OS pipe buffer (~64KB)** — the task waits for exit while the child blocks
  on a full pipe nobody drains. Over `~/Programming` (1187 dirs ≈ 71KB) it hung forever, so the
  New-session **fuzzy folder type-ahead silently produced nothing**. Now the scan runs via
  `/bin/sh` with stdout **redirected to a temp file** (the task's own pipe stays empty → no
  deadlock; the login-shell path always worked for the same reason), read back on exit, with a
  **15s timeout backstop** so a wedged scan can never pin the index. New pure
  `core.folderScanShellCommand` (POSIX-quoted argv + redirect, unit-tested); verified live
  (`folder scan: fd … -> 1187 dir(s)`, was 0).

### Added
- **Runtime engine visibility** — the search/scan paths now log which engine actually ran:
  `[cc-search] engine=rg …` and `[cc-spawn] folder scan: fd …` (with an "install for speed" hint
  on the `grep`/`find` fallbacks). Previously neither logged anything, so rg "looked unused."
- **`make doctor`** (alias `tools`) + an install.sh **tooling-check** step: reports jq (required)
  + the rg/fd accelerators (optional), offers to `brew install` a missing one when interactive
  (prints the command otherwise), never hard-fails, and is skipped non-interactively (tests /
  `make setup` never block). README note on the optional accelerators.

### Tests
- Suite **1211 core + 192 ui + 167 bash**, all green. New: `folderScanShellCommand` quoting +
  redirect (incl. spaces and a single-quote injection guard); fscan-pins that the scan runs via
  `/bin/sh` + temp file + timeout and that the direct-exec path is gone; and 8 hermetic
  install.test.sh cases for the non-interactive tooling check.

## 2026-06-13 (later) — Review fixes + collapse the toolbar into a ☰ views drawer

Applied the leaderboard review of `80dddb8` (each claim verified against the code first;
the "loosen the js-pins to patterns" note was declined — the whole ui.test.lua uses exact
source tripwires by design, and the fragility is documented).

### Fixed
- **`context.autoCompactFraction` had no lower bound** — a tiny hand-tuned value (e.g. `0.01`)
  passed the `>0` guard, shrank the denominator to ~0, and pinned every tile to a false 100%
  b6. Clamped to a sane `[0.5, 1]` (output reserve is never half the window), falling back to
  the default otherwise. The `0.5` floor stays valid (the existing tighter-fraction test).

### Added
- **Toolbar collapse**: the five view icons (🔍 filter, 🔎 fleet-search, 📊 insights, 📜 audit,
  🔔 notifications) now live behind a single **☰** button that pops a labeled drawer (icon +
  name per row). The unseen-notification badge rides the ☰ button (and the drawer's
  Notifications row); the drawer closes on pick or outside-click. New / ☕ / ⚙ / theme stay put.
- **Comment cross-refs** between `core.contextBand` and the JS `barLevel` twin (each names the
  other + the guarding test), so the next edit jumps straight to the mirror.
- Tests: explicit `stepAutoContinue` cases for the `working`-doesn't-reset-the-budget anti-loop
  invariant (as a natural fire→working→re-error sequence) and the `nil` clock (elapsed 0, no
  fire); the `autoCompactFraction` floor cases; and a ui-pin that the ☰ drawer still wires all
  five views. Suite **1206 core + 187 ui + 167 bash**, all green.

### Security
- Noted (Settings help + README + example config) that `remoteControl.onSpawn` is **on by
  default** and that `--remote-control` lets anyone with your claude.ai account drive a local
  shell — an informed-choice note, no behavior change.

## 2026-06-13 — Context bar (% + match-editor + ramp), Auto-Continue, Auto-Remote-Control

A single batch: make the per-tile context bar legible and accurate, auto-recover sessions
frozen on an API error, and auto-enable Claude Code's Remote Control across the fleet.

### Added — context-fullness bar
- **The numeric `% lives ON the bar`** (right-aligned, shadowed for legibility over every
  color), the bar is taller (3px → 12px) to fit it, and the fill is still `width:N%`.
- **It tracks the editor, not the raw window.** `core.contextFractionFor` now divides by
  `window * context.autoCompactFraction` (default **0.92**), modeling the output reserve Claude
  Code holds back — so the tile matches the editor's "% until auto-compact" instead of reading
  ~8% low. The auto-compact threshold is **undocumented** (confirmed against the live transcript,
  which carries no context field, and the official docs, which don't expose the formula); the
  fraction is therefore an approximation, hand-tunable, and preserved across Settings saves
  (`SETTINGS_KEEP_SUBKEYS.context`). The observed-size tier self-heal still floors the denominator.
- **7-color ramp** (`core.contextBand`, mirrored in the panel `barLevel` twin): calm `<50`, a new
  color every 10% (50/60/70/80/90), and a distinct **critical** band for the last 5% (95–100,
  gently pulsing). Replaces the old 3-level bar (the fleet-footer usage bars keep their scheme).

### Added — Auto-Continue on a frozen API error (opt-in, off by default)
- A tile in the magenta `Error` state (e.g. ECONNRESET, no Stop hook) **auto-types `continue`**
  after `autoContinue.delaySeconds` (default 60) — the SAME serialized keystroke the manual
  Continue button uses. Capped at `autoContinue.maxAttempts` (default 3) **per launch folder**,
  with fires spaced ~delaySeconds apart; the budget resets only on a clean `done`/`idle`, never on
  the `working` the continue itself produces, so a persistently dead connection can't loop. Emits
  an `auto_continue` ledger event (surfaced in the 🔔 Alerts feed). `core.shouldAutoContinue` /
  `core.stepAutoContinue` (pure, unit-tested); ⚙ Settings toggle + delay/cap.

### Added — Auto-enable Claude Code Remote Control (on by default)
- **New spawns launch with `--remote-control`** (`remoteControl.onSpawn`) — the documented,
  keystroke-free way to register RC — but only for a **LOCAL native-Anthropic** session (RC needs
  claude.ai auth and rejects gateway/ssh providers; the flag is also dropped for ssh in spawnSpec).
- **Startup sweep** (`remoteControl.sweepOnStartup`): types `/rc` into already-running idle/done
  LOCAL sessions on Shepherd boot, so a computer restart re-arms RC across sessions started outside
  Shepherd. `core.remoteControlSweepTargets` picks safe targets (never mid-turn / mid-approval);
  the keystroke rides the serialized chokepoint; `/rc` is idempotent.
- ⚙ Settings section (kept **distinct** from the existing Kitty `kitty @` remote control, which is
  Shepherd-drives-the-window, not claude.ai-drives-the-session). NOTE: the "Enable Remote Control
  for all sessions" Claude Code setting has **no documented settings.json key**, so Shepherd can't
  set it — to auto-register RC for sessions you start yourself in a terminal, run `/config` and
  toggle it once (documented in the ⚙ help, the README, and cc-config.example.json).

### Deferred
- The **4c-E routing follow-ups** (task→session tags, auto-spawn on starvation, idle/remote
  routing targets) were intentionally **not** built — each needs a UX decision first, and shipping
  speculative automation behind dead flags wasn't worth it. Documented in todos.md for a later
  green-light. A **hardware-verification runbook** ([docs/hardware-verification.md]) now captures
  the Kitty-token + SSH-bridge checks for when the real boxes are available.

### Tests
- Suite **1193 core + 178 ui + 167 bash**, all green (was 1062 + 167 + 167). New core coverage:
  `contextBand` boundaries, the effective-limit fraction + `autoCompactFraction` clamp,
  `shouldAutoContinue`/`stepAutoContinue` (grace clock, per-folder cap, loop-guard), `spawnFlags`
  rc + `spawnSpec` ssh-drop, `remoteControlSweepTargets`. New UI source-pins: the `%`/band classes,
  and the auto-continue + RC-sweep dispatches routing through the serialized chokepoint.

## 2026-06-12 (later) — Review hardening: gate lost-decision fix + coverage

Applied the leaderboard reviews against `c023468`/`d4aebc6`/`0f31c42` (every
claim verified against the code first).

### Fixed
- **Approval gate could silently destroy a held sibling decision**: when a
  waiter claimed a not-ours answer and the panel wrote a *fresh* decision
  before the hardlink restore ran, the restore failed EEXIST (correctly
  protecting the fresh write) — but the unconditional `rm` then deleted the
  held answer, and that sibling timed out to the native prompt with no trace.
  The claim is now restored on success or **parked** under a unique
  `.claim.<pid>.parked` name on collision (loud stderr note; swept by
  `cc_remove` on SessionEnd) — a claimed-but-not-ours decision is never rm'd.
  The poll-loop comment is condensed to the four load-bearing invariants, with
  the long-form rationale moved to the top of tests/gate.test.sh next to the
  cases that pin each one.

### Added — tests & refactors
- gate.test.sh: **concurrent same-key case** documenting the known
  one-pending-block-per-session-key limitation (the panel can only answer the
  most-recent request; earlier waiters degrade to the native prompt). The
  review's "same-second bare-allow reject is unpinned" claim was outdated —
  case `ss1` already pins it.
- `core.runSequence(steps, schedule)`: the spawn keystroke ladder's scheduler
  moved to cc-core with the scheduler injected — unit-tested (cumulative
  offsets, per-beat pcall isolation, handles) — and it now **returns the timer
  handles**; spawnEditorWindow cancels a superseded ladder so rapid
  double-spawns can't interleave keystrokes into one window.
- handleAction's strict `== false` delivery contract defined once (`delivered`
  helper) and pinned by tests: paste/sendKeys returning false → nil + no
  ledger/re-base; returning nil → success (fakes stay on the success path).
  fx_recorder gained `_pasteResult`/`_sendKeysResult` knobs and a recording
  `log`.
- `core.staggerSlot` pinned (cold start, queued-behind-tail, stale-tail
  rebase, nil/garbage coercion).
- install.sh's timeout-migration jq hoisted into named defs
  (`patch_approve` / `migrate_timeout`) with the shape-preservation invariant
  documented inline, keyed to install.test.sh's "shape:" checks.
- make-icon.sh is now a pure "PNG → Resources/<CFBundleIconFile>.icns" step:
  the dead legacy-applet cleanup (Assets.car/IconName/Identifier — no-ops
  since the hand-rolled bundle) and its redundant `touch` removed;
  build-app.sh owns the closing codesign + touch.

## 2026-06-12 — Feature roadmap shipped: all 7 items + 4c-E project routing

The June 2026 scan's whole gap-analysis roadmap, in one pass. External-tool stance
throughout: detect → use → degrade gracefully (`rg`/`fd` are auto-detected accelerators;
`jq` stays the only hard dependency). Suite grew 795 → **1062 core** checks (+167 ui,
+167 bash), all green.

### Added — visibility (pure reads of data we already had)
- **Per-session gate decision log** in the detail panel: the last N gate decisions,
  grouped ("⛔ deny Bash ×4 (autoDeny: Bash(rm*)) · 2m ago") via `core.gateDecisionSummary`.
  Loads on tile selection and on the selected tile's status transitions — never on the
  1s tick. Config: `decisions.limit`/`decisions.hours`.
- **Notification history** (🔔 top-bar button + unseen badge): escalation and
  stuck-session alerts now write ledger events at fire time (`escalation`/`hung` — add
  them to `ledger.captureTypes` if you've customized it); together with `auto_respawn`
  and non-human `decision` events they feed a new **Alerts** tab in the audit overlay,
  with a "since you last looked" highlight (`hs.settings` last-seen mark). The badge
  recomputes only when the cached ledger snapshot actually changed.
- **Fleet-wide transcript/ledger search** (🔎): "which session touched auth.ts?" across
  every session's transcript JSONL (live and dead) + the ledger. ripgrep when installed,
  BSD-grep fallback — both built as `-o` context-wrapped literal matches so multi-KB
  JSONL lines never reach the panel. Async `hs.task` with terminate-on-new-query + a
  generation guard; hits select live tiles (with Jump) or open a dead session's audit
  timeline.

### Added — operator ergonomics
- **Settings UI for the dark config**: risk (enabled + thresholds; a hand-edited
  `risk.weights` now survives Settings saves via `SETTINGS_KEEP_SUBKEYS`), collision,
  drain, respawn (manual + auto incl. `staleSeconds`), and `insights.maxBlockSeconds`
  are all editable in ⚙. Pattern-syntax hints under the auto-allow/deny textareas.
- **Queue upgrades**: "Queue: N" opens an inline editor — reorder (▲▼) and remove (✕),
  every edit guarded by the clicked task text (`expect`) so the 1s autofeed race can
  never move/delete the wrong task, and every reply pushes the fresh list. Multi-line
  paste into Queue auto-splits into one task per line (`core.queueSplitLines`: CRLF,
  bullets, blanks — confirm first). Saved task templates ("Tpl ▾", `cc-templates.json`)
  insert into the input, never auto-send.
- **Spawn presets + fuzzy folder search** in the New Session modal: ▶ preset chips
  (one-click spawn of folder+editor+mode+provider, `cc-presets.json`), "Save as preset",
  per-project last-used recall, and type-ahead folder suggestions — the project roots
  (`spawn.searchRoots`, default ~/Programming) are scanned once per modal open (fd when
  installed: gitignore-aware; else find) and ranked by pure `core.fuzzyFilter`.

### Added — orchestration
- **4c-E project routing** (the orchestrator doc's last deferred piece): arm a project
  (detail-panel "route" toggle writes `routing:true` into its queue file) AND enable
  `queue.routing.enabled`, and queued tasks feed **whichever session of that project is
  free** — done-only in v1 (an idle session may be one you're typing into). Level-
  triggered single dispatcher (one feed per project per tick), `routePending` in-flight
  guard with timeout, delivery-gated pops, `by:"router"` ledger events, dry-run honored,
  optional starvation flag (`queue.routing.starveMinutes` → ⌛ + one ledger event).
  Every queue rebuild now carries the arm flag (`qkeep`) — a routed feed popping the
  queue can't disarm its own project.
- **SSH status bridge** (Phase 2): with `bridge.enabled` and an ssh provider, a per-host
  timer rsync-pulls the remote `~/.claude/cc-status/` into `~/.claude/cc-status-mirror/
  <host>/` and merges those sessions as **⇄ remote tiles** with `host:`-namespaced keys
  (projectKey namespaced too, so a same-path clone can't share queues/labels/budgets).
  Remote tiles are **headless-only**: Approve/Deny route back over ssh as nonce-bound,
  injection-guarded decision files (`core.decisionSshArgv`); keystroke actions are
  disabled (loud refusal, reduced right-click menu), and autofeed/watchdog/auto-respawn/
  collision all skip remote tiles while stale-approval escalation stays on. Staleness is
  widened by `bridge.staleSlackSeconds`; a stalled sync shows "bridge offline" distinctly.
  End-to-end verification needs a real remote box — checklist in todos.md.

### Changed
- `riskLedgerEvents()` generalized to `ledgerSnapshot()` (returns `events, changed`) and
  shared by risk scoring, the decision log, and the 🔔 badge — still one cached parse.
- `core.selectActionable` now takes remote tiles into account: bulk Approve reaches a
  waiting remote gate; bulk Stop/Nudge never target remote tiles. `core.actionIsHeadless`
  returns true for remote tiles (they never focus a local window).
- `core.sshDest` extracted as the single user@host formatter (sshWrap/spawnSpec/bridge).

## 2026-06-11 — Three-round full-project scan: 46 verified bugs fixed

Three rounds of flow-by-flow multi-agent auditing (8 finders per round, every finding
adversarially verified against the code before being fixed, a regression test per fix,
`make test` gating each round). Majors went 13 → 3 → 1 → 0. Commit `d46c215` has the
full per-bug detail; highlights:

### Fixed — approval gate & decision IPC
- **Decisions are now request-bound.** The gate publishes a per-request `pending.nonce`;
  the panel echoes it in the decision file (written atomically, tmp+rename); the gate
  consumes only a matching nonce via an atomic PID-owned claim and restores non-matching
  answers (no-clobber hardlink). Closes a concurrent-request decision steal AND a
  same-second leftover that could silently allow the wrong tool call.
- **The gate actually gets its 2 minutes.** Claude Code's 60s default hook timeout was
  killing `cc-approve.sh` mid-poll; the shipped registration now carries `timeout: 130`
  and `install.sh` migrates existing installs (idempotently, shape-preserving jq).
- NotebookEdit-style tools (no command/file_path) got digest signatures — one
  approveRepeats approval no longer blanket-approves the whole tool. SessionEnd now also
  cleans approveRepeats memos, autopilot expiries, and stray claim files.

### Fixed — autonomy loops
- **Auto-respawn can no longer duplicate live sessions.** It fires only on a `working`
  status file frozen past `respawn.auto.staleSeconds` (default 600s — above the longest
  tool call; display staleness is 90s and was the old, wrong trigger), never on pending
  approvals (escalation owns those), and its per-folder budget resets only after
  sustained health. Ghost-prune now needs positive terminal-identity evidence.
- **Queue feeds are delivery-safe.** No feed on the first refresh after a reload (nil
  prev is not a transition), never to a stale tile, the pop persists only when the paste
  actually delivered (`task_feed_skipped` otherwise), and queues are keyed by projectKey
  so respawn//clear can't strand them.

### Fixed — keystroke delivery
- **No more typing into the wrong window.** Window targeting threads cwd+editor through
  every injection path; an unmatched window means skip+log, not fire-at-frontmost.
  Cursor no longer falls through to VS Code; Terminal.app sessions are targetable.
- **One dispatch chokepoint.** All window-keystroke sends serialize through
  `dispatchSerialized` (shared stagger tail): bulk actions, drain-close, auto-feed,
  hotkeys, Stream Deck — chains can't interleave. Kitty answer/mode keys go in a single
  ordered `kitty @ send-key`. Callers gate their side effects (mode patch, ledger,
  alerts) on the delivery status.

### Fixed — ledger, spawn & settings
- Audit purge honors the exact confirmed filter (was deleting a superset); redact
  refuses the hot day-file; size-cap GC spares today; export bypasses the 2000-event
  cap; risk scoring caches ledger reads. Settings Save merges provider cards (was
  regenerating ids and stripping `ssh`/`contextLimit`); kind-switch clears gateway
  fields; explicit "(none — bare claude)" is honored. Kitty spawns use `zsh -lic` so
  `~/.zshrc`-exported gateway secrets resolve. Heartbeat writes no longer self-trigger
  the pathwatcher refresh loop; malformed `cc-config.json` warns loudly instead of
  silently disabling features.

### Tests
- **795 core + 167 ui + 167 bash = 1,129 checks** (from ~895), all green. Every fix
  carries a regression test; gate tests now exercise the nonce protocol end-to-end.

## 2026-06-11 — Frozen-on-API-error state + Continue button

### Added
- **"Error" session state.** When a turn aborts on an API error (e.g. `Unable to connect to
  API (ECONNRESET)`) WITHOUT firing a Stop hook, the session sits frozen in "working" — the
  dashboard now detects this (the latest transcript line is a `system`/`api_error` entry with
  no recovery after it) and shows a distinct **magenta "Error"** tile: pulsing, sorted up near
  approvals, with the error message in the meta. The detail **Approve button becomes Continue**
  — one click types `continue` + Enter to resume the aborted turn. Pure `core.transcriptError`
  + a `continue` action (`handleAction`); auto-respawn is suppressed for errored tiles so you
  resume the SAME session rather than relaunching it. Detection is client-side, no Claude Code
  or hook changes: the error IS recorded in the local transcript, so the tail read each refresh
  already does is enough.

### Fixed
- **`make deploy` reloads cleanly.** `hs -c "hs.reload()"` tore down the IPC message port
  mid-command, so the CLI exited non-zero and deploy printed a false "'hs' CLI not available"
  even though the reload worked. The reload is now scheduled 0.4s out (`hs.timer.doAfter`) so
  the command disconnects first — deploys auto-reload and report success accurately.
- **Approval hooks run the status update FIRST.** A session sitting at a live permission prompt
  could show "Working" instead of "Needs you" when `cc-status.sh` (the status write) ran *after*
  a slower popup / desktop-notification / network-push command in the PermissionRequest /
  Notification hooks. The shipped template already orders `cc-status.sh` first; added install
  assertions that lock it in so the order can't regress.

### Tests
- **659 core + 104 ui + 132 bash**, all green. `transcriptError` coverage (stuck vs recovered
  vs clean vs garbled, plus a check against a real ECONNRESET line), the `continue` action, and
  error sort priority. Round-4 leaderboard review of the prior commit folded in: a **positive
  control** in escaping.test.sh (plants a known raw `'+it.group+'` sink and asserts the grep
  FIRES, so the absence-assertion can't silently rot into a no-op), a `\bg\b` anchor fix, a
  `TODO(headless-js)`, and a `pts`-provenance note in make-icon.sh. The review's "derive the
  field list" idea was deliberately NOT applied -- it false-positives on numeric fields like
  `it.queue` that are concatenated raw-but-safe into the meta string.


## 2026-06-10 — Dock UX fixes + round-3 review

### Fixed
- **Right-click "Reload" blanked the panel.** On macOS 26, WebKit's native context menu (a
  dark "↻ Reload" pill) popped wherever no tile handler caught the right-click — e.g. the
  header. Reloading the webview loads an empty URL (the HTML is injected once via `wv:html`),
  so the panel went white and the app was dead. A global `contextmenu` suppressor in the
  panel JS kills the native menu everywhere; tiles keep their own menu and ⌘V still pastes.
- **Dock icon never lit its running indicator.** The Shepherd.app launcher quit the instant
  it toggled the panel, so macOS never showed the running dot. An `on idle` handler makes
  `osacompile` produce a stay-open applet that keeps running (dot lit) until you quit it.

### Changed
- **App/Dock icon is now a black German shepherd** (`docs/assets/shepherd.png`).
  `make-icon.sh` prefers that committed image and otherwise draws a black GSD-head silhouette
  (was the 🐑 glyph). The menubar icon stays 🐑 (the flock the shepherd watches).

### Tests
- Round-3 leaderboard review of the prior commit folded in: a one-line rationale for the
  `nowEsc` carry-forward accumulator (why a local, not a mutation of the read-only `pv`
  snapshot), and a **deny-list** assertion in `escaping.test.sh` that fails if ANY user field
  is concatenated into panel HTML without `esc()` — the prior allow-list only caught the three
  KNOWN sinks. Confirmed no deleted-table (`prevStatus`/`prevStale`/`escalated`) references
  linger. **648 core + 104 ui + 129 bash**, all green.


## 2026-06-10 — Round-2 review hardening

A second pass over the bug-sweep commits, driven by leaderboard review. Each suggestion was
verified against the code before applying — one flagged "XSS vulnerability" was already
mitigated, and one proposed test was too weak to catch its own regression; both were
corrected rather than taken at face value.

### Fixed
- **`applyGroups` / `applyLabelsByCwd` cwd-fallback (latent).** The `projectKey`-then-`cwd`
  lookup short-circuited a missing projectKey entry and fell through to the live `cwd`, so a
  session *with* a projectKey but no group/label could inherit a stale legacy cwd-keyed entry
  — re-introducing the cd-drift sensitivity projectKey exists to prevent. The cwd fallback is
  now gated on the absence of a projectKey (genuinely keyless legacy sessions still resolve).
  Both mirror functions fixed, each with a regression test.

### Changed
- **Per-tile refresh snapshot consolidated.** Three parallel module tables —
  `prevStatus` / `prevStale` / `escalated`, all keyed by tile key and touched on the same
  refresh transition — collapsed into one `prev[key] = { status, stale, escalated }` row
  (mirroring the earlier watchdog consolidation), so one delete clears the whole per-tile
  snapshot and the fields can't desync. `respawnAttempts` stays standalone (projectKey-keyed
  per-folder budget). `escalated` now GCs with the row, so a vanished-then-returning stuck
  approval re-nags once.
- **Trimmed four restated header comments** (`filterTiles` / `applyGroups` / `BULK_RULES` /
  `bucketEvents`) to the non-obvious "why", keeping the cross-file "stays in sync with the
  panel JS" warnings.

### Tests
- **648 core + 104 ui + 128 bash** checks, all green. New regression coverage: blocked-
  sparkline per-bucket placement (a wait that crosses an hour boundary) and cross-session
  mis-pairing (a never-resolving dangling request); an `applyGroups` case for the cwd-fallback
  bug; a new `sessionRisk.rawScore` field so the F-002 boundary asserts the raw `(33.5, 34)`
  window directly instead of only the rounded score; and a new **XSS escaping tripwire**
  ([tests/escaping.test.sh](tests/escaping.test.sh)) that fails if a user-text sink drops its
  `esc()` wrapper or `esc()` stops entity-encoding. Each new regression test was confirmed to
  fail against the reverted fix. Adds [context.md](context.md) (architecture/workflow
  orientation for new sessions).


## 2026-06-10 — Fleet-scale console + adversarial bug sweep

### Added
- **Tile search (🔍).** A magnifying-glass header button reveals a filter bar that
  scopes the live grid by free-text, token-AND over each session's display label, name,
  cwd, projectKey, status, and group. Empty query shows all. Pure `core.filterTiles`,
  mirrored in the panel JS so typing stays instant (the same untested-mirror idiom as
  `fmtDur`/`barLevel`).
- **Session groups.** Right-click → **Set group…** tags a session into a named cohort
  (e.g. "backend", "refactor"), keyed by the stable projectKey like relabels so it
  survives close/reopen and a new session in the same folder inherits it. Persisted to
  `~/.claude/cc-groups.json`. A filter-chip row appears only when groups exist; clicking
  a chip scopes the grid (composing with search). Pure `core.applyGroups`/`groupNames`/
  `setGroup`.
- **Bulk fleet actions.** A "Fleet" bar acts on the **visible** (post search/group) set
  at once — approve every waiting session, stop every working one (confirm), or broadcast
  a nudge (prompt). Counts shown live; buttons appear only when relevant. Targets are
  re-derived server-side from the keys the panel shows (WYSIWYG). Pure `core.selectActionable`
  driven by a single-source `core.BULK_RULES` injected into the panel so the count can't
  drift from what Lua acts on. nudge excludes `approval` (it submits — would corrupt a y/n).
- **Per-session timeline (📜).** A detail-panel button opens the audit overlay scoped to
  the selected session's chronological history (timeline view), reusing the overlay +
  `filterLedger`/`renderNarrative`. Pure `core.sessionTimeline`. Needs the ledger enabled.
- **Auto-respawn (opt-in, bounded).** When `respawn.auto.enabled` is on, a session that
  wasn't intentionally closed/drained and goes stale (crash, kill, lost terminal) is
  relaunched from its cwd once per stale edge, capped by `maxRetries` **per launch
  folder**; the budget resets when a session there runs healthy again (the ~90s stale
  latency is the backoff). Pure `core.shouldAutoRespawn` + `core.stepAutoRespawn` (the
  per-folder bookkeeping, charged only on a real relaunch). Off by default.
- **Insights sparklines.** The 📊 overlay gains a "Trends — last 24h (hourly)" section
  with four inline-SVG trend lines: time blocked on you, fleet activity (prompts +
  tool-requests), active sessions, and denial rate. Pure `core.bucketEvents` (a per-metric
  handler table); the blocked metric pairs request→decision **per session** and uses a
  maxBlock window lookback. Ledger-gated.
- **Stuck-session watchdog.** When `escalation.hung.enabled` is on, a session that stays
  `working` with no transcript growth past `minutes` is flagged (⏳ + a purple ring) and
  nags once per stall via the existing escalation sound/push prefs — complementing the
  approval-wait escalation. Pure `core.isHung`/`trackProgress`/`applyProgress`/
  `watchdogShouldReset` (re-armed on progress so it nags once **per stall**, not per
  stint); growth tracked via a cheap `FX.fileSize` seek. Off by default.

### Fixed
Most of these came from an adversarial multi-agent bug sweep (per-flow finders →
adversarial verifiers that re-ran each repro), the rest from leaderboard review of the
feature commits:
- **sessionRisk crash on string thresholds (major).** A quoted-number `risk.thresholds`
  from config hit a Lua number↔string compare and threw inside the 1s refresh loop,
  freezing the whole panel. Thresholds are now coerced via `tonumber` like the weights;
  the risk band is also derived from the **rounded** score so the number and its color
  always agree.
- **Stale `pending.ask` leak.** A new pending without an `ask` (a Write PermissionRequest
  after an AskUserQuestion) inherited the old `pending.ask` via jq's recursive merge,
  leaking dead option buttons onto an unrelated approval tile. cc-status.sh now clears the
  old pending before the merge (a replacement is authoritative).
- **`staleDuplicateKeys` cross-prune.** /clear-ghost detection grouped by the basename
  `name`, so two sessions in different folders sharing a basename cross-pruned — silently
  swallowing the dead one's auto-respawn. Now keyed by the stable projectKey (cwd fallback).
- **`mergeHooks` over-broad match.** A bare `cc-` substring made any user hook containing
  "cc-" (e.g. their own `cc-notify.sh`) suppress wiring Shepherd's hooks for that event.
  Now matches the exact `core.OUR_HOOK_SCRIPTS` basenames; `install.sh`'s jq mirrors it.
- **Watchdog re-alert lost after a resume.** "Nag once per stall" had degraded to "once
  per working stint" — `applyProgress` now clears the alert flag on progress (re-arm) and
  preserves it on a held tick.
- **Blocked sparkline session-blindness.** It tracked one pending request across the
  fleet-wide stream, so concurrent sessions mis-paired and under-reported blocked time
  (disagreeing with the per-session headline). Now keyed per session_id.

### Tests
- Suite grew from ~475 to **641 core + 103 ui + bash** checks, all green. Every new pure
  function and every bug fix landed with regression tests (including a two-session
  blocked-pairing case, an install.sh jq-mirror case, and a watchdog stall→resume→stall
  re-alert replay).

## 2026-06-10

### Added
- **Fleet insights view.** A new **📊** toolbar button opens a read-only overlay that
  aggregates the audit ledger into fleet stats — turns per session, approval/denial
  rates, decision provenance (autoDeny/autoAllow/autopilot/approveRepeats/human/
  timeout), most-active sessions, and the total time the fleet spent **blocked on you**.
  Pure `core.fleetStats` / `core.fmtDuration` / `core.blockedSeconds`; zero model cost.
  Always available like the audit view (shows zeros until the ledger is enabled).
- **Same-directory collision warning.** When 2+ **active** sessions (working/approval)
  share a working dir, their tiles get an amber ring + "⚠ shared dir" so two agents
  don't silently clobber each other's edits. `collision.useGitRoot` groups by repo root
  (one cached `git rev-parse` per dir). Detection only — it can't lock another process's
  writes. Pure `core.collisions`; cached `FX.gitRoot`. Off by default (`collision.enabled`).
- **Per-session tool gating (least-privilege).** The detail panel's **Gate** dropdown
  (Default / All / None / Custom) overrides the fleet `gate.tools` for one session,
  stored in `~/.claude/cc-gate-tools/<key>`; `cc-approve.sh` consults it on the hot path.
  Lets a risky experiment lock everything down while a trusted session runs free. Pure
  `core.resolveGateTools`. No override → identical to before.
- **Empirical per-session risk score.** An indicator (not a gate) computed from a
  session's ledger history — deny rate, auto-deny hits, timeout-fallbacks, slow
  approvals, tool volume — surfaced as a med/high ⚠/▲ tile badge (low shows nothing).
  No quarantine, no enforcement. Pure `core.sessionRisk`. Off by default (`risk.enabled`);
  `risk.thresholds`/`risk.weights` tunable in config.
- **Graceful drain + one-click respawn.** Right-click **Drain (finish turn, then close)**
  waits for the in-flight turn to finish before closing (closes now if already idle/done;
  wins over auto-feed). **Respawn from cwd** relaunches a dead/stale session from its last
  cwd + matched provider + editor. Pure `core.shouldDrainClose` / `core.respawnSpec` /
  `core.providerByModel`; reuses `FX.spawnSession`. Both off by default
  (`drain.enabled` / `respawn.enabled`).
- **Launch on startup.** ⚙ Settings → **General → "Launch Shepherd on startup"** toggles
  Hammerspoon's real *Open at Login* item (`hs.autoLaunch`). **On by default** the first
  run (one-time, gated by an `hs.settings` flag) so Shepherd returns after a restart.
- **`make dock`.** Pins the existing `Shepherd.app` launcher to the Dock idempotently
  (`app/add-to-dock.sh`; the Dock briefly restarts, reversible by dragging the icon off).

### Changed
- **Settings Save now merges** the managed keys onto the existing `cc-config.json`
  instead of overwriting the whole file, so hand-edited top-level blocks (the new
  risk/collision/drain/respawn/insights blocks, `spawn.kittyBin`, …) survive a Save.

### Fixed
- **Gate-override fails safe.** An empty/half-written `cc-gate-tools/<key>` file was
  lumped with the `-`/`none` sentinels and gated **nothing**; now an empty file falls
  back to the fleet default (only `-`/`none` mean "gate nothing"), matching
  `core.resolveGateTools`. A blank or partial write can no longer silently disable the gate.
- **Accurate "time blocked on you" / risk.** `lastReqTs` was only cleared on a human
  decision, so an auto-allow/deny between a request and a later human decision
  mis-attributed the gap (inflating `approvalBlockedSeconds` / `staleApprovals`). Any
  decision now resolves the pending request; only human/timeout decisions credit the wait.

### Tests
- **~683** side-effect-free checks. New pure coverage for `fleetStats` / `blockedSeconds`
  (incl. the maxBlock-cap drop and auto-decision-clears-pending cases), `sessionRisk`,
  `collisions`, `resolveGateTools` (sentinel + empty-file precedence), `shouldDrainClose`,
  `respawnSpec` / `providerByModel`; new gate cases for per-session overrides (the
  empty-file-still-gates case, polling instead of fixed sleeps).

## 2026-06-09

### Added
- **Audit / event ledger.** Opt-in append-only JSONL record of fleet activity at
  `~/.claude/cc-ledger/YYYY-MM-DD.jsonl` (one event per line), written by the hooks +
  panel: session start/end, prompts, tool requests, gate decisions (with provenance),
  mode/model/effort changes, nudges, clears, compacts, spawns, relabels. **Off by
  default** (`ledger.enabled`), with retention (`retentionDays`, `maxTotalMB`) GC'd ~hourly.
  A **📜 Audit** overlay (Rows + Timeline tabs) filters by session/type/date and supports
  per-row redact, export, and purge. A **Review activity** button sends a slice to the
  selected session as a read-only governance prompt. Pure `core.parseLedger` /
  `filterLedger` / `renderNarrative` / `narrateEvent` / `auditReviewPrompt`.

### Added
- **Providers / multi-model spawn.** A new **Providers** tab in ⚙ Settings defines named
  profiles that launch `claude` against a chosen model: **Claude** tiers (sets
  `ANTHROPIC_MODEL`) or a **Gateway** (sets `ANTHROPIC_BASE_URL` for a LiteLLM-style proxy →
  Gemini/OpenAI, or a local/remote REST server). Pick a provider in the **New session** modal
  or set a **Default provider** (`spawn.provider`); switch a running session's model live from a
  detail-panel **Model** dropdown (`/model`). **No API keys are stored** — a profile names an env
  var (`authTokenEnv`) the spawned login shell expands as `$VAR`. `cc-status.sh` captures
  `ANTHROPIC_MODEL`/`ANTHROPIC_BASE_URL` so tiles show the live backend.
- **SSH remote harness (spawn).** A profile with `ssh:{host,user}` launches
  `ssh -t <dest> '<inner>'` in a local terminal (`core.sshWrap`), so keystroke effects still
  target the local window and `$VAR` secrets expand on the remote. (The status bridge to surface
  remote sessions as tiles is tracked in `todos.md`.)
- **Token-usage bars (local, zero model tokens).** Read from Claude Code's local transcript JSONL.
  Per-tile **context-fullness bar** (model-aware window: Opus 4.x / Sonnet 4.6 = 1M, else 200k,
  with a per-provider `contextLimit` override and a self-healing tier guard). A **fleet-total
  footer** (excludes cache reads) with per-model breakdown in the detail panel, recomputed every
  60s (incremental reads) + an **Update now** button.
- **Official plan-usage window.** The footer's **Session (5h)** / **Weekly** / **Sonnet** %
  comes from Anthropic's `GET /api/oauth/usage` (matches `claude.ai/settings/usage`), using the
  local Claude Code OAuth token. A metadata call — **no model tokens** — polled ≤ every 180s,
  token never logged; falls back to a labeled local approximation if unavailable.
- **Clear / Compact in the tile right-click menu.** Both added next to Relabel / Close, each with
  a native confirm-submenu, reusing the detail-panel effect (`/clear` / `/compact`).
- **Improve button (review-first).** A detail-panel **Improve** button pulls this repo's
  un-applied improvement cards from the AI Monsters leaderboard (`POST /api/grade/claim-cards`)
  and, instead of applying them wholesale like `/improve`, injects a **review** prompt into the
  session (assess and suggest where applicable, propose a plan — no blind edits). Toasts "No
  improvements found" when the latest push's cards are already claimed. Reads `LB_URL`/
  `GRADE_PREVIEW_TOKEN` from the shell via an interactive zsh (Hammerspoon doesn't inherit the
  env; the token is never persisted). Pure `core.repoFromRemote` / `core.improvePrompt` helpers.
- **Jump in the tile right-click menu.** Focus a session's window from the context menu
  (double-click isn't always reliable).

### Fixed
- **Relabels now stick.** Labels were keyed by the session's live `cwd`, which drifts as the
  agent `cd`s around, so the override silently fell off (it would "relabel itself" back). Now
  keyed by a **stable project identity** derived from `transcript_path` (the launch folder),
  with a legacy-`cwd` fallback — a relabel survives directory changes, reloads, and new sessions
  in the same folder. (`core.projectKey`; `applyLabelsByCwd` resolves projectKey then cwd.)
- **Reliable keystroke injection** (nudge / clear / compact / feed / effort / model / answer /
  spawn). Nested `hs.timer.doAfter` chains used anonymous timers that could be garbage-collected
  before firing, silently aborting the sequence mid-way — the chronic "flaky nudge" and the dead
  right-click `/clear` `/compact`. A new `after()` wrapper holds a strong reference to every
  pending timer until it fires. Chat-input focus is also made deterministic (focus the editor
  group, then ⌘Esc, so the toggle always lands on *focused*) and slash commands get a second
  Return past the autocomplete popup.

### Changed
- **Reset countdown shows days/hours/min.** The usage footer renders reset times as `6d 16h 0m`
  instead of `160h 0m` (days only appear past 24h; short windows still read `1h 0m` / `45m`).

### Tests
- ~320 → **~517** side-effect-free checks. New pure-logic coverage for provider env-injection
  (`providerEnv`/`envPrefix`/`spawnSpec` with no real keys), `sshWrap`, and the usage helpers
  (`parseUsageLine`/`sumUsage`/`usageInWindow`/`contextFractionFor`/`isoToEpoch`) — no real keys,
  spawns, or network. The no-provider spawn output is asserted byte-identical to before.
- Added `repoFromRemote` (ssh/https → `owner/repo`), `improvePrompt` (review framing + each card,
  never wholesale), and `projectKey`-keyed relabel tests (projectKey beats a drifted `cwd`).

## 2026-06-04

### Added
- **Persistent relabels.** Tile relabels now survive a reload, a new instance, and
  close/reopen — keyed by **project path** in `~/.claude/cc-labels.json` (was
  in-memory/ephemeral). Relabel to blank or the folder name to clear.
- **Caffeinate toggle.** A **☕ keep-awake** button in the header runs
  `pmset -a disablesleep 1/0` (holds with the lid closed) via a per-toggle admin
  prompt; reads true state with `pmset -g` and reflects it.
- **In-panel "New session" modal** (replaces the two native prompts): folder browser
  (drill in / breadcrumb / "use this folder"), **recent directories**
  (`~/.claude/cc-recent-dirs.json`), **new-project** creation, an editor picker, and
  a permission-mode picker.
- **Editor-aware spawn.** + New opens in Terminal / Kitty / VS Code / Cursor per the
  picker (default `spawn.editor`). Gated by `spawn.live` (default off = dry-run);
  Kitty/Terminal spawn reliably, VS Code/Cursor are best-effort.
- **Shepherd.app Dock launcher.** `make app` / `make setup` builds
  `~/Applications/Shepherd.app` (sheep icon); clicking toggles the panel via the
  `hammerspoon://` URL scheme.
- **Headless approvals.** One-click ⚙ Settings toggle: arms the gate + turns off all
  auto-policies, so Approve/Deny go through the panel headlessly while Claude stays
  fully gated. **Editable gated-tools** list (`gate.tools`) and per-control
  explanations in Settings.
- **Kitty effect routing (Part A).** Per-session effects (focus / approve / deny /
  nudge / close / answer / mode-switch) run headlessly via `kitty @` for Kitty
  sessions — no window focus. Kitty remote control is auto-enabled in `kitty.conf`
  (backed up first) when Kitty is in use; spawned Kitty windows get it via flags.
- **Permission-mode dropdown (Part C).** Switch Default / Accept edits / Plan live via
  Shift+Tab from the detail panel (reliable on Kitty, best-effort in VS Code).
- **Installer (Part E).** `make setup` / `install.sh` — idempotent: copies scripts +
  logic, merges hooks into `settings.json` (backup first, preserving your hooks),
  ensures the `init.lua` dofile, and builds Shepherd.app.

### Changed
- **Editor-window pop split** into `focus.popOnComplete` / `focus.popOnApproval`
  (was a single `focus.popEditor`, still honored as a fallback). `cc-popup.sh` is now
  event-aware and **editor-aware** (routes to the detected editor; leaves Kitty/terminal
  alone instead of hardcoding VS Code).
- `cc_detect_editor` / `cc_editor_app` moved to `cc-lib.sh` (shared by `cc-status.sh`
  + `cc-popup.sh`). Window focus matching (`focusCandidates` / `titleFolderMatch`)
  extracted into `cc-core.lua` and unit-tested.
- `jsString` moved into `cc-core.lua` (escaping now unit-tested).

### Fixed
- **`parseDataUrl`** tolerates extra params (e.g. `data:image/svg+xml;charset=utf-8;base64,`).
- **Multi-select AskUserQuestion** is guarded — Shepherd jumps you to it instead of
  mis-driving the single-select picker keys.

### Tests
- ~188 → **~320** side-effect-free checks, including the config-driven gated-tool
  list and the installer (`tests/install.test.sh`).
