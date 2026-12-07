-- branch-diff-panel.test.lua : the branch diff's wiring under a STUBBED Hammerspoon (2026-12-07,
-- mining round 5 #6). FX.refreshBranchDiff runs core.BRANCH_DIFF_SH per repo, for the worktrees
-- its sessions work in, in an hs.task with stdout in a scratch file -- on its own timer and when a
-- session's status file changes, never on the tick. The tick only reads the cached scan
-- (FX.annotateBranchDiff) for the card's and the Instances row's chip. The Changes tab of a session
-- in a linked worktree paints the cached scan at once, scans that worktree again in the background,
-- and paints the answer; its per-file diff is taken from the merge-base. A session in the main
-- checkout keeps the plain uncommitted view.
-- Side-effect-free: a temp HOME holds the config, the status files and the scratch dir.

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"
local json = dofile(HERE .. "support/json.lua")

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then print("ok   - " .. name) else failed = failed + 1; print("FAIL - " .. name) end
end
local function eq(name, got, want)
  check(name .. "  (got=" .. tostring(got) .. " want=" .. tostring(want) .. ")", got == want)
end
local function finish() print("-- branch-diff-panel.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

local T
do local p = io.popen('cd "$(mktemp -d 2>/dev/null)" && pwd -P'); T = p and p:read("*l"); if p then p:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
local function write(path, s) local f = assert(io.open(path, "w")); f:write(s); f:close() end
local function exists(path) local f = io.open(path, "r"); if f then f:close(); return true end return false end

-- shop: a repo with a session at its main checkout and one in its linked worktree shop-fix
local SHOP, FIX = T .. "/shop", T .. "/shop-fix"
os.execute('mkdir -p "' .. T .. '/status" "' .. T .. '/.claude" "' .. T .. '/scratch"'
  .. ' "' .. SHOP .. '/.git/worktrees/shop-fix" "' .. FIX .. '"')
write(SHOP .. "/.git/HEAD", "ref: refs/heads/main\n")
write(SHOP .. "/.git/worktrees/shop-fix/HEAD", "ref: refs/heads/fix/y\n")
local function enc(p) return (p:gsub("[^A-Za-z0-9]", "-")) end
local now = os.time()
local function session(id, name, cwd, updated)
  write(T .. "/status/" .. id .. ".json", json.encode({ status = "idle", session_id = id, name = name, cwd = cwd,
    since = now, updated = updated or now, editor = "vscode",
    transcript_path = T .. "/.claude/projects/" .. enc(cwd) .. "/" .. id .. ".jsonl" }))
end
session("main", "shop", SHOP)
session("fix", "shop-fix", FIX)

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json",
              CC_LABELS_FILE = T .. "/labels.json", CC_SCRATCH_DIR = T .. "/scratch", HOME = T,
              CC_CONFIG_FILE = T .. "/.claude/cc-config.json" }
os.getenv = function(k)
  if ENV[k] then return ENV[k] end
  if k:sub(1, 3) == "CC_" then return nil end
  return realGetenv(k)
end
local CONFIG = ENV.CC_CONFIG_FILE

