// review-delta.test.js - BEHAVIORAL: the merge review's diff as the panel draws it (2026-12-07, mining
// round 5 #7 + #8). Runs the REAL shipped reviewDiffHtml / reviewNotesHtml / reviewSinceText /
// reviewLineAt (and esc) sliced out of claude-dashboard.lua:
//   * every string in a diff -- a path, a line of code, a rename's old path -- and every note Adam
//     typed reaches innerHTML escaped: markup in them stays text, nothing runs;
//   * attributes carry only numbers (indices into the data), never the unit's text;
//   * a removed line is numbered in the old file, an added or unchanged one in the new;
//   * a note shows under the line it was written on;
//   * a file marked seen at its current blob folds to its header; marked at an older blob (it
//     changed since) it is drawn again and says so;
//   * the since-your-Not-yet line says what the review leads with.
//
// Usage: node tests/review-delta.test.js [path/to/claude-dashboard.lua]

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
function done() { console.log("-- review-delta.test.js: " + run + " run, " + failed + " failed --"); process.exit(failed ? 1 : 0); }

const src = fs.readFileSync(DASH, "utf8");
function slice(startNeedle) {
  const i = src.indexOf(startNeedle);
  if (i < 0) return null;
  const j = src.indexOf("\n    }\n", i);
  return j < 0 ? null : src.slice(i, j + 7);
}
const parts = {
  esc: slice("    function esc(s){"),
  lineAt: slice("    function reviewLineAt(r){"),
  diffHtml: slice("    function reviewDiffHtml(diff, st, edit){"),
  notesHtml: slice("    function reviewNotesHtml(notes){"),
  sinceText: slice("    function reviewSinceText(s, dp){"),
};
for (const k of Object.keys(parts)) check("the panel ships " + k, parts[k] !== null);
if (Object.values(parts).some((p) => p === null)) done();
const api = new Function(Object.values(parts).join("\n")
  + "\nreturn { esc: esc, reviewLineAt: reviewLineAt, reviewDiffHtml: reviewDiffHtml, reviewNotesHtml: reviewNotesHtml, reviewSinceText: reviewSinceText };")();

// a tiny DOM-free reading of the HTML: the text between tags, and every attribute value
function tagsOf(html) { return html.match(/<[a-z][^>]*>/gi) || []; }
function attrValues(html) {
  const out = [];
  for (const t of tagsOf(html)) { let m; const re = /\s([a-z-]+)="([^"]*)"/gi; while ((m = re.exec(t))) out.push([m[1], m[2]]); }
  return out;
}

const EVIL = '<img src=x onerror=window.__pwned=1>';
const diff = { files: [
  { path: "src/" + EVIL + ".lua", from: "old/" + EVIL, st: "R", blob: "2".repeat(40), add: 2, del: 1, lines: [
    { k: "@", t: "@@ -10,3 +10,4 @@ " + EVIL },
    { k: " ", t: "local a = 1", o: 10, n: 10 },
    { k: "-", t: "local b = " + EVIL, o: 11 },
    { k: "+", t: "local b = '</div><script>x()</script>'", n: 11 },
    { k: "+", t: "local c = 4", n: 12 },
    { k: "\\", t: "\\ No newline at end of file" },
  ] },
  { path: "seen.lua", st: "M", blob: "3".repeat(40), add: 1, del: 0, lines: [{ k: "+", t: "SEEN-FILE-LINE", n: 1 }] },
  { path: "moved.lua", st: "M", blob: "5".repeat(40), add: 1, del: 0, lines: [{ k: "+", t: "MOVED-ON-LINE", n: 7 }], more: 40 },
], cut: true };
const st = {
  seen: { "seen.lua": "3".repeat(40), "moved.lua": "4".repeat(40) },
  notes: [
    { path: "src/" + EVIL + ".lua", line: 11, side: "new", text: "rename " + EVIL },
    { path: "src/" + EVIL + ".lua", line: 11, side: "old", text: "why drop this?" },
  ],
};

// ---- escaping (2026-12-07) ----
const html = api.reviewDiffHtml(diff, st, { f: 0, l: 3 });
check("the unit's markup never becomes markup: no <img>, no <script> tag in the drawn diff",
  !/<img/i.test(html) && !/<script/i.test(html));
check("...it shows as text instead", html.indexOf("&lt;img src=x onerror=window.__pwned=1&gt;") >= 0
  && html.indexOf("&lt;/div&gt;&lt;script&gt;x()&lt;/script&gt;") >= 0);
check("...a rename's old path too", html.indexOf("← old/&lt;img") >= 0);
check("...and Adam's own note text", html.indexOf("✎ rename &lt;img") >= 0);
const attrs = attrValues(html);
check("attributes carry only numbers, fixed class names and fixed titles -- never the unit's text  ("
  + attrs.length + " attributes)",
  attrs.length > 0 && attrs.every(([k, v]) => ["data-f", "data-l", "data-seen", "data-note", "data-note-add", "data-note-cancel", "maxlength"].indexOf(k) >= 0
    ? /^\d+$/.test(v) : (k === "class" || k === "title" || k === "type" || k === "placeholder") && v.indexOf("img") < 0 && v.indexOf("<") < 0));

