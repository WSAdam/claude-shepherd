// new-project-wizard.test.js - BEHAVIORAL: the Start new project wizard's own logic (2026-12-07).
//
// Adam asked for Start new project to be a small wizard: where the folder goes, its name, and a
// GitHub repo under his account by default or one of his orgs. Lua decides every rule (the folder,
// the repo name, whether GitHub can be used); the panel's part is which fields show at each step,
// when Next is allowed, the owner list, the summary and the message Create sends. Runs the REAL
// shipped functions sliced out of claude-dashboard.lua.
//
// Usage: node tests/new-project-wizard.test.js [path/to/claude-dashboard.lua]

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
  console.log("-- new-project-wizard.test.js: " + run + " run, " + failed + " failed --");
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
const NAMES = ["npFresh", "npView", "npShows", "npOwnerOptions", "npOwnerOf", "npWantsRepo", "npCheckKey", "npFreshCheck",
               "npCanNext", "npJumpTarget", "npSummary", "npCreatePayload"];
const parts = [], missing = [];
NAMES.forEach(function (n) {
  const s = slice("    function " + n + "(", "\n    }\n");
  if (s === null) missing.push(n); else parts.push(s);
});
check("the panel ships the wizard's helpers" + (missing.length ? "  (missing: " + missing.join(", ") + ")" : ""), missing.length === 0);
if (missing.length) finish();
const W = new Function(parts.join("\n") + "\nreturn { " + NAMES.map(function (n) { return n + ": " + n; }).join(", ") + " };")();

