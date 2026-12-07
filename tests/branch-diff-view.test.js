// branch-diff-view.test.js - BEHAVIORAL: what a worktree did since it branched, as the panel draws it
// (2026-12-07, mining round 5 #6).
//
// A session in a linked worktree: its card's badges row and its Instances row carry a "+N −M · K↑"
// chip (it.branchDiff / im.diff, core.branchDiffChip), and its Changes tab lists everything the
// branch did since it left the base -- commits, then every committed, uncommitted and new file with
// its +/- counts -- each opening its diff through the same colorDiff the plain view uses. Branch
// names, commit subjects and paths come from git: every one goes through esc(). Runs the REAL shipped
// functions sliced out of claude-dashboard.lua.
//
// Usage: node tests/branch-diff-view.test.js [path/to/claude-dashboard.lua]

const fs = require("fs");
const path = require("path");
const DASH = process.argv[2] || path.join(__dirname, "..", "claude-dashboard.lua");

let run = 0, failed = 0;
function check(name, cond) {
  run++;
  if (cond) { console.log("ok   - " + name); }
  else { failed++; console.log("FAIL - " + name); }
}
function eq(name, got, want) { check(name + "  (got=" + JSON.stringify(got) + " want=" + JSON.stringify(want) + ")", got === want); }
function done() { console.log("-- branch-diff-view.test.js: " + run + " run, " + failed + " failed --"); process.exit(failed ? 1 : 0); }

const src = fs.readFileSync(DASH, "utf8");
function slice(startNeedle, endNeedle) {
  const i = src.indexOf(startNeedle);
  if (i < 0) return null;
  const j = src.indexOf(endNeedle, i);
  if (j < 0) return null;
  return src.slice(i, j + endNeedle.length);
}
const escSrc = slice("    function esc(s){", "\n    }\n");
const summarySrc = slice("    function changeSummary(s, n){", "\n    }\n");
const colorSrc = slice("    function colorDiff(text){", "\n    }\n");
const chipSrc = slice("    function branchDiffChipHtml(d, cls){", "\n    }\n");
const badgeSrc = slice("    function diffBadge(it){", "\n    }\n");
const viewSrc = slice("    function branchChangesHtml(d, open, diffs){", "\n    }\n");
check("the panel ships branchDiffChipHtml", chipSrc !== null);
check("the panel ships diffBadge", badgeSrc !== null);
check("the panel ships branchChangesHtml", viewSrc !== null);
if (!(escSrc && summarySrc && colorSrc && chipSrc && badgeSrc && viewSrc)) done();

// eslint-disable-next-line no-new-func
const api = new Function(escSrc + "\n" + summarySrc + "\n" + colorSrc + "\n" + chipSrc + "\n" + badgeSrc + "\n" + viewSrc
  + "\nreturn { branchDiffChipHtml, diffBadge, branchChangesHtml };")();

// ---- the chip (card badge and Instances row) ----
eq("no scan: no badge", api.diffBadge({ key: "k" }), "");
eq("a null card: nothing", api.diffBadge(null), "");
const b = api.diffBadge({ branchDiff: { text: "+18 −3 · 2↑", title: "Since it left main: 2 commits" } });
check("the card's badge reads +N −M · K↑", b.indexOf(">+18 −3 · 2↑</span>") >= 0);
check("...in its own class", b.indexOf('<span class="bdiff-b"') === 0);
check("...its tooltip says what it counts", b.indexOf('title="Since it left main: 2 commits"') >= 0);
const evil = api.diffBadge({ branchDiff: { text: "<img src=x onerror=alert(1)>", title: '"><script>alert(2)</script>' } });
check("a hostile chip never reaches the HTML raw", evil.indexOf("<img") < 0 && evil.indexOf("<script>") < 0);
eq("an Instances row with no chip gets nothing", api.branchDiffChipHtml(null, "in-diff"), "");
check("an Instances row's chip has its own class", api.branchDiffChipHtml({ text: "+1 −0" }, "in-diff").indexOf('<span class="in-diff"') === 0);

