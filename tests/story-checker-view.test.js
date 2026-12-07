// story-checker-view.test.js - BEHAVIORAL fixture for the merge review's story checks and its
// green-gate test count (2026-12-07, mining round 5, unit feat/story-checker). Runs the REAL shipped
// checkerText and gateTestsText: they are sliced straight out of claude-dashboard.lua, so there is
// no copy of the wording to drift.
//
// The checker reports, per story check the branch adds or ticks, whether the diff delivers it and
// whether a test would fail without it -- a report, never a verification (only Adam's click in My
// List verifies). A green gate says how many tests it saw: N, "green, but no tests seen", or
// "couldn't tell" for a runner Shepherd can't read -- never "zero" for that one.
//
// Usage: node tests/story-checker-view.test.js [path/to/claude-dashboard.lua]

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
function done() { console.log("-- story-checker-view.test.js: " + run + " run, " + failed + " failed --"); process.exit(failed ? 1 : 0); }

const src = fs.readFileSync(DASH, "utf8");
function shipped(sig, name) {
  const i = src.indexOf("    function " + sig + "{");
  const j = i < 0 ? -1 : src.indexOf("\n    }\n", i);
  check("the shipped " + name + " is in the panel source", i >= 0 && j > i);
  if (i < 0 || j < 0) return null;
  return new Function(src.slice(i, j + 7) + "\nreturn " + name + ";")();
}
const checkerText = shipped("checkerText(c)", "checkerText");
const gateTestsText = shipped("gateTestsText(t)", "gateTestsText");
if (!checkerText || !gateTestsText) done();

// ---- story checks in the checker's line (2026-12-07) ----
const checks = [
  { n: 1, text: "US-012: A declined card keeps the form filled (checkout)", how: "ticked", box: "x",
    delivered: "yes", test: "yes", evidence: "tests/checkout.test.ts:40" },
  { n: 2, text: "US-013: The total includes tax (checkout)", how: "added", box: " ",
    delivered: "no", test: "no", evidence: "nothing adds tax" },
  { n: 3, text: "US-013: The card form works on a phone (needs live run)", how: "added", box: "~", delivered: "partly" },
  { n: 4, text: "US-99: A check whose story isn't written yet", how: "added", box: " " },
];
let r = checkerText({ state: "done", verdict: "pass", summary: "Adds tax.", flags: [], findings: [],
  stories: { checks: checks, more: 2 } });
check("the checks follow the verdict, labelled a report that verifies nothing  (" + JSON.stringify(r.text) + ")",
  r.text.indexOf("Checker: ✓ pass — Adds tax.") === 0
  && r.text.indexOf("\nStory checks (a report — only your click in My List verifies):") > 0);
check("a delivered check with a test, and where",
  r.text.indexOf("\n• [x] US-012: A declined card keeps the form filled (checkout) — ✓ delivered · ✓ has a test — tests/checkout.test.ts:40") > 0);
check("a check the diff doesn't deliver, with no test",
  r.text.indexOf("\n• [ ] US-013: The total includes tax (checkout) — ✗ not delivered · ✗ no test would fail without it — nothing adds tax") > 0);
check("partly, and a test answer it didn't give is left out",
  r.text.indexOf("\n• [~] US-013: The card form works on a phone (needs live run) — ◐ partly delivered\n") > 0);
check("a check the model didn't answer says so", r.text.indexOf("\n• [ ] US-99: A check whose story isn't written yet — not reported") > 0);
check("the ones left out are counted", r.text.indexOf("\n…and 2 more story checks the checker wasn't given") > 0);
eq("a pass with checks not delivered is still styled a pass (report only)", r.cls, "dm-checker c-pass");

r = checkerText({ state: "running", flags: [], stories: { checks: [{ n: 1, text: checks[0].text, how: "ticked", box: "x" }], more: 0 } });
check("while it runs, the checks show with what they wait for",
  r.text.indexOf("\n• [x] US-012: A declined card keeps the form filled (checkout) — waiting for the review") > 0);

r = checkerText({ state: "done", verdict: "pass", summary: "ok", flags: [], findings: [] });
check("no story checks: no story section", r.text.indexOf("Story checks") < 0);

r = checkerText({ state: "done", verdict: "pass", summary: "ok", flags: [], findings: [],
  stories: { checks: [{ n: 1, text: "US-1: <img src=x onerror=alert(1)>", box: " ", delivered: "yes", test: "yes", evidence: "<b>x</b>" }] } });
check("a check's text and evidence are text, never markup (textContent)", r.text.indexOf("US-1: <img src=x onerror=alert(1)>") > 0
  && r.text.indexOf("<b>x</b>") > 0);

// ---- a green gate's test count (2026-12-07) ----
eq("a count", gateTestsText({ seen: "counted", n: 15 }), " — 15 tests seen");
eq("one test", gateTestsText({ seen: "counted", n: 1 }), " — 1 test seen");
eq("no tests seen says so", gateTestsText({ seen: "none" }), " — green, but no tests seen");
eq("a runner it can't read: couldn't tell, never zero", gateTestsText({ seen: "unknown" }), " — couldn't tell how many tests ran");
eq("nothing known: nothing said", gateTestsText(null), "");
eq("a state it doesn't know: nothing said", gateTestsText({ seen: "zero" }), "");

// the review wires it into the passed gate's line, and styles no-tests as a warning
const k = src.indexOf('else if(gt.state === "passed")');
const passedLine = k < 0 ? "" : src.slice(k, src.indexOf("\n", k));
check("the passed gate's line ends with gateTestsText  (" + passedLine.trim() + ")", passedLine.indexOf("gateTestsText(gt.tests)") > 0);
check("a green gate with no tests seen gets its own class", src.indexOf('" g-notests"') > 0 && src.indexOf(".dm-gate.g-passed.g-notests {") > 0);

done();
