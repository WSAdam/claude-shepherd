// review-delta.browser.test.js - BEHAVIORAL fixture: replays the SHIPPED panel HTML in a real
// (headless Chromium) browser and measures the merge review after a Not yet (2026-12-07, mining
// round 5 #7 + #8):
//   * the review LEADS with what changed since the Not yet: the since line and the delta sit above
//     the gate and the file list, and the panel asked Shepherd for that delta by itself;
//   * with a diff open the review grows but stays capped: Merge and Not yet stay on screen;
//   * a long line of code wraps inside the review instead of running off its edge;
//   * clicking a line opens a note editor directly under it; Enter adds the note under that line,
//     saves it to Shepherd (review-save) as path / line / side, and Not yet counts it;
//   * ticking a file seen folds it to its header and saves the mark with the file's blob;
//   * Full diff stays one click away and opens at the bottom, the delta still leading;
//   * Not yet sends the hold and the notes list empties;
//   * the unit's markup in a path or a line never runs.
// The diff is parsed by the REAL core (core.parseUnifiedDiff), as Shepherd hands it over.
//
// Needs Playwright (the isolate runner's copy, or CC_PLAYWRIGHT=<module path>); without it this
// prints an explicit skip, like the other *.browser.test.js suites.
// Usage: node tests/review-delta.browser.test.js

const fs = require("fs");
const os = require("os");
const path = require("path");
const { execFileSync } = require("child_process");

const ROOT = path.join(__dirname, "..");
let run = 0, failed = 0;
function check(name, cond) {
  run++;
  if (cond) console.log("ok   - " + name);
  else { failed++; console.log("FAIL - " + name); }
}
function finish() {
  console.log("-- review-delta.browser.test.js: " + run + " run, " + failed + " failed --");
  process.exit(failed ? 1 : 0);
}

function loadPlaywright() {
  const tries = [process.env.CC_PLAYWRIGHT,
    path.join(os.homedir(), ".isolate-runner", "node_modules", "playwright"), "playwright"].filter(Boolean);
  for (const t of tries) { try { return require(t); } catch (e) { /* next */ } }
  return null;
}
const pw = loadPlaywright();
if (!pw) {
  console.log("skip - real-browser review-delta check: Playwright not installed (set CC_PLAYWRIGHT or install the isolate runner)");
  process.exit(0);
}

const out = fs.mkdtempSync(path.join(os.tmpdir(), "cc-panel-"));
const home = fs.mkdtempSync(path.join(os.tmpdir(), "cc-home-"));
try {
  execFileSync("lua", [path.join(ROOT, "tests/support/capture-panel.lua"), ROOT, out],
    { env: Object.assign({}, process.env, { HOME: home }), stdio: ["ignore", "pipe", "inherit"] });
} catch (e) {
  check("captured the shipped panel html under a stubbed hs", false);
  finish();
}
const update = fs.readFileSync(path.join(out, "update.js"), "utf8");

