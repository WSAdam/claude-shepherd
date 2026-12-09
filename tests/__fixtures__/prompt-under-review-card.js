// prompt-under-review-card.js - the card Adam could not approve on (2026-12-09), with its SHAPE and
// sizes kept and its words made neutral (this repo is public): a VS Code session sharing its window,
// a hands-free gate waiting on a long shell command, and its merge already approved -- so the
// checker's verdict (12 story checks, 7 more, a finding, 6 red flags) had moved out of the review's
// capped body into #d-checker, which has no cap, and pushed the Approve row off the panel.
"use strict";

const checks = [];
for (let i = 1; i <= 12; i++) {
  checks.push({
    box: "x",
    text: "US-063: Dry Run check " + i + " keeps its write on the Dry Run record and sends nothing (lib/module-" + i + ".ts)",
    delivered: "yes", test: "yes",
    evidence: "lib/module-" + i + ".test.ts:" + (40 + i) + "; lib/module-" + i + ".ts:" + (100 + i * 7) + " dryRunActive() check before the send",
  });
}

function card(now) {
  return {
    key: "dryrun1", name: "dry-run", label: "dry-run", status: "approval", gate: "waiting",
    editor: "vscode", sharedWindow: 2, host_window: "1316", session_pid: "1831",
    since: now - 58, updated: now - 58, cwd: "/r/Sentinel/.claude/worktrees/dry-run",
    branch: "feat/dry-run", isMainWt: false, stackSize: 2,
    needsYou: "needs", needsYouSource: "gate",
    pending: { summary: 'G=/private/tmp/scratchpad/gate; rm -rf "$G"; mkdir -p "$G"; git archive HEAD | tar -x -C "$G"; '
      + 'ls -a "$G" | grep -c "^.env$"; echo "exported $(git rev-parse --short HEAD)"' },
    activity: "7257 passed, 0 failed. Now the project's pre-push gate for a worktree merge: a clean git archive export "
      + "with no .env, on CI's runtime version. Fetching that version into the scratchpad.",
    last_prompt: "<task-notification> <task-id>bv4trfk8p</task-id> <status>completed</status> "
      + "<summary>Background command \"Ask Shepherd for the merge review\" completed (exit code 0)</summary> </task-notification>",
    merge: {
      phase: "approved", line: "⇡ merging feat/dry-run into master", branch: "feat/dry-run", base: "master",
      summary: "US-063 Dry Run: one master-only /settings switch under which the team works live disputes while nothing "
        + "leaves the app. A file press keeps a Dry Run record on the dispute and never sets a filed field; every outside "
        + "write is held, with a banner on every page. Also fixes two gaps that now ask the writes toggle.",
      tests: "test: 7170 passed / 0 failed; check: clean; layout sweep on /settings: red (6 of 12 failing) then green 12 passing",
    },
    checker: {
      state: "done", verdict: "pass", costUsd: 0.72,
      summary: "All 12 delivery checks are present with tests; the lint suppressions and the apparent test-line removal are "
        + "each justified by existing patterns, and no real correctness defect was found.",
      findings: [{ file: "TODO.md", line: 2, issue: "a banner check cites the wrong file; delivery is correct", severity: "low" }],
      stories: { checks: checks, more: 7 },
      flags: [
        "test changed: 1 line(s) removed from lib/decline.test.ts",
        "lint/type check switched off in lib/portals/base.ts: // deno-lint-ignore no-explicit-any",
        "lint/type check switched off in routes/_middleware-dry-run.test.ts: // deno-lint-ignore no-explicit-any",
        "lint/type check switched off in routes/api/record-refund.integration.test.ts: // deno-lint-ignore no-explicit-any",
        "lint/type check switched off in routes/api/policy-dry-run.integration.test.ts: // deno-lint-ignore no-explicit-any",
        "lint/type check switched off in routes/api/dry-run-legacy.integration.test.ts: // deno-lint-ignore no-explicit-any",
      ],
    },
  };
}

module.exports = { card };
