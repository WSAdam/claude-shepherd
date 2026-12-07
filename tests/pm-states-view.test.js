// pm-states-view.test.js - BEHAVIORAL: the Plan tab's words for a story that waits, is dropped or is
// parked (mining round 5, 2026-12-07).
//
// cc-pm.sh reads a story's _(after US-012)_, _(dropped ...)_ and _(parked: when ...)_ notes into a
// `state` beside its derived stage. The panel owns only the labels and the markup: a waiting story
// reads "Planned · waiting on US-012", a dropped or parked one says so instead of a stage, and none of
// it is ever drawn unescaped. Runs the REAL shipped functions sliced out of claude-dashboard.lua (the
// plan-view.test.js pattern).
//
// Usage: node tests/pm-states-view.test.js [path/to/claude-dashboard.lua]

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
  console.log("-- pm-states-view.test.js: " + run + " run, " + failed + " failed --");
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
const NAMES = ["planArr", "planChipHtml", "planStateNote", "planCounted", "planSummaryText", "planNotes"];
const parts = [], missing = [];
NAMES.forEach(function (n) {
  const s = slice("    function " + n + "(", "\n    }\n");
  if (s === null) missing.push(n); else parts.push(s);
});
const tables = ["    var PLAN_STAGE = {", "    var PLAN_SUB = {", "    var PLAN_STATE = {"]
  .map(function (needle) { return slice(needle, "\n") || ""; }).join("\n");
check("the panel ships the Plan tab's state helpers" + (missing.length ? "  (missing: " + missing.join(", ") + ")" : ""),
  missing.length === 0 && tables.indexOf("PLAN_STATE") >= 0);
if (missing.length) finish();
const escSrc = slice("    function esc(", "\n    }\n");
const P = new Function(escSrc + "\n" + tables + "\n" + parts.join("\n")
  + "\nreturn { " + NAMES.map(function (n) { return n + ": " + n; }).join(", ") + " };")();

// ---- the chip (2026-12-07) ----
const waiting = P.planChipHtml({ id: "US-003", stage: "planned", state: "waiting", waitingOn: ["US-001", "US-002"] }, true);
check("a waiting story keeps its stage and says what it waits on", waiting.indexOf("Planned · waiting on US-001, US-002") >= 0);
check("...with its stage as its class", waiting.indexOf("pl-planned") >= 0);
const live = P.planChipHtml({ id: "US-3", stage: "toverify", sub: "live", state: "waiting", waitingOn: ["F-01"] }, true);
check("...after its sub-state", live.indexOf("To verify · needs live run · waiting on F-01") >= 0);
const dropped = P.planChipHtml({ id: "US-004", stage: "scoped", state: "dropped", stateNote: "nobody asked" }, true);
check("a dropped story reads Dropped, not its stage", dropped.indexOf(">Dropped<") >= 0 && dropped.indexOf("Scoped") < 0);
check("...classed as dropped", dropped.indexOf("pl-chip pl-dropped") >= 0);
const parked = P.planChipHtml({ id: "US-005", stage: "progress", state: "parked", stalled: true }, true);
check("a parked story reads Parked, never stalled", parked.indexOf(">Parked<") >= 0 && parked.indexOf("stalled") < 0);
check("a waiting id is escaped", P.planChipHtml({ id: "US-1", stage: "planned", state: "waiting", waitingOn: ["<img src=x>"] }, true)
  .indexOf("<img") < 0);
check("a state the panel has no word for draws the stage as before",
  P.planChipHtml({ id: "US-1", stage: "planned", state: "<b>x</b>" }, true).indexOf(">Planned<") >= 0);
check("waitingOn that isn't a list draws no waiting words",
  P.planChipHtml({ id: "US-1", stage: "planned", state: "waiting", waitingOn: "US-2" }, true).indexOf("waiting") < 0);

// ---- the note beside a dropped or parked story ----
eq("a dropped story's note is its date and why", P.planStateNote({ state: "dropped", stateDate: "2026-12-07", stateNote: "nobody asked" }), "2026-12-07: nobody asked");
eq("...or just the why", P.planStateNote({ state: "dropped", stateNote: "replaced by US-008" }), "replaced by US-008");
eq("a parked story's note is its when", P.planStateNote({ state: "parked", stateNote: "when a provider supports it" }), "when a provider supports it");
eq("...or says there's none", P.planStateNote({ state: "parked", stateNote: "" }), "no condition given");
eq("an active or waiting story has no note", P.planStateNote({ state: "waiting", stateNote: "x" }), "");
eq("...nor does no story", P.planStateNote(null), "");

// ---- counted: what an area's roll-up counts ----
eq("an active story is counted", P.planCounted({ stage: "planned", state: "active" }), true);
eq("...a waiting one too", P.planCounted({ stage: "planned", state: "waiting" }), true);
eq("...an answer from before states too", P.planCounted({ stage: "planned" }), true);
eq("a dropped one is not", P.planCounted({ stage: "planned", state: "dropped" }), false);
eq("a parked one is not", P.planCounted({ stage: "planned", state: "parked" }), false);
eq("a baseline one is not (it isn't work)", P.planCounted({ stage: "baseline", state: "active" }), false);

// ---- the summary and the notes ----
const plan = { plan: "ok", mylist: "ok",
  counts: { stories: 10, scoped: 4, planned: 2, progress: 2, verified: 1, baseline: 1, stalled: 1, waiting: 3, parked: 2, dropped: 2, checks: 8, toClick: 3 },
  noId: [], unlinked: [], orphans: [], dupes: [], onBranch: [],
  afterUnknown: [{ id: "US-999", story: "US-003" }, { id: "<b>", story: "US-004" }] };
const sum = P.planSummaryText(plan);
check("the summary counts the waiting, parked and dropped stories apart", sum.indexOf("3 waiting · 2 parked · 2 dropped") >= 0);
const notes = P.planNotes(plan).join(" | ");
check("the notes name a story waiting on an id no story declares", notes.indexOf("US-003 waits on US-999, which no story declares") >= 0);
check("...as text the panel escapes where it draws it (planNotes returns words, never markup)", notes.indexOf("<b>") >= 0);

finish();
