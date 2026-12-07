// new-project-wizard.browser.test.js - BEHAVIORAL fixture: Start new project's wizard, walked in a real
// (headless Chromium) browser on the shipped panel (2026-12-07).
//
// Adam asked for Start new project to be a small wizard: where the folder goes, its name, and a GitHub
// repo under his account by default or one of his orgs. This walks the four steps the way he would --
// the test plays Lua's part, answering np-check / np-owners / np-create as the panel asks -- and
// measures what shows at each step, when Next is allowed, the message Create sends, a refusal sending
// him back to the step it names, and that nothing overflows a narrow panel.
//
// Needs Playwright (the isolate runner's copy, or CC_PLAYWRIGHT=<module path>); without it this
// prints an explicit skip.
// Usage: node tests/new-project-wizard.browser.test.js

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
  console.log("-- new-project-wizard.browser.test.js: " + run + " run, " + failed + " failed --");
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
  console.log("skip - real-browser wizard check: Playwright not installed (set CC_PLAYWRIGHT or install the isolate runner)");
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

const OWNERS = { ok: true, user: "WSAdam", orgs: [
  { login: "MonsterReservationsGroup", canCreate: true, canPrivate: true, canPublic: true },
  { login: "locked-co", canCreate: false, canPrivate: false, canPublic: false }] };

