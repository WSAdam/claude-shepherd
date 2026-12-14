#!/usr/bin/env bash
# run.sh - run Claude Shepherd's whole test suite (bash + standalone lua).
# Side-effect-free: every suite uses temp dirs and recorder doubles. Never
# touches ~/.claude/cc-status, never fires keystrokes, never spawns a session.

DIR="$(cd "$(dirname "$0")" && pwd)"
fail=0

# One run of this suite per checkout (2026-09-17). It is genuinely not concurrency-safe here:
# install.test.sh shells out to the real `make` in this checkout -- so two runs in one checkout
# corrupt each other's results. (Its reload test runs against a fake `hs` in its own temp dir
# and stops only that; nothing here touches the real Hammerspoon -- corrected 2026-09-22.)
# Shepherd's merge test gate started two of them at once in the same main checkout; both died
# and reported `exited 2` about a main that was green, and two cards pulsed red for hours over
# it. This also protects Adam's own hand-run. The lock is PER CHECKOUT (a worktree has its own tests/), so parallel
# units are unaffected. Exit code + token are pinned in cc-core (TEST_LOCK_EXIT/_TOKEN): `make`
# masks a recipe's exit code as 2, so the token is what survives a wrapper.
CC_TEST_LOCK="$DIR/.run.lock"
cc_take_lock() { mkdir "$CC_TEST_LOCK" 2>/dev/null && printf '%s\n' "$$" > "$CC_TEST_LOCK/pid"; }
if ! cc_take_lock; then
  holder="$(cat "$CC_TEST_LOCK/pid" 2>/dev/null | tr -dc '0-9')"
  if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then
    echo "CC_TEST_SUITE_LOCKED"
    echo "❌ tests/run.sh is already running in this checkout (pid $holder)."
    echo "   The suite shells out to make in this checkout, so two runs here corrupt each"
    echo "   other. Wait for that run, or remove $CC_TEST_LOCK if the process is gone."
    exit 9
  fi
  # Its holder is gone (a killed run, a reboot): take it over rather than wedge forever.
  rm -rf "$CC_TEST_LOCK"
  cc_take_lock || { echo "CC_TEST_SUITE_LOCKED"; echo "❌ couldn't take $CC_TEST_LOCK"; exit 9; }
fi
trap 'rm -rf "$CC_TEST_LOCK"' EXIT

# how many suites run at once (2026-12-11, US-229) -- read before hermetic-env.sh drops every CC_*
TEST_JOBS="${CC_TEST_JOBS:-6}"
# ...and whether this run must be fresh (2026-12-11, US-228: Shepherd's pre-merge gate sets it)
TEST_FRESH="${CC_SUITE_FRESH:-}"
# a CC_* override set in the calling shell must not reach the suites
. "$DIR/hermetic-env.sh"

# File mode (2026-09-29, the red-first proof): `bash tests/run.sh tests/a.test.lua tests/b.test.sh`
# runs JUST those files (paths from the checkout root), each under a `== <path> ==` header, by its
# extension: .lua with lua and a temp HOME (as the stubbed suites below run), .sh with bash, .js
# with node, .ts with node --test (Deno until 2026-10-20). Shepherd's red-first proof runs a unit's changed tests this way
# on the merge-base without the fix (merge.gates' redFirstCommand "bash tests/run.sh {files}") and
# ties each FAIL line to the header above it. A file that exits non-zero without a FAIL line of
# its own -- a crash at load: the function the fix adds isn't there yet -- gets one, naming it.
if [ "$#" -gt 0 ]; then
  cc_out="$(mktemp)"
  for f in "$@"; do
    echo "== $f =="
    if [ ! -f "$f" ]; then echo "not found: $f"; fail=1; continue; fi
    case "$f" in
      *.lua) HOME="$(mktemp -d)" lua "$f" > "$cc_out" 2>&1 ;;
      *.sh)  bash "$f" > "$cc_out" 2>&1 ;;
      *.js)  node "$f" > "$cc_out" 2>&1 ;;
      *.ts)  node --test "$f" > "$cc_out" 2>&1 ;;
      *)     echo "skipped: no runner for $f"; fail=1; continue ;;
    esac
    rc=$?
    cat "$cc_out"
    if [ "$rc" -ne 0 ]; then
      fail=1
      if ! grep -qE '^[[:space:]]*(FAIL|not ok)' "$cc_out"; then
        why="$(grep -m 1 -E '^lua: |Error|error:' "$cc_out")"
        [ -n "$why" ] || why="$(grep -v '^[[:space:]]*$' "$cc_out" | tail -n 1)"
        echo "FAIL - $f exited $rc before naming a failing test: $(printf '%s' "$why" | cut -c1-200)"
      fi
    fi
  done
  rm -f "$cc_out"
  if [ "$fail" -eq 0 ]; then echo "✅ ALL GREEN"; else echo "❌ SOME TESTS FAILED"; fi
  exit $fail
fi

# ---- the same code, the same answer (2026-12-11, US-228) ----
# A unit ran this whole suite up to six times on the same code: before asking to merge, in
# Shepherd's gate, after the rebase, on main after the fast-forward, in the post-merge gate, in make
# deploy and make setup. A full run that passed on this exact code -- the commit's tree, with nothing
# uncommitted and no untracked file -- is remembered in the repo's shared git dir (git-common-dir,
# so every worktree sees it), and a later full run on that same code says so and runs nothing.
# FORCE=1 runs everything anyway, and so does Shepherd's pre-merge gate (CC_SUITE_FRESH: its run is
# its own evidence, D-5); file mode (above) always runs what it is given.
CC_PASS_TREE=""; CC_PASS_DIR=""
cc_pass_tree() { # the tree this checkout's code is, when nothing is uncommitted or untracked
  local root="$DIR/.."
  git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 1
  [ -z "$(git -C "$root" status --porcelain --untracked-files=all 2>/dev/null)" ] || return 1
  git -C "$root" rev-parse 'HEAD^{tree}' 2>/dev/null
}
if CC_PASS_TREE="$(cc_pass_tree)" && [ -n "$CC_PASS_TREE" ]; then
  CC_PASS_DIR="$( (cd "$DIR/.." && cd "$(git rev-parse --git-common-dir)" && pwd) 2>/dev/null)/cc-suite-pass"
else
  CC_PASS_TREE=""