// ---- which fields show at each step ----
const HTML = slice('  <div id="newsession">', '\n  </div>\n') || "";
check("the dialog's markup was found", HTML.length > 500);
function shownAt(view) {
  const out = [];
  const re = /id="([^"]+)"[^>]*data-show="([^"]+)"|data-show="([^"]+)"[^>]*id="([^"]+)"/g;
  let m;
  while ((m = re.exec(HTML))) {
    const id = m[1] || m[4], tokens = m[2] || m[3];
    if (W.npShows(tokens, view)) out.push(id);
  }
  return out.sort().join(",");
}
eq("Open existing shows what it always did", W.npView("existing", 3), "existing");
eq("Start new project names its step", W.npView("new", 2), "w2");
check("a field for every wizard step shows only on its step",
  W.npShows("w2", "w2") && !W.npShows("w2", "w3") && !W.npShows("w2", "existing"));
check("'w' shows on every step of the wizard and never on Open existing",
  W.npShows("w", "w1") && W.npShows("w", "w4") && !W.npShows("w", "existing"));
check("a field shared by Open existing and a step shows on both", W.npShows("existing w1", "existing") && W.npShows("existing w1", "w1"));
const w1 = shownAt("w1"), w2 = shownAt("w2"), w3 = shownAt("w3"), w4 = shownAt("w4"), ex = shownAt("existing");
check("step 1 shows the folder picker  (" + w1 + ")", w1.indexOf("n-where") >= 0 && w1.indexOf("n-name-grp") < 0);
check("step 2 shows the name  (" + w2 + ")", w2.indexOf("n-name-grp") >= 0 && w2.indexOf("n-where") < 0);
check("step 3 shows GitHub  (" + w3 + ")", w3.indexOf("n-gh-grp") >= 0 && w3.indexOf("n-name-grp") < 0);
check("step 4 shows the summary and the launch options  (" + w4 + ")", w4.indexOf("n-np-sum-grp") >= 0 && w4.indexOf("n-launch") >= 0);
check("Open existing keeps presets, the folder picker and the launch options, and no wizard part  (" + ex + ")",
  ex.indexOf("n-presets-grp") >= 0 && ex.indexOf("n-where") >= 0 && ex.indexOf("n-launch") >= 0
  && ex.indexOf("n-gh-grp") < 0 && ex.indexOf("n-steps") < 0 && ex.indexOf("n-next") < 0);
check("the wizard's footer is Back / Next, and Spawn is Open existing's",
  w2.indexOf("n-next") >= 0 && w2.indexOf("n-back") >= 0 && w2.indexOf("n-spawn") < 0 && ex.indexOf("n-spawn") >= 0);

// ---- the owners ----
const OWNERS = { ok: true, user: "WSAdam", orgs: [
  { login: "MonsterReservationsGroup", canCreate: true, canPrivate: true, canPublic: true },
  { login: "locked-co", canCreate: false, canPrivate: false, canPublic: false },
  { login: "private-only", canCreate: true, canPrivate: true, canPublic: false }] };
const opts = W.npOwnerOptions(OWNERS);
eq("his own account comes first, marked as his", opts[0].label, "WSAdam (you)");
eq("...then his orgs, in order", opts.map(function (o) { return o.value; }).join(","), "WSAdam,MonsterReservationsGroup,locked-co,private-only");
check("an org he can't create repos in is listed, disabled, saying why", opts[2].disabled === true && /can.t create/.test(opts[2].label));
eq("no owners until gh answers", W.npOwnerOptions(null).length, 0);
eq("...nor when it can't be used", W.npOwnerOptions({ ok: false, why: "gh isn't signed in" }).length, 0);
eq("an orgs list that arrives as {} (an empty Lua table) is no orgs", W.npOwnerOptions({ ok: true, user: "me", orgs: {} }).length, 1);

// ---- when Next is allowed ----
let st = W.npFresh("/Users/me/Programming");
eq("a fresh wizard starts on step 1", st.step, 1);
eq("...with GitHub on and private", st.gh + "/" + st.vis, "true/private");
eq("...and Scope it first ticked", st.pm, true);
check("step 1: an absolute parent may go on", W.npCanNext(st).ok === true);
check("step 1: a typed ~ path may too", W.npCanNext(Object.assign({}, st, { parent: "~/Programming" })).ok === true);
check("step 1: a relative one may not, and says why", (function () {
  const v = W.npCanNext(Object.assign({}, st, { parent: "Programming" })); return v.ok === false && /absolute/.test(v.why); })());
check("step 1: none at all may not", W.npCanNext(Object.assign({}, st, { parent: "" })).ok === false);

st = Object.assign(W.npFresh("/w"), { step: 2, name: "Alpha App", seq: 3 });
check("step 2: not before Lua has checked the name", W.npCanNext(st).ok === false);
st.check = { seq: 2, key: W.npCheckKey(st), ok: true, dir: "/w/Alpha App", repo: "Alpha-App" };
check("step 2: not on an answer to an OLDER name (he typed since)", W.npCanNext(st).ok === false);
st.check = { seq: 3, key: W.npCheckKey(st), ok: true, dir: "/w/Alpha App", repo: "Alpha-App" };
check("step 2: a checked, free name may go on", W.npCanNext(st).ok === true);
check("step 2: not when the folder it was checked in has changed since (2026-12-07: the answer names the old folder)",
  W.npCanNext(Object.assign({}, st, { parent: "/elsewhere" })).ok === false);
st.check = { seq: 3, key: W.npCheckKey(st), ok: false, why: "/w/full already has files in it" };
check("step 2: a folder with files may not, and Lua's words are the why", (function () {
  const v = W.npCanNext(st); return v.ok === false && /already has files/.test(v.why); })());
check("step 2: no name may not", W.npCanNext(Object.assign({}, st, { name: "  " })).ok === false);

st = Object.assign(W.npFresh("/w"), { step: 3, name: "Alpha App", seq: 4, owner: "WSAdam", repo: "Alpha-App" });
st.check = { seq: 4, key: W.npCheckKey(st), ok: true, dir: "/w/Alpha App", repo: "Alpha-App" };
check("step 3: not while gh is still being asked", (function () {
  const v = W.npCanNext(st); return v.ok === false && /Checking/.test(v.why); })());
st.owners = OWNERS;
check("step 3: his account, a good repo name, private: go on", W.npCanNext(st).ok === true);
check("step 3: GitHub switched off: go on", W.npCanNext(Object.assign({}, st, { gh: false })).ok === true);
check("step 3: gh can't be used: go on without a repo",
  W.npCanNext(Object.assign({}, st, { owners: { ok: false, why: "signed out" }, gh: false })).ok === true);
check("step 3: an org he can't create in: not", W.npCanNext(Object.assign({}, st, { owner: "locked-co" })).ok === false);
check("step 3: public in an org that allows private only: not, and says so", (function () {
  const v = W.npCanNext(Object.assign({}, st, { owner: "private-only", vis: "public" }));
  return v.ok === false && /public/.test(v.why); })());
check("step 3: a repo name Lua rejects: not, with Lua's words", (function () {
  const v = W.npCanNext(Object.assign({}, st, { check: { seq: 4, key: W.npCheckKey(st), ok: true, repo: "a b", repoWhy: "isn't a name GitHub takes" } }));
  return v.ok === false && /GitHub takes/.test(v.why); })());
check("step 3: an owner that isn't in the list: not", W.npCanNext(Object.assign({}, st, { owner: "someone-else" })).ok === false);
check("nothing while it's being made", W.npCanNext(Object.assign({}, st, { step: 4, creating: true })).ok === false);

// ---- clicking a step in the bar (2026-12-07: Adam, "can we make these clickable") ----
// back to any earlier step; forward as far as the filled-in steps allow, stopping at the first that
// still needs something from him
let j = Object.assign(W.npFresh("/Users/me/Programming"), { step: 3, name: "x" });
eq("an earlier step: straight back to it", W.npJumpTarget(j, 1), 1);
eq("the step he's on: stays", W.npJumpTarget(j, 3), 3);
j = W.npFresh("/Users/me/Programming");
eq("from Where to Start with no name yet: stops at Name", W.npJumpTarget(j, 4), 2);
eq("from Where with no folder: stays on Where", W.npJumpTarget(Object.assign({}, j, { parent: "" }), 3), 1);
j = Object.assign(W.npFresh("/w"), { step: 2, name: "Alpha App", seq: 5, owners: OWNERS, owner: "WSAdam" });
j.check = { seq: 5, key: W.npCheckKey(j), ok: true, dir: "/w/Alpha App", repo: "Alpha-App" };
j.repo = "Alpha-App";
eq("a checked name, gh answered: Start is reachable from Name", W.npJumpTarget(j, 4), 4);
eq("...but not while gh is still being asked: stops at GitHub", W.npJumpTarget(Object.assign({}, j, { owners: null }), 4), 3);
eq("...nor past a name whose folder has files: stops at Name",
  W.npJumpTarget(Object.assign({}, j, { check: Object.assign({}, j.check, { ok: false, why: "has files" }) }), 4), 2);
eq("nothing moves while it's being made", W.npJumpTarget(Object.assign({}, j, { creating: true }), 4), 2);
eq("a step number outside the bar is no step", W.npJumpTarget(j, 9), 2);

// ---- the summary and what Create sends ----
st = Object.assign(st, { step: 4, owner: "MonsterReservationsGroup", vis: "private", pm: true });
const sum = W.npSummary(st, "VS Code").map(function (l) { return l[0] + ": " + l[1]; }).join(" | ");
check("the summary names the folder  (" + sum + ")", sum.indexOf("Folder: /w/Alpha App") >= 0);
check("...the repo, its owner and visibility", sum.indexOf("private repo MonsterReservationsGroup/Alpha-App") >= 0);
check("...and what happens next", sum.indexOf("opens in VS Code and starts on /pm init") >= 0);
check("no repo reads no repo", W.npSummary(Object.assign({}, st, { gh: false }), "VS Code")
  .some(function (l) { return l[0] === "GitHub" && l[1] === "no repo"; }));
let p = W.npCreatePayload(st, "a booking app", "vscode", "plan");
eq("Create sends the parent and the name as typed", p.parent + "|" + p.name, "/w|Alpha App");
eq("...the repo he picked", JSON.stringify(p.github), JSON.stringify({ owner: "MonsterReservationsGroup", repo: "Alpha-App", visibility: "private" }));
eq("...Scope it first, his task, editor and mode", [p.pm, p.task, p.editor, p.permMode].join("|"), "true|a booking app|vscode|plan");
eq("no repo when GitHub is off", W.npCreatePayload(Object.assign({}, st, { gh: false }), "", "vscode", "").github, null);
eq("...or when gh can't be used", W.npCreatePayload(Object.assign({}, st, { owners: { ok: false } }), "", "vscode", "").github, null);

finish();
