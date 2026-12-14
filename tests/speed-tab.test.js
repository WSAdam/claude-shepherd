// speed-tab.test.js - BEHAVIORAL: the Speed tab's renderer (2026-12-14, US-232).
//
// Adam: "a feature for tracking efficiencies in a new tab next to compare". This slices the REAL
// shipped renderer (speedNum .. speedSplitHtml) and esc() out of claude-dashboard.lua and runs it on
// the view FX.speedView sends (tests/__fixtures__/speed-tab-view.js), so there is no copy to drift.
//
// Usage: node tests/speed-tab.test.js [path/to/claude-dashboard.lua]

const fs = require("fs");
const path = require("path");
const DASH = process.argv[2] || path.join(__dirname, "..", "claude-dashboard.lua");
const { weekly, split } = require("./__fixtures__/speed-tab-view.js");

let run = 0, failed = 0;
function check(name, cond) {
  run++;
  if (cond) { console.log("ok   - " + name); }
  else { failed++; console.log("FAIL - " + name); }
}

const src = fs.readFileSync(DASH, "utf8");
function slice(startNeedle, endNeedle) {
  const i = src.indexOf(startNeedle);
  if (i < 0) return null;
  const j = src.indexOf(endNeedle, i);
  if (j < 0) return null;
  return src.slice(i, j);
}
const escSrc = slice("    function esc(s){", "\n    function ") ;
const speedSrc = slice("    function speedNum(v){", "    function speedAct(e){");
check("the renderer and esc() were found in the panel source (no vacuous pass below)", !!escSrc && !!speedSrc);
if (!escSrc || !speedSrc) { console.log(`-- speed-tab.test.js: ${run} run, ${failed} failed --`); process.exit(1); }
const api = new Function(escSrc + "\n" + speedSrc + "\nreturn { speedHtml: speedHtml };")();

function count(s, needle) { return s.split(needle).length - 1; }

// ---- week by week ----
const w = api.speedHtml(weekly, "");
check("the four headline numbers are there", ["units landed", "tab → merged, median", "merged on your grant", "waiting on you, h/day"]
  .every((l) => w.includes("<td>" + l + "</td>")));
check("...this week, last week and the 4-week average", w.includes("<td>25 min</td><td>84 min</td><td>84 min</td>"));
check("...merges on the grant as a share; a week the ledger didn't keep reads —, never 0",
  w.includes("<td>75%</td><td>—</td><td>—</td>"));
check("...a number that went down and is better: a green ▼", w.includes('<td>25 min</td><td>84 min</td><td>84 min</td><td><span class="sp-good">▼</span>'));
check("...fewer units landed: a red ▼", w.includes('<td>6</td><td>12</td><td>12</td><td><span class="sp-bad">▼</span>'));
check("...and no arrow where there's nothing to compare", w.includes("<td>75%</td><td>—</td><td>—</td><td></td>"));
check("a bar per week for each headline number, the current week solid",
  (w.match(/class="sp-bar( sp-now)?"/g) || []).length === 8 && count(w, 'class="sp-bar sp-now"') === 4);
check("...an empty week draws no bar", w.includes('title="2026-12-07: —"><div class="sp-bar" style="height:0px"'));
check("each changelog marker sits on its week and asks for before/after its date",
  w.includes('data-speed-split="2026-12-11"') && w.includes('data-speed-split="2026-12-14"'));
check("...its title escaped", w.includes("&quot;parallel&quot;") && !w.includes('"parallel"'));
check("the week's biggest wait, escaped", w.includes("questions in CBS &lt;b&gt;, 1.5 h (9)"));
check("a row per project with batch work, linked to its folder", w.includes('data-speed-root="/r/CBS"') && w.includes("<td>CBS &lt;b&gt;</td>"));
check("...none for a project with no batch units in these weeks", !w.includes("Quiet"));
check("...this week's numbers with last week's beside them", w.includes('<td>24 min <span class="sp-dim">(90 min)</span></td>'));
check("no project name reaches the page unescaped", !w.includes("<b>"));

// 2026-12-14: the live changelog put 26 markers on the 8 weeks shown; the list under the bars ran 26
// lines. It shows the 6 newest; the rest stay on the bars.
const many = Object.assign({}, weekly, { markerWeeks: { "2026-12-14": [] } });
for (let i = 1; i <= 9; i++) many.markerWeeks["2026-12-14"].push({ date: "2026-12-1" + (i % 10), title: "change " + i });
const m = api.speedHtml(many, "");
check("the changes list shows the 6 newest, and says how many more are on the bars",
  count(m, 'class="sp-ml"') === 6 && m.includes("change 9") && !m.includes(">◆ 12-11 · change 1<") && m.includes("and 3 more on the bars"));
check("...while every marker stays on the bars", count(m, 'class="sp-mark"') === 9);

// ---- empty and failed ----
check("no numbers yet, reading: it says so", api.speedHtml({ running: true }, "").includes("Reading the numbers…"));
check("...a failure says what went wrong, escaped", api.speedHtml({ error: "cc-speed.sh <gave> no numbers" }, "").includes("cc-speed.sh &lt;gave&gt; no numbers"));
check("a note (a row whose project has no open session) is shown, escaped",
  api.speedHtml(weekly, "No session of CBS <b> is open").includes("No session of CBS &lt;b&gt; is open"));

// ---- before / after a marker ----
const s = api.speedHtml(split, "");
check("a marker's click shows before and after its date, with Weekly to go back",
  s.includes("Before and after 2026-12-14") && s.includes('data-speed-weekly="1"'));
check("...for all projects and each project with batch work", s.includes("<th>All projects</th>") && s.includes("<th>CBS &lt;b&gt;</th>"));
check("...landed units and times side by side", s.includes("<td>units landed</td><td>52</td><td>6</td>") && s.includes("<td>tab → merged, median</td><td>84 min</td><td>25 min</td>"));
check("...merges on the grant before the ledger kept them: not recorded", s.includes("<td>not recorded</td><td>3 / 1</td>"));

console.log(`-- speed-tab.test.js: ${run} run, ${failed} failed --`);
process.exit(failed === 0 ? 0 : 1);