fi
if [ -n "$CC_PASS_TREE" ] && [ -z "${FORCE:-}" ] && [ -z "$TEST_FRESH" ] && [ -f "$CC_PASS_DIR/$CC_PASS_TREE" ]; then
  read -r cc_when cc_checks cc_where < "$CC_PASS_DIR/$CC_PASS_TREE"
  echo "✅ The full suite already passed on this exact code (tree ${CC_PASS_TREE:0:7}, $(( ( $(date +%s) - ${cc_when:-0} ) / 60 )) min ago, in ${cc_where:-?}): nothing to run. FORCE=1 runs it anyway."
  echo "-- the full run on this exact code: ${cc_checks:-0} run, 0 failed --"
  echo ""
  echo "✅ ALL GREEN"
  exit 0
fi

# ---- the suites (2026-12-11, US-229: several at a time) ----
# Each S line is one suite: the header it prints and its command, run in a bash of its own with DIR
# exported. They run CC_TEST_JOBS at a time (default 6; CC_TEST_JOBS=1 runs them one at a time, as
# before), and each suite's output prints whole, in this list's order, followed by how long it took.
# A suite listed with S1 instead runs alone, after all the others -- for one that can't share the
# machine; none needs it today (every suite works in its own temp dirs). The lock above still keeps
# two whole runs of this file apart in one checkout. The run ends with the slowest suites and, when
# something failed, the name of each suite that did.
# (run-lock.test.sh copies this file up to the marker line below to test the lock on its own.)
# ---- cc-run-suites ----
SUITE_H=(); SUITE_C=(); SUITE_S=()
S()  { SUITE_H[${#SUITE_H[@]}]="$1"; SUITE_C[${#SUITE_C[@]}]="$2"; SUITE_S[${#SUITE_S[@]}]=""; }
S1() { SUITE_H[${#SUITE_H[@]}]="$1"; SUITE_C[${#SUITE_C[@]}]="$2"; SUITE_S[${#SUITE_S[@]}]="serial"; }

S "== bash: config ==" 'bash "$DIR/config.test.sh"'
S "== bash: status writer ==" 'bash "$DIR/status.test.sh"'
S "== bash: cc-lib helpers ==" 'bash "$DIR/lib.test.sh"'
S "== bash: GC-unsafe timer guard ==" 'bash "$DIR/lint-timers.sh"'
S "== bash: editor detection ==" 'bash "$DIR/editor.test.sh"'
S "== bash: AskUserQuestion capture ==" 'bash "$DIR/ask.test.sh"'
S "== bash: approval gate ==" 'bash "$DIR/gate.test.sh"'
S "== bash: ready-to-merge requests (cc-merge.sh) ==" 'bash "$DIR/merge.test.sh"'
S "== bash: a Not yet carrying line notes on the review's diff reaches the unit whole (cc-merge.sh) ==" 'bash "$DIR/review-delta.test.sh"'
S "== bash: batch driving (cc-fleet.sh) ==" 'bash "$DIR/fleet.test.sh"'
S "== bash: commit stats -- your commits in the repos Claude worked in (cc-commits.sh) ==" 'bash "$DIR/commits.test.sh"'
S "== bash: questions held for Shepherd (cc-ask.sh) ==" 'bash "$DIR/ask-hold.test.sh"'
S "== bash: Claude Code's own prompts and plans answered on the card (cc-native.sh) ==" 'bash "$DIR/native.test.sh"'
S "== bash: audit ledger ==" 'bash "$DIR/ledger.test.sh"'
S "== bash: no suite writes into the real ledger ==" 'bash "$DIR/ledger-isolation.test.sh"'
S "== bash: synthetic test events move out of a ledger into quarantine/ ==" 'bash "$DIR/ledger-quarantine.test.sh"'
S "== bash: installer ==" 'bash "$DIR/install.test.sh"'
S "== bash: Claude Code's attribution ships off -- fresh install, upgrade, and a user's own attribution / includeCoAuthoredBy kept whole ==" 'bash "$DIR/attribution-defaults.test.sh"'
S "== bash: suites ignore CC_* variables from the calling shell ==" 'bash "$DIR/hermetic-env.test.sh"'
S "== bash: uninstaller ==" 'bash "$DIR/uninstall.test.sh"'
S "== bash: uninstall stops the phone-spawn servers Shepherd kept, and only them (real processes) ==" 'bash "$DIR/phone-uninstall.test.sh"'
S "== bash: double-click bootstrap ==" 'bash "$DIR/bootstrap.test.sh"'
S "== bash: installer suite without the optional tools (no rg/fd/Homebrew) ==" 'bash "$DIR/install-hermetic.test.sh"'
S "== bash: xss escaping tripwire ==" 'bash "$DIR/escaping.test.sh"'
S "== bash: worklist UI wiring tripwire ==" 'bash "$DIR/worklist-ui.test.sh"'
S "== node: Done-drawer ordering (behavioral, runs the shipped comparator) ==" 'node "$DIR/done-order.test.js"'
S "== node: a page left scrolled past its content is put back, so clicks land where things are drawn (behavioral, runs the shipped function) ==" 'node "$DIR/stray-scroll.test.js"'
S "== node: commit stats -- the Today / This week lines and their drawer (behavioral, runs the shipped block) ==" 'node "$DIR/commits-render.test.js"'
S "== node: a ledger row's redact button can't smuggle in markup (behavioral, runs the shipped row) ==" 'node "$DIR/audit-row-escaping.test.js"'
S "== node: tile presses (behavioral, runs the shipped press logic) ==" 'node "$DIR/tile-dblclick.test.js"'
S "== node: My List review -- double-clicking a review heads-up opens the project's To verify list, every other card still jumps; the 📋 badge is text only (behavioral, runs the shipped tileActivate) ==" 'node "$DIR/review-open.test.js"'
S "== node: an approval card's change -- an Edit / Write / MultiEdit drawn as a capped line diff under Wants, every line escaped, a cut change says so (behavioral, runs the shipped changeLineDiff / changeDiffHtml) ==" 'node "$DIR/change-diff.test.js"'
S "== node: Claude Code's own prompt on the card -- a plan's text, an Approve per mode and Keep planning, each greyed with core's why; the tab's dialog stays up, says so (behavioral, runs the shipped renderNative) ==" 'node "$DIR/native-card.test.js"'
S "== node: tile presses in a real browser (skips without Playwright) ==" 'node "$DIR/tile-press.browser.test.js"'
S "== node: the merge review keeps its buttons in view in a real browser (skips without Playwright) ==" 'node "$DIR/merge-review.browser.test.js"'
S "== node: the merge review after a Not yet -- the delta leads, line notes, seen marks, every string escaped (behavioral, runs the shipped renderers) ==" 'node "$DIR/review-delta.test.js"'
S "== node: the merge review after a Not yet in a real browser -- the delta leads, a note under its line, the buttons on screen (skips without Playwright) ==" 'node "$DIR/review-delta.browser.test.js"'
S "== node: hiding the detail panel's chrome, and the gate bringing it back (real browser) ==" 'node "$DIR/detail-chrome.browser.test.js"'
S "== node: the detail panel's Wants: box and Why: line stop at five lines and scroll (real browser) ==" 'node "$DIR/detail-wants.browser.test.js"'
S "== node: a prompt waiting on Adam leads the detail panel, ahead of a merge review and the checker's verdict (real browser) ==" 'node "$DIR/prompt-first.browser.test.js"'
S "== node: the detail pane's text drag-selects for ⌘C; buttons, tabs and cards don't (real browser) ==" 'node "$DIR/detail-copy.browser.test.js"'
S "== node: the Plan tab -- each story's id, stage and checks; the stage under the text; a click opens the checks; an answer never repaints over an edit (real browser) ==" 'node "$DIR/plan-view.browser.test.js"'
S "== node: My List -- a check-off lands at once, collapsed Done isn't built (real browser) ==" 'node "$DIR/worklist-checkoff.browser.test.js"'
S "== node: My List -- Mark all done asks first, and counts what it would change (real browser) ==" 'node "$DIR/worklist-markall.browser.test.js"'
S "== node: My List -- the Archive tab, fetched only when opened (real browser) ==" 'node "$DIR/worklist-archive.browser.test.js"'
S "== node: My List -- the filter box, the Archive's alone since 2026-10-13 (real browser) ==" 'node "$DIR/worklist-search.browser.test.js"'
S "== node: My List lanes -- the panel's wlLane twin answers to tests/fixtures/worklist-lanes.tsv like core.worklistLane (behavioral, runs the shipped wlLane) ==" 'node "$DIR/worklist-lanes.test.js"'
S "== node: the Plan view's shipped helpers -- the id a story leads with (plan-lines.tsv), stage chips, check badges, the summary and notes ==" 'node "$DIR/plan-view.test.js"'
S "== node: the Plan tab's words for a story that waits, is dropped or is parked -- the chip, the note beside it, the roll-up, the summary, escaped (behavioral, runs the shipped helpers) ==" 'node "$DIR/pm-states-view.test.js"'
S "== node: My List lanes -- To do / To verify / All under the import row, Mark all marks the lane, MASTER, Archive, remembered across a reload (real browser) ==" 'node "$DIR/worklist-lanes.browser.test.js"'
S "== node: fleet bulk bar -- the panel's actionableKeys twin answers to tests/fixtures/bulk-shared-window.tsv like core.selectActionable (behavioral, runs the shipped actionableKeys) ==" 'node "$DIR/bulk-actionable.test.js"'
S "== node: project-card layout geometry in a real browser (skips without Playwright) ==" 'node "$DIR/card-layout.browser.test.js"'
S "== node: a held question's options read like the tab's, and the opt-in checkbox, in a real browser (skips without Playwright) ==" 'node "$DIR/ask-options.browser.test.js"'
S "== node: Instances -- checkboxes, Select finished and Close selected (real browser) ==" 'node "$DIR/instances-select.browser.test.js"'
S "== node: commit stats -- the lines fit a narrow panel, the drawer opens and stays open (real browser) ==" 'node "$DIR/commits-layout.browser.test.js"'
S "== node: the top toolbar fits a narrow panel -- title hides, controls wrap, no sideways scroll (real browser) ==" 'node "$DIR/toolbar-width.browser.test.js"'
S "== node: project cards (behavioral, runs the shipped fold + card extras) ==" 'node "$DIR/stack-fold.test.js"'
S "== node: the New worktree tab form (behavioral, runs the shipped form helpers) ==" 'node "$DIR/new-tab-form.test.js"'
S "== node: the Shepherd companion VS Code extension (behavioral, the real extension against a fake vscode) ==" 'node "$DIR/bridge.test.js"'
S "== bash: the companion extension packages and installs locally (fake VS Code CLI) ==" 'bash "$DIR/bridge-build.test.sh"'
S "== bash: CLI-tools viewer wiring tripwire ==" 'bash "$DIR/mcpskills-tools.test.sh"'
S "== bash: prune UI wiring tripwire ==" 'bash "$DIR/prune-ui.test.sh"'
S "== bash: worktree hygiene (.gitignore keeps git worktree remove unblocked) ==" 'bash "$DIR/worktree-hygiene.test.sh"'
S "== bash: one worktree, one agent (EnterWorktree into a busy worktree is denied) ==" 'bash "$DIR/worktree-guard.test.sh"'
S "== bash: README front page -- links resolve, every in-app feature is in the tour ==" 'bash "$DIR/readme.test.sh"'
S "== bash: the suite runs on Linux too -- no BSD-only stat in a test, and bash libraries are run with bash ==" 'bash "$DIR/portability.test.sh"'
S "== bash: the suite refuses a second concurrent run in one checkout ==" 'bash "$DIR/run-lock.test.sh"'
S "== bash: the suites run several at a time, each printed whole in list order with its time; S1 runs alone; a failure is named (2026-12-11) ==" 'bash "$DIR/run-parallel.test.sh"'
S "== bash: a full run that passed on this exact code counts again -- in any worktree, after a fast-forward; never with uncommitted or untracked files, a red run, FORCE=1 or Shepherd's fresh gate (2026-12-11) ==" 'bash "$DIR/run-cache.test.sh"'
S "== bash: cc-speed.sh -- per project, before and after a date: build time, merge wait, tab to merged, merges on the grant vs by click (not recorded before the ledger kept it), waits on Adam by kind (literal records in __fixtures__/speed, 2026-12-14) ==" 'bash "$DIR/speed.test.sh"'
S "== bash: a merge train's one run against real git -- units stacked on the base in order, a conflicting one left out, .worktreeinclude copied, the test run once, the worktree removed with git (core.trainStackCmd, 2026-12-14) ==" 'bash "$DIR/train.test.sh"'
S "== bash: a unit's own test run, captured by the PostToolUse hook for a capture gate -- command, output tail, checkout, commit, clean; nothing for other commands or tools (cc-status.sh, 2026-12-11) ==" 'bash "$DIR/capture.test.sh"'
S "== lua: no assignment to a for-loop variable (read-only in Lua 5.5) ==" 'lua "$DIR/loopvar.test.lua"'
S "== lua: cc-core ==" 'lua "$DIR/core.test.lua"'
S "== lua: local UTC offset under pinned time zones (tz-offset) ==" 'lua "$DIR/tz-offset.test.lua"'
S "== lua: transcript parsers replayed over scrubbed windows of real transcripts (tests/fixtures/transcripts/) ==" 'HOME="$(mktemp -d)" lua "$DIR/transcript-replay.test.lua"'
S "== lua: scenario corpus -- each transcript detector's accuracy over labelled real windows ==" 'HOME="$(mktemp -d)" lua "$DIR/scenario-replay.test.lua"'
S "== node: the transcript scrubber (cc-scrub.js) and the fixture cutter that wraps it ==" 'node "$DIR/scrub.test.js"'
S "== lua: Capture as scenario -- a scrubbed window into ~/.claude/cc-scenarios, never the repo (behavioral, stubbed hs + node) ==" 'HOME="$(mktemp -d)" lua "$DIR/scenario-capture.test.lua"'
S "== lua: panel UX ==" 'lua "$DIR/ui.test.lua"'
S "== lua: jump by typing (hs.chooser hotkey) + the menu bar's needs-you count (pure + stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/jump-menubar.test.lua"'
# Redirect HOME so a stray read/write can't touch the real ~/.claude.
S "== lua: dashboard smoke (load + first refresh under a stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/smoke.test.lua"'
S "== lua: My List auto-sync keeps renamed tabs (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/worklist-autosync.test.lua"'
S "== lua: My List review heads-up -- a project past 30 items / 24h stamps its cards, badges 📋, fires one banner per crossing (not again after a reload), costs no decode per quiet tick (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/worklist-review.test.lua"'
S "== lua: My List re-reads every enrolled TODO.md once when the parser learns a fact ([~] -> fileWait), never again (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/worklist-parserev.test.lua"'
S "== lua: My List keeps its store under its cap (worklist-cap.test.lua) ==" 'HOME="$(mktemp -d)" lua "$DIR/worklist-cap.test.lua"'
S "== lua: My List -- a check-off doesn't re-decode the whole store (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/worklist-perf.test.lua"'
S "== lua: My List -- one tab per project across worktrees (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/worklist-worktrees.test.lua"'
S "== lua: a session working in another worktree (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/tab-worktree.test.lua"'
S "== lua: no keystrokes into a window shared by several sessions (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/shared-window.test.lua"'
S "== lua: phone spawn -- one Remote Control server per chosen project: restarted with backoff, stopped (only it) when turned off, found again after a reload; its sessions get no keystrokes (pure + behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/phone-spawn.test.lua"'
S "== lua: readiness before typing -- automated sends wait for a session that can take them (behavioral, stubbed hs + kitty) ==" 'HOME="$(mktemp -d)" lua "$DIR/readiness.test.lua"'
S "== lua: a leftover claude process with no tab is marked, and End stops only it (behavioral, stubbed hs + ps) ==" 'HOME="$(mktemp -d)" lua "$DIR/tabless.test.lua"'
S "== lua: a card stuck at a status it no longer has -- a dismissed prompt, Clear status (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/clear-status.test.lua"'
S "== lua: batch driving -- one approval, unit tabs, merges on the grant (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/fleet.test.lua"'
S "== lua: ready to merge -- review, one merge per repo, Not yet (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/merge-request.test.lua"'
S "== lua: the merge review after a Not yet -- the delta and the diff parsed, the real git lines, line notes as one note (pure core) ==" 'lua "$DIR/review-delta.test.lua"'
S "== lua: the merge review after a Not yet -- diffs as background tasks, seen marks and notes saved, Not yet carries them (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/review-delta-wiring.test.lua"'
S "== lua: token totals -- each message once, subagents included, 1-hour cache priced (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/usage-totals.test.lua"'
S "== lua: commit stats -- one count at a time, cached, a hung one reclaimed (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/commits-refresh.test.lua"'
S "== lua: Shepherd answers -- a held question answered from the card (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/ask.test.lua"'
S "== lua: Claude Code's own prompts and plans answered on the card -- a file bound to the nonce on disk, never keystrokes (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/native.test.lua"'
S "== lua+sh: a session's files are reaped by BOTH removers, parked and torn ones too (behavioral) ==" 'HOME="$(mktemp -d)" lua "$DIR/reap-session-files.test.lua"'
S "== node: the answer form (behavioral, runs the shipped form helpers) ==" 'node "$DIR/ask-form.test.js"'
S "== node: a card waiting on Adam says Needs you (behavioral, runs the shipped status helpers) ==" 'node "$DIR/needs-you.test.js"'
S "== node: a finished card says how its turn ended (behavioral, runs the shipped turnTail) ==" 'node "$DIR/turn-label.test.js"'
S "== node: a card waiting out auto-continue's back-off says so (behavioral, runs the shipped backoffTail) ==" 'node "$DIR/backoff-hint.test.js"'
S "== node: ⌘V lands in the focused field, not the nudge box (behavioral, runs the shipped paste helpers) ==" 'node "$DIR/paste-target.test.js"'
# 2026-10-20: Deno is being retired. The demo runs on Node alone, so this runs it with every Deno
# directory taken off PATH: anything that still reached for deno would fail here.
S "== node: the worktree demo's setup and check (demo/), with no Deno on PATH ==" '(cd "$DIR/.." && PATH="$(printf '\''%s'\'' "$PATH" | tr '\'':'\'' '\''\n'\'' | grep -v -i '\''deno'\'' | paste -sd: -)"  node --test demo/setup_test.ts)'
S "== lua: New worktree tab opens a prefilled Claude tab, never a keystroke (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/new-worktree-tab.test.lua"'
S "== lua: a new session in a window that already has a Claude tab gets its own tab (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/spawn-open-window.test.lua"'
S "== lua: handoff notes -- written on the done edge, left for a respawn, pruned after 14 days (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/handoff.test.lua"'
S "== bash: the session mailbox -- a message handed over at the turn end or the next start, once (cc-status.sh) ==" 'bash "$DIR/mailbox.test.sh"'
S "== bash: an idle session's mail wakes it in the background, no typing (cc-rewake.sh) ==" 'bash "$DIR/rewake.test.sh"'
S "== bash: Stop guards -- a turn that ends asking Adam in prose is sent back once, to ask with AskUserQuestion (cc-status.sh) ==" 'bash "$DIR/stop-guards.test.sh"'
S "== bash: a loosened test is a red flag too, and a turn that says done over TODO.md lines it added and left open is sent back once (cc-status.sh, red-flag-lines.tsv) ==" 'bash "$DIR/guard-flags.test.sh"'
S "== lua: the merge checker's scan catches a loosened test -- suppressions, CI bypasses, raised timeouts, swallowed errors, snapshots without their test (red-flag-lines.tsv); the open-items switch ==" 'lua "$DIR/guard-flags.test.lua"'
S "== lua: the session mailbox -- sent whole, typed only where typing is allowed, else waiting (behavioral, stubbed hs + kitty) ==" 'HOME="$(mktemp -d)" lua "$DIR/mailbox.test.lua"'
S "== node: a card whose Shepherd message is waiting says so (behavioral, runs the shipped mailboxTail) ==" 'node "$DIR/mailbox-hint.test.js"'
S "== lua: the merge checker -- a headless review per request, one per repo, a pass before a delegated merge (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/checker.test.lua"'
S "== node: the merge checker's line in the review (behavioral, runs the shipped checkerText) ==" 'node "$DIR/checker-view.test.js"'
S "== lua: the story-aware checker -- the plan's story checks a branch adds or ticks go to the checker as data, answered per check (delivered, a test) as a report that never moves the verdict; a green gate says how many tests its runner's summary shows, none, or couldn't tell (pure + behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/story-checker.test.lua"'
S "== node: the story checks in the checker's line and a green gate's test count in the review (behavioral, runs the shipped checkerText / gateTestsText) ==" 'node "$DIR/story-checker-view.test.js"'
S "== node: the Speed tab -- headline numbers this week / last week / 4-week average with better-or-worse arrows, weekly bars, changelog markers, project rows, before/after a marker, everything escaped (behavioral, runs the shipped speedHtml, 2026-12-14) ==" 'node "$DIR/speed-tab.test.js"'
S "== node: each card says what its session is working on, the tool running and the skill in use (behavioral, runs the shipped workingOnHtml) ==" 'node "$DIR/working-on.test.js"'
S "== lua: the working-on label is read from the tick's own tail, again only when the transcript changes (behavioral, runs the shipped FX.workingOnFor) ==" 'lua "$DIR/working-on.test.lua"'
S "== browser: the working-on line keeps its label on one line inside a default-width card (real Chromium, geometry) ==" 'node "$DIR/working-on.browser.test.js"'
S "== lua: automation dry run and trace -- every automatic effect through one door, a dry run acts on nothing (behavioral, stubbed hs + FX recorder) ==" 'HOME="$(mktemp -d)" lua "$DIR/automation-trace.test.lua"'
S "== node: the Automation trace's rows -- acted / would / refused, ×N, every field escaped -- and Settings' dry-run switches (behavioral, runs the shipped JS) ==" 'node "$DIR/trace-view.test.js"'
S "== lua: the red-first proof -- a unit's changed tests on the merge-base without its fix, in the gate lane, split from the base tip's own failures (behavioral, stubbed hs + a real git repo) ==" 'HOME="$(mktemp -d)" lua "$DIR/redfirst.test.lua"'
S "== node: the red-first proof's line in the merge review (behavioral, runs the shipped redFirstText) ==" 'node "$DIR/redfirst-view.test.js"'
S "== lua: gate blame -- a red gate's command again at the merge-base, behind the gates that judge a merge, split into main's failures and the branch's (behavioral, stubbed hs + a real git repo) ==" 'HOME="$(mktemp -d)" lua "$DIR/gateblame.test.lua"'
S "== lua: the main-green check -- a request runs the repo's merge gate in its main checkout, in the gate lane; red raises one banner, a card flag and a coach-log entry, green clears it, couldn't-run never reds (behavioral, stubbed hs + a real git repo) ==" 'HOME="$(mktemp -d)" lua "$DIR/maingreen.test.lua"'
S "== lua: Remote Control on every card -- a session file with no bridgeSessionId shows a chip, and a VS Code tab alone in its window gets /remote-control once past the grace, never a shared window or one that's in (behavioral, stubbed hs + a temp session registry) ==" 'HOME="$(mktemp -d)" lua "$DIR/remote-control.test.lua"'
S "== lua: a tab's rename is read once in the background, then only from the bytes a transcript grows by -- never a blocking grep of the whole file on the tick (behavioral, stubbed hs + a real transcript) ==" 'HOME="$(mktemp -d)" lua "$DIR/tab-title-scan.test.lua"'
S "== lua: the Compare tab's GitHub check -- nothing until the tab is opened, then background gh calls (4 at once) for who you are, each person's repos, commits and lines, once a day or on Refresh; a hung call is ended (behavioral, stubbed hs + a fake gh) ==" 'HOME="$(mktemp -d)" lua "$DIR/compare.test.lua"'
S "== node: the Compare tab's leaderboard -- ranked by the column clicked, a name opens their repos, This/Last week, the user list edits, everything escaped (behavioral, runs the shipped compareHtml / compareAct) ==" 'node "$DIR/compare-view.test.js"'
S "== node: a card's main-is-red flag, its failing lines in the tooltip, both escaped (behavioral, runs the shipped mainRedBadge) ==" 'node "$DIR/maingreen-badge.test.js"'
S "== bash: tests/run.sh runs just the files it is given (the red-first proof's runner) ==" 'bash "$DIR/run-files.test.sh"'
S "== bash: auto-compact with notes -- asked once per cycle past the due-at, told at PreCompact, handed back after (cc-status.sh) ==" 'bash "$DIR/compact.test.sh"'
S "== lua: auto-compact with notes -- the thresholds ([1m] too), the settings.json writer run for real, due-ats, Diagnostics (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/compact.test.lua"'
S "== node: a card with saved notes shows 📝, and the detail panel when they're next due (behavioral, runs the shipped notesLine) ==" 'node "$DIR/compact-notes.test.js"'
S "== node: the usage footer -- Anthropic's plan bars when either window comes back, else the local estimate saying why (behavioral, runs the shipped renderUsageFoot) ==" 'node "$DIR/usage-foot.test.js"'
S "== lua: a finished session's background job keeps it Working however far back it started -- the read reaches back over the job window, never past its cap (behavioral, runs the shipped FX.jobsTail / FX.backgroundJobsFor on real files) ==" 'lua "$DIR/bg-jobs-tail.test.lua"'
S "== lua: overlap radar + blockedBy -- a batch's order (unknown slug, cycle, old files), waits at the tab and the merge, the radar's parser on literal merge-tree output and a real repo ==" 'lua "$DIR/overlap.test.lua"'
S "== lua: the overlap radar's wiring -- one background scan per repo on its own timer (never the tick), cached, reclaimed when hung, stamped on worktree tiles (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/radar-refresh.test.lua"'
S "== lua: branch diff -- what a worktree did since it branched: the scan's parser (-z lists, renames, binary, uncommitted, new files), the chip, the Changes tab's payload, when to rescan, the Instances row, and the real program on a real repo ==" 'lua "$DIR/branch-diff.test.lua"'
S "== lua: the branch diff's wiring -- a background scan per repo on its own timer and after a status write (never the tick), the chip on worktree tiles and Instances rows, the Changes tab's branch view and merge-base diffs, the main checkout's plain view (stubbed hs) ==" 'lua "$DIR/branch-diff-panel.test.lua"'
S "== node: the branch diff as the panel draws it -- the card's and the Instances row's chip, the Changes tab's commits and per-file +/- lines, every git word escaped (behavioral, runs the shipped functions) ==" 'node "$DIR/branch-diff-view.test.js"'
S "== lua: coverage index -- a batch's issue list, covers and triage (all covered, uncovered, triaged, a bad id, old files) ==" 'lua "$DIR/coverage.test.lua"'
S "== node: the batch review lists uncovered issues as text and disables Approve until every issue is covered or triaged (behavioral, runs the shipped renderBatch) ==" 'node "$DIR/coverage-view.test.js"'
S "== lua: brief pre-flight -- risky asks in a batch's full briefs (force push, push to main, deleting or skipping tests, rm -rf, secrets, CI/deploy), negation-aware, on the table cc-fleet.sh's jq is held to; two units citing one file, two hook-wiring units; advisory in the review ==" 'lua "$DIR/brief-flags.test.lua"'
S "== node: the batch review shows the pre-flight's line and rows as text while proposed, and never disables Approve (behavioral, runs the shipped renderBatch) ==" 'node "$DIR/brief-flags-view.test.js"'
S "== lua: worktree leases -- lowest free port of the range, reused after release, env file in the worktree's git dir, stamped by the tick, released by the sweep (behavioral, runs the shipped FX block on a real worktree) ==" 'lua "$DIR/leases.test.lua"'
S "== node: a card shows its worktree's leased :PORT, the database path in the tooltip, both escaped (behavioral, runs the shipped leaseBadge) ==" 'node "$DIR/lease-badge.test.js"'
S "== node: a phone-spawn project's card shows its 📱 chip, a session the app started says so, both escaped (behavioral, runs the shipped phoneBadge) ==" 'node "$DIR/phone-badge.test.js"'
S "== lua: where the time went -- turns, retries, exits and tokens folded from literal and scrubbed transcripts, the index's plan, the tick's episodes as ledger events, the view's callouts ==" 'lua "$DIR/time-lost.test.lua"'
S "== lua: the time index's wiring -- its own timer (never the tick), only what changed read in a background task, a hung pass reclaimed; waits ledgered when they end; the view's payload (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/time-index.test.lua"'
S "== node: the Time view renders its callouts and cards, every session word escaped (behavioral, runs the shipped timeLostHtml) ==" 'node "$DIR/time-view.test.js"'
S "== lua: On purpose -- a repo's DECISIONS.md parsed, an entry added through the hash-guarded save, the checker and the handoff note reading it (behavioral, stubbed hs + git) ==" 'HOME="$(mktemp -d)" lua "$DIR/onpurpose.test.lua"'
S "== lua: requirement ids and the merge receipt -- REQ-NNN per repo, never reused, a racing writer never loses an id (temp + mv), the add guard, the receipt on literal request/facts fixtures, display only ==" 'lua "$DIR/reqs.test.lua"'
S "== node: the merge receipt's text -- source, the requester's words, tests by layer, evidence, known issues (behavioral, runs the shipped receiptText) ==" 'node "$DIR/receipt-view.test.js"'
S "== lua: cross-repo tickets -- offered to the target repo's least-busy live session through the mailbox, reclaimed after 45 min or when its holder is gone, news to each side, the card and the board (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/ticket.test.lua"'
S "== bash: cc-ticket.sh -- file/take/reply/close/wait, the claim race, the 45-minute reclaim (injected clock), SessionEnd and SessionStart ==" 'bash "$DIR/ticket.test.sh"'
S "== node: the Tickets board and the card's badge, every session word escaped, a click sends only the id or the card's key (behavioral, runs the shipped ticketRowsHtml) ==" 'node "$DIR/tickets-view.test.js"'
S "== lua: crossings -- a ticket, reply or close for another project held on its author's card until Adam approves it (edited if he likes), Shepherd the only publisher, a Deny's note to the author (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/cross.test.lua"'
S "== bash: crossings -- cc-ticket.sh leaves requests for Adam, a third repo can't take or show a ticket, a session's project is where it launched, notes at the next start, the removers ==" 'bash "$DIR/cross.test.sh"'
S "== node: a crossing's review on the card and the board -- edits survive the refresh, a click sends the id and Adam's text, every session word escaped (behavioral, runs the shipped renderCrossing) ==" 'node "$DIR/cross-view.test.js"'
S "== bash: the find-only audit's own hook -- a playwright call naming a file is denied, one without passes silently; the settings and MCP config are valid JSON ==" 'bash "$DIR/audit-preset.test.sh"'
S "== lua: the find-only audit -- the chip's spawn (dontAsk, one writable file, settings + MCP config written under ~/.claude) and its findings imported into My List (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/audit-preset.test.lua"'
S "== node: the 🔍 Audit chip posts only the preset and folder; a finding's chip on My List, escaped (behavioral, runs the shipped auditSpawn / wlAuditChip) ==" 'node "$DIR/audit-findings-view.test.js"'
S "== lua: how often each skill works -- skill runs folded by the time index from literal transcripts (Skill tool_use, slash-skill, nested, subagent, still running), incrementally; the ok-rate with and without hand labels; the labels file ==" 'lua "$DIR/skill-outcomes.test.lua"'
S "== lua: skill runs wired -- the index's background pass, the 🔌 payload, re-pushed only while the viewer is open, a label written atomically, the session remover leaving the labels (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/skill-runs.test.lua"'
S "== node: the 🔌 viewer's runs chip and list, labelled by a click, every session word escaped (behavioral, runs the shipped mkRunsHtml/mkRunRow) ==" 'node "$DIR/skill-runs-view.test.js"'
S "== lua: the coach -- the digest on literal transcripts (sections, the 30KB cap), the scan, the proposal parser (bad JSON couldn't run), Apply's refusals (hash moved, dirty file), a commit of CLAUDE.md alone (temp repo), the weekly catch-up clock, a lost run retried (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/coach.test.lua"'
S "== bash: a lesson for the coach -- one line filed for the repo's main checkout, from a worktree too, refusals outside a repo (cc-lesson.sh) ==" 'bash "$DIR/lesson.test.sh"'
S "== node: the Coach overlay and the card's chip, every suggested word escaped, a click sends only the root and a number (behavioral, runs the shipped coachRowsHtml) ==" 'node "$DIR/coach-view.test.js"'
S "== node: the ▶ live run chip on My List -- only a real flag shows it, no item text reaches it, never a done claim (behavioral, runs the shipped wlLiveRunChip) ==" 'node "$DIR/live-run-view.test.js"'
S "== node: My List -- the ▶ live run lines: chip on every one, [~] in To verify, the toggle gone (real browser) ==" 'node "$DIR/worklist-liverun.browser.test.js"'
S "== lua: the scheduled-tasks lock verdict -- literal locks plus ps and git output: live, dead pid, reused pid (another start time), committed, held by another card, malformed JSON, the per-HEAD cache, the fix text ==" 'lua "$DIR/schedlock.test.lua"'
S "== lua: the scheduled-tasks lock probe -- one background ps + git per refresh on real folders, never the tick, stamped on every tile of the card, git asked again only when HEAD moves, hung/failed/disabled (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/schedlock-refresh.test.lua"'
S "== node: a card's lock badge shows what's wrong with the fix in its tooltip, both escaped (behavioral, runs the shipped schedLockBadge) ==" 'node "$DIR/schedlock-badge.test.js"'
S "== lua: Claude Code compatibility -- the version trigger (new, same, unreadable), each check on literal and real fixtures (no message.usage, a missing session field, an unknown hook event), the check's shell command run for real, the once-per-version alert, Diagnostics (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/compat.test.lua"'
S "== lua: Diagnostics says when the headless claude is older than the sessions' -- versions read from --version output, the session files and extension folders; the row for each case; one background --version per binary, cached, retried, its backstop (stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/claude-drift.test.lua"'
S "== node: Diagnostics' section header -- where the compatibility rows start, escaped (behavioral, runs the shipped doctorRowsHtml) ==" 'node "$DIR/diagnostics-sections.test.js"'
S "== lua: the fleet-idle alert -- one banner (plus an ntfy push) once every local session has been idle for alerts.idleMinutes, re-armed only when one works again, an interrupted turn idle and a quiet one not, spoken through hs.speech when alerts.voice is on (pure + behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/fleet-idle.test.lua"'
S "== lua: the main moved notice -- who hears (live sibling worktrees whose files overlap the merge), the message, the verify's @@files and the radar's one-worktree scan on real repos, then the verified edge to the sibling's inbox: turn-end only (never typed), once per merged sha on disk across a reload (pure + behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/main-moved.test.lua"'
S "== bash: a checklist run's reports -- done and blocked for the run and item a brief names, refusals, the record core.parseRunReport reads (cc-run.sh) ==" 'bash "$DIR/checklist-run.test.sh"'
S "== bash: the project plan -- each story's stage from the TODO.md lines that lead with its id and Adam's own My List marks, archive included; read-only; a session reads only its own project (cc-pm.sh) ==" 'bash "$DIR/pm.test.sh"'
S "== bash: story states -- _(after ...)_ waits until those are Verified, _(dropped ...)_ and _(parked ...)_ leave the counts; the spec's milestones; the To verify lane with its marks (cc-pm.sh) ==" 'bash "$DIR/pm-states.test.sh"'
S "== lua: story states, Lua side -- core.parsePlanStatus clamps them, the card chip leaves dropped and parked stories out, the Plan tab draws them (pure + source pins) ==" 'lua "$DIR/pm-states.test.lua"'
S "== lua: a project's plan is its main checkout's -- the stories tab from a subfolder, a worktree, a branch-only copy, a plain folder; a save lands in the file that was loaded (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/plan-root.test.lua"'
S "== lua: the Plan view's data -- cc-pm.sh in a background task, one run per project, kept a few seconds, a failed run leaves no status (behavioral, stubbed hs running the real script) ==" 'HOME="$(mktemp -d)" lua "$DIR/plan-panel.test.lua"'
S "== bash: the /pm skill -- its frontmatter and marker, every file listed in SHIPPED, and its format examples read by cc-pm.sh as the stages it says they are (skills/pm) ==" 'bash "$DIR/skill-pm.test.sh"'
S "== bash: a new project -- the owners a repo can go under, the folder, its first commit on main and its repo pushed; a taken name, an unreachable GitHub or a folder with files refuses before anything is made (cc-newproject.sh, fake gh) ==" 'bash "$DIR/newproject.test.sh"'
S "== lua: Start new project's wizard, Lua side -- the check as he types (a stat, no process), the owners and the create in background tasks, one create at a time, the session started on /pm init in the new folder, a refusal starting nothing, a closed dialog starting no session (behavioral, stubbed hs running the real script against a fake gh) ==" 'HOME="$(mktemp -d)" lua "$DIR/new-project-panel.test.lua"'
S "== node: Start new project's wizard logic -- which fields show at each step, when Next is allowed, the owner list, the summary, what Create sends (behavioral, runs the shipped functions) ==" 'node "$DIR/new-project-wizard.test.js"'
S "== node: Start new project's wizard walked in a real browser -- the four steps, Lua's answers, a refusal back to its step, gh signed out, nothing overflowing at 380px (real browser) ==" 'node "$DIR/new-project-wizard.browser.test.js"'
S "== lua: Run selected -- a run of what can run, each item's tab opened with its brief typed in (never a key), the box or its own session's report, Adam's checkmark by the run, one run per repo, live-run / Stop (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/worklist-runner.test.lua"'
S "== node: My List Run selected -- ▶ Run… picks nothing preselected, Run selected sends the tab and ids in tab order, the run bar, ✓ by run, escaped (real browser) ==" 'node "$DIR/worklist-runner.browser.test.js"'
S "== node: grey cards -- a live session with no status file drawn grey in its own row under the grid, busy/idle and why, no data-key, every field escaped (behavioral, runs the shipped hooklessCardHtml / ccHookless) ==" 'node "$DIR/hookless-card.test.js"'
S "== lua: past sessions -- a transcript's first prompt, folder and surface (whole lines, walked with find), its newest AI title, the capped newest-first scan plan, rows merged with the ledger, verified dead (no card, no live session file, no process using its id), the resume plan, the kept copy restored for real and never over a file (pure) ==" 'lua "$DIR/past-sessions.test.lua"'
S "== lua: past sessions' wiring -- History's background scan (never the tick), Resume refused for a live or still-resumed session, a VS Code tab through FX.openClaudeTab's ?session= rule, claude -r for a terminal one, a kept-only session restored first (behavioral, stubbed hs) ==" 'HOME="$(mktemp -d)" lua "$DIR/past-sessions-wiring.test.lua"'
S "== node: past sessions in History -- prompt, title and size on a row, Resume only where Lua allows it, live and transcript-gone rows, the filter, Resume's click, escaped (behavioral, runs the shipped functions) ==" 'node "$DIR/past-sessions-view.test.js"'

# ---- run them ----
export DIR
JOBS="$TEST_JOBS"
case "$JOBS" in ''|*[!0-9]*|0) JOBS=6 ;; esac
N=${#SUITE_H[@]}
OUTD="$(mktemp -d)"
trap 'rm -rf "$CC_TEST_LOCK" "$OUTD"; kill $(jobs -p) 2>/dev/null' EXIT
T0=$SECONDS
FAILED=(); RUN=(); printed=0

# start suite <i> in the background: its output in <i>.out, then "<exit> <seconds>" in <i>.rc
start_suite() {
  ( s=$SECONDS
    bash -c "${SUITE_C[$1]}" > "$OUTD/$1.out" 2>&1
    rc=$?
    echo "$rc $(( SECONDS - s ))" > "$OUTD/$1.rc.tmp" && mv "$OUTD/$1.rc.tmp" "$OUTD/$1.rc" ) &
  RUN[${#RUN[@]}]="$1"
}
# drop the finished ones from RUN
reap() {
  local k keep=()
  for k in ${RUN[@]+"${RUN[@]}"}; do [ -f "$OUTD/$k.rc" ] || keep[${#keep[@]}]="$k"; done
  RUN=(${keep[@]+"${keep[@]}"})
}
# print every suite whose result is in, whole and in list order, up to the first still running
flush() {
  local rc secs
  while [ "$printed" -lt "$N" ] && [ -f "$OUTD/$printed.rc" ]; do
    read -r rc secs < "$OUTD/$printed.rc"
    echo "${SUITE_H[$printed]}"
    cat "$OUTD/$printed.out"
    echo "   ⏱ ${secs}s"
    echo ""
    printf '%s\t%s\n' "$secs" "${SUITE_H[$printed]}" >> "$OUTD/times"
    if [ "$rc" -ne 0 ]; then fail=1; FAILED[${#FAILED[@]}]="${SUITE_H[$printed]}"; fi
    printed=$((printed + 1))
  done
}

# the ones that share the machine, JOBS at a time
i=0
while [ "$i" -lt "$N" ]; do
  if [ "${SUITE_S[$i]}" != "serial" ]; then
    reap
    while [ "${#RUN[@]}" -ge "$JOBS" ]; do flush; sleep 0.2; reap; done
    start_suite "$i"
  fi
  i=$((i + 1))
done
reap
while [ "${#RUN[@]}" -gt 0 ]; do flush; sleep 0.2; reap; done
flush
# then the ones that run alone
i=0
while [ "$i" -lt "$N" ]; do
  if [ "${SUITE_S[$i]}" = "serial" ]; then
    start_suite "$i"; wait; reap; flush
  fi
  i=$((i + 1))
done
flush

# a green run on clean code is remembered -- only if the code is still that same code now
if [ "$fail" -eq 0 ] && [ -n "$CC_PASS_TREE" ] && [ "$(cc_pass_tree)" = "$CC_PASS_TREE" ]; then
  cc_checks="$(cat "$OUTD"/*.out 2>/dev/null | grep -oE '^-- [^:]+: [0-9]+ run' | awk '{ s += $(NF - 1) } END { print s + 0 }')"
  if mkdir -p "$CC_PASS_DIR" 2>/dev/null; then
    printf '%s %s %s\n' "$(date +%s)" "$cc_checks" "$(cd "$DIR/.." && pwd)" > "$CC_PASS_DIR/$CC_PASS_TREE.tmp.$$" \
      && mv "$CC_PASS_DIR/$CC_PASS_TREE.tmp.$$" "$CC_PASS_DIR/$CC_PASS_TREE"
    find "$CC_PASS_DIR" -type f -mtime +30 -exec rm -f {} + 2>/dev/null   # old passes go after a month
  fi
fi
echo "⏱ $N suites in $(( SECONDS - T0 ))s, $JOBS at a time. Slowest:"
sort -rn "$OUTD/times" 2>/dev/null | head -n 5 | while IFS="$(printf '\t')" read -r s h; do echo "   ${s}s  $h"; done
echo ""
if [ "$fail" -eq 0 ]; then
  echo "✅ ALL GREEN"
else
  echo "❌ SOME TESTS FAILED"
  for h in "${FAILED[@]}"; do echo "   ❌ $h"; done
fi
exit $fail
