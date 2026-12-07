-- review-delta.test.lua : the merge review after a Not yet, and line notes on its diff
-- (2026-12-07, mining round 5 picks #7 and #8). Pure logic in cc-core.lua:
--   * the Not yet record cc-merge.sh leaves (<key>.notyet) read back, and matched to the unit's
--     NEXT request: the review then leads with only what changed since that commit;
--   * the two git lines Shepherd runs in the background (the delta, the full diff), run here for
--     real against a throwaway repo -- a straight follow-up commit, and a unit that rebased;
--   * a unified diff parsed into files and numbered lines the panel can draw and click;
--   * the review's own state (per-file seen marks, line notes) cleaned of anything a panel
--     message could smuggle in;
--   * Adam's line notes folded into the ONE Not yet note, as `path:line -- note` lines.
-- Side-effect-free: the git repo lives in a temp dir.

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"
local core = dofile(ROOT .. "cc-core.lua")
local json = dofile(HERE .. "support/json.lua")
core.json = json

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then print("ok   - " .. name) else failed = failed + 1; print("FAIL - " .. name) end
end
local function eq(name, got, want)
  check(name .. "  (got=" .. tostring(got) .. " want=" .. tostring(want) .. ")", got == want)
end
local function finish() print("-- review-delta.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

local SHA_A = string.rep("a", 40)
local SHA_B = string.rep("b", 40)
local REQ = { key = "k1", phase = "requested", worktree = "/r/A/.claude/worktrees/u1", commonDir = "/r/A/.git",
              branch = "feat/u1", base = "main", nonce = "n1", at = 1795000000 }

-- ---- the Not yet record (2026-12-07) ----
do
  local ny = core.parseNotYet(json.encode({ worktree = REQ.worktree, commonDir = REQ.commonDir, branch = "feat/u1",
                                             head = SHA_A, at = 1794990000 }))
  check("a Not yet record reads back: worktree, repo, branch, the commit Adam said Not yet to",
    ny and ny.worktree == REQ.worktree and ny.commonDir == REQ.commonDir and ny.branch == "feat/u1" and ny.head == SHA_A)
  check("...garbage reads as no record", core.parseNotYet("{nope") == nil and core.parseNotYet(nil) == nil)
  check("...a head that isn't a commit id reads as no record (it reaches a git command line)",
    core.parseNotYet(json.encode({ worktree = "/w", commonDir = "/c", branch = "b", head = "HEAD; rm -rf ~" })) == nil)
  check("...and so does a relative path",
    core.parseNotYet(json.encode({ worktree = "w", commonDir = "/c", branch = "b", head = SHA_A })) == nil)
end

-- ---- since your Not yet: which request it belongs to (2026-12-07) ----
do
  local ny = { worktree = REQ.worktree, commonDir = REQ.commonDir, branch = "feat/u1", head = SHA_A }
  local s = core.reviewSince(REQ, ny, SHA_B)
  check("the unit asked again on a new commit: the review leads with what changed since the Not yet",
    s and s.from == SHA_A and s.to == SHA_B and not s.same)
  s = core.reviewSince(REQ, ny, SHA_A)
  check("...asked again on the SAME commit: it says nothing changed", s and s.same == true)
  check("...another worktree's Not yet is not this one's",
    core.reviewSince(REQ, { worktree = "/r/A/.claude/worktrees/other", commonDir = REQ.commonDir, branch = "feat/u1", head = SHA_A }, SHA_B) == nil)
  check("...nor another branch's",
    core.reviewSince(REQ, { worktree = REQ.worktree, commonDir = REQ.commonDir, branch = "feat/other", head = SHA_A }, SHA_B) == nil)
  check("...no record, no delta", core.reviewSince(REQ, nil, SHA_B) == nil)
  check("...nor before the worktree's head is known", core.reviewSince(REQ, ny, nil) == nil)
  local done = {}; for k, v in pairs(REQ) do done[k] = v end; done.phase = "merged"
  check("...nor for a merge that already happened", core.reviewSince(done, ny, SHA_B) == nil)
end

-- ---- the view carries it (2026-12-07) ----
do
  local v = core.mergeView(REQ, { ready = true, checking = false, problems = {} }, nil,
    { since = { from = SHA_A, to = SHA_B }, review = { seen = { ["a.lua"] = SHA_B }, notes = { { path = "a.lua", line = 3, side = "new", text = "x" } } } })
  check("the review view says since which commit, as short ids", v.since and v.since.from == "aaaaaaa" and v.since.to == "bbbbbbb")
  check("...and carries the seen marks and line notes", v.review and v.review.seen["a.lua"] == SHA_B and #v.review.notes == 1)
  local done = {}; for k, val in pairs(REQ) do done[k] = val end; done.phase = "merged"
  v = core.mergeView(done, nil, nil, { since = { from = SHA_A, to = SHA_B }, review = { seen = {}, notes = {} } })
  check("...only while the request is asking", v.since == nil and v.review == nil)
end

-- ---- parsing a unified diff into files and numbered lines (2026-12-07) ----
local DIFF = table.concat({
  "diff --git a/src/app.lua b/src/app.lua",
  "index " .. string.rep("1", 40) .. ".." .. string.rep("2", 40) .. " 100644",
  "--- a/src/app.lua",
  "+++ b/src/app.lua",
  "@@ -10,4 +10,5 @@ local function main()",
  " local a = 1",
  "-local b = 2",
  "+local b = 3",
  "+local c = 4",
  " return a",
  " end",
  "diff --git a/docs/new file.md b/docs/new file.md",
  "new file mode 100644",
  "index " .. string.rep("0", 40) .. ".." .. string.rep("3", 40),
  "--- /dev/null",
  "+++ b/docs/new file.md\t",
  "@@ -0,0 +1,2 @@",
  "+# Title",
  "+<script>alert(1)</script>",
  "\\ No newline at end of file",
  "diff --git a/old.lua b/old.lua",
  "deleted file mode 100644",
  "index " .. string.rep("4", 40) .. ".." .. string.rep("0", 40),
  "--- a/old.lua",
  "+++ /dev/null",
  "@@ -1 +0,0 @@",
  "-gone",
  "diff --git a/img.png b/img.png",
  "index " .. string.rep("5", 40) .. ".." .. string.rep("6", 40) .. " 100644",
  "Binary files a/img.png and b/img.png differ",
  "diff --git a/from.lua b/to.lua",
  "similarity index 90%",
  "rename from from.lua",
  "rename to to.lua",
  "index " .. string.rep("7", 40) .. ".." .. string.rep("8", 40) .. " 100644",
  "--- a/from.lua",
  "+++ b/to.lua",
  "@@ -1,1 +1,1 @@",
  "-x = 1",
  "+x = 2",
  "" }, "\n")
do
  local d = core.parseUnifiedDiff(DIFF)
  eq("five files in the diff", #d.files, 5)
  local f = d.files[1]
  check("a changed file: its path, status M, its post-image blob (what a seen mark is tied to)",
    f.path == "src/app.lua" and f.st == "M" and f.blob == string.rep("2", 40))
  eq("...2 added, 1 removed", (f.add or 0) .. "/" .. (f.del or 0), "2/1")
  local L = f.lines
  check("...the hunk header first", L[1].k == "@" and L[1].t:find("@@ -10,4 +10,5 @@", 1, true) == 1)
  check("...a context line has both numbers", L[2].k == " " and L[2].o == 10 and L[2].n == 10 and L[2].t == "local a = 1")
  check("...a removed line has its old number only", L[3].k == "-" and L[3].o == 11 and L[3].n == nil and L[3].t == "local b = 2")
  check("...added lines number the new file", L[4].k == "+" and L[4].n == 11 and L[5].n == 12 and L[4].o == nil)
  check("...context after them carries on in both", L[6].o == 12 and L[6].n == 13)
  f = d.files[2]
  check("a new file: status A, a path with a space (git's trailing tab dropped)", f.path == "docs/new file.md" and f.st == "A")
  check("...its text kept as text, markup and all (the panel escapes it)", f.lines[3].t == "<script>alert(1)</script>")
  check("...'no newline at end of file' is a note line, numbered nothing",
    f.lines[4].k == "\\" and f.lines[4].n == nil and f.lines[4].o == nil)
  f = d.files[3]
  check("a deleted file: status D, its old path", f.path == "old.lua" and f.st == "D" and f.lines[2].k == "-" and f.lines[2].o == 1)
  f = d.files[4]
  check("a binary file: listed, no lines, said to be binary", f.path == "img.png" and f.binary == true and #f.lines == 0)
  f = d.files[5]
  check("a rename: the new path, where it came from, status R", f.path == "to.lua" and f.from == "from.lua" and f.st == "R")
  check("nothing was cut from a small diff", not d.cut)
  local e = core.parseUnifiedDiff("")
  check("an empty diff is no files, not an error", e and #e.files == 0)
  local m = core.parseUnifiedDiff("@@mode rebased\n" .. DIFF)
  eq("the delta's mode line is read and not taken for diff text", m.mode, "rebased")
  eq("...the files still parse after it", #m.files, 5)
end

-- the cap: a huge diff draws a bounded number of lines, and says it was cut
do
  local big = { "diff --git a/big.txt b/big.txt", "--- a/big.txt", "+++ b/big.txt", "@@ -0,0 +1,5000 @@" }
  for i = 1, 5000 do big[#big + 1] = "+line " .. i end
  big[#big + 1] = "diff --git a/after.txt b/after.txt"
  big[#big + 1] = "--- a/after.txt"; big[#big + 1] = "+++ b/after.txt"
  big[#big + 1] = "@@ -1 +1 @@"; big[#big + 1] = "-a"; big[#big + 1] = "+b"
  local d = core.parseUnifiedDiff(table.concat(big, "\n") .. "\n", { maxLines = 100 })
  local drawn = 0
  for _, f in ipairs(d.files) do drawn = drawn + #f.lines end
  check("a diff past the line cap draws only up to the cap  (drawn=" .. drawn .. ")", drawn <= 100)
  check("...says it was cut", d.cut == true)
  check("...and still lists the files past the cap, with how many lines it left out",
    #d.files == 2 and d.files[2].path == "after.txt" and (d.files[1].more or 0) > 0)
  -- a byte-capped read ends mid-line: the torn line is dropped, never drawn as if whole
  local torn = core.parseUnifiedDiff("diff --git a/t b/t\n--- a/t\n+++ b/t\n@@ -0,0 +1,2 @@\n+whole\n+tor", { torn = true })
  check("a torn last line is dropped, and the diff says it was cut",
    #torn.files[1].lines == 2 and torn.files[1].lines[2].t == "whole" and torn.cut == true)
  -- 2026-12-07: the parse is a find() walk, not a *-quantified line pattern (CLAUDE.md: that
  -- backtracked quadratically over a torn 16KB head and froze the panel)
  local long = "diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -0,0 +1 @@\n+" .. string.rep("y", 190000)
  local t0 = os.clock()
  core.parseUnifiedDiff(long, { torn = true })
  check("a 190KB torn line parses in well under 100ms  (" .. math.floor((os.clock() - t0) * 1000) .. "ms)", os.clock() - t0 < 0.1)
end

-- ---- the review's state: seen marks and line notes, cleaned (2026-12-07) ----
do
  local s = core.sanitizeReviewState({
    seen = { ["src/app.lua"] = string.rep("2", 40), ["bad\npath"] = SHA_A, ["x.lua"] = "not-hex", ["y.lua"] = 7 },
    notes = {
      { path = "src/app.lua", line = 12, side = "new", text = "  rename this\nplease  " },
      { path = "src/app.lua", line = 0, side = "new", text = "line zero" },
      { path = "", line = 3, text = "no path" },
      { path = "a.lua", line = 3, side = "sideways", text = "odd side" },
      { path = "a.lua", line = 4, text = "   " },
      { path = "a.lua", line = 5, text = string.rep("z", 900) },
      "a string, not a note",
    } })
  check("a seen mark keeps its path and blob", s.seen["src/app.lua"] == string.rep("2", 40))
  check("...a path with a newline, a blob that isn't hex, a non-string blob are dropped",
    s.seen["bad\npath"] == nil and s.seen["x.lua"] == nil and s.seen["y.lua"] == nil)
  eq("notes: the usable ones survive", #s.notes, 3)
  check("...text trimmed, a newline folded to a space (it becomes ONE line of the Not yet note)",
    s.notes[1].text == "rename this please" and s.notes[1].line == 12 and s.notes[1].side == "new")
  check("...an unknown side reads as the new file", s.notes[2].side == "new")
  eq("...a long note capped", #s.notes[3].text, core.REVIEW_NOTE_CHARS)
  local many = { notes = {} }
  for i = 1, core.REVIEW_NOTES_MAX + 10 do many.notes[i] = { path = "a", line = i, text = "n" .. i } end
  eq("...at most REVIEW_NOTES_MAX notes", #core.sanitizeReviewState(many).notes, core.REVIEW_NOTES_MAX)
  local empty = core.sanitizeReviewState("nonsense")
  check("anything else is an empty state", type(empty.seen) == "table" and next(empty.seen) == nil and #empty.notes == 0)
  -- empty tables round-trip as JSON arrays: seen = [] still reads as no marks
  check("seen written as [] (an empty Lua table encodes that way) reads as no marks",
    next(core.sanitizeReviewState({ seen = {}, notes = {} }).seen) == nil
    and next(core.parseReviewState('{"v":1,"worktree":"' .. REQ.worktree .. '","branch":"feat/u1","seen":[],"notes":[]}', REQ).seen) == nil)
end

-- kept per unit until the merge: the file names the worktree and branch it belongs to
do
  local st = { seen = { ["a.lua"] = SHA_B }, notes = { { path = "a.lua", line = 2, side = "new", text = "why?" } } }
  local raw = core.encodeReviewState(st, REQ)
  local back = core.parseReviewState(raw, REQ)
  check("the review state round-trips through its file", back.seen["a.lua"] == SHA_B and back.notes[1].text == "why?")
  local other = {}; for k, v in pairs(REQ) do other[k] = v end; other.branch = "feat/another"
  local stale = core.parseReviewState(raw, other)
  check("...a file left from another branch of the same session reads as empty",
    next(stale.seen) == nil and #stale.notes == 0)
  check("...so does garbage", #core.parseReviewState("{oops", REQ).notes == 0)
end

-- ---- the line notes become the ONE Not yet note (2026-12-07) ----
do
  local notes = {
    { path = "src/b.lua", line = 30, side = "new", text = "this can be nil" },
    { path = "src/a.lua", line = 12, side = "new", text = "rename the helper" },
    { path = "src/a.lua", line = 4, side = "old", text = "why did this check go?" },
  }
  local text = core.reviewHoldNote("Close, but not yet.", notes)
  local lines = {}
  for l in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
  eq("Adam's typed note leads", lines[1], "Close, but not yet.")
  eq("...then each line note as path:line -- note, in file and line order", lines[2], "src/a.lua:4 (removed line) -- why did this check go?")
  eq("...a note on an added or unchanged line", lines[3], "src/a.lua:12 -- rename the helper")
  eq("...the next file", lines[4], "src/b.lua:30 -- this can be nil")
  eq("...nothing else", #lines, 4)
  eq("line notes alone, with no typed note", core.reviewHoldNote("", { notes[2] }), "src/a.lua:12 -- rename the helper")
  eq("no line notes: the typed note exactly as before", core.reviewHoldNote("rename the helper first", {}), "rename the helper first")
  eq("...and nothing at all is an empty note", core.reviewHoldNote(nil, nil), "")
  local many = {}
  for i = 1, 60 do many[i] = { path = "src/file" .. i .. ".lua", line = i, side = "new", text = string.rep("w", 200) } end
  local capped = core.reviewHoldNote("typed", many)
  check("a note past the cap keeps whole lines and says how many didn't fit  (" .. #capped .. " chars)",
    utf8.len(capped) <= core.MERGE_HOLD_NOTE_CHARS and capped:match("%(%+%d+ more line notes? didn't fit%)$") ~= nil)
  check("...never a line cut in half",
    (function() for l in capped:gmatch("[^\n]+") do
      if l:find(" -- ", 1, true) and not l:match(" %-%- " .. string.rep("w", 200) .. "$") then return false end end
      return true end)())
end

-- ---- the git lines, run for real (2026-12-07) ----
local function sh(cmd)
  local p = io.popen(cmd .. " 2>&1"); local out = p and p:read("*a") or ""; if p then p:close() end; return out
end
local REPO
do local p = io.popen("mktemp -d 2>/dev/null"); REPO = p and p:read("*l"); if p then p:close() end end
if not REPO or REPO == "" then check("mktemp a repo dir", false); finish() end
REPO = REPO:gsub("/+$", "") .. "/repo"
local GIT = "git -c user.email=t@example.invalid -c user.name=t -C '" .. REPO .. "' "
sh("git init -q -b main '" .. REPO .. "'")
local function put(name, text) local f = io.open(REPO .. "/" .. name, "w"); f:write(text); f:close() end
put("main.txt", "main 1\n"); put("app.lua", "a = 1\nb = 2\nc = 3\n")
sh(GIT .. "add -A"); sh(GIT .. "commit -qm init")
sh(GIT .. "switch -q -c feat/u1")
put("app.lua", "a = 1\nb = 20\nc = 3\n"); put("unit.txt", "first\n")
sh(GIT .. "add -A"); sh(GIT .. "commit -qm 'unit: first pass'")
local notYetHead = sh(GIT .. "rev-parse HEAD"):match("%x+")
put("unit.txt", "first\nsecond, after the Not yet\n")
sh(GIT .. "add -A"); sh(GIT .. "commit -qm 'unit: act on the note'")
local newHead = sh(GIT .. "rev-parse HEAD"):match("%x+")
local req = { key = "k1", phase = "requested", worktree = REPO, commonDir = REPO .. "/.git", branch = "feat/u1", base = "main" }

do
  local d = core.parseUnifiedDiff(sh(core.reviewDeltaCmd(req, notYetHead, newHead)))
  eq("a straight follow-up commit: the delta is a plain diff of the two heads", d.mode, "linear")
  eq("...only the file that changed since the Not yet", #d.files, 1)
  check("...and only its new line", d.files[1] and d.files[1].path == "unit.txt" and d.files[1].add == 1
    and d.files[1].lines[#d.files[1].lines].t == "second, after the Not yet")
  local full = core.parseUnifiedDiff(sh(core.mergeDiffCmd(req, newHead)))
  local paths = {}
  for _, f in ipairs(full.files) do paths[#paths + 1] = f.path end
  table.sort(paths)
  eq("the full diff is still the whole branch against main", table.concat(paths, ","), "app.lua,unit.txt")
  local blobNow = sh(GIT .. "rev-parse " .. newHead .. ":unit.txt"):match("%x+")
  check("...each file's blob is the file at the head, the same in both views (seen marks hold across them)",
    full.files[2] and (full.files[1].path == "unit.txt" and full.files[1].blob or full.files[2].blob) == blobNow
    and d.files[1].blob == blobNow)
end

-- the unit rebased onto a main that moved: the old head is not an ancestor any more
sh(GIT .. "switch -q main")
put("main.txt", "main 1\nmain 2, someone else's merge\n")
sh(GIT .. "add -A"); sh(GIT .. "commit -qm 'main moved'")
sh(GIT .. "switch -q feat/u1")
sh(GIT .. "rebase -q main")
put("app.lua", "a = 1\nb = 20\nc = 30\n")
sh(GIT .. "add -A"); sh(GIT .. "commit -qm 'unit: after the rebase'")
local rebasedHead = sh(GIT .. "rev-parse HEAD"):match("%x+")
do
  local d = core.parseUnifiedDiff(sh(core.reviewDeltaCmd(req, notYetHead, rebasedHead)))
  eq("a unit that rebased: the delta says so", d.mode, "rebased")
  local paths = {}
  for _, f in ipairs(d.files) do paths[#paths + 1] = f.path end
  table.sort(paths)
  eq("...and keeps to the unit's own files: main's change doesn't show as the unit's", table.concat(paths, ","), "app.lua,unit.txt")
  local gone = core.parseUnifiedDiff(sh(core.reviewDeltaCmd(req, string.rep("d", 40), rebasedHead)))
  eq("a Not yet commit git no longer has: said so, no diff", gone.mode, "missing")
  check("...with no files", #gone.files == 0)
end
check("a delta line for an id that isn't a commit id is refused", core.reviewDeltaCmd(req, "HEAD;ls", rebasedHead) == nil)
-- the git-locks rule (tests/ui.test.lua): the review's git moved here from FX.mergeDiff, so every git
-- these lines run must still be GIT_OPTIONAL_LOCKS=0 git -- the panel never takes a checkout's lock
for name, cmd in pairs({ delta = core.reviewDeltaCmd(req, notYetHead, rebasedHead), full = core.mergeDiffCmd(req, rebasedHead) }) do
  local n, bare, pos = 0, 0, 1
  while true do
    local s = cmd:find("git --git-dir=", pos, true)
    if not s then break end
    n = n + 1
    if cmd:sub(s - 21, s - 1) ~= "GIT_OPTIONAL_LOCKS=0 " then bare = bare + 1 end
    pos = s + 1
  end
  check("every git in the " .. name .. " line takes no lock  (" .. n .. " gits, " .. bare .. " bare)", n > 0 and bare == 0)
end
sh("rm -rf '" .. REPO:gsub("/repo$", "") .. "'")

finish()
