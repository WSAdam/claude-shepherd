# Flows — Claude Shepherd

End-to-end journeys across several stories, each naming the stories it crosses, in order. A
journey is proven by walking it on the real panel with real sessions: Shepherd's whole point is
the live Mac, so most of these walks are live runs. Written 2026-12-11, when the plan was adopted.

## F-01 A blocked session is approved from the card

Stories: US-003, US-088, US-075, US-220

1. With Headless approvals on, a session reaches a gated tool call (a shell command, say).
2. Its card pulses red and reads Needs you; the panel and the 🐑 count show it.
3. Select the card: the Wants line and Approve / Deny lead the detail panel.
4. Click Approve.

Expect: the session carries on and its card reads Working within a couple of seconds. No key is
typed into its window, so it works in a VS Code window shared with other sessions.

## F-02 A question is answered from the card

Stories: US-003, US-202

1. A session asks a question with AskUserQuestion.
2. Its card reads Needs you, with the question and its options as buttons.
3. Click an option (or type an Other answer).

Expect: the session receives the answer and continues; nothing was picked in the tab.

## F-03 A unit goes from its worktree to merged

Stories: US-028, US-029, US-042, US-044, US-030, US-041, US-032

1. A worktree session finishes its unit and asks to merge (`cc-merge.sh request`).
2. Its card shows the ready-to-merge review; Shepherd runs the project's test gate and the
   merge checker itself.
3. Click Merge.
4. The unit rebases, the gate runs again, main fast-forwards, and the post-merge gate runs on main.

Expect: main carries the branch, the worktree and its branch are gone, and a tab Shepherd opened
for the unit has closed. Merges in one repo ran in the order they were clicked.

## F-04 A batch runs on one approval

Stories: US-035, US-050, US-036, US-211, US-048, US-032

1. A driving session proposes a batch; its card shows the units, their briefs and anything risky
   the pre-flight scan found.
2. Approve it, choosing whether its merges may go through without a click.
3. Each unit's tab opens in the repo's window, which stays where it is.
4. The units work and ask to merge; on the grant each goes through on Shepherd's own gate pass.

Expect: every unit ends merged or blocked, each merged unit's tab closes, and the driver stops
the batch and summarises it.

## F-05 Work is verified in My List and the plan moves

Stories: US-186, US-181, US-182, US-187, US-191

1. A session ticks a story's check in `TODO.md` (`[x]`, or `[~]` when only a live run proves it).
2. The check shows in that project's My List under To verify.
3. Look at the work and check the item off.

Expect: the story's stage on the Plan tab and the card chip goes from To verify to Verified once
every one of its checks carries your own checkmark; a Run selected mark never does that.

## F-06 A new project starts and is scoped

Stories: US-215, US-216, US-185

1. New → Start new project: pick Where, the Name, the GitHub owner, then Start with Scope it first.
2. Shepherd makes the folder, its first commit and the GitHub repo, and opens a session there.
3. The session receives `/pm init` once it has started, and runs the interview.

Expect: the folder and the repo exist, the session's first prompt is the `/pm init` line, and
after the interview the project's Plan tab lists its stories.

## F-07 A unit fixes what I flagged

Stories: US-031, US-209, US-208

1. On a unit's merge review, click two lines of its diff and write a note on each; mark some
   files seen.
2. Click Not yet with a short note.
3. The unit receives one prompt with the note and both line notes, runs `/clear`, fixes them and
   asks to merge again.

Expect: the new review leads with only what changed since the Not yet, the seen marks are still
on the files that didn't change, and the line notes that were sent are not sent again.