local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
local jsCalls, CALLBACK = {}, nil
local function webviewHandle()
  return setmetatable({ evaluateJavaScript = function(_, s) jsCalls[#jsCalls + 1] = tostring(s) end },
    { __index = function() return function() return webviewHandle() end end })
end
-- toplevel, common dir, git dir -- for the LONGEST fixture folder the command names
local GIT = {
  { FIX, FIX .. "\n" .. SHOP .. "/.git\n" .. SHOP .. "/.git/worktrees/shop-fix\n" },
  { SHOP, SHOP .. "\n" .. SHOP .. "/.git\n" .. SHOP .. "/.git\n" },
}
local SYNC = {}   -- every command run SYNCHRONOUSLY (hs.execute blocks the whole panel)
local DIFF_TEXT = "diff --git a/x b/x\n+added\n"
local TASKS = {}
local function newTask(bin, cb, args)
  local t = { bin = bin, cb = cb, args = args or {}, started = false, terminated = false, done = false }
  t.cmd = tostring(bin) .. " " .. table.concat(t.args, " ")
  return setmetatable(t, { __index = function(_, k)
    if k == "start" then return function(self) self.started = true; TASKS[#TASKS + 1] = self; return self end end
    if k == "terminate" then return function(self) self.terminated = true; return self end end
    return function(self) return self end
  end })
end
local frame = { x = 0, y = 0, w = 1920, h = 1080 }
local settingsStore = {}
local hs = {
  json = json,
  fs = {
    dir = function(path)
      local files, p = {}, io.popen('ls -1 "' .. tostring(path) .. '" 2>/dev/null')
      if p then for line in p:lines() do files[#files + 1] = line end; p:close() end
      local i = 0; return function() i = i + 1; return files[i] end
    end,
    attributes = function(path, attr)
      if type(path) == "string" and exists(path) then
        local f = io.open(path, "r"); local size = f and f:seek("end") or 0; if f then f:close() end
        if attr == "modification" then return now - 10 end
        if attr == "size" then return size end
        if attr == nil then return { mode = "file", modification = now - 10, size = size } end
        return nil
      end
      return nil, "No such file or directory"
    end,
    symlinkAttributes = function() return nil end,
    mkdir = function() return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function(cmd)
    cmd = tostring(cmd)
    SYNC[#SYNC + 1] = cmd
    if cmd:find("rev-parse", 1, true) then
      for _, g in ipairs(GIT) do
        if cmd:find("'" .. g[1] .. "'", 1, true) or cmd:find("'" .. g[1] .. "/", 1, true) then
          if cmd:find("--show-toplevel", 1, true) and not cmd:find("--git-common-dir", 1, true) then
            return (g[2]:match("^([^\n]*)\n")) .. "\n"
          end
          return g[2]
        end
      end
    end
    if cmd:find("status --porcelain", 1, true) then return " M app.lua\0" end
    if cmd:find(" diff ", 1, true) then return DIFF_TEXT end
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
    return setmetatable({ setCallback = function(_, fn) CALLBACK = fn end },
      { __index = function() return function() return mkstub() end end })
  end },
}, { __index = function() return function() return mkstub() end end })
hs.drawing = setmetatable({
  windowLevels    = setmetatable({}, { __index = function() return 0 end }),
  windowBehaviors = setmetatable({}, { __index = function() return 0 end }),
}, { __index = function() return function() return mkstub() end end })
for _, ns in ipairs({ "eventtap", "streamdeck", "urlevent", "mouse", "application", "window", "pasteboard",
  "keycodes", "canvas", "image", "sound", "notify", "osascript", "dialog", "http", "base", "console" }) do
  hs[ns] = mkstub()
end
hs.task = { new = newTask }
hs.reload = function() end
setmetatable(hs, { __index = function() return mkstub() end })
_G.hs = hs

local realPrint = print
local function quiet(fn) print = function() end; local ok, err = pcall(fn); print = realPrint; return ok, err end
local ok, err = quiet(function() dofile(ROOT .. "claude-dashboard.lua") end)
check("the dashboard loads and runs its first refresh", ok)
if not ok then print("       " .. tostring(err)); finish() end
check("the panel's message callback was registered", type(CALLBACK) == "function")
if type(CALLBACK) ~= "function" then finish() end
local function post(tbl) return quiet(function() CALLBACK({ body = json.encode(tbl) }) end) end

local fx = _G.__ccDashboard.fx
check("the dashboard exposes the branch diff's effects", type(fx.refreshBranchDiff) == "function"
      and type(fx.annotateBranchDiff) == "function")
if type(fx.refreshBranchDiff) ~= "function" then finish() end
local CLOCK = now
fx.now = function() return CLOCK end
local function tick() return quiet(function() fx._refreshBody() end) end
local function tile(key) for _, it in ipairs(fx._shownItems or {}) do if it.key == key then return it end end end
local function bdTasks()
  local out = {}
  for _, t in ipairs(TASKS) do if t.cmd:find("cc-branchdiff", 1, true) then out[#out + 1] = t end end
  return out
end
local function pendingBd()
  local out = {}
  for _, t in ipairs(bdTasks()) do if not t.done then out[#out + 1] = t end end
  return out
end
local function outFileOf(t) return t.cmd:match("> '([^']+)' 2>/dev/null$") end
local function land(t, code, output)
  local out = outFileOf(t)
  if output and out then write(out, output) end
  t.done = true
  quiet(function() t.cb(code, "", "") end)
  return out
end
local function lastJs(prefix)
  for i = #jsCalls, 1, -1 do if jsCalls[i]:sub(1, #prefix) == prefix then return jsCalls[i] end end
end
local function changesCalls(key)
  local out = {}
  for _, s in ipairs(jsCalls) do
    local k, body = s:match("^window%.ccDetailChanges%((%b\"\"), (.*)%)$")
    if k and json.decode(k) == key then out[#out + 1] = json.decode(body) end
  end
  return out
end
local function syncSince(n, needle)
  local hits = {}
  for i = n + 1, #SYNC do if SYNC[i]:find(needle, 1, true) then hits[#hits + 1] = SYNC[i] end end
  return hits
end

check("the sessions have their worktree identity", tile("fix") and tile("fix").wtRoot == FIX and tile("fix").isMainWt == false
      and tile("main") and tile("main").isMainWt == true)

local MB = "cccccccccccccccccccccccccccccccccccccccc"
local NUL = "\0"
local function z(t) return table.concat(t, NUL) .. NUL end
local SCAN = table.concat({
  "@@base\tmain\t1111111111111111111111111111111111111111",
  "@@wt\t" .. FIX .. "\tfix/y\taaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\t" .. MB,
  "@@ahead\t2",
  "@@commits", "abc1234\tAdd the chip", "def5678\tWire the tab",
  "@@numstat", z({ "10\t2\tapp.lua", "1\t1\t", "old name.txt", "new name.txt", "3\t0\tREADME.md" }),
  "@@status", z({ "M", "app.lua", "R095", "old name.txt", "new name.txt", "M", "README.md" }),
  "@@dirty", z({ "README.md" }),
  "@@untracked", "4\t0\tnew.lua",
  "" }, "\n")

-- ==== 0. the tick never scans ====
local n0 = #bdTasks()
eq("loading the panel starts no branch-diff scan", n0, 0)
tick(); tick()
eq("...nor does the tick", #bdTasks(), 0)

-- ==== 1. the refresher: one scan per repo, for its linked worktrees only ====
quiet(function() fx.refreshBranchDiff() end)
local t1 = pendingBd()[1]
eq("one scan for the repo", #bdTasks(), 1)
check("...through /bin/sh with its stdout in a scratch file",
      t1 and t1.bin == "/bin/sh" and (outFileOf(t1) or ""):find(T .. "/scratch/bdiff-", 1, true) == 1)
check("...from the main checkout, for the worktree the session works in", t1 and t1.cmd:find("'cc-branchdiff' '" .. SHOP .. "'", 1, true) ~= nil
      and t1.cmd:find("'" .. FIX .. "' > '", 1, true) ~= nil)
check("...running the branch diff's own program", t1 and t1.cmd:find("merge-base", 1, true) ~= nil)
local syncN = #SYNC
quiet(function() fx.refreshBranchDiff() end)
eq("no second scan while one runs", #bdTasks(), 1)
eq("...and the refresher runs no git synchronously", #syncSince(syncN, "merge-base"), 0)

-- ==== 2. it lands: the chip on the worktree's card and Instances row ====
local out1 = land(t1, 0, SCAN)
check("the scratch file is removed", not exists(out1))
tick()
local fixTile = tile("fix")
eq("the worktree session's tile carries the chip", fixTile and fixTile.branchDiff and fixTile.branchDiff.text, "+18 −3 · 2↑")
eq("...the main checkout's none", tile("main").branchDiff, nil)
fx._instancesView = { stackKey = fixTile.stackKey }
quiet(function() fx.pushInstances(true) end)
local inst = lastJs("window.ccInstances(")
check("the Instances row carries the chip", inst ~= nil and inst:find("+18 −3 · 2↑", 1, true) ~= nil)
fx._instancesView = nil

-- ==== 3. cadence: the cache holds; a status write or age scans again ====
write(CONFIG, json.encode({ branchDiff = { refreshSeconds = 120 } }))
CLOCK = CLOCK + 10
quiet(function() fx.refreshBranchDiff() end)
eq("a fresh scan isn't repeated", #bdTasks(), 1)
session("fix", "shop-fix", FIX, now + 500); tick()
quiet(function() fx.refreshBranchDiff() end)
eq("a status write within the gap waits (a burst of hook writes is one scan)", #bdTasks(), 1)
CLOCK = CLOCK + 25
quiet(function() fx.refreshBranchDiff() end)
eq("...and past the gap scans that worktree again", #bdTasks(), 2)
land(pendingBd()[1], 0, SCAN)
CLOCK = CLOCK + 60
quiet(function() fx.refreshBranchDiff() end)
eq("a quiet worktree holds for branchDiff.refreshSeconds", #bdTasks(), 2)
CLOCK = CLOCK + 70
quiet(function() fx.refreshBranchDiff() end)
eq("...then scans again", #bdTasks(), 3)
local t3 = pendingBd()[1]

-- ==== 4. a hung scan is reclaimed; its late exit can't clobber the new one ====
CLOCK = CLOCK + 70
quiet(function() fx.refreshBranchDiff() end)
check("a scan hung past 60s is terminated and restarted", t3.terminated == true and #bdTasks() == 4)
land(t3, 0, (SCAN:gsub("@@ahead\t2", "@@ahead\t9")))
tick()
eq("the reclaimed scan's late exit is dropped", tile("fix").branchDiff and tile("fix").branchDiff.text, "+18 −3 · 2↑")
-- a scan that fails keeps the last good chip
land(pendingBd()[1], 1, "")
tick()
eq("a failed scan keeps the last good chip", tile("fix").branchDiff and tile("fix").branchDiff.text, "+18 −3 · 2↑")

-- ==== 5. the Changes tab of a worktree session ====
local c0, k0 = #changesCalls("fix"), #bdTasks()
syncN = #SYNC
post({ a = "detail-changes", v = "fix" })
local cc = changesCalls("fix")
eq("opening it paints the cached scan at once", #cc - c0, 1)
local first = cc[#cc]
check("...as the branch view: base, merge-base, commits", first and first.branch and first.branch.base == "main"
      and first.branch.mb == "ccccccc" and first.branch.ahead == 2 and #first.branch.commits == 2)
check("...with every file and its counts", first and #first.files == 4 and first.totals and first.totals.add == 18)
eq("...and scans that worktree again in the background", #bdTasks() - k0, 1)
check("...for that worktree only", pendingBd()[1] and pendingBd()[1].cmd:find("'" .. FIX .. "' > '", 1, true) ~= nil)
eq("...running no git status of its own", #syncSince(syncN, "status --porcelain"), 0)
land(pendingBd()[1], 0, (SCAN:gsub("@@ahead\t2", "@@ahead\t3")))
cc = changesCalls("fix")
eq("the fresh scan is painted when it lands", cc[#cc] and cc[#cc].branch and cc[#cc].branch.ahead, 3)
local c1 = #changesCalls("fix")
CLOCK = CLOCK + 200
quiet(function() fx.refreshBranchDiff() end)
check("(a later scan from the refresher)", pendingBd()[1] ~= nil)
land(pendingBd()[1], 0, SCAN)
eq("...once: a later scan doesn't repaint a tab nobody asked again", #changesCalls("fix"), c1)

-- its per-file diff: from the merge-base, rename-aware, and only for a listed file
syncN = #SYNC
post({ a = "detail-diff", v = "fix", text = "new name.txt" })
local dcmd = syncSince(syncN, " diff ")[1] or ""
check("a file's diff is taken from the merge-base  (" .. dcmd .. ")", dcmd:find("diff " .. MB, 1, true) ~= nil
      and dcmd:find("'" .. FIX .. "'", 1, true) ~= nil)
check("...rename-aware, from its old path", dcmd:find("-M", 1, true) ~= nil and dcmd:find("'old name.txt'", 1, true) ~= nil)
check("...and reaches the tab", (lastJs("window.ccDetailDiff(") or ""):find("+added", 1, true) ~= nil)
syncN = #SYNC
post({ a = "detail-diff", v = "fix", text = "/etc/passwd" })
eq("a path the tab didn't list runs no git", #syncSince(syncN, " diff "), 0)
check("...and gets an empty diff", (lastJs("window.ccDetailDiff(") or ""):find('"/etc/passwd", ""', 1, true) ~= nil)

-- 2026-12-07: a scan that fails must still answer the tab that asked -- with no answer, the tab sat
-- on "Loading changes…" until it was reopened
local c2 = #changesCalls("fix")
post({ a = "detail-changes", v = "fix" })
land(pendingBd()[1], 1, "")
cc = changesCalls("fix")
eq("a failed scan answers the waiting tab with the last good scan", #cc - c2, 2)
check("...as the branch view", cc[#cc] and cc[#cc].branch ~= nil)
fx._bdiff.byWt[FIX] = nil   -- never scanned
c2 = #changesCalls("fix")
post({ a = "detail-changes", v = "fix" })
eq("with no scan yet the tab waits for one", #changesCalls("fix"), c2)
land(pendingBd()[1], 1, "")
cc = changesCalls("fix")
check("...and if that scan fails, it gets the plain view instead of loading forever",
      #cc == c2 + 1 and cc[#cc].branch == nil and cc[#cc].files ~= nil)
quiet(function() fx.refreshBranchDiff() end)   -- back to a good scan for what follows
if pendingBd()[1] then land(pendingBd()[1], 0, SCAN) end

-- ==== 6. the main checkout keeps the plain view ====
k0 = #bdTasks()
syncN = #SYNC
post({ a = "detail-changes", v = "main" })
cc = changesCalls("main")
check("a main-checkout session gets the plain uncommitted view", cc[#cc] and cc[#cc].branch == nil and cc[#cc].files
      and cc[#cc].files[1] and cc[#cc].files[1].path == "app.lua")
eq("...from git status", #syncSince(syncN, "status --porcelain"), 1)
eq("...and starts no branch scan", #bdTasks(), k0)
syncN = #SYNC
post({ a = "detail-diff", v = "main", text = "app.lua" })
check("...its diff is against HEAD, as before", (syncSince(syncN, " diff ")[1] or ""):find("diff HEAD", 1, true) ~= nil)

-- ==== 7. branchDiff.enabled = false ====
write(CONFIG, json.encode({ branchDiff = { enabled = false } }))
CLOCK = CLOCK + 1000
k0 = #bdTasks()
quiet(function() fx.refreshBranchDiff() end)
eq("switched off: no scans", #bdTasks(), k0)
tick()
eq("...and no chip", tile("fix").branchDiff, nil)
post({ a = "detail-changes", v = "fix" })
cc = changesCalls("fix")
check("...and the Changes tab is the plain view again", cc[#cc] and cc[#cc].branch == nil)

os.execute("rm -r '" .. T .. "' 2>/dev/null")
finish()