// The delta and the full diff, parsed by the real core exactly as Shepherd hands them to the panel.
function parsed(text) {
  return JSON.parse(execFileSync("lua", ["-e", `
    local core = dofile(${JSON.stringify(path.join(ROOT, "cc-core.lua"))})
    local json = dofile(${JSON.stringify(path.join(ROOT, "tests/support/json.lua"))})
    core.json = json
    io.write(json.encode(core.parseUnifiedDiff(io.read("a"))))
  `], { input: text, encoding: "utf8" }));
}
const BLOB = "2".repeat(40);
const longLine = "local message = " + JSON.stringify("x".repeat(400));
const deltaText = "@@mode linear\n"
  + "diff --git a/src/app.lua b/src/app.lua\nindex " + "1".repeat(40) + ".." + BLOB + " 100644\n--- a/src/app.lua\n+++ b/src/app.lua\n"
  + "@@ -10,3 +10,5 @@ local function main()\n local a = 1\n-local b = 2\n+local b = 3\n+" + longLine + "\n return a\n"
  + "diff --git a/docs/x<img src=x onerror=window.__pwned=1>.md b/docs/x<img src=x onerror=window.__pwned=1>.md\n"
  + "index " + "3".repeat(40) + ".." + "4".repeat(40) + " 100644\n"
  + "--- a/docs/x<img src=x onerror=window.__pwned=1>.md\n+++ b/docs/x<img src=x onerror=window.__pwned=1>.md\n"
  + "@@ -1 +1 @@\n-old\n+<script>window.__pwned=1</script>\n"
  // a third file, long enough that the review has to scroll
  + "diff --git a/src/long.lua b/src/long.lua\nindex " + "5".repeat(40) + ".." + "6".repeat(40) + " 100644\n--- a/src/long.lua\n+++ b/src/long.lua\n"
  + "@@ -0,0 +1,60 @@\n" + Array.from({ length: 60 }, (_, i) => "+line " + (i + 1)).join("\n") + "\n";
const fullText = "diff --git a/src/app.lua b/src/app.lua\nindex " + "0".repeat(40) + ".." + BLOB + " 100644\n--- a/src/app.lua\n+++ b/src/app.lua\n"
  + "@@ -1,2 +1,3 @@\n a = 0\n+FULL-DIFF-LINE\n b = 2\n";
let DELTA, FULL;
try { DELTA = parsed(deltaText); FULL = parsed(fullText); }
catch (e) { check("the real core parses the fixture diffs: " + e.message, false); finish(); }

const files = [];
for (let i = 0; i < 30; i++) files.push({ st: "M", path: "src/module-" + i + "/file-" + i + ".lua" });
const review = { key: "k1", merge: {
  phase: "requested", sent: false, ready: true, queued: false, base: "main", ahead: 3, branch: "feat/u1", folder: "u1",
  line: "⇡ ready to merge feat/u1 → main", summary: "Acts on the Not yet note: the handle is closed and the retry is bounded.",
  tests: "make test: green", commits: [{ h: "bbbbbbb", s: "act on the note" }], files: files, problems: [],
  gate: { state: "passed", code: 0, command: "make lint && make test" },
  since: { from: "aaaaaaa", to: "bbbbbbb" }, review: { seen: [], notes: [] },
} };

