// plan-view.test.js - BEHAVIORAL: the Plan view's own words and markup (2026-12-05).
//
// Adam has no project manager; the stories tab only ever listed stories. It is the Plan view now:
// each story shows its id, its stage and how many of its checks are ticked and checked off. The
// stage itself comes from cc-pm.sh (the panel never computes one); what the panel owns is the id
// it reads off a story's text, the labels, and the HTML. Runs the REAL shipped functions sliced out
// of claude-dashboard.lua (the worklist-lanes.test.js pattern), the id reader against
// tests/fixtures/plan-lines.tsv -- the table cc-pm.sh and core.planLeadIds answer to as well.
//
// Usage: node tests/plan-view.test.js [path/to/claude-dashboard.lua]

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
function finish() {
  console.log("-- plan-view.test.js: " + run + " run, " + failed + " failed --");
  process.exit(failed ? 1 : 0);
}

const src = fs.readFileSync(DASH, "utf8");
function slice(startNeedle, endNeedle) {
  const i = src.indexOf(startNeedle);
  if (i < 0) return null;
  const j = src.indexOf(endNeedle, i);
  if (j < 0) return null;
  return src.slice(i, j + endNeedle.length);
}
const NAMES = ["planArr", "storyLeadId", "storyBody", "planChipHtml", "planCountText", "planCheckBadge",
               "planChecksHtml", "planSummaryText", "planNotes", "planBadge"];
const parts = [];
let missing = [];
NAMES.forEach(function (n) {
  const s = slice("    function " + n + "(", "\n    }\n");
  if (s === null) missing.push(n); else parts.push(s);
});
const tables = slice("    var PLAN_STAGE = {", "\n") + (slice("    var PLAN_SUB = {", "\n") || "");
check("the panel ships the Plan view's helpers" + (missing.length ? "  (missing: " + missing.join(", ") + ")" : ""),
  missing.length === 0 && tables.indexOf("PLAN_STAGE") >= 0);
if (missing.length) finish();
// the panel's own esc(), so the markup below is escaped by the real thing
const escSrc = slice("    function esc(", "\n    }\n");
check("the panel ships esc()", escSrc !== null);
if (escSrc === null) finish();
const P = new Function(escSrc + "\n" + tables + "\n" + parts.join("\n")
  + "\nreturn { " + NAMES.map(function (n) { return n + ": " + n; }).join(", ") + ", PLAN_STAGE: PLAN_STAGE };")();

// ---- the id a story leads with: one grammar, three readers ----
const table = fs.readFileSync(path.join(__dirname, "fixtures", "plan-lines.tsv"), "utf8");
let n = 0;
table.split("\n").forEach(function (line) {
  const tab = line.indexOf("\t");
  if (tab < 0) return;
  const want = line.slice(0, tab), text = line.slice(tab + 1);
  if (!want) return;
  n++;
  eq("plan-lines.tsv: first lead id of " + JSON.stringify(text), P.storyLeadId(text), want === "-" ? "" : want.split(",")[0]);
});
check("the table was read (18+ rows)", n >= 18);
eq("a missing text leads with nothing", P.storyLeadId(null), "");
eq("a story's body is its text without the id", P.storyBody("US-012: As a **guest**, I want to pay."), "As a **guest**, I want to pay.");
eq("...also when it leads with two ids", P.storyBody("US-012, US-020: Paying sends both"), "Paying sends both");
eq("a story with no id keeps its whole text", P.storyBody("As a guest: I want a thing"), "As a guest: I want a thing");

// ---- the stage chip ----
const chip = P.planChipHtml({ id: "US-006", stage: "toverify", sub: "live", stalled: false }, true);
check("a To verify story waiting on a live run says so", chip.indexOf("To verify · needs live run") >= 0);
check("...with the stage as its class", chip.indexOf('class="pl-chip pl-toverify pl-toggle"') >= 0);
check("...and its id to open its checks by", chip.indexOf('data-plan="US-006"') >= 0);
check("a run's mark reads 'by run'", P.planChipHtml({ id: "US-7", stage: "toverify", sub: "run" }, true).indexOf("To verify · by run") >= 0);
check("a stalled story says stalled", P.planChipHtml({ id: "US-3", stage: "progress", stalled: true }, true).indexOf("In progress · stalled") >= 0);
check("a baseline story reads Shipped before plan", P.planChipHtml({ id: "US-1", stage: "baseline" }, true).indexOf("Shipped before plan") >= 0);
eq("every stage cc-pm.sh prints has a label", ["scoped", "planned", "progress", "toverify", "verified", "baseline"]
  .filter(function (s) { return !P.PLAN_STAGE[s]; }).join(","), "");
eq("a stage the panel has no word for draws nothing", P.planChipHtml({ id: "US-1", stage: 'x"><img src=x>' }, true), "");
eq("no stage at all draws nothing", P.planChipHtml({ id: "US-1" }, true), "");
check("an unknown sub-state is left off, not printed", P.planChipHtml({ id: "US-1", stage: "toverify", sub: "<b>" }, true).indexOf("<b>") < 0);
check("an id is escaped where it becomes an attribute",
  P.planChipHtml({ id: 'US-1" onclick="x', stage: "scoped" }, true).indexOf('onclick="x') < 0);
