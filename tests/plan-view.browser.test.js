// plan-view.browser.test.js - BEHAVIORAL fixture: the Plan tab draws each story's id, stage and
// checks, in a real (headless Chromium) browser on the shipped panel (2026-12-05).
//
// Adam has no project manager; the stories tab only listed stories. It now shows where each one
// stands. What a real browser has to prove: the stage sits UNDER the story's text and inside the
// narrow panel (beside it, it squeezed the text into a ribbon); a click on the stage opens that
// story's checks and never starts an edit; an answer arriving from cc-pm.sh never repaints over a
// story being edited; and nothing a story or a check says is ever read as markup.
//
// Needs Playwright (the isolate runner's copy, or CC_PLAYWRIGHT=<module path>); without it this
// prints an explicit skip, like `make lint` does for a missing luacheck.
// Usage: node tests/plan-view.browser.test.js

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
  console.log("-- plan-view.browser.test.js: " + run + " run, " + failed + " failed --");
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
  console.log("skip - real-browser Plan view check: Playwright not installed (set CC_PLAYWRIGHT or install the isolate runner)");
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

const NOW = Math.floor(Date.now() / 1000);
const ITEM = { key: "k1", name: "shop", label: "Shop", status: "idle", editor: "vscode",
               since: NOW - 60, updated: NOW, cwd: "/tmp/shop", has_user_stories: true };
const T1 = "US-001: As a **guest**, I want to pay by card with <b>any</b> card & no fuss, so that my booking is confirmed.";
const T2 = "US-002: As a **guest**, I want a receipt by email, so that I have proof of payment.";
const T3 = "US-003: As an **owner**, I want to see today's paid bookings, so that I can prepare.";
const T4 = "As an **owner**, I want to rename the shop, so that the brand is right.";
function story(id, area, text) { return { id: id, area: area, marker: "-", text: text, src: "- " + text + "\n" }; }
const STORIES = { hash: "h1", path: "spec/product/user-stories.md", areas: ["Checkout", "Admin"], blocks: [
  { raw: "# Shop\n\n## Checkout\n\n", headingArea: "Checkout" },
  story("s1", "Checkout", T1), story("s2", "Checkout", T2),
  { raw: "\n## Admin\n\n", headingArea: "Admin" },
  story("s3", "Admin", T3), story("s4", "Admin", T4)] };
const PLAN = { v: 1, root: "/tmp/shop", plan: "ok", mylist: "ok",
  stories: [
    { id: "US-001", area: "Checkout", text: "x", stage: "verified", stalled: false,
      rows: [{ text: "US-001: A test card payment marks the booking paid (checkout)", box: "x", mark: "you", live: false }] },
    { id: "US-002", area: "Checkout", text: "x", stage: "toverify", sub: "live", stalled: false,
      rows: [{ text: "US-002: The receipt <img src=x onerror=window.__pwned=1> is mailed (mailer)", box: "x", mark: "none", live: false },
             { text: "US-002: The receipt arrives on staging (needs live run)", box: "~", mark: "none", live: true }] },
    { id: "US-003", area: "Admin", text: "x", stage: "scoped", stalled: false, rows: [] }],
  flows: [{ id: "F-01", title: "Guest books and pays", stories: ["US-001", "US-002", "US-050"], unknown: ["US-050"],
            stage: "planned", rows: [{ text: "F-01: Walk it end to end on staging (needs live run)", box: " ", mark: "none", live: true }] }],
  counts: { stories: 3, baseline: 0, scoped: 1, planned: 0, progress: 0, toverify: 1, verified: 1, stalled: 0, flows: 1, checks: 4, toClick: 2 },
  noId: [T4], unlinked: [], orphans: [], dupes: [], onBranch: [] };

