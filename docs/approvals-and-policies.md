# Approvals and policies

[← README](../README.md) · [Configuration](configuration.md) · [Merging and batches](merging-and-batches.md)

How a session's requests reach you, what can answer them without you, and what never does.

## The safety model

- **The gate is opt-in.** Shepherd's approval gate ([cc-approve.sh](../cc-approve.sh)) is a
  Claude Code `PreToolUse` hook. It does nothing until it is armed (⚙ Settings → Approvals →
  **Headless approvals**, or `touch ~/.claude/cc-gate.enabled`). The one exception is the
  [always-ask commands](#always-ask-commands) (`git push`, `rm -rf`, history rewrites, publish):
  those are held for your click whether the gate is armed or not.
- **It only holds the tools in `gate.tools`** (default `Bash Write Edit MultiEdit NotebookEdit`).
  Every other tool goes through Claude Code's own permission flow, untouched. Policies apply only to
  gated tools too: an `autoDeny` rule for `WebFetch` fires only if `WebFetch` is in `gate.tools`.
- **What can approve a gated tool without you**, and only while the gate is armed:
  - an `autoAllow` pattern: the fleet `policies.patterns` when enabled,
  - `policies.approveRepeats`: the exact same request was approved by you before in this session.

  `autoDeny` is checked first and always wins. All of these are **off by default**, and none of
  them can approve an [always-ask command](#always-ask-commands).
  **Headless approvals** turns off approve-repeats and the fleet patterns. Policies apply whether
  or not the panel is open. (Named policy bundles and Autopilot were removed on 2026-11-19; a
  `~/.claude/cc-policy/` or `cc-autopilot/` file an older Shepherd left is never read.)
- **When the gate can't answer**, it steps aside and returns no decision: the gate is off, the tool
  isn't gated, Shepherd wasn't running when the request came in (its heartbeat was older than 5
  seconds; a hidden panel still counts as running), or you didn't answer within 120 seconds.
  **Claude Code's own permission mode then decides.** In the default mode that is the usual prompt
  in the tab. In Accept edits, Auto or Bypass permissions mode, or for a tool your Claude Code
  settings already allow, there may be no prompt at all and the tool runs. The gate never approves
  on a timeout. An always-ask command doesn't step aside like that: it answers **ask**, so Claude
  Code's own prompt shows whatever its mode.
- **Your Merge click approves the merge itself.** Once you press **Merge** (or a batch grant merges
  on your behalf), the hook answers **allow** for that unit's own `git merge --ff-only <its branch>`
  into main, gate armed or not, so Claude Code's auto mode doesn't refuse it. It allows nothing else
  ([details](merging-and-batches.md#your-merge-click-carries-the-merge)).
- **A session stays in its own worktree.** With the [worktree fence](#worktree-fence) on, a session
  can't edit files in another worktree of its repo or run git that changes one, gate armed or not.
- **Questions are yours.** A question a session asks with AskUserQuestion is answered only by you,
  from the card or in the tab. Approve / Deny and Approve all skip it.
- **Merges are yours.** A unit merges only when you press **Merge**, or on a batch's grant you gave.
  On a grant it merges only for that unit's own session and branch, after Shepherd's own git check,
  with its merge gate's pass on record for that commit (a repo with no gate waits for your click),
  the checker's pass when `verify.onMerge` is on, and nothing [grant grading](merging-and-batches.md#grant-grading-a-risky-merge-waits-for-your-click)
  holds back: a risky change waits for your **Merge** too.
- **Answers are bound to their request.** Gate decisions, merge answers and question answers are
  files bound to a one-time nonce, so a leftover or concurrent answer can never answer a different
  request.

## Headless approvals (the gate)

Want to approve or deny from the panel with **no window switch** and still keep Claude fully gated?
Flip **Headless approvals** in ⚙ Settings → Approvals. One click arms the gate and turns off
approve-repeats and the fleet patterns. A request for a *gated* tool then turns the tile red, and Approve / Deny answer
it through a decision file: **no window focus, no keystrokes**. Claude can't run a gated tool until
you decide, or until the gate steps aside (above). This works for terminal *and* VS Code sessions.
(By hand: `touch ~/.claude/cc-gate.enabled` to arm, `rm` it to disarm.)

It is built to be safe:

- **It never waits for nobody.** The gate only starts waiting if Shepherd is running (Hammerspoon
  up and the panel heartbeat fresh; a hidden panel still counts). If Shepherd isn't running, the
  request goes straight to Claude Code's own permission flow. If Shepherd quits mid-wait, the gate
  steps aside when the timeout ends.
- **It times out gracefully.** If you don't answer within `CC_GATE_TIMEOUT` seconds (default 120),
  it steps aside rather than denying. The shipped hook registration carries a 130-second hook
  timeout so Claude Code doesn't kill the gate mid-wait; the installer migrates existing installs.
- **Decisions are request-bound.** Each gated request publishes a one-time nonce and the panel's
  Approve / Deny echoes it back, so a leftover or concurrent decision file can never answer a
  *different* request, even with several gated calls in flight on one session.
- **Reads stay fast.** Only the tools in `gate.tools` are gated; everything else runs normally.

### Deny with a reason

While a request is waiting, a **Why?** box sits beside Deny. Whatever you type goes back with the
refusal (*"Denied from the Claude Shepherd panel: use trash, not rm"*), so the session learns why and
changes course instead of just failing. It is optional, up to 500 characters, and Enter denies with
it. It travels in a sidecar file (`<session_id>.decision.note`, bound to the same request nonce as
the decision), never in the decision line itself. The audit ledger records it as the decision's
`reason`. A remote (SSH bridge) tile has no such box: a remote deny carries no note.

### Which tools are gated

- **`gate.tools`**: a space- or comma-separated list of the tools the gate holds for you, editable in
  ⚙ Settings. Emptying it (to `""` or `[]`) does **not** mean "gate nothing": it restores the
  default five and logs a warning, because a blank value can't be told apart from unset. To gate
  nothing fleet-wide, disarm the gate. To gate nothing for one session, use the per-session
  **None** setting below.
- **Per-session tool gating**: the detail panel's **Gate** dropdown (shown when **Model controls**
  is on in ⚙ Settings → Appearance) overrides `gate.tools` for one session: *Default* (the fleet
  list), *All* (everything the fleet considers risky), *None* (a trusted session: gate nothing), or
  *Custom*. It is stored per session in `~/.claude/cc-gate-tools/<key>` and read on every request, so
  a risky experiment can lock down while a trusted session runs free. It is only enforced while the
  gate is armed.

Hook environment tunables: `CC_GATE_TOOLS` (overrides `gate.tools`), `CC_GATE_TIMEOUT`
(default 120), `CC_PANEL_MAX_AGE` (default 5).

## Always-ask commands

Some commands can't be taken back. These Bash commands always wait for your click, **whatever the
gate, `gate.tools`, a session's **None** gating, `autoAllow` or approve-repeats says**:

- `git push`
- `rm` with both `-r` and `-f`, in any spelling (`-rf`, `-fr`, `-Rf`, `-r -f`, `--recursive --force`)
- history rewrites: `git reset --hard`, `git clean -f`, `git branch -D`,
  `git worktree remove --force`, `git checkout -- .`
- any tool's `publish` (`npm`, `deno`, `cargo`, `yarn npm`, `npx jsr` …), `gh release create`,
  `gh pr merge`
- a Cloudflare production deploy: `wrangler deploy`, `wrangler pages deploy`, `wrangler versions
  deploy` (and the old `wrangler publish`), whether run directly or through `npx`, `bunx`,
  `pnpm dlx`/`exec`, `yarn dlx` or `npm exec`; and a package script named `deploy` or `deploy:<env>`
  (`npm run deploy`, `pnpm run deploy:prod`, `yarn deploy`, `bun run deploy`). `make deploy` and
  pnpm's own `pnpm deploy` (which copies a workspace package) aren't held

What happens to one:

- **Shepherd running:** the card holds it for **Approve / Deny**, exactly like a gated request,
  even with the gate unarmed. The request's `pending.alwaysAsk` names the rule that held it.
- **Shepherd not running, or no answer within 120 seconds:** the hook answers **ask**, so Claude
  Code shows its own permission prompt, even in Accept edits, Auto or Bypass permissions mode.
- **autoDeny still wins** while the gate is armed: a matching `autoDeny` pattern denies it.
- **An Approve is never remembered.** Approve-repeats doesn't record it, so the next one asks again.
- **The audit ledger** records the hand-off to Claude Code as `outcome: "fallback"`,
  `by: "alwaysAsk"`, with the rule as its `pattern`. Your own answer stays `by: "human"`, with the
  rule as its `pattern`.

It reads the command the way the shell does, so what counts is what actually runs:

- **Held:** `cd x && git push`, `make test; git push`, `git -C ../main push`,
  `git -c k=v --git-dir=.git push`, `sh -c "git push"`, `bash -lc '…'`, `sudo`, `env A=1`, `time`,
  `nohup`, `command`, `exec`, `xargs git push`, `find . -exec rm -rf {} \;`, `trap 'git push' EXIT`,
  `echo $(git push)`, and a heredoc fed to a shell.
- **Left alone:** `git status`, `rm -r dir`, `rm -f file`, `echo "git push"`,
  `git commit -m "git push later"`, a comment, and a heredoc that is only text (`cat <<EOF`).
- **Hidden commands are held too:** a held word behind `eval`, `$VAR`, `$(…)` or a heredoc that never
  ends (`CMD="git push"; eval "$CMD"`, `$GIT push`, `git $(echo push)`) is held as *hidden command*.

**Your own additions.** ⚙ Settings → Approvals → **Always ask** lists the built-ins (they can't be
switched off) and takes more, one per line: a command name, then words it must contain in that
order (`terraform apply`, `kubectl delete`, `docker push`; `*` and `?` work inside a word). They are
saved as `policies.alwaysAsk.patterns`.

```json
"policies": {
  "alwaysAsk": { "patterns": ["terraform apply", "kubectl delete"] }
}
```

The hook runs for every tool call, so the check is cheap for the calls that can't match: one that
isn't Bash, or a Bash command with none of the held words, is passed on without starting `jq`.

## Worktree fence

Parallel units each work in their own worktree. The worktree fence keeps a session there: it can't
change a **sibling worktree**, another worktree of the same repo. It is `gate.fence` in
`~/.claude/cc-config.json`, on in a fresh install's defaults (it has no Settings switch, and a Save
keeps it).

A sibling is a folder with the same `git rev-parse --git-common-dir` as the session's cwd but a
different `--show-toplevel`. The main checkout is a sibling of every linked worktree, so a unit
can't change main from its worktree. A session whose cwd **is** the main checkout may change main:
the post-merge steps run there after `ExitWorktree`. It still can't change a linked worktree, even
one inside it under `.claude/worktrees/`.

While it is on, whether or not the gate is armed:

- **Edits into a sibling are denied** (Edit, Write, MultiEdit, NotebookEdit), including a path that
  climbs into one with `..`.
- **Git that changes a sibling is denied**: git aimed at one with `-C <dir>`, `--git-dir`,
  `--work-tree`, `GIT_DIR=` or `GIT_WORK_TREE=`, or run after `cd <sibling>` (or `pushd`) in the
  same command line, also inside `(…)`, `sh -c "…"` and `$(…)`. A redirection into a sibling
  (`> <sibling>/log.txt`) in such a command is denied too.
- **Read-only git goes on**: `status`, `log`, `diff`, `show`, `blame`, `grep`, `rev-parse`,
  `merge-base`, `ls-files` and friends, and the listing forms of `branch`, `tag`, `stash list`,
  `worktree list`, `remote` and `config --get`. Not read-only: `git -c …`, `--output=<file>`, and a
  git option that names a program to run (`ls-remote --upload-pack=…`, its alias `--exec`, `-u`;
  `grep -O…` / `--open-files-in-pager`, in any abbreviation or short-option cluster git accepts).
- **The one exception** is the session's own merge after you approve it: `git -C <main> merge
  --ff-only <its branch>` (or `cd <main> && git merge --ff-only <its branch>`) goes on while its
  [merge request](merging-and-batches.md#ready-to-merge) is approved, for that branch only and with
  nothing else in the command. Shepherd answers **allow** for it, fence on or off; see
  [your Merge click carries the merge](merging-and-batches.md#your-merge-click-carries-the-merge).
- The denial reads **"Worktree fence: `<path>` belongs to another worktree of this repo"**, and the
  audit ledger records it as `outcome: "deny"`, `by: "fence"`.

The fence only ever refuses, before the [always-ask](#always-ask-commands) check and
the gate. A command that is both, like `git -C <sibling> push`, is denied, not held, and no gate
policy or permission mode can approve it.

It guards against accidents; it isn't a sandbox. A folder named by a variable or a command
(`git -C "$DIR" commit`, `cd $(…)`) can't be judged and goes on, `git worktree remove <path>` isn't
judged by its path (the manual finish runs it from main), and other commands that write files
(`cp`, `sed -i`, a script) aren't checked. A `cd` counts for the rest of the command line, even
after a `(…)` closes.

It stays cheap because the hook runs for every tool call. The first look is pure bash: an edit in
the session's own tree (or in no repo), a command that names no git or `cd`, and git with no `-C`,
`cd` or redirection start no `jq` and no `git`. Only a path outside the cwd's own toplevel costs a
`git rev-parse`.

## Policies

Policies let some gated requests decide themselves. They are all off by default, configured in
`~/.claude/cc-config.json` (or ⚙ Settings → Approvals). Whenever one fires, the hook logs it to its
stderr and, when the audit ledger is on, to the ledger. The gate checks them in this order:

1. **autoDeny** patterns: deny (safety first).
2. **autoAllow** patterns: allow.
3. **approveRepeats**: allow a request identical to one you approved before in this session.
4. Otherwise the request goes to the panel. While approveRepeats is on, a human allow is
   remembered for it.

```json
"policies": {
  "approveRepeats": false,
  "patterns":  { "enabled": false, "autoAllow": [], "autoDeny": [] }
}
```

- **`policies.approveRepeats`**: if you already approved the *exact* command in a session,
  auto-approve it next time. A multi-line command only matches the same multi-line command.
- **`policies.patterns`**: `autoDeny` (wins) and `autoAllow` globs, written like
  `"Bash(npm test*)"` or `"Read"`. `Tool` matches by tool name; `Tool(glob)` also matches the
  command or path against a shell glob.

> **Keep `autoAllow` tight.** A `Tool(glob)` pattern is a shell-glob match on the whole command, so
> `Bash(ls*)` also allows `ls; rm -rf /`. Prefer exact tools or anchored commands, and deny
> dangerous shapes with `autoDeny`, which always wins.

## Answer questions from Shepherd

When a session needs your decision it asks with Claude Code's question tool (AskUserQuestion). With
Shepherd running, the `cc-ask.sh` hook **holds that question for Shepherd** instead of showing it in
the tab:

- **The card pulses** and says *❓ asks you: …*. It leads its project card, and you get one alert
  (plus an OS banner if approval banners are on). The hook wakes the panel itself, so the question
  reaches the card in a fraction of a second rather than on the next one-second tick.
- **The answers are buttons** in its detail panel and on its Instances row, **each with its
  explanation written out under its label**: the same text the tab shows, in full, not a hover
  tooltip. One click on a single-choice question answers it. With several parts or multi-select,
  pick per part (or type your own answer under **Other…**) and press **Submit answers**
  under the options. Either way
  the answer goes straight to the session as the tool's own answer: no tab to find, no keystrokes.
  The hook looks for your answer every 0.1 seconds.
- **Answer in the tab instead** hands the question back to the tab's own picker and takes you
  there. The tab's picker also takes over at once if Shepherd isn't running when the question is
  asked, and after `ask.waitSeconds` (default 120, 2 minutes; it was 15) otherwise, including when
  Shepherd quits while holding it.
- **Away from the Mac, the tab takes it.** While the screen is locked, Shepherd's 🔒 is up, or
  there has been no keyboard or mouse input for `ask.awayIdleSeconds` (default 120), a question
  isn't held: it goes straight to the tab, where Remote Control shows it on your phone. A question
  already held is handed to the tab the moment you walk away. Shepherd keeps
  `~/.claude/cc-ask/.away` while you're away, and the hook reads it.
- Approve / Deny (and Approve all) skip a held question: it is answered with its own buttons.

Your answer is `~/.claude/cc-ask/<key>.answer`, bound to the question it's for. The hook is wired by
`make setup`.

**It is on by default.** Switch it off in ⚙ Settings → Approvals → **"Answer questions in
Shepherd"** (or `"ask": { "enabled": false }` in `~/.claude/cc-config.json`); from the next question
on, every question goes straight to the tab, exactly as Claude Code does on its own. A config that
says nothing about `ask` leaves it on. (It was briefly opt-in on 2026-09-18, when the options showed
their descriptions only as hover tooltips and the panel froze. The freeze turned out to be a slow
transcript parse elsewhere in the panel; with that fixed and the descriptions written out, the
default went back on.)

### Questions asked in prose come back

A session that ends its turn with a question in plain text ("Want me to push?", "A or B?") never
reaches the card: to Shepherd it looks like a finished session. So with `stopGuards.question` on,
the Stop hook sends that turn back **once**, telling the session: *You ended by asking Adam in
prose. Ask it with the AskUserQuestion tool so it reaches his Shepherd card.* The session asks
again with the question tool, the card pulses with the buttons, and its card stays working while it
does.

- **What counts as a question.** The last paragraph ends in "?", or one of its "?" sentences is put
  to you: it starts "Want", "Should I" or "Shall I", or says "you" ("Want me to fix it now? It's
  small."). When that paragraph is only a list of options, the paragraph before it counts too.
  Code (fenced or inline), quoted text and blockquotes are ignored, and so is a question answered
  in the same breath ("Questions? None.") or one a paragraph before the end. A question someone
  else asked, reported behind a colon ("It left one question for you: should …?", "The unit
  asks: …?"), counts only when the question itself is put to you ("The unit asks: do you want it
  tonight?"). An imperative with no question mark ("Say go and I'll build it") isn't caught.
- **Once per turn.** A turn is sent back at most once: Claude Code marks the stop that ends it
  `stop_hook_active`, and Shepherd keeps a marker per session (`~/.claude/cc-guard/<key>.question`,
  removed with the session). The next prompt starts a new turn.
- **When it stays out of the way.** In plan mode, in Shepherd's own runs, while a question is
  already held on the card, when a mailbox message arrives at that turn end (it may be the answer),
  and where Shepherd isn't running: on a machine with no panel heartbeat, such as a remote host
  behind the SSH bridge, there is no card to send the question to.
- **The text.** Claude Code hands the hook the turn's last message (`last_assistant_message`); an
  older one that doesn't is read from the transcript instead.
- **Switch.** ⚙ Settings → Approvals → **Stop guards**, or `"stopGuards": { "question": true }` in `~/.claude/cc-config.json`. A fresh install,
  and `make setup` on an older one, turns it on; a config that says nothing leaves it off. The
  ledger records each send-back as `stop_guard` (`guard`, and the question as `detail`).

### Finished units get a merge reminder

A unit can end its turn with "Done, all green" and never ask to merge. Its card reads finished, so
the work sits in its worktree until you notice. With `stopGuards.unfinished` on, the Stop hook
sends such a turn back **once per commit**, with the finish steps: `ExitWorktree` (keep), then
`~/.claude/cc-merge.sh request --worktree <its path> --summary … --tests …` from the main checkout,
in the background (see [Ready to merge](merging-and-batches.md#ready-to-merge)). If the unit isn't
actually finished, the reminder tells it to carry on.

- **When it fires.** All of these hold:
  - the session works in a worktree under `.claude/worktrees/` (a tab's worktree, not the main
    checkout or a sibling folder);
  - its branch has commits ahead of `main` (or `master`);
  - its last message claims the work is done: "done", "complete", "ready to merge" or "all …
    green", in a sentence that doesn't cancel it ("not done yet", "once it's done", "almost
    done", "the complete diff", a question). Code, quotes and blockquotes are ignored, as for the
    question guard;
  - no merge request exists for that worktree. Requests are matched by the worktree's path, from
    any session, in any phase, so a `/clear` or a resumed unit still counts as having asked.
- **Once per commit.** The marker (`~/.claude/cc-guard/<key>.unfinished`) holds the head sha it
  reminded about. A new commit that's claimed done gets reminded again.
- **When it stays out of the way.**
  - The question guard goes first: a turn that both asks you something and claims done is sent
    back for the question only.
  - Background work still running (Claude Code's `background_tasks`) will wake the session, so
    that turn isn't reminded.
  - A commit you answered **Not yet** is never pushed back at you. `cc-merge.sh` records that
    answer's commit in `~/.claude/cc-merge/<key>.notyet`, removed with the session.
  - Plus everything the question guard skips: `stop_hook_active`, plan mode, Shepherd's own runs,
    and machines where the panel isn't running.
- **After a compaction.** A summary can drop how a unit finishes, so with the switch on, a session
  compacted inside a unit's worktree is told the finish steps again (`[Shepherd: finish]`). If a
  merge request is already open, it is told to wait for that answer instead.
- **Switch.** ⚙ Settings → Approvals → **Stop guards**, or `"stopGuards": { "unfinished": true }` in `~/.claude/cc-config.json`. It is on in a
  fresh install and after `make setup`; off when the config says nothing. The ledger records each
  reminder as `stop_guard` with `guard: "unfinished"`.

### "Done" is checked against the diff

A session can say "Done, all green" over a diff that focuses a test with `.only`, switches one off
with `.skip`, deletes one, or leaves a `not implemented` stub. The suite really is green, but only
because the test stopped running. The [merge checker](merging-and-batches.md#the-checker-a-read-only-review-of-every-merge-request)
flags those lines after the merge request. With `stopGuards.fakeDone` on, the Stop hook flags them
at the turn end, while the session can still fix them. It sends the turn back **once per commit**
with the lines, for example:

```
[shepherd] You said the work is done, but your changes since main (committed and not) look unfinished:
- test deleted: tests/old.test.sh (2 line(s))
- new skip/only in tests/cart.test.js: test.only("adds", () => {});
- stub in src/pay.js: export const pay = () => { throw new Error("not implemented"); };
```

The session either fixes them or, when a line is meant to be there, says why in one line and
carries on.

- **When it fires.** The last message claims the work is done, read as for the
  [merge reminder](#finished-units-get-a-merge-reminder) (that cheap check comes first). Then
  Shepherd diffs the checkout from where it left `main` (or `master`) to the working tree, so
  committed and uncommitted changes both count; a file git doesn't track yet doesn't. In a unit's
  worktree that is the whole branch; in the main checkout, its uncommitted work.
- **What it flags.** The merge checker's own rules, ported to the hook: a test file the diff
  deletes; a new `.only`, `.skip`, `xit`, `xdescribe`, `xtest`, `fdescribe`, `@Disabled`,
  `@pytest.mark.skip`, `@unittest.skip`, `t.Skip(`, `#[ignore]` or `ignore: true` in a test file;
  a test **loosened** rather than switched off (2026-12-07) -- a catch, `except` or `rescue` in a
  test that throws the error away (`catch (e) {}`, `.catch(() => {})`, `except: pass`), a snapshot
  changed without its own test changing in the same diff, a timeout or retry count raised or a
  coverage floor or threshold relaxed in a test, CI or config file, CI told to skip or carry on
  (`[skip ci]`, `continue-on-error: true`, `allow_failure: true`) or a git hook skipped
  (`--no-verify`), and a lint or type check switched off (`@ts-ignore`, `eslint-disable`,
  `# noqa`, `# type: ignore`, `-- luacheck: ignore`, `# shellcheck disable` and the like; the
  [merge checker](merging-and-batches.md#the-checker-a-read-only-review-of-every-merge-request)
  lists them all); and a stub in code (`not implemented`, `NotImplementedError`, `todo!()`,
  `unimplemented!`, a `TODO`/`FIXME` comment: the word right after `//`, `#`, `--` or `/*`, so a
  path like `"/TODO.md"` doesn't count), never in docs or tests. Up to 8 lines are listed, then a
  count of the rest (the hook reads at most 30 flags). Two test suites check that the hook and the
  checker read the same diffs alike (`tests/fixtures/red-flags/`) and the same lines alike
  (`tests/fixtures/red-flag-lines.tsv`).
- **Bounded.** The hook reads at most the first 200,000 bytes of the diff (changed lines only), so
  a huge diff can't hold up a turn end. A flag past that point isn't seen here; the merge checker
  still reads it.
- **Once per commit.** The marker (`~/.claude/cc-guard/<key>.fakeDone`) holds the head sha. A new
  commit that's claimed done is checked again, even for the same lines.
- **Order.** The question guard goes first, then this check, then the
  [open-items check](#open-todo-lines-come-back), then the merge reminder: a unit with flagged lines
  and no merge request hears about the lines first, and about the merge at its next claim.
- **When it stays out of the way.** Everything the question guard skips (`stop_hook_active`, plan
  mode, Shepherd's own runs, machines where the panel isn't running), a folder that isn't a git
  checkout, and a repo with neither `main` nor `master`.
- **Switch.** ⚙ Settings → Approvals → **Stop guards**, or `"stopGuards": { "fakeDone": true }` in
  `~/.claude/cc-config.json`. It is on in a fresh install and after `make setup`; off when the config
  says nothing. The ledger records each send-back as `stop_guard` with `guard: "fakeDone"` and the
  flag count and first line as `detail`.

### Open TODO lines come back

A session that writes its plan into `TODO.md` can report "Done, all green" with some of its own
lines still `- [ ]`. You then have to work out which items it actually finished. With
`stopGuards.openItems` on, the Stop hook sends such a turn back **once per commit**, naming them:

```
[shepherd] You said the work is done, but TODO.md lines you added this session are still open:
In /Users/you/Programming/shop/TODO.md:
- [ ] US-012: A declined card keeps the form filled (checkout)
- [ ] Fix the flaky date test (tests)
Flip each one to [x] once it is done and its test is green ([~] when only a live run can check it), or finish it first. If a line is meant to stay open, say why in one line and carry on.
```

- **Only the session's own lines.** Shepherd doesn't compare against the file at the session's
  start or at the branch point. A gitignored `TODO.md` (this repo's own) has no branch-point copy,
  the main checkout's branch point is its HEAD, and a worktree entered after the start had no
  start copy. Both baselines would also hand the session the lines another session appended
  meanwhile. Instead, it watches the session's own writes. Before each tool call that names a
  `TODO.md`, Shepherd keeps that file's items: an `Edit`, `Write` or `MultiEdit` of one, or a Bash
  command with `TODO.md` in it (the cwd's, its checkout's, and any absolute path in the command).
  Right after the call, the `- [ ]` lines the file didn't hold before go on the session's record
  (`~/.claude/cc-guard/<key>.todo-added`). An edit that restates an old open line as its anchor
  doesn't make it the session's, and neither does a line a script appends without naming the file.
- **Open means `- [ ]`.** A line flipped to `[x]` is done, and so is `[~]` (only a live run can
  check it). Each line is matched by its text in the file it was written to, so a worktree's
  `TODO.md` that is gone after its merge has nothing open.
- **When it fires.** The last message claims the work is done, read as for the
  [merge reminder](#finished-units-get-a-merge-reminder), and at least one line on the record is
  still open. Up to 8 are listed, grouped by file, then a count of the rest.
- **Once per commit.** The marker (`~/.claude/cc-guard/<key>.openItems`) holds the head sha of the
  session's checkout (`none` outside git). A new commit that's claimed done is checked again.
- **Order.** After the question guard and the [diff check](#done-is-checked-against-the-diff),
  before the [merge reminder](#finished-units-get-a-merge-reminder).
- **When it stays out of the way.** Everything the question guard skips (`stop_hook_active`, plan
  mode, Shepherd's own runs, machines where the panel isn't running). Lines a session writes while
  the switch is off are never recorded, so switching it on mid-session counts only what comes after.
- **Switch.** ⚙ Settings → Approvals → **Stop guards**, or `"stopGuards": { "openItems": true }` in
  `~/.claude/cc-config.json`. **Off by default**, including in a fresh install. The ledger records
  each send-back as `stop_guard` with `guard: "openItems"` and the count and first line as
  `detail`. The record files go with the session.

### Questions in the tab

With the setting off (or after **Answer in the tab instead**), the panel still shows the question
and its options as buttons under the detail. On a **Kitty** session a click drives the picker
directly. In the **VS Code extension** the picker is mouse-only, so a click **jumps you to it** to
pick by hand. **Multi-select** questions, and asks with several questions, can't be driven by
synthesized keys, so Shepherd jumps you to those regardless of editor.

## Prompts and plans answered on the card

**Off by default.** Switch it on in ⚙ Settings → Approvals → **"Answer Claude Code's own prompts in
Shepherd"** (or `"native": { "enabled": true }` in `~/.claude/cc-config.json`). It needs the
`cc-native.sh` hook from `make setup`.

With it on and Shepherd running, Claude Code's **own** permission prompt (the dialog in the tab, not
the [gate](#headless-approvals-the-gate)) can be answered from the card. The `cc-native.sh` hook
(`PermissionRequest`) waits **beside** the tab's dialog. The dialog shows at once as usual, and
whichever answers first decides:

- **Approve** and **Deny** in the detail panel answer it from Shepherd, with no tab and no
  keystrokes, so they work in a VS Code window shared with other sessions too. The reason typed
  beside Deny goes to the session with the refusal. ⌘⌥A and **Approve all** answer a held prompt
  the same way. The card reads *wants: … -- answer it on the card*.
- **A plan** (`ExitPlanMode`) shows its text on the card, with three buttons that approve it into
  the mode the session carries on in: **Auto**, **Accept edits** or **Ask before edits**. **Keep
  planning** sends it back to planning, with the reason typed beside Deny. A bare Approve can't
  approve a plan: Claude Code ignores an approval with no mode, so it is greyed out, and Approve
  all doesn't count a plan.
- **The tab's own dialog stays on screen** after you answer on the card. It is dead: ignore it.
  The toast says so.
- **Answering in the tab still works.** The hook watches the session's transcript and lets go
  once the tool's result appears there. In VS Code that line lands only when the tool finishes,
  so a long approved command keeps its buttons on the card until then. A card answer in the
  meantime does nothing.
- The hook also lets go when a newer prompt arrives, when Shepherd stops (its heartbeat 20 seconds
  stale), and after `native.waitSeconds` (default 3600, at most 3600). It doesn't hold anything
  while you're away from the Mac (`~/.claude/cc-ask/.away`), or for AskUserQuestion, which
  [cc-ask.sh](#answer-questions-from-shepherd) holds.

Your answer is `~/.claude/cc-native/<key>.<nonce>.answer`, one per prompt, since two hooks of one
session can wait at once. Shepherd binds it to the nonce it reads from the session's status file.
The ledger records each card answer as `native_answer`. Whether the card may give an answer is
decided in one place, `core.nativeAnswerAllowed`. Today it checks only that the answer is valid: the
prompt is still held, it's the one the card showed, and a plan's Approve names a mode. A greyed-out
button shows its reason as a tooltip.

## Approving from anywhere

- **⌘⌥A** approves the front-most waiting approval, hands-free through the gate when it's waiting,
  or through the card when [the prompt is held for it](#prompts-and-plans-answered-on-the-card).
  Nothing is bound to Deny; use the panel.
- **Approve all** in the Fleet bar approves every waiting session currently visible (after search
  and group filters), with no confirm. A session in a VS Code window shared with other sessions
  counts only while its gate is waiting or its prompt is held for the card: otherwise Claude Code's
  own prompt there is answered in the tab. A held plan never counts: it needs its mode chosen.
- A Stream Deck key approves a gate-waiting session on a short press and denies it on a long press
  ([Controls → Stream Deck](controls.md#stream-deck)).
- On an approval, the tile shows the **exact command** being requested (for example
  `wants: npm test -- --watch`); the detail panel adds the **Why** (the assistant's reasoning before
  the request).
