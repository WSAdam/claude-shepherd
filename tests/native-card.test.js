// native-card.test.js - BEHAVIORAL: the detail panel's box for Claude Code's own prompt held for the
// card (cc-native.sh, 2026-11-19, Adam's call: built switched off, native.enabled).
//
// An ordinary prompt is answered with the panel's Approve / Deny (they write the hook's answer file,
// no keystrokes); a plan (ExitPlanMode) shows its text and an Approve per mode -- Auto, Accept edits,
// Ask before edits -- plus Keep planning. Every button's verdict is core.nativeAnswerAllowed's, stamped
// on the tile as it.nativeView, so a refused one is greyed with its why. The tab keeps its own dialog
// up after a card answer, and the box says so. Runs the REAL renderNative (and askEl) sliced out of
// claude-dashboard.lua against a minimal DOM.
//
// Usage: node tests/native-card.test.js [path/to/claude-dashboard.lua]

const fs = require("fs");
const path = require("path");
const DASH = process.argv[2] || path.join(__dirname, "..", "claude-dashboard.lua");

let run = 0, failed = 0;
function check(name, cond) {
  run++;
  if (cond) console.log("ok   - " + name);
  else { failed++; console.log("FAIL - " + name); }
}
function eq(name, got, want) { check(name + "  (got=" + JSON.stringify(got) + " want=" + JSON.stringify(want) + ")", got === want); }
function done() { console.log("-- native-card.test.js: " + run + " run, " + failed + " failed --"); process.exit(failed ? 1 : 0); }

const src = fs.readFileSync(DASH, "utf8");
function slice(startNeedle, endNeedle) {
  const i = src.indexOf(startNeedle);
  if (i < 0) return null;
  const j = src.indexOf(endNeedle, i);
  return j < 0 ? null : src.slice(i, j + endNeedle.length);
}
const askElSrc = slice("    function askEl(tag, cls, text){", "\n    }\n");
const renderSrc = slice("    function renderNative(it){", "\n    }\n");
check("the panel ships askEl", askElSrc !== null);
check("the panel ships renderNative", renderSrc !== null);
if (!askElSrc || !renderSrc) done();

function FakeEl(tag) {
  this.tagName = tag; this.children = []; this.className = ""; this.style = {}; this.title = ""; this._text = "";
  this.disabled = false; this.attrs = {};
}
Object.defineProperty(FakeEl.prototype, "textContent", {
  get: function () { return this._text + this.children.map((c) => c.textContent).join(""); },
  set: function (v) { this._text = String(v); this.children = []; },
});
FakeEl.prototype.appendChild = function (c) { this.children.push(c); return c; };
FakeEl.prototype.setAttribute = function (k, v) { this.attrs[k] = String(v); };
FakeEl.prototype.getAttribute = function (k) { return Object.prototype.hasOwnProperty.call(this.attrs, k) ? this.attrs[k] : null; };
FakeEl.prototype.hasClass = function (c) { return this.className.split(" ").indexOf(c) >= 0; };
FakeEl.prototype.all = function (c) {
  let out = [];
  this.children.forEach((k) => { if (k.hasClass && k.hasClass(c)) out.push(k); if (k.all) out = out.concat(k.all(c)); });
  return out;
};
let box = new FakeEl("div");
const fakeDoc = {
  getElementById: function (id) { return id === "d-native" ? box : null; },
  createElement: function (t) { return new FakeEl(t); },
  createTextNode: function (t) { const e = new FakeEl("#text"); e._text = String(t); return e; },
};
const sent = [];
const acted = [];
// eslint-disable-next-line no-new-func
const api = new Function("document", "send", "act", "selectedKeyRef",
  "var NATF = { sig: '' };\n" + askElSrc + "\n" + renderSrc.replace(/selectedKey/g, "selectedKeyRef.k") +
  "\nreturn { renderNative: renderNative };")(fakeDoc, function () { sent.push([].slice.call(arguments)); },
  function (a) { acted.push(a); }, { k: "p1" });

check("renderNative never writes innerHTML (the plan and the summary were written by a session)",
      renderSrc.indexOf("innerHTML") < 0);

// ---- an ordinary prompt ----
api.renderNative({ key: "b1", nativeHeld: true, native_nonce: "12.34", pending: { tool: "Bash", summary: "git push" },
  nativeView: { tool: "Bash", plan: false, line: "wants: git push -- answer it on the card",
                allow: { ok: true }, deny: { ok: true } } });
eq("a held prompt shows the box", box.style.display, "block");
check("...saying it is answered from Shepherd  (" + box.textContent + ")", /Shepherd/.test(box.textContent));
check("...and that the tab's own dialog stays up -- ignore it", /dialog/.test(box.textContent) && /ignore/i.test(box.textContent));
eq("...with no plan buttons (Approve / Deny below answer it)", box.all("nat-btn").length, 0);

// ---- a plan: its text, an Approve per mode, Keep planning ----
const PLAN = "# The plan\n1. <b>write</b> the failing test\n2. make it pass";
const planItem = { key: "p1", nativeHeld: true, native_nonce: "56.78", pending: { tool: "ExitPlanMode", summary: "ExitPlanMode" },
  nativeView: { tool: "ExitPlanMode", plan: true, line: "a plan", planText: PLAN, planCut: true,
    allow: { ok: false, why: "pick how it carries on: Auto, Accept edits or Ask before edits" }, deny: { ok: true },
    modes: [ { mode: "auto", label: "Auto", ok: true }, { mode: "acceptEdits", label: "Accept edits", ok: true },
             { mode: "default", label: "Ask before edits", ok: false, why: "not from the card (a hard rule)" } ] } };
api.renderNative(planItem);
const planEl = box.all("nat-plan");
eq("a plan's text is on the card, as text", planEl.length ? planEl[0].textContent : null, PLAN);
check("...and a cut plan says the tab has the rest", box.all("nat-cut").length === 1);
const btns = box.all("nat-btn");
eq("three Approve buttons and Keep planning", btns.map((b) => b.textContent).join(" | "),
   "Approve · Auto | Approve · Accept edits | Approve · Ask before edits | Keep planning");
sent.length = 0;
if (btns.length === 4) btns[1].onclick();
check("Approve · Accept edits sends approve with that mode  (" + JSON.stringify(sent) + ")",
      sent.length === 1 && sent[0][0] === "approve" && sent[0][1] === "p1" && sent[0][2] === "acceptEdits");
check("...the mode rides a data- attribute, read back with getAttribute", btns.length === 4 && btns[1].getAttribute("data-mode") === "acceptEdits");
check("a mode the card may not give is greyed, with the why as its tooltip",
      btns.length === 4 && btns[2].disabled === true && btns[2].title === "not from the card (a hard rule)");
check("...the others stay live", btns.length === 4 && !btns[0].disabled && !btns[1].disabled && !btns[3].disabled);
acted.length = 0;
if (btns.length === 4) btns[3].onclick();
eq("Keep planning is the panel's Deny (it carries the reason typed beside Deny)", acted.join(","), "deny");

// ---- the 1Hz refresh doesn't rebuild an unchanged box; a gone hold hides it ----
const before = box.children.length ? box.children[0] : null;
api.renderNative(planItem);
check("an unchanged prompt keeps its DOM across the refresh", box.children[0] === before);
api.renderNative({ key: "p1", status: "working" });
eq("no hold: the box is hidden", box.style.display, "none");
eq("...and empty", box.textContent, "");

done();