// ---- numbering and notes (2026-12-07) ----
eq("a removed line is numbered in the old file", JSON.stringify(api.reviewLineAt({ k: "-", o: 11 })), JSON.stringify({ side: "old", line: 11 }));
eq("an added line in the new file", JSON.stringify(api.reviewLineAt({ k: "+", n: 12 })), JSON.stringify({ side: "new", line: 12 }));
eq("an unchanged line in the new file", JSON.stringify(api.reviewLineAt({ k: " ", o: 10, n: 10 })), JSON.stringify({ side: "new", line: 10 }));
const rows = html.split('<div class="rv-l ');
const addRow = rows.findIndex((r) => r.indexOf("&lt;/div&gt;&lt;script") >= 0);
check("the note on new line 11 sits under the added line 11", addRow > 0 && rows[addRow].indexOf("✎ rename &lt;img") >= 0
  && rows[addRow].indexOf("why drop this?") < 0);
const delRow = rows.findIndex((r) => r.indexOf("local b = &lt;img") >= 0);
check("...the note on old line 11 under the removed line", delRow > 0 && rows[delRow].indexOf("✎ why drop this?") >= 0);
// file 0's four code lines + moved.lua's one (seen.lua is folded)
check("every code line can be clicked, named by its indices", (html.match(/class="rv-l rv-click /g) || []).length === 4 + 1
  && html.indexOf('data-f="0" data-l="3"') >= 0);
check("the hunk header and git's no-newline note can't be (no line to note)",
  html.indexOf('rv-hunk" data-') < 0 && html.indexOf('rv-meta" data-') < 0);
check("the open editor sits under the clicked line, numbered", rows[addRow].indexOf('class="rv-edit-in"') >= 0
  && rows[addRow].indexOf("Note on line 11") >= 0);

// ---- seen marks (2026-12-07) ----
check("a file marked seen at its current blob folds to its header", html.indexOf("SEEN-FILE-LINE") < 0
  && /<div class="rv-file rv-seen">/.test(html));
check("...its box is ticked", /data-seen="1" checked/.test(html));
check("a file that changed since it was marked seen is drawn again", html.indexOf("MOVED-ON-LINE") >= 0
  && !/data-seen="2" checked/.test(html));
check("...and says so", html.indexOf("changed since you marked it seen") >= 0);
check("a file longer than the review draws says how much is left out", html.indexOf("… 40 more lines of this file not drawn") >= 0);
check("a cut diff says so at the end", html.indexOf("cut here") >= 0);
check("an unseen, unmarked file has an unticked box", /data-seen="0">/.test(html));

// ---- the notes list (2026-12-07) ----
const nl = api.reviewNotesHtml(st.notes);
check("the notes list escapes paths and notes", !/<img/i.test(nl) && nl.indexOf("&lt;img") >= 0);
check("...names each note's place the way the unit will read it", nl.indexOf(".lua:11 (removed line)</span>") >= 0);
check("...says Not yet carries them", nl.indexOf("2 line notes — Not yet sends them to the unit") >= 0);
check("...each removable by its index", /data-note="0"/.test(nl) && /data-note="1"/.test(nl));
eq("no notes, no list", api.reviewNotesHtml([]), "");

// ---- the since line (2026-12-07) ----
const s = { from: "aaaaaaa", to: "bbbbbbb" };
check("waiting for the delta", api.reviewSinceText(s, null).indexOf("Since your Not yet (aaaaaaa → bbbbbbb): reading what changed") === 0);
check("the delta in: how many files, and the full diff one click away",
  api.reviewSinceText(s, { from: "aaaaaaa", to: "bbbbbbb", diff: { mode: "linear", files: [{}, {}] } })
    === "Since your Not yet (aaaaaaa → bbbbbbb): 2 files changed — only those are shown here. The full diff is one click away.");
check("a rebased unit's delta says what it keeps to",
  api.reviewSinceText(s, { from: "aaaaaaa", to: "bbbbbbb", diff: { mode: "rebased", files: [{}] } }).indexOf("the unit rebased") >= 0);
check("asked again on the same commit: nothing changed",
  api.reviewSinceText({ from: "aaaaaaa", to: "aaaaaaa", same: true }, null) === "Since your Not yet (aaaaaaa): nothing changed — the unit asked again on the same commit.");
check("a delta for another pair of commits is not this one's",
  api.reviewSinceText(s, { from: "ccccccc", to: "bbbbbbb", diff: { files: [] } }).indexOf("reading what changed") >= 0);
check("a Not yet commit git lost: said so",
  api.reviewSinceText(s, { from: "aaaaaaa", to: "bbbbbbb", diff: { mode: "missing", files: [] } }).indexOf("no longer has") >= 0);
eq("no Not yet, no line", api.reviewSinceText(null, null), "");

done();
