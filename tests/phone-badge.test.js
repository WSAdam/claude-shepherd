// phone-badge.test.js - BEHAVIORAL: a project that the Claude app can start sessions in shows it on its
// card, and a session the app started says so (2026-12-07, mining round 5 #17).
//
// FX.stepPhone stamps it.phone ({ label, tip }, core.phoneChip) on every card of a project whose
// Remote Control server Shepherd keeps, and it.phoneSpawned on a session that server started (it has
// no window on this Mac). The tooltip of a failed server carries the last line of the server's own
// log, so label and tooltip both go through esc(). Runs the REAL shipped phoneBadge / badgesHtml
// sliced out of claude-dashboard.lua (the lease-badge.test.js pattern).
//
// Usage: node tests/phone-badge.test.js [path/to/claude-dashboard.lua]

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

const src = fs.readFileSync(DASH, "utf8");
function slice(startNeedle, endNeedle) {
  const i = src.indexOf(startNeedle);
  if (i < 0) return null;
  const j = src.indexOf(endNeedle, i);
  if (j < 0) return null;
  return src.slice(i, j + endNeedle.length);
}
const escSrc = slice("    function esc(s){", "\n    }\n");
const badgeSrc = slice("    function phoneBadge(it){", "\n    }\n");
const badgesSrc = slice("    function badgesHtml(it){", "\n    }\n");
check("the panel ships phoneBadge", badgeSrc !== null);
if (!(escSrc && badgeSrc && badgesSrc)) {
  console.log("\n-- phone-badge.test.js: " + run + " run, " + failed + " failed --");
  process.exit(1);
}
const lib = new Function(
  "function riskBadge(){ return ''; } function prBadgeHtml(){ return ''; }\n" +
  "function bgBadge(){ return ''; } function notesBadge(){ return ''; } function leaseBadge(){ return ''; }\n" +
  "function ticketBadge(){ return ''; } function coachBadge(){ return ''; } function schedLockBadge(){ return ''; }\n" +
  "function mainRedBadge(){ return ''; } function rcOffBadge(){ return ''; } function planBadge(){ return ''; }\n" +
  "function diffBadge(){ return ''; }\n" +      // 2026-12-07: the branch-diff chip joined the row

  escSrc + "\n" + badgeSrc + "\n" + badgesSrc +
  "\nreturn { phoneBadge, badgesHtml };")();

// ---- phone spawn: the card's chip (2026-12-07) ----
eq("no server: no chip", lib.phoneBadge({ key: "k" }), "");
eq("a null card: nothing", lib.phoneBadge(null), "");
eq("a chip with no label: nothing", lib.phoneBadge({ phone: { tip: "x" } }), "");
const on = lib.phoneBadge({ phone: { label: "📱 phone", tip: "The Claude app can start sessions here" } });
check("a project's server shows its label", on.indexOf(">📱 phone</span>") >= 0);
check("...in its own class", on.indexOf('<span class="phone-b"') === 0);
check("...with its tooltip", on.indexOf('title="The Claude app can start sessions here"') >= 0);
const evil = lib.phoneBadge({ phone: { label: "<img src=x onerror=alert(1)>", tip: '"><script>alert(2)</script>' } });
check("a hostile label never reaches the HTML raw", evil.indexOf("<img") < 0 && evil.indexOf("&lt;img") >= 0);
check("...nor a hostile tooltip (the server's own log line can't close the attribute)",
      evil.indexOf("<script>") < 0 && evil.indexOf('">') === evil.lastIndexOf('">'));
const spawned = lib.phoneBadge({ phoneSpawned: true, phone: { label: "📱 phone", tip: "x" } });
check("a session the app started says so", spawned.indexOf("from phone") >= 0);
check("...and explains it has no window here", spawned.indexOf("no window") >= 0);
check("...instead of repeating the project's chip", spawned.indexOf(">📱 phone</span>") < 0);
const row = lib.badgesHtml({ phone: { label: "📱 phone", tip: "t" } });
check("the card's badges row carries it", row.indexOf('<span class="badges">') === 0 && row.indexOf(">📱 phone</span>") >= 0);
eq("a card with no server and no other badge gets no row", lib.badgesHtml({ key: "k" }), "");

console.log("\n-- phone-badge.test.js: " + run + " run, " + failed + " failed --");
process.exit(failed === 0 ? 0 : 1);
