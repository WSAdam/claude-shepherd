// prompt-first.browser.test.js - BEHAVIORAL fixture: a prompt waiting on Adam leads the detail
// panel, ahead of a merge review and the checker's verdict. Driven in a real (headless Chromium)
// browser, so what is measured is where things actually land on screen.
//
// 2026-12-09, Adam: "i couldn't see anything to approve it there". The dry-run card waited on a
// hands-free gate, but its merge had just been approved, so the checker's verdict (12 story checks,
// 7 more, 6 red flags) left the review's capped body for #d-checker, which has no cap, and pushed
// the Wants line and the Approve row below the panel's bottom edge.
//
// Needs Playwright (the isolate runner's copy, or CC_PLAYWRIGHT=<module path>); without it this
// prints an explicit skip, like the other browser tests.
// Usage: node tests/prompt-first.browser.test.js

const fs = require("fs");
const os = require("os");
const path = require("path");
const { execFileSync } = require("child_process");
const { card } = require("./__fixtures__/prompt-under-review-card.js");

const ROOT = path.join(__dirname, "..");
let run = 0, failed = 0;
function check(name, cond) {
  run++;
  if (cond) console.log("ok   - " + name);
  else { failed++; console.log("FAIL - " + name); }
}
function finish() {
  console.log("-- prompt-first.browser.test.js: " + run + " run, " + failed + " failed --");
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
  console.log("skip - real-browser prompt-first check: Playwright not installed (set CC_PLAYWRIGHT or install the isolate runner)");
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

(async () => {
  let browser;
  try { browser = await pw.chromium.launch({ headless: true }); }
  catch (e) {
    console.log("skip - real-browser prompt-first check: Chromium could not launch (" + String(e.message).split("\n")[0] + ")");
    process.exit(0);
  }
  // about the size of Adam's panel on 2026-12-09
  const page = await browser.newPage({ viewport: { width: 440, height: 900 } });
  await page.addInitScript(() => {
    window.__sent = [];
    window.webkit = { messageHandlers: { cc: { postMessage: (m) => window.__sent.push(String(m)) } } };
  });
  await page.goto("file://" + path.join(out, "panel.html"));
  await page.evaluate((code) => { (0, eval)(code); }, update);
  await page.evaluate(() => {
    // push one item, select it, render, and measure where the pieces landed
    window.__show = function (item) {
      window.ccUpdate([item]);
      selectedKey = item.key;
      renderDetail(); setDetailTab("activity", false);
      const top = (id) => { const el = document.getElementById(id); return el ? Math.round(el.getBoundingClientRect().top) : null; };
      const shown = (id) => { const el = document.getElementById(id); return !!el && getComputedStyle(el).display !== "none"; };
      return { approve: top("b-approve"), wants: top("d-pending"), merge: top("d-merge"), checker: top("d-checker"),
               tabs: top("d-tabs"), mergeShown: shown("d-merge"), checkerShown: shown("d-checker"),
               approveOk: !document.getElementById("b-approve").disabled,
               order: Array.prototype.map.call(document.getElementById("detail").children, (el) => el.id).filter(Boolean).join(",") };
    };
  });

  // ---- 1. the dry-run card: the prompt and its Approve lead, the review and verdict follow ----
  const waiting = card(NOW);
  waiting.promptFirst = true;   // stamped by FX.annotateNeedsYou from core.detailPromptFirst
  const a = await page.evaluate((it) => window.__show(it), waiting);
  check("the merge review and the checker's verdict are both on the card  (merge=" + a.mergeShown + " checker=" + a.checkerShown + ")",
        a.mergeShown && a.checkerShown);
  check("a waiting gate's Approve is live in a shared window", a.approveOk);
  check("the Approve row sits above the merge review  (approve=" + a.approve + " merge=" + a.merge + ")",
        a.approve !== null && a.merge !== null && a.approve < a.merge);
  check("...and above the checker's verdict  (approve=" + a.approve + " checker=" + a.checker + ")",
        a.approve !== null && a.checker !== null && a.approve < a.checker);
  check("the Wants line sits above the merge review too  (wants=" + a.wants + " merge=" + a.merge + ")",
        a.wants !== null && a.wants < a.merge);

  // ---- 2. once the prompt is answered, the panel goes back to its usual order ----
  const answered = card(NOW);
  answered.status = "working"; answered.gate = "none"; answered.pending = null; answered.promptFirst = undefined;
  const b = await page.evaluate((it) => window.__show(it), answered);
  check("answered: the merge review is back above the tabs  (merge=" + b.merge + " tabs=" + b.tabs + ")",
        b.merge !== null && b.tabs !== null && b.merge < b.tabs);
  check("answered: ...with the checker's verdict right under it  (" + b.order + ")",
        b.order.indexOf("d-merge,d-checker,d-tabs") >= 0);

  // ---- 2b. the checker's verdict stops at a fixed height and scrolls ----
  // 2026-12-11, Adam: "giant fucking block of green is bad, this needs to be pinned to a max height
  // and scrollable". A merged branch's verdict (story checks, 16 red flags) ran to ~1100px: #d-checker
  // had no cap, unlike the review body above it (220px).
  const box = await page.evaluate((it) => {
    window.__show(it);
    const el = document.getElementById("d-checker");
    const cs = getComputedStyle(el);
    return { h: Math.round(el.getBoundingClientRect().height), sh: el.scrollHeight, ch: el.clientHeight, oy: cs.overflowY,
             text: el.textContent.length };
  }, answered);
  check("the checker's verdict box stops at about the review body's height  (" + box.h + "px for " + box.text + " chars)",
        box.h > 0 && box.h <= 240);
  check("...and scrolls to show the rest  (scrollHeight=" + box.sh + " clientHeight=" + box.ch + " overflow-y=" + box.oy + ")",
        box.sh > box.ch && (box.oy === "auto" || box.oy === "scroll"));
  const short = await page.evaluate((it) => {
    window.__show(it);
    const el = document.getElementById("d-checker");
    return { sh: el.scrollHeight, ch: el.clientHeight };
  }, Object.assign({}, answered, { checker: { state: "done", verdict: "pass", summary: "fine" } }));
  check("a short verdict takes only the room it needs, no scroll  (" + short.sh + "/" + short.ch + ")", short.sh <= short.ch);

  // ---- 3. a note half-typed in a review keeps its place (and its focus) when a prompt arrives ----
  const asking = card(NOW);
  asking.status = "working"; asking.gate = "none"; asking.pending = null; asking.promptFirst = undefined;
  asking.merge = Object.assign({}, asking.merge, { phase: "requested", line: "⇡ ready to merge feat/dry-run → master", ready: true, needsYou: true });
  await page.evaluate((it) => window.__show(it), asking);
  const typing = await page.evaluate((it) => {
    const note = document.getElementById("dm-note");
    note.focus(); note.value = "half a note";
    const r = window.__show(it);
    return { r: r, focused: document.activeElement === note, value: note.value };
  }, Object.assign({}, card(NOW), { merge: asking.merge, promptFirst: true }));
  check("typing a review note: the review isn't moved under the cursor  (" + typing.r.order.split(",").slice(7, 10).join(",") + ")",
        typing.r.merge < typing.r.tabs);
  check("...and the note keeps its focus and text", typing.focused && typing.value === "half a note");
  const after = await page.evaluate((it) => { document.getElementById("dm-note").blur(); return window.__show(it); },
    Object.assign({}, card(NOW), { merge: asking.merge, promptFirst: true }));
  check("...once it loses focus, the prompt leads  (approve=" + after.approve + " merge=" + after.merge + ")",
        after.approve < after.merge);

  await browser.close();
  finish();
})().catch((e) => { check("the browser run finished: " + String(e.message).split("\n")[0], false); finish(); });
