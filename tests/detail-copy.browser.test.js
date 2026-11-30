// detail-copy.browser.test.js - BEHAVIORAL fixture: the detail pane's text (Wants, a held question,
// the Error line, Last prompt) can be drag-selected and read back for ⌘C, while buttons, the tab strip
// and the cards stay unselectable -- measured in a real (headless Chromium) browser on the shipped panel.
//
// 2026-11-30, Adam: "can we make text in these boxes able to be highlighted and copied? for instance i
// wanted to highlight and copy that command but cannot" -- a Wants box naming
// `ssh-add --apple-use-keychain ~/.ssh/id_ed25519`. Cause: html,body carry -webkit-user-select:none, so
// nothing in the panel could be selected, and with no Edit menu WKWebView never gets a native copy.
//
// Needs Playwright (the isolate runner's copy, or CC_PLAYWRIGHT=<module path>); without it this
// prints an explicit skip, like `make lint` does for a missing luacheck.
// Usage: node tests/detail-copy.browser.test.js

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
  console.log("-- detail-copy.browser.test.js: " + run + " run, " + failed + " failed --");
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
  console.log("skip - real-browser copy check: Playwright not installed (set CC_PLAYWRIGHT or install the isolate runner)");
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
// The live case (OmniSource, 2026-11-30): a question held on the card, its summary under Wants.
const CMD = "ssh-add --apple-use-keychain ~/.ssh/id_ed25519";
const Q = "The commit is pushed, but your Mac's SSH agent only has the omnisource-vps key again, so the VPS "
  + "can't pull from GitHub and the deploy would fail. Run `" + CMD + "`, then pick Added to deploy.";
const ASKING = { key: "k1", name: "omni", label: "Confirmations", status: "approval", editor: "vscode",
                 since: NOW - 60, updated: NOW, cwd: "/tmp/omni", askHeld: true, ask_nonce: "n1",
                 last_prompt: "deploy it to the vps please",
                 pending: { summary: Q, ask: [{ header: "SSH key", question: Q, multiSelect: false,
                   options: [{ label: "Added", description: "I ran it; deploy now" }, { label: "Skip" }] }] } };
const ERRORED = { key: "k2", name: "omni", label: "Confirmations", status: "error", editor: "vscode",
                  since: NOW - 60, updated: NOW, cwd: "/tmp/omni",
                  error_message: "Can't reach the API server — check your internet or DNS (ENOTFOUND)" };

(async () => {
  let browser;
  try { browser = await pw.chromium.launch({ headless: true }); }
  catch (e) {
    console.log("skip - real-browser copy check: Chromium could not launch (" + String(e.message).split("\n")[0] + ")");
    process.exit(0);
  }
  const page = await browser.newPage({ viewport: { width: 460, height: 1400 } });
  await page.addInitScript(() => {
    window.__sent = [];
    window.webkit = { messageHandlers: { cc: { postMessage: (m) => window.__sent.push(String(m)) } } };
  });
  await page.goto("file://" + path.join(out, "panel.html"));
  await page.evaluate((code) => { (0, eval)(code); }, update);

  const show = (it) => page.evaluate((item) => {
    window.ccUpdate([item]);
    selectedKey = item.key;
    renderDetail(); setDetailTab("activity", false);
    window.getSelection().removeAllRanges();
  }, it);
  const userSelect = (sel) => page.evaluate((s) => {
    const el = document.querySelector(s);
    if (!el) return "missing";
    const cs = getComputedStyle(el);
    return cs.userSelect || cs.webkitUserSelect;
  }, sel);
  // Drag across an element's text the way a mouse does, and read back what got selected.
  async function dragSelect(sel) {
    const box = await page.locator(sel).first().boundingBox();
    await page.mouse.move(box.x + 2, box.y + 4);
    await page.mouse.down();
    await page.mouse.move(box.x + box.width - 4, box.y + box.height - 4, { steps: 8 });
    await page.mouse.up();
    return page.evaluate(() => window.getSelection().toString());
  }

  await show(ASKING);
  for (const sel of ["#d-pending", "#d-ask .ask-q", "#d-prompt", "#d-name"]) {
    const us = await userSelect(sel);
    check(sel + " is selectable  (user-select " + us + ")", us === "text" || us === "auto");
  }
  for (const sel of ["#d-ask .ask-opt", "#d-tabs", ".tile"]) {
    const us = await userSelect(sel);
    check(sel + " stays unselectable  (user-select " + us + ")", us === "none");
  }
  const wants = await dragSelect("#d-pending");
  check("dragging across Wants selects its text, the command included  (" + wants.length + " chars)", wants.includes(CMD));
  check("...ccSelectedText hands that selection to ⌘C",
    (await page.evaluate(() => typeof ccSelectedText === "function" ? ccSelectedText() : "")).includes(CMD));
  await show(ASKING);
  const asked = await dragSelect("#d-ask .ask-q");
  check("dragging across a held question selects it  (" + asked.length + " chars)", asked.includes(CMD));

  await show(ERRORED);
  const err = await dragSelect("#d-activity");
  check("dragging across the Error line selects it", err.includes("ENOTFOUND"));

  // A text field's own selection wins (the deny note, a question's Other box): ⌘C copies that.
  // The deny note shows only beside a hands-free gate's Deny, so put one up first.
  await show({ key: "k3", name: "omni", label: "Confirmations", status: "approval", editor: "vscode",
               since: NOW - 60, updated: NOW, cwd: "/tmp/omni", gate: "waiting", pending: { summary: "git push" } });
  const field = await page.evaluate(() => {
    const dn = document.getElementById("deny-note");
    if (!dn) return "missing";
    dn.value = "not that branch, use main"; dn.focus(); dn.setSelectionRange(4, 15);
    return typeof ccSelectedText === "function" ? ccSelectedText() : "";
  });
  check("a focused text field's selected part is what ⌘C copies  (" + JSON.stringify(field) + ")", field === "that branch");
  const none = await page.evaluate(() => {
    document.activeElement && document.activeElement.blur && document.activeElement.blur();
    window.getSelection().removeAllRanges();
    return typeof ccSelectedText === "function" ? ccSelectedText() : "missing";
  });
  check("nothing selected -> ccSelectedText is empty, so ⌘C copies nothing", none === "");

  await browser.close();
  finish();
})().catch((e) => { console.log("FAIL - " + String(e && e.stack || e)); process.exit(1); });
