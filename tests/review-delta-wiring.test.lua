-- review-delta-wiring.test.lua : BEHAVIORAL fixture for Shepherd's side of the review after a Not
-- yet and of line notes on its diff (2026-12-07, mining round 5 picks #7 and #8). Loads the real
-- claude-dashboard.lua under a stubbed hs: git answers are canned, hs.task is a recorder, and the
-- test plays git by writing a task's output file and firing its exit callback. Drives the panel's
-- own messages through its message channel:
--   * a request whose unit Adam answered Not yet carries `since` -- the review leads with the delta;
--   * the delta and the full diff run as BACKGROUND tasks (never hs.execute: Hammerspoon is
--     single-threaded) and come back to the panel parsed, as data;
--   * seen marks and line notes are saved to Shepherd's own <key>.review.json and ride on the view;
--   * Not yet folds the line notes into its ONE note, as `path:line -- note` lines, through the
--     decision file it always wrote -- then the notes are gone and the seen marks stay;
--   * the review file goes when the unit merges, and with the session (both removers).
-- Side-effect-free: every file lives in a temp dir; HOME is pointed there too.

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"
local json = dofile(HERE .. "support/json.lua")

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then print("ok   - " .. name) else failed = failed + 1; print("FAIL - " .. name) end
end
local function finish() print("-- review-delta-wiring.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

local T
do local p = io.popen("mktemp -d 2>/dev/null"); T = p and p:read("*l"); if p then p:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
T = T:gsub("/+$", "")
local MD = T .. "/.claude/cc-merge"
os.execute('mkdir -p "' .. T .. '/status" "' .. MD .. '" "' .. T .. '/.claude/cc-scratch"')
local now = os.time()
local function write(path, s) local f = io.open(path, "w"); f:write(s); f:close() end
local function read(path) local f = io.open(path, "r"); if not f then return nil end local s = f:read("*a"); f:close(); return s end

local SHA_A, SHA_B = string.rep("a", 40), string.rep("b", 40)
local WT, REPO, BR = "/r/A/.claude/worktrees/u1", "/r/A", "feat/u1"
write(T .. "/status/u1.json", string.format(
  '{"status":"done","session_id":"u1","name":"u1","cwd":"%s","since":%d,"updated":%d,"editor":"vscode","host_window":"701","session_pid":"901","transcript_path":"%s"}',
  WT, now - 60, now - 60, T .. "/u1.jsonl"))
write(T .. "/u1.jsonl", '{"type":"user","message":{"role":"user","content":"Start unit feat/u1 in its own worktree"}}\n')
write(MD .. "/u1.json", json.encode({ v = 1, key = "u1", session_id = "u1", pid = "901", nonce = "n-u1",
  worktree = WT, branch = BR, base = "main", commonDir = REPO .. "/.git", summary = "Unit u1, second ask",
  tests = "make test: green", ahead = 2, at = now, phase = "requested", head = SHA_B }))
-- what cc-merge.sh left when Adam answered Not yet to the unit's first ask
write(MD .. "/u1.notyet", json.encode({ worktree = WT, commonDir = REPO .. "/.git", branch = BR, head = SHA_A, at = now - 600 }))
write(T .. "/.panel-alive", tostring(now))
local FACTS = table.concat({ "@@listed", "worktree " .. REPO, "HEAD a", "branch refs/heads/main", "",
  "worktree " .. WT, "HEAD b", "branch refs/heads/" .. BR, "",
  "@@head", BR, "@@sha", SHA_B, "@@status", "", "@@ahead", "2", "@@behind", "0",
  "@@commits", "bbbbbbb\tact on the note", "@@stat", " 2 files changed", "@@files", "M\tapp.lua\nA\tunit.txt", "" }, "\n")

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json",
              CC_LABELS_FILE = T .. "/labels.json", HOME = T }
os.getenv = function(k) if ENV[k] then return ENV[k] end return realGetenv(k) end

local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
local taps, js, EXECS, PANEL_CB = 0, {}, {}, nil
local function webviewHandle()
  return setmetatable({ evaluateJavaScript = function(_, s) js[#js + 1] = s end },
    { __index = function() return function() return webviewHandle() end end })
end
local settingsStore, frame = {}, { x = 0, y = 0, w = 1920, h = 1080 }
local hs = {
  json = json,
  fs = {
    dir = function(path)
      local files, p = {}, io.popen('ls -1 "' .. tostring(path) .. '" 2>/dev/null')
      if p then for line in p:lines() do files[#files + 1] = line end; p:close() end
      local i = 0; return function() i = i + 1; return files[i] end
    end,
    attributes = function(path) return nil, "no such file: " .. tostring(path) end,
    mkdir = function() return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function(cmd)
    cmd = tostring(cmd or "")
    EXECS[#EXECS + 1] = cmd
    if cmd:find("ps -o pid=", 1, true) then
      local out = {}
      for d in (cmd:match("%-p ([%d,]+)") or ""):gmatch("%d+") do out[#out + 1] = "  " .. d end
      return table.concat(out, "\n") .. "\n"
    end
    if cmd:find("@@listed", 1, true) and cmd:find(WT, 1, true) then return FACTS end
    return ""
  end,
  hotkey = { bind = function() return mkstub() end },
  pathwatcher = { new = function() return mkstub() end },
  menubar = { new = function() return mkstub() end },
  autoLaunch = function() return false end,
  alert = { show = function() end },
}
hs.timer = setmetatable({
  secondsSinceEpoch = function() return os.time() end,
  absoluteTime = function() return os.time() * 1e9 end,
  doEvery = function() return mkstub() end, doAfter = function() return mkstub() end,
  new = function() return mkstub() end, usleep = function() end,
}, { __index = function() return function() return mkstub() end end })
hs.webview = setmetatable({
  windowMasks  = setmetatable({}, { __index = function() return 0 end }),
  windowLevels = setmetatable({}, { __index = function() return 0 end }),
  new = function() return webviewHandle() end,
  usercontent = { new = function()
    return setmetatable({ setCallback = function(_, fn) PANEL_CB = fn end }, { __index = function() return function() return mkstub() end end })
  end },
}, { __index = function() return function() return mkstub() end end })
hs.drawing = setmetatable({
  windowLevels    = setmetatable({}, { __index = function() return 0 end }),
  windowBehaviors = setmetatable({}, { __index = function() return 0 end }),
}, { __index = function() return function() return mkstub() end end })
for _, ns in ipairs({ "eventtap", "streamdeck", "urlevent", "mouse", "application", "window", "pasteboard",
  "keycodes", "canvas", "image", "sound", "notify", "osascript", "dialog", "http", "task", "base", "console" }) do
  hs[ns] = mkstub()
end
rawset(hs.eventtap, "keyStroke", function() taps = taps + 1 end)
rawset(hs.eventtap, "keyStrokes", function() taps = taps + 1 end)
local fakeApp = { allWindows = function() return {} end, activate = function() end }
rawset(hs.application, "applicationsForBundleID", function() return { fakeApp } end)
rawset(hs.application, "find", function() return fakeApp end)
local TASKS = {}
FAIL_START = false   -- a global the test flips: the next task refuses to start
rawset(hs.task, "new", function(bin, cb, a3, a4)
  local args = a3
  if type(a3) == "function" then args = a4 end
  local t = { bin = bin, cb = cb, args = args or {}, running = false }
  function t:start() if FAIL_START then return false end self.running = true; return self end
  function t:setWorkingDirectory() return true end
  function t:terminate() self.running = false; return true end
  function t:isRunning() return self.running end
  TASKS[#TASKS + 1] = t
  return setmetatable(t, { __index = function() return function() return nil end end })
end)
hs.reload = function() end
hs.processInfo = { processID = 10000, bundleID = "org.hammerspoon.Hammerspoon" }
setmetatable(hs, { __index = function() return mkstub() end })
_G.hs = hs

local realPrint = print
local function quiet(fn) print = function() end; local r = { pcall(fn) }; print = realPrint; return table.unpack(r) end
local ok, err = quiet(function() dofile(ROOT .. "claude-dashboard.lua") end)
check("the dashboard loads and runs its first refresh", ok)
if not ok then print("       " .. tostring(err)); finish() end
local fx = rawget(_G, "__ccDashboard").fx
local function tick() return quiet(function() fx._refreshBody() end) end
local function item() for _, it in ipairs(fx._shownItems or {}) do if it.key == "u1" then return it end end end
local function post(tbl) return quiet(function() PANEL_CB({ body = json.encode(tbl) }) end) end
local function cmdOf(t) return tostring(t.args[2] or "") end
local function tasks(needle)
  local out = {}
  for _, t in ipairs(TASKS) do if cmdOf(t):find(needle, 1, true) then out[#out + 1] = t end end
  return out
end
local function finishTask(t, text)
  if not t then return end   -- the check before already failed: no task to finish
  local f = cmdOf(t):match("> '([^']+)' 2> '[^']*'$")
  if f then write(f, text) end
  t.running = false
  quiet(function() t.cb(0, "", "") end)
end
local function pushed(view)
  for i = #js, 1, -1 do
    local body = js[i]:match("^window%.ccMergeDiff%((.*)%)$")
    if body then
      local okd, p = pcall(json.decode, body)
      if okd and type(p) == "table" and p.view == view then return p end
    end
  end
end
local function diffExecs()
  local n = 0
  for _, c in ipairs(EXECS) do if c:find(" diff ", 1, true) and not c:find("@@listed", 1, true) then n = n + 1 end end
  return n
end

tick(); tick()
check("the panel's message channel is wired", type(PANEL_CB) == "function")
local it = item()
check("the unit's request is on its card", it and it.merge and it.merge.phase == "requested")
local m = it and it.merge or {}

-- ---- since your Not yet (2026-12-07) ----
check("asked again after a Not yet: the review says since which commit  (" .. json.encode(m.since or {}) .. ")",
  m.since and m.since.from == "aaaaaaa" and m.since.to == "bbbbbbb" and not m.since.same)
check("...and nothing ran a diff on the tick", #tasks("@@mode") == 0 and diffExecs() == 0)

-- the delta: one background task, git never on Hammerspoon's thread
js = {}
post({ a = "merge-diff", v = "u1", text = "delta" })
local dt = tasks("@@mode")
check("the panel asks for the delta: ONE background task runs it", #dt == 1 and dt[1].running)
check("...comparing the Not yet commit with the head now", dt[1] and cmdOf(dt[1]):find(SHA_A, 1, true) ~= nil
  and cmdOf(dt[1]):find(SHA_B, 1, true) ~= nil)
check("...never hs.execute", diffExecs() == 0)
post({ a = "merge-diff", v = "u1", text = "delta" })
check("asking again while it runs starts no second one", #tasks("@@mode") == 1)
finishTask(dt[1], "@@mode linear\ndiff --git a/unit.txt b/unit.txt\nindex " .. string.rep("1", 40) .. ".." .. string.rep("2", 40)
  .. " 100644\n--- a/unit.txt\n+++ b/unit.txt\n@@ -1 +1,2 @@\n first\n+<b>second</b>\n")
local p = pushed("delta")
check("when it ends, the delta goes to the panel as data", p and p.key == "u1" and p.diff and p.diff.mode == "linear")
local f1 = p and p.diff and p.diff.files and p.diff.files[1]
check("...parsed: the file, its blob, numbered lines, its text untouched (the panel escapes it)",
  f1 and f1.path == "unit.txt" and f1.blob == string.rep("2", 40) and f1.lines and f1.lines[3]
  and f1.lines[3].k == "+" and f1.lines[3].n == 2 and f1.lines[3].t == "<b>second</b>")
check("...with the two commits, short", p and p.from == "aaaaaaa" and p.to == "bbbbbbb")
js = {}
post({ a = "merge-diff", v = "u1", text = "delta" })
check("asking again for the same commits answers from what it has, with no new run",
  #tasks("@@mode") == 1 and pushed("delta") ~= nil)

-- 2026-12-07: a delta whose shell failed printed no mode line, and read in the panel as "no file
-- changed" -- and a run that couldn't start carried no commits, so the panel kept "reading…" forever
write(MD .. "/u1.notyet", json.encode({ worktree = WT, commonDir = REPO .. "/.git", branch = BR, head = string.rep("c", 40), at = now - 300 }))
js = {}
post({ a = "merge-diff", v = "u1", text = "delta" })
local et = tasks("cccccccccc")
finishTask(et[1], "")
p = pushed("delta")
check("a delta whose shell gave no answer says so, never 'no file changed'  (" .. json.encode(p or {}) .. ")",
  p and p.error ~= nil and p.diff == nil)
check("...naming its commits, so the panel can tell which review it belongs to", p and p.from == "ccccccc" and p.to == "bbbbbbb")
write(MD .. "/u1.notyet", json.encode({ worktree = WT, commonDir = REPO .. "/.git", branch = BR, head = string.rep("e", 40), at = now - 200 }))
js = {}
FAIL_START = true
post({ a = "merge-diff", v = "u1", text = "delta" })
FAIL_START = false
p = pushed("delta")
check("a delta that couldn't start says so, naming its commits  (" .. json.encode(p or {}) .. ")",
  p and p.error ~= nil and p.from == "eeeeeee" and p.to == "bbbbbbb")

-- the full diff: the same way, base...head
js = {}
post({ a = "merge-diff", v = "u1", text = "" })
local ft = tasks("--dst-prefix=b/ main..." .. SHA_B)
check("Full diff runs base...head as a background task too", #ft == 1 and cmdOf(ft[1]):find("--full-index", 1, true) ~= nil
  and diffExecs() == 0)
finishTask(ft[1], "diff --git a/app.lua b/app.lua\nindex " .. string.rep("3", 40) .. ".." .. string.rep("4", 40)
  .. " 100644\n--- a/app.lua\n+++ b/app.lua\n@@ -1 +1 @@\n-a = 1\n+a = 2\n")
p = pushed("full")
check("...and comes back parsed", p and p.diff and p.diff.files and p.diff.files[1] and p.diff.files[1].path == "app.lua")

-- ---- seen marks and line notes, saved by Shepherd (2026-12-07) ----
post({ a = "review-save", v = "u1", text = json.encode({
  seen = { ["unit.txt"] = string.rep("2", 40) },
  notes = { { path = "unit.txt", line = 2, side = "new", text = "say <why>" },
            { path = "app.lua", line = 1, side = "old", text = "keep the old default" } } }) })
local saved = json.decode(read(MD .. "/u1.review.json") or "null")
check("the panel's seen marks and notes are saved in Shepherd's own review file",
  saved and saved.branch == BR and saved.seen and saved.seen["unit.txt"] == string.rep("2", 40) and #saved.notes == 2)
tick()
m = (item() or {}).merge or {}
check("...and ride on the review", m.review and m.review.seen["unit.txt"] == string.rep("2", 40) and #m.review.notes == 2)
post({ a = "review-save", v = "u1", text = "{not json" })
check("a garbled message leaves the saved review alone", #(json.decode(read(MD .. "/u1.review.json") or "null") or { notes = {} }).notes == 2)
post({ a = "review-save", v = "nobody", text = json.encode({ seen = { x = "1234567" } }) })
check("a review for a session with no request writes nothing", read(MD .. "/nobody.review.json") == nil)

-- ---- Not yet carries them, as ONE note (2026-12-07) ----
post({ a = "merge-hold", v = "u1", text = "Nearly." })
local d = json.decode(read(MD .. "/u1.decision") or "null")
check("Not yet answers the request it was asked for", d and d.verdict == "hold" and d.nonce == "n-u1")
check("...its note: the typed note, then each line note as path:line -- note  (" .. tostring(d and d.note) .. ")",
  d and d.note == "Nearly.\napp.lua:1 (removed line) -- keep the old default\nunit.txt:2 -- say <why>")
saved = json.decode(read(MD .. "/u1.review.json") or "null")
check("...sent, the notes are cleared; the seen marks stay for the next ask",
  saved and #saved.notes == 0 and saved.seen["unit.txt"] == string.rep("2", 40))
check("no keystroke anywhere in this", taps == 0)

-- ---- kept until the merge (2026-12-07) ----
local r = json.decode(read(MD .. "/u1.json"))
r.phase, r.sha, r.approvedAt, r.doneAt = "merged", "cccccccdddd", now, now
write(MD .. "/u1.json", json.encode(r))
os.remove(MD .. "/u1.decision")
tick(); tick()
check("the unit merged: its review file goes", read(MD .. "/u1.review.json") == nil)

-- both removers drop it with the session (the per-key merge file rule in CLAUDE.md)
local src = read(ROOT .. "claude-dashboard.lua")
local rm = src:match("function FX%.removeStatus%(key%)(.-)\nend") or ""
check("FX.removeStatus drops <key>.review.json and a torn write of it",
  rm:find('key .. ".review.json"', 1, true) ~= nil and rm:find('key .. ".review.json.tmp."', 1, true) ~= nil)
local lib = read(ROOT .. "cc-lib.sh")
check("cc_remove drops the same files", lib:find('"$CC_MERGE_DIR/$1.review.json"', 1, true) ~= nil
  and lib:find('"$CC_MERGE_DIR/$1.review.json".tmp.*', 1, true) ~= nil)

finish()