check("a chip that isn't a toggle carries no id", P.planChipHtml({ id: "F-01", stage: "scoped" }, false).indexOf("data-plan") < 0);

// ---- the counts beside it ----
const rows = [{ text: "a", box: "x", mark: "you" }, { text: "b", box: "~", mark: "none" }, { text: "c", box: " ", mark: "none" }];
eq("checks ticked in the file and checked off by you are counted apart", P.planCountText({ rows: rows }), "2/3 ticked · 1 ✔");
eq("a story with no checks shows no count", P.planCountText({ rows: [] }), "");
eq("...nor one whose rows aren't a list (an empty table can arrive as {})", P.planCountText({ rows: {} }), "");

// ---- a check row ----
eq("a check you checked off", P.planCheckBadge({ box: "x", mark: "you" }), "✔ you");
eq("a check a run marked is not yours", P.planCheckBadge({ box: "x", mark: "run" }), "✓ by run");
eq("a check whose My List item was cleared", P.planCheckBadge({ box: "x", mark: "gone" }), "cleared from My List");
eq("a check waiting on a live run", P.planCheckBadge({ box: "~", mark: "none" }), "▶ live run");
eq("a check a session ticked", P.planCheckBadge({ box: "x", mark: "none" }), "✓ auto");
eq("an open check", P.planCheckBadge({ box: " ", mark: "none" }), "☐ open");
const checks = P.planChecksHtml({ id: "US-002", rows: [{ text: "US-002: Mail <b>sent</b> & read", box: "x", mark: "none" }] });
check("a check's text is escaped", checks.indexOf("<b>") < 0 && checks.indexOf("&lt;b&gt;sent&lt;/b&gt; &amp; read") >= 0);
check("a story with no checks says where checks come from",
  P.planChecksHtml({ id: "US-005", rows: [] }).indexOf("TODO.md lines that lead with US-005:") >= 0);

// ---- the summary line and the notes under it ----
const plan = { plan: "ok", mylist: "ok",
  counts: { stories: 8, baseline: 0, scoped: 1, planned: 1, progress: 1, toverify: 4, verified: 1, stalled: 1, flows: 2, checks: 12, toClick: 7 },
  noId: ["x"], unlinked: ["a", "b"], orphans: [{ id: "US-099", text: "t" }, { id: "US-099", text: "u" }], dupes: [],
  onBranch: [{ branch: "feat/<x>", count: 2 }] };
eq("the summary counts stories by stage, leaving out the empty ones",
  P.planSummaryText(plan), "8 stories · 1 verified · 4 to verify · 1 in progress · 1 planned · 1 scoped · 1 stalled");
eq("no plan: no summary", P.planSummaryText({ plan: "no-ids", counts: {} }), "");
eq("no answer yet: no summary", P.planSummaryText(null), "");
const notes = P.planNotes(plan).join(" | ");
check("the notes say how many checks wait on your click", notes.indexOf("7 of 12 checks wait on your click") >= 0);
check("...name an id no story declares, once", notes.indexOf("US-099") >= 0 && notes.indexOf("US-099, US-099") < 0);
check("...count stories with no id", notes.indexOf("1 story has no id") >= 0);
check("...count open items with no story", notes.indexOf("2 open TODO items serve no story") >= 0);
check("...and checks waiting on a branch", notes.indexOf("2 checks wait on branch feat/<x>") >= 0);
check("a project My List hasn't imported says nothing can read Verified",
  P.planNotes({ plan: "ok", mylist: "not-enrolled", counts: {} }).join(" ").indexOf("nothing can read Verified") >= 0);
check("stories with no ids are told how to get a plan, in words, never a button",
  P.planNotes({ plan: "no-ids", mylist: "ok", counts: {}, noId: ["a", "b"] }).join(" ").indexOf("/pm init") >= 0);
eq("no answer yet: no notes", P.planNotes(null).length, 0);

// ---- the chip on the project card (it.plan, stamped by FX.stepPlan from core.planBadge) ----
const card = P.planBadge({ plan: { label: "📐 1/6 ✔ · 1 stalled", tip: 'Plan: 1 of 6 stories verified. Stalled 7+ days: US-003 "x" <y>.' } });
check("a card with a plan shows its chip", card.indexOf('class="plan-b"') >= 0 && card.indexOf("📐 1/6 ✔ · 1 stalled") >= 0);
check("...its tooltip escaped", card.indexOf('<y>') < 0 && card.indexOf("&quot;x&quot; &lt;y&gt;") >= 0);
check("...a label that came from a project's files is escaped too",
  P.planBadge({ plan: { label: "<img src=x>" } }).indexOf("<img") < 0);
eq("a card with no plan shows none", P.planBadge({ key: "k" }), "");
eq("a plan with no label shows none", P.planBadge({ plan: {} }), "");
eq("a plan that isn't one shows none", P.planBadge({ plan: "📐" }), "");
eq("no card: none", P.planBadge(null), "");

finish();