// ---- the Changes tab's branch view ----
const D = {
  branch: { base: "main", head: "feat/a", mb: "ccccccc", ahead: 2,
            commits: [{ h: "abc1234", s: "Add the chip" }, { h: "def5678", s: "Wire the tab" }] },
  files: [
    { path: "README.md", mark: "M", cls: "mod", add: 3, del: 0, tag: "uncommitted" },
    { path: "app.lua", mark: "M", cls: "mod", add: 10, del: 2 },
    { path: "logo.png", mark: "A", cls: "add", add: 0, del: 0, bin: true },
    { path: "new name.txt", orig: "old name.txt", mark: "R", cls: "ren", add: 1, del: 1 },
    { path: "new.lua", mark: "?", cls: "untracked", add: 4, del: 0, tag: "new" },
  ],
  summary: { modified: 2, added: 1, renamed: 1, untracked: 1 },
  totals: { add: 18, del: 3 },
};
const h = api.branchChangesHtml(D, {}, {});
check("the head names the base and the fork point", h.indexOf("Since main") >= 0 && h.indexOf("ccccccc") >= 0);
check("...the commits and the totals", h.indexOf("2 commits") >= 0 && h.indexOf("+18") >= 0 && h.indexOf("−3") >= 0);
check("...and keeps the Refresh button", h.indexOf('onclick="refreshChanges()"') >= 0);
check("each commit is listed", h.indexOf("abc1234") >= 0 && h.indexOf("Add the chip") >= 0 && h.indexOf("Wire the tab") >= 0);
check("each file is listed with its mark", h.indexOf(">app.lua") >= 0 && h.indexOf('class="ch-mark mod">M</span>') >= 0);
check("...and its +/- counts", h.indexOf('<span class="ch-add">+10</span>') >= 0 && h.indexOf('<span class="ch-del">−2</span>') >= 0);
check("a rename shows its old path", h.indexOf("← old name.txt") >= 0);
check("a binary file says so instead of counts", /logo\.png[\s\S]*?bin/.test(h));
check("an uncommitted file is tagged", h.indexOf('<span class="ch-tag">uncommitted</span>') >= 0);
check("a new file is tagged", h.indexOf('<span class="ch-tag">new</span>') >= 0);
check("each row opens its diff by index (a controlled integer)", h.indexOf('onclick="toggleChangeFile(1)"') >= 0);
const opened = api.branchChangesHtml(D, { "app.lua": true }, { "app.lua": "diff --git a/app.lua b/app.lua\n+x\n-y" });
check("an opened file shows its diff through colorDiff", opened.indexOf('<div class="ch-diff">') >= 0
      && opened.indexOf('<span class="da">+x</span>') >= 0 && opened.indexOf('<span class="dd">-y</span>') >= 0);
check("...and one still loading says so", api.branchChangesHtml(D, { "new.lua": true }, {}).indexOf("Loading diff") >= 0);

const none = api.branchChangesHtml({ branch: { base: "main", mb: "ccccccc", ahead: 0, commits: [] }, files: [], summary: {}, totals: { add: 0, del: 0 } }, {}, {});
check("a branch with nothing yet says so", none.indexOf("No commits yet") >= 0 && none.indexOf("Nothing changed since") >= 0);
const cut = api.branchChangesHtml(Object.assign({}, D, { branch: Object.assign({}, D.branch, { cut: true }) }), {}, {});
check("a cut list says it was cut", cut.indexOf("only the first") >= 0);

const hostile = api.branchChangesHtml({
  branch: { base: "<b>main</b>", head: "x", mb: "<i>", ahead: 1, commits: [{ h: "<u>", s: "<img src=x onerror=alert(1)>" }] },
  files: [{ path: "<script>alert(1)</script>", orig: '"><svg onload=alert(2)>', mark: "<M>", cls: 'x" onclick="alert(3)', add: "<9>", del: 1, tag: "<t>" }],
  summary: {}, totals: { add: 1, del: 1 } }, {}, {});
check("git's words never reach the HTML raw", hostile.indexOf("<script>") < 0 && hostile.indexOf("<img") < 0
      && hostile.indexOf("<svg") < 0 && hostile.indexOf("<b>") < 0 && hostile.indexOf("<u>") < 0 && hostile.indexOf("<t>") < 0);
check("...not even a class or a count", hostile.indexOf('onclick="alert(3)') < 0 && hostile.indexOf("<9>") < 0);

// ---- wiring: the tab picks the branch view, the card and the Instances row show the chip ----
check("the Changes tab draws the branch view for a branch payload",
      src.indexOf("if(d.branch){ box.innerHTML = branchChangesHtml(d, CH_OPEN, CH_DIFFS); return; }") >= 0);
check("the card's badges row carries the chip", /function badgesHtml\(it\)\{[\s\S]*?b \+= diffBadge\(it\);/.test(src));
check("the Instances row carries the chip", src.indexOf("branchDiffChipHtml(im.diff, \"in-diff\")") >= 0);

done();