(async () => {
  let browser;
  try { browser = await pw.chromium.launch({ headless: true }); }
  catch (e) {
    console.log("skip - real-browser Plan view check: Chromium could not launch (" + String(e.message).split("\n")[0] + ")");
    process.exit(0);
  }
  // Adam's panel is narrow (about 450 css px)
  const page = await browser.newPage({ viewport: { width: 460, height: 1600 } });
  await page.addInitScript(() => {
    window.__sent = [];
    window.webkit = { messageHandlers: { cc: { postMessage: (m) => window.__sent.push(String(m)) } } };
  });
  await page.goto("file://" + path.join(out, "panel.html"));
  await page.evaluate((code) => { (0, eval)(code); }, update);

  await page.evaluate((item) => {
    window.ccUpdate([item]);
    selectedKey = item.key;
    renderDetail(); setDetailTab("stories", false);
  }, ITEM);
  const sent = await page.evaluate(() => window.__sent.map((m) => { try { return JSON.parse(m); } catch (e) { return {}; } }));
  check("opening the tab asks for the stories", sent.some((m) => m.a === "detail-stories" && m.v === "k1"));
  check("...and for the plan", sent.some((m) => m.a === "detail-plan" && m.v === "k1"));
  const tabLabels = await page.evaluate(() => Array.from(document.querySelectorAll("#d-tabs *")).map((e) => e.textContent.trim()));
  check("the tab is called Plan", tabLabels.includes("Plan") && !tabLabels.includes("User Stories"));

  // the stories arrive first; the plan a moment later
  await page.evaluate((d) => window.ccStories("k1", d), STORIES);
  const before = await page.evaluate(() => ({
    rows: document.querySelectorAll("#d-stories .us-row").length,
    chips: document.querySelectorAll("#d-stories .pl-chip").length,
    ids: Array.from(document.querySelectorAll("#d-stories .us-id")).map((e) => e.textContent) }));
  check("before the plan answers, the stories are listed as ever  (" + before.rows + " rows)", before.rows === 4 && before.chips === 0);
  check("...each id already its own chip", before.ids.join(",") === "US-001,US-002,US-003");

  await page.evaluate((p) => window.ccStoriesPlan("k1", p), PLAN);
  const view = await page.evaluate(() => {
    const box = document.getElementById("d-stories");
    const rows = Array.from(box.querySelectorAll(".us-row")).map((r) => {
      const chip = r.querySelector(".pl-chip"), txt = r.querySelector(".us-txt");
      const rr = r.getBoundingClientRect(), cr = chip ? chip.getBoundingClientRect() : null, tr = txt.getBoundingClientRect();
      return { id: (r.querySelector(".us-id") || {}).textContent || "", txt: txt.textContent, chip: chip ? chip.textContent : "",
               count: (r.querySelector(".pl-count") || {}).textContent || "",
               chipBelowText: cr ? cr.top >= tr.bottom - 1 : null, chipInside: cr ? (cr.right <= rr.right + 1 && cr.left >= rr.left - 1) : null,
               txtWidth: tr.width, rowWidth: rr.width, overflow: r.scrollWidth - r.clientWidth };
    });
    return { rows: rows, sum: (box.querySelector(".pl-sum") || {}).textContent || "",
             notes: Array.from(box.querySelectorAll(".pl-note")).map((e) => e.textContent),
             grps: Array.from(box.querySelectorAll(".us-grp")).map((e) => e.textContent.trim()),
             bold: box.querySelectorAll("b, img").length, pwned: window.__pwned === 1 };
  });
  const r1 = view.rows[0], r2 = view.rows[1], r3 = view.rows[2], r4 = view.rows[3];
  check("the summary counts stories by stage  (" + view.sum + ")", view.sum === "3 stories · 1 verified · 1 to verify · 1 scoped");
  check("...and says what waits on your click", view.notes.some((n) => n.indexOf("2 of 4 checks wait on your click") >= 0));
  check("...and that one story has no id", view.notes.some((n) => n.indexOf("1 story has no id") >= 0));
  check("a verified story reads Verified", r1.id === "US-001" && r1.chip === "Verified" && r1.count === "1/1 ticked · 1 ✔");
  check("a story waiting on a live run says so", r2.chip === "To verify · needs live run" && r2.count === "2/2 ticked · 0 ✔");
  check("a story with no checks reads Scoped, with no count", r3.chip === "Scoped" && r3.count === "");
  check("a story with no id has no stage", r4.id === "" && r4.chip === "");
  check("the story's text is shown without its id", r1.txt.indexOf("US-001") < 0 && r1.txt.indexOf("As a **guest**, I want to pay by card") === 0);
  check("...and as text, never markup", view.bold === 0 && r1.txt.indexOf("<b>any</b>") >= 0);
  check("the stage sits under the story's text, not beside it", r1.chipBelowText === true && r2.chipBelowText === true);
  check("...inside the row", r1.chipInside === true && r2.chipInside === true);
  check("...so the text keeps the row's width  (text " + r2.txtWidth.toFixed(0) + " of " + r2.rowWidth.toFixed(0) + ")",
    r2.txtWidth > r2.rowWidth * 0.6);
  check("no row scrolls sideways", view.rows.every((r) => r.overflow <= 1));
  check("an area rolls up its tracked stories", view.grps.some((g) => g.replace(/\s+/g, " ") === "Checkout 1/2 verified".replace(/\s+/g, " ")
    || g.replace(/\s+/g, " ").toLowerCase() === "checkout 1/2 verified"));
  check("journeys get a section of their own", view.grps.some((g) => g.toLowerCase() === "journeys"));

  // ---- a click on the stage opens that story's checks ----
  await page.click('#d-stories .pl-toggle[data-plan="US-002"]');
  const open = await page.evaluate(() => {
    const box = document.getElementById("d-stories");
    const row = box.querySelectorAll(".us-row")[1], next = row.nextElementSibling;
    return { isChecks: !!next && next.classList.contains("pl-checks"),
             checks: next ? Array.from(next.querySelectorAll(".pl-check")).map((c) => c.textContent) : [],
             imgs: box.querySelectorAll("img").length, pwned: window.__pwned === 1,
             editing: box.querySelectorAll("textarea").length, others: box.querySelectorAll(".pl-checks").length };
  });
  check("clicking a stage shows that story's checks right under it", open.isChecks && open.checks.length === 2 && open.others === 1);
  check("...each with what the file says and whether you checked it off",
    open.checks[0].indexOf("✓ auto") === 0 && open.checks[1].indexOf("▶ live run") === 0);
  check("...a check's text is text, never markup", open.imgs === 0 && !open.pwned && open.checks[0].indexOf("<img src=x") >= 0);
  check("...and the click starts no edit", open.editing === 0);
  await page.dblclick('#d-stories .pl-toggle[data-plan="US-001"]');
  check("a double-click on a stage starts no edit either",
    (await page.evaluate(() => document.querySelectorAll("#d-stories textarea").length)) === 0);
  await page.click('#d-stories .pl-toggle[data-plan="US-002"]');
  check("clicking the stage again hides the checks",
    (await page.evaluate(() => Array.from(document.querySelectorAll("#d-stories .pl-checks")).filter((c) => c.textContent.indexOf("US-002") >= 0).length)) === 0);

  // ---- journeys ----
  const flow = await page.evaluate(() => {
    const f = document.querySelector("#d-stories .pl-flow");
    return f ? { id: f.querySelector(".us-id").textContent, title: f.querySelector(".us-txt").textContent,
                 chip: (f.querySelector(".pl-chip") || {}).textContent || "", crossed: (f.querySelector(".pl-fstories") || {}).textContent || "" } : null;
  });
  check("a journey shows its id, title and stage", flow && flow.id === "F-01" && flow.title === "Guest books and pays" && flow.chip === "Planned");
  check("...and the stage of every story it crosses, an undeclared one named as unknown",
    flow && flow.crossed === "US-001 Verified, US-002 To verify, US-050 unknown");
  await page.click('#d-stories .pl-toggle[data-plan="F-01"]');
  check("clicking a journey's stage shows its own checks",
    (await page.evaluate(() => { const f = document.querySelector("#d-stories .pl-flow"); const n = f && f.nextElementSibling;
      return !!n && n.classList.contains("pl-checks") && n.textContent.indexOf("F-01: Walk it end to end") >= 0; })));

  // ---- an answer never repaints over a story being edited ----
  await page.dblclick("#d-stories .us-row:nth-of-type(1) .us-txt, #d-stories .us-row .us-txt");
  const ed = await page.evaluate(() => { const ta = document.querySelector("#d-stories textarea"); return ta ? ta.value : null; });
  check("double-clicking a story's text edits it whole, id included", ed === T1);
  await page.evaluate(() => { const ta = document.querySelector("#d-stories textarea"); ta.value = ta.value + " EDITED"; });
  const PLAN2 = JSON.parse(JSON.stringify(PLAN)); PLAN2.stories[2].stage = "planned";
  await page.evaluate((p) => window.ccStoriesPlan("k1", p), PLAN2);
  const mid = await page.evaluate(() => { const ta = document.querySelector("#d-stories textarea"); return ta ? ta.value : null; });
  check("an answer arriving mid-edit leaves the textarea and what was typed", mid === T1 + " EDITED");
  await page.keyboard.press("Escape");
  const after = await page.evaluate(() => Array.from(document.querySelectorAll("#d-stories .us-row")).map((r) => (r.querySelector(".pl-chip") || {}).textContent || ""));
  check("...and is painted once the edit ends", after[2] === "Planned");

  // ---- answers for another session, and no answer ----
  await page.evaluate((p) => window.ccStoriesPlan("someone-else", Object.assign({}, p, { counts: { stories: 99 } })), PLAN);
  check("an answer for another session is ignored",
    (await page.evaluate(() => (document.querySelector("#d-stories .pl-sum") || {}).textContent || "")).indexOf("99") < 0);
  await page.evaluate(() => window.ccStoriesPlan("k1", null));
  const none = await page.evaluate(() => ({ rows: document.querySelectorAll("#d-stories .us-row").length,
    chips: document.querySelectorAll("#d-stories .pl-chip").length, sum: document.querySelectorAll("#d-stories .pl-sum").length }));
  check("no answer (the script couldn't run): the stories stay, with no stages and no summary", none.rows === 4 && none.chips === 0 && none.sum === 0);
  await page.evaluate(() => window.ccStoriesPlan("k1", { v: 1, plan: "no-ids", mylist: "ok", stories: {}, flows: {}, counts: {}, noId: ["a", "b"] }));
  check("stories with no ids are told how to get a plan",
    (await page.evaluate(() => Array.from(document.querySelectorAll("#d-stories .pl-note")).map((e) => e.textContent).join(" "))).indexOf("/pm init") >= 0);

  await browser.close();
  finish();
})().catch((e) => { console.log("FAIL - " + String(e && e.stack || e)); process.exit(1); });