(async () => {
  let browser;
  try { browser = await pw.chromium.launch({ headless: true }); }
  catch (e) {
    console.log("skip - real-browser review-delta check: Chromium could not launch (" + String(e.message).split("\n")[0] + ")");
    process.exit(0);
  }
  // Shepherd's default panel width, and a modest height: the buttons must stay on THIS screen
  const VIEW_H = 900;
  const page = await browser.newPage({ viewport: { width: 580, height: VIEW_H } });
  await page.addInitScript(() => {
    window.__sent = [];
    window.webkit = { messageHandlers: { cc: { postMessage: (m) => window.__sent.push(JSON.parse(String(m))) } } };
  });
  await page.goto("file://" + path.join(out, "panel.html"));
  await page.evaluate((code) => { (0, eval)(code); }, update);
  await page.evaluate((r) => { Object.assign(findItem(r.key), r); selectedKey = r.key; renderDetail(); }, review);

  const asked = await page.evaluate(() => window.__sent.filter((m) => m.a === "merge-diff"));
  check("the review asks Shepherd for the delta by itself, once  (" + JSON.stringify(asked) + ")",
    asked.length === 1 && asked[0].v === "k1" && asked[0].text === "delta");
  const waiting = await page.evaluate(() => document.getElementById("dm-since").textContent);
  check("...and says it is reading what changed", waiting.indexOf("Since your Not yet (aaaaaaa → bbbbbbb): reading what changed") === 0);

  await page.evaluate((d) => {
    window.ccMergeDiff({ key: "k1", view: "delta", from: "aaaaaaa", to: "bbbbbbb", diff: d });
    renderDetail();   // the next refresh must neither ask again nor rebuild
  }, DELTA);
  const lead = await page.evaluate(() => {
    const r = (id) => document.getElementById(id).getBoundingClientRect();
    const vis = (id) => getComputedStyle(document.getElementById(id)).display !== "none";
    return { since: r("dm-since"), delta: r("dm-delta"), gate: r("dm-gate"), files: r("dm-files"), deltaShown: vis("dm-delta"),
             text: document.getElementById("dm-since").textContent,
             asks: window.__sent.filter((m) => m.a === "merge-diff").length };
  });
  check("the delta is drawn", lead.deltaShown && lead.delta.height > 40);
  check("...it LEADS the review: above the gate and the file list  (delta.top=" + Math.round(lead.delta.top)
    + " gate.top=" + Math.round(lead.gate.top) + " files.top=" + Math.round(lead.files.top) + ")",
    lead.since.top < lead.gate.top && lead.delta.top < lead.gate.top && lead.delta.top < lead.files.top);
  check("...the since line says how many files and that the full diff is one click away  (" + lead.text + ")",
    lead.text.indexOf("3 files changed") >= 0 && lead.text.indexOf("full diff is one click away") >= 0);
  check("...a refresh asks no second time", lead.asks === 1);

  const geo = await page.evaluate(() => {
    const box = document.getElementById("d-merge").getBoundingClientRect();
    const btn = document.getElementById("dm-merge").getBoundingClientRect();
    const hold = document.getElementById("dm-hold").getBoundingClientRect();
    const body = document.querySelector("#d-merge .dm-body");
    return { boxTop: box.top, btnBottom: btn.bottom, holdBottom: hold.bottom, bodyH: body.clientHeight,
             scrolls: body.scrollHeight > body.clientHeight, sw: body.scrollWidth, cw: body.clientWidth };
  });
  check("with the delta open, Merge stays on screen  (bottom=" + Math.round(geo.btnBottom) + " of " + VIEW_H + ")", geo.btnBottom <= VIEW_H);
  check("...and so does Not yet  (bottom=" + Math.round(geo.holdBottom) + ")", geo.holdBottom <= VIEW_H);
  check("...the review grew to show more of the diff than the closed 220px  (body=" + Math.round(geo.bodyH) + "px)", geo.bodyH > 230);
  check("...and scrolls for the rest", geo.scrolls);
  check("a 400-character line of code wraps inside the review, never off its edge  (scrollWidth=" + geo.sw + " clientWidth=" + geo.cw + ")",
    geo.sw <= geo.cw);
  check("the unit's markup in a path and a line stayed text: nothing ran",
    (await page.evaluate(() => window.__pwned === undefined && !document.querySelector("#dm-delta img, #dm-delta script"))));

  // ---- a line note (2026-12-07) ----
  const lineSel = '#dm-delta .rv-click[data-f="0"][data-l="3"]';   // "+local b = 3", new line 11
  await page.click(lineSel + " .rv-t");
  const ed = await page.evaluate((sel) => {
    const line = document.querySelector(sel).getBoundingClientRect();
    const e = document.querySelector("#dm-delta .rv-edit");
    const inp = document.querySelector("#dm-delta .rv-edit-in");
    return e ? { gap: e.getBoundingClientRect().top - line.bottom, focused: document.activeElement === inp, ph: inp.placeholder } : null;
  }, lineSel);
  check("clicking a line opens a note editor directly under it  (" + JSON.stringify(ed) + ")", ed && ed.gap >= 0 && ed.gap < 6);
  check("...focused, naming the line", ed && ed.focused && ed.ph.indexOf("line 11") >= 0);
  await page.evaluate(() => renderDetail());   // a refresh while typing keeps the editor
  await page.keyboard.type("close the handle here");
  await page.evaluate(() => renderDetail());
  const typed = await page.evaluate(() => { const i = document.querySelector("#dm-delta .rv-edit-in"); return i && i.value; });
  check("a refresh while Adam types keeps what he typed", typed === "close the handle here");
  await page.keyboard.press("Enter");
  const saved = await page.evaluate(() => {
    const s = window.__sent.filter((m) => m.a === "review-save");
    const last = s.length ? JSON.parse(s[s.length - 1].text) : null;
    const note = document.querySelector('#dm-delta .rv-click[data-f="0"][data-l="3"] + .rv-note');
    return { last: last, note: note && note.textContent, hold: document.getElementById("dm-hold").textContent,
             list: document.getElementById("dm-notes").textContent, editor: !!document.querySelector("#dm-delta .rv-edit") };
  });
  check("Enter saves the note to Shepherd as path, line, side and text  (" + JSON.stringify(saved.last) + ")",
    saved.last && saved.last.notes.length === 1 && saved.last.notes[0].path === "src/app.lua"
    && saved.last.notes[0].line === 11 && saved.last.notes[0].side === "new" && saved.last.notes[0].text === "close the handle here");
  check("...shows it under its line, the editor closed", saved.note && saved.note.indexOf("close the handle here") >= 0 && !saved.editor);
  check("...lists it at the top as the unit will read it", saved.list.indexOf("src/app.lua:11") >= 0);
  check("...and Not yet counts it  (" + saved.hold + ")", saved.hold === "Not yet · 1 note");
  // a removed line: numbered in the old file
  await page.click('#dm-delta .rv-click[data-f="0"][data-l="2"] .rv-t');
  await page.keyboard.type("why?");
  await page.keyboard.press("Enter");
  const old = await page.evaluate(() => {
    const s = window.__sent.filter((m) => m.a === "review-save");
    return JSON.parse(s[s.length - 1].text).notes[1];
  });
  check("a note on a removed line names the old file's line  (" + JSON.stringify(old) + ")", old && old.side === "old" && old.line === 11);

  // ---- a seen mark (2026-12-07) ----
  const before = await page.evaluate(() => document.querySelectorAll("#dm-delta .rv-file")[1].getBoundingClientRect().height);
  await page.click('#dm-delta input[data-seen="1"]');
  const seen = await page.evaluate(() => {
    const s = window.__sent.filter((m) => m.a === "review-save");
    const f = document.querySelectorAll("#dm-delta .rv-file")[1];
    return { last: JSON.parse(s[s.length - 1].text), h: f.getBoundingClientRect().height, lines: f.querySelectorAll(".rv-l").length,
             checked: f.querySelector("input[data-seen]").checked };
  });
  const seenPath = Object.keys(seen.last.seen || {})[0] || "";
  check("ticking seen saves the mark with the file's blob  (" + JSON.stringify(seen.last.seen) + ")",
    seenPath.indexOf("docs/x<img") === 0 && seen.last.seen[seenPath] === "4".repeat(40));
  check("...and folds the file to its header  (" + Math.round(before) + "px -> " + Math.round(seen.h) + "px)",
    seen.lines === 0 && seen.h < before && seen.checked);
  check("...the other file's notes are untouched", seen.last.notes.length === 2);

  // ---- the full diff, one click away (2026-12-07) ----
  await page.click("#dm-diffbtn");
  const askFull = await page.evaluate(() => window.__sent.filter((m) => m.a === "merge-diff").pop());
  check("Full diff asks Shepherd for the whole branch's diff", askFull && askFull.text === "");
  await page.evaluate((d) => window.ccMergeDiff({ key: "k1", view: "full", diff: d }), FULL);
  const both = await page.evaluate(() => {
    const r = (id) => document.getElementById(id).getBoundingClientRect();
    return { full: r("dm-diff"), delta: r("dm-delta"), files: r("dm-files"),
             text: document.getElementById("dm-diff").textContent, btn: document.getElementById("dm-diffbtn").textContent,
             btnBottom: document.getElementById("dm-merge").getBoundingClientRect().bottom };
  });
  check("...it opens at the bottom of the review, the delta still leading",
    both.text.indexOf("FULL-DIFF-LINE") >= 0 && both.full.top > both.files.top && both.delta.top < both.full.top);
  check("...the button closes it again", both.btn === "Hide full diff");
  check("...and Merge is still on screen  (bottom=" + Math.round(both.btnBottom) + ")", both.btnBottom <= VIEW_H);
  // src/app.lua has the same blob at the head in both views: a mark set in one holds in the other
  await page.click('#dm-diff input[data-seen="0"]');
  const cross = await page.evaluate(() => ({
    full: document.querySelectorAll("#dm-diff .rv-file")[0].classList.contains("rv-seen"),
    delta: document.querySelectorAll("#dm-delta .rv-file")[0].classList.contains("rv-seen") }));
  check("a seen mark set in the full diff folds the same file in the delta  (" + JSON.stringify(cross) + ")", cross.full && cross.delta);

  // ---- Not yet carries them (2026-12-07) ----
  await page.fill("#dm-note", "Nearly.");
  await page.click("#dm-hold");
  const held = await page.evaluate(() => ({ hold: window.__sent.filter((m) => m.a === "merge-hold").pop(),
    list: document.getElementById("dm-notes").textContent, label: document.getElementById("dm-hold").textContent }));
  check("Not yet sends the hold with the typed note (Shepherd adds the saved line notes)", held.hold && held.hold.text === "Nearly.");
  check("...and the notes list empties", held.list === "" && held.label === "Not yet");

  // 2026-12-07: the full diff of the LAST ask stayed open on the next one, showing an old head's diff
  const next = await page.evaluate((r) => {
    const h = JSON.parse(JSON.stringify(r));
    h.merge.at = 1796000000; h.merge.since = { from: "bbbbbbb", to: "ddddddd" };
    Object.assign(findItem(h.key), h); renderDetail();
    return { full: getComputedStyle(document.getElementById("dm-diff")).display,
             btn: document.getElementById("dm-diffbtn").textContent,
             asked: window.__sent.filter((m) => m.a === "merge-diff").pop() };
  }, review);
  check("the unit asks again: the last ask's full diff is closed  (" + JSON.stringify(next) + ")",
    next.full === "none" && next.btn === "Full diff");
  check("...and the new delta is asked for", next.asked && next.asked.text === "delta");

  // 2026-12-11 (M1, US-208): after a /clear the unit asks under a NEW session, and Shepherd hands its
  // review the unit's old marks. A file that changed since its mark reads unseen; the rest stay folded.
  const cleared = await page.evaluate((a) => {
    const it = JSON.parse(JSON.stringify(findItem("k1")));
    Object.assign(it, JSON.parse(JSON.stringify(a.r)));
    it.key = "k2"; it.merge.at = 1796100000; it.merge.since = { from: "bbbbbbb", to: "ccccccc" };
    it.merge.review = { seen: { "src/app.lua": a.blob, "src/long.lua": "9".repeat(40) }, notes: [] };
    window.ccUpdate([it]); selectedKey = "k2"; renderDetail();
    window.ccMergeDiff({ key: "k2", view: "delta", from: "bbbbbbb", to: "ccccccc", diff: a.d });
    const fs = Array.from(document.querySelectorAll("#dm-delta .rv-file"));
    return { n: fs.length, app: !!fs[0] && fs[0].classList.contains("rv-seen"),
             long: !!fs[2] && fs[2].classList.contains("rv-seen") };
  }, { r: review, blob: BLOB, d: DELTA });
  check("after a /clear, a file whose mark still matches stays seen  (" + JSON.stringify(cleared) + ")",
    cleared.n === 3 && cleared.app === true);
  check("...and a file that changed since its mark reads unseen", cleared.long === false);

  await browser.close();
  finish();
})().catch((e) => { console.log("FAIL - browser run crashed: " + e.message); process.exit(1); });