(async () => {
  let browser;
  try { browser = await pw.chromium.launch({ headless: true }); }
  catch (e) {
    console.log("skip - real-browser wizard check: Chromium could not launch (" + String(e.message).split("\n")[0] + ")");
    process.exit(0);
  }
  // as narrow as the panel gets docked
  const page = await browser.newPage({ viewport: { width: 380, height: 1000 } });
  await page.addInitScript(() => {
    window.__sent = [];
    window.webkit = { messageHandlers: { cc: { postMessage: (m) => window.__sent.push(JSON.parse(String(m))) } } };
  });
  await page.goto("file://" + path.join(out, "panel.html"));
  await page.evaluate((code) => { (0, eval)(code); }, update);

  const sent = (a) => page.evaluate((x) => window.__sent.filter((m) => m.a === x), a);
  const lastSent = async (a) => { const s = await sent(a); return s[s.length - 1]; };
  const shown = (sel) => page.evaluate((s) => {
    const el = document.querySelector(s);
    return !!(el && el.offsetParent !== null && getComputedStyle(el).display !== "none");
  }, sel);
  const text = (sel) => page.evaluate((s) => { const el = document.querySelector(s); return el ? el.textContent : ""; }, sel);
  const nextState = () => page.evaluate(() => {
    const b = document.getElementById("n-next"); return { text: b.textContent, disabled: b.disabled };
  });
  const answerCheck = (extra) => page.evaluate((ex) => {
    const m = window.__sent.filter((x) => x.a === "np-check").pop();
    const q = JSON.parse(m.text);
    const dir = q.parent.replace(/\/+$/, "") + "/" + q.name;
    const repo = q.repo || q.name.trim().replace(/\s+/g, "-");
    ccNpCheck(Object.assign({ seq: q.seq, ok: true, dir: dir, repo: repo, folder: "missing" }, ex || {}));
    return q;
  }, extra || null);
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  await page.evaluate(() => showNew({}, ["/Users/me/Programming/app"],
    { path: "/Users/me/Programming", parent: "/Users/me", dirs: ["app", "other"] }, { presets: [], lastByProject: {} }));
  check("Open existing shows presets and Spawn, no step bar",
    (await shown("#n-presets-grp")) && (await shown("#n-spawn")) && !(await shown("#n-steps")) && !(await shown("#n-next")));

  // ---- step 1: where ----
  await page.click("#n-mode-new");
  check("Start new project shows the step bar and the folder picker",
    (await shown("#n-steps")) && (await shown("#n-where")) && !(await shown("#n-presets-grp")) && !(await shown("#n-name-grp")));
  check("...with Back / Next instead of Spawn", (await shown("#n-next")) && (await shown("#n-back")) && !(await shown("#n-spawn")));
  check("...and asks Lua for the GitHub owners straight away", (await sent("np-owners")).length === 1);
  const steps = await page.evaluate(() => Array.from(document.querySelectorAll("#n-steps .n-step")).map((b) => b.textContent));
  check("the step bar names the four steps  (" + steps.join(" | ") + ")", steps.join("|") === "1 · Where|2 · Name|3 · GitHub|4 · Start");
  check("the folder label says the project's folder is made inside it",
    /made inside this one/.test(await text("#n-path-lbl")));
  // 2026-12-07, Adam: "can we make it default to /Users/adam/Programming/ as the where?"
  check("Where starts filled with the folder the dialog browses first  (" + await page.inputValue("#n-path") + ")",
    (await page.inputValue("#n-path")) === "/Users/me/Programming");
  // 2026-12-07, Adam: "can we make these clickable"
  check("every step but the current one can be clicked", await page.evaluate(() =>
    Array.from(document.querySelectorAll("#n-steps .n-step")).map((b) => b.disabled).join(",") === "true,false,false,false"));
  check("the folder being browsed is enough to go on", !(await nextState()).disabled);
  await page.fill("#n-path", "Programming");
  check("a relative folder can't go on, and says why", (await nextState()).disabled && /absolute/.test(await text("#n-np-msg")));
  await page.fill("#n-path", "/Users/me/Programming");
  check("an absolute one can", !(await nextState()).disabled);
  const bodyFits = await page.evaluate(() => {
    const b = document.getElementById("n-body"); return b.scrollWidth <= b.clientWidth + 1;
  });
  check("nothing overflows the dialog sideways at 380px", bodyFits);
  const pillsFit = await page.evaluate(() => {
    const bar = document.getElementById("n-steps").getBoundingClientRect();
    return Array.from(document.querySelectorAll("#n-steps .n-step")).every((p) => {
      const r = p.getBoundingClientRect(); return r.left >= bar.left - 1 && r.right <= bar.right + 1 && p.scrollWidth <= p.clientWidth + 1;
    });
  });
  check("every step pill fits whole inside the bar", pillsFit);
  await page.click("#n-steps .n-step:nth-child(3)");
  check("clicking GitHub before there's a name stops at Name", (await shown("#n-name-grp")) && !(await shown("#n-gh-grp")));

  // ---- step 2: name ----
  check("step 2 shows the name, not the folder picker", (await shown("#n-name-grp")) && !(await shown("#n-where")));
  check("...and Next waits for Lua's check", (await nextState()).disabled);
  await page.fill("#n-name", "Alpha App");
  await sleep(250);
  const q = await answerCheck();
  check("the check carries the parent he picked and the name he typed", q.parent === "/Users/me/Programming" && q.name === "Alpha App");
  const preview = await text("#n-np-preview");
  check("the preview shows the folder and the repo name  (" + preview + ")",
    preview.includes("/Users/me/Programming/Alpha App") && preview.includes("Alpha-App"));
  check("a checked, free name can go on", !(await nextState()).disabled);
  await page.fill("#n-name", "full");
  await sleep(250);
  await answerCheck({ ok: false, why: "/Users/me/Programming/full already has files in it -- pick another name" });
  check("a folder with files can't go on, and says so in Lua's words",
    (await nextState()).disabled && /already has files/.test(await text("#n-np-msg")));
  await page.fill("#n-name", "<b>x</b>");
  await sleep(250);
  await answerCheck();
  check("a name with markup in it shows as text, never as markup",
    (await page.evaluate(() => document.querySelectorAll("#n-np-preview b b, #n-np-preview div > b + b").length)) === 0
    && (await text("#n-np-preview")).includes("<b>x</b>"));
  await page.fill("#n-name", "Alpha App");
  await sleep(250);
  await answerCheck();
  await page.press("#n-name", "Enter");

  // ---- step 3: GitHub ----
  check("Return goes on to step 3, GitHub", await shown("#n-gh-grp"));
  check("...where Next waits for gh's answer, and says so",
    (await nextState()).disabled && /Checking your GitHub access/.test(await text("#n-np-msg")));
  await page.evaluate((o) => ccNpOwners(o), OWNERS);
  await answerCheck();
  const gh = await page.evaluate(() => ({
    on: document.getElementById("n-gh-on").checked,
    owner: document.getElementById("n-gh-owner").value,
    opts: Array.from(document.getElementById("n-gh-owner").options).map((o) => o.textContent + (o.disabled ? " [off]" : "")),
    repo: document.getElementById("n-gh-repo").value,
    priv: document.getElementById("n-gh-private").checked,
  }));
  check("GitHub is on by default", gh.on);
  check("the owner defaults to his own account  (" + gh.owner + ")", gh.owner === "WSAdam");
  check("his orgs are listed; one he can't create in is listed off  (" + gh.opts.join(" | ") + ")",
    gh.opts[0] === "WSAdam (you)" && gh.opts[1] === "MonsterReservationsGroup" && /locked-co .*\[off\]$/.test(gh.opts[2]));
  check("the repo name follows the project name", gh.repo === "Alpha-App");
  check("private by default", gh.priv);
  check("...and he can go on", !(await nextState()).disabled);
  await page.selectOption("#n-gh-owner", "MonsterReservationsGroup");
  check("picking an org keeps him able to go on", !(await nextState()).disabled);
  await page.click("#n-gh-on");
  check("switching GitHub off hides its fields", !(await shown("#n-gh-fields")));
  await page.click("#n-gh-on");
  check("...and on again shows them", await shown("#n-gh-fields"));
  await page.click("#n-steps .n-step:nth-child(1)");
  check("clicking Where goes back to it", (await shown("#n-where")) && !(await shown("#n-gh-grp")));
  await page.click("#n-steps .n-step:nth-child(4)");
  check("with every step filled in, clicking Start goes straight there", await shown("#n-np-sum-grp"));
  check("...keeping the org he picked", (await text("#n-np-summary")).includes("MonsterReservationsGroup/Alpha-App"));
  await page.click("#n-steps .n-step:nth-child(3)");
  await page.click("#n-next");

  // ---- step 4: start ----
  const sum = await text("#n-np-summary");
  check("step 4 sums up what Create does  (" + sum + ")", sum.includes("/Users/me/Programming/Alpha App")
    && sum.includes("private repo MonsterReservationsGroup/Alpha-App") && sum.includes("/pm init"));
  check("...with the launch options", (await shown("#n-launch")) && (await shown("#n-np-pm")));
  check("...and Scope it first ticked", await page.evaluate(() => document.getElementById("n-np-pm").checked));
  check("Next reads Create project", (await nextState()).text === "Create project");
  await page.fill("#n-task", "a booking app");
  await page.selectOption("#n-editor", "vscode");
  await page.click("#n-next");
  const create = await lastSent("np-create");
  const p = create ? JSON.parse(create.text) : {};
  check("Create sends the folder, the name and the repo he picked",
    p.parent === "/Users/me/Programming" && p.name === "Alpha App"
    && p.github && p.github.owner === "MonsterReservationsGroup" && p.github.repo === "Alpha-App" && p.github.visibility === "private");
  check("...Scope it first, his task and the editor", p.pm === true && p.task === "a booking app" && p.editor === "vscode");
  const busy = await nextState();
  check("while it's made the button says so and can't be pressed again", busy.text === "Creating…" && busy.disabled);

  // ---- a refusal sends him back to the step it names ----
  await page.evaluate((id) => ccNpResult({ id: id, ok: false, step: 3,
    why: "MonsterReservationsGroup/Alpha-App already exists on GitHub -- pick another repo name" }), p.id);
  check("a taken repo name brings him back to the GitHub step", await shown("#n-gh-grp"));
  check("...with GitHub's reason in red", /already exists on GitHub/.test(await text("#n-np-msg"))
    && (await page.evaluate(() => document.getElementById("n-np-msg").className)) === "n-np-err");
  check("...and he can press Next again", !(await nextState()).disabled);
  await page.evaluate(() => ccNpResult({ id: "someone-else", ok: true }));
  check("an answer to another create is ignored", await page.evaluate(() => document.getElementById("newsession").classList.contains("show")));

  // ---- made: the dialog closes ----
  await page.click("#n-next");
  await page.click("#n-next");
  const p2 = JSON.parse((await lastSent("np-create")).text);
  await page.evaluate((id) => ccNpResult({ id: id, ok: true, dir: "/Users/me/Programming/Alpha App" }), p2.id);
  check("once it's made the dialog closes", !(await page.evaluate(() => document.getElementById("newsession").classList.contains("show"))));

  // ---- gh can't be used: no repo, and Retry ----
  await page.evaluate(() => showNew({}, [], { path: "/Users/me/Programming", parent: "/Users/me", dirs: [] }, {}));
  await page.click("#n-mode-new");
  await page.click("#n-next");
  await page.fill("#n-name", "solo");
  await sleep(250);
  await answerCheck();
  await page.click("#n-next");
  await page.evaluate(() => ccNpOwners({ ok: false, orgs: [], why: "gh isn't signed in -- run gh auth login" }));
  const off = await page.evaluate(() => ({ on: document.getElementById("n-gh-on").checked, dis: document.getElementById("n-gh-on").disabled }));
  check("gh signed out: GitHub is off and can't be switched on", !off.on && off.dis);
  check("...the reason is shown", /gh auth login/.test(await text("#n-gh-status")));
  check("...and he can still go on, without a repo", !(await nextState()).disabled);
  await page.click("#n-gh-status button");
  check("Retry asks gh again", (await lastSent("np-owners")).v === "force");
  await page.evaluate((o) => ccNpOwners(o), OWNERS);
  // 2026-12-07 REQUIREMENT CHANGE: a check holds while the folder and name it was asked about
  // are unchanged, so GitHub coming back on needs no fresh one (it used to re-ask on every entry).
  check("with GitHub back on and the name already checked, he can go on", !(await nextState()).disabled);
  await page.click("#n-next");
  check("closing while it's made tells Lua", await (async () => {
    await page.click("#n-next");
    await page.evaluate(() => closeNew());
    return (await sent("np-cancel")).length === 1;
  })());

  await browser.close();
  finish();
})().catch((e) => { console.log("FAIL - the wizard walk threw: " + (e && e.stack || e)); failed++; finish(); });
