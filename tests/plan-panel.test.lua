-- plan-panel.test.lua : BEHAVIORAL fixture -- the Plan view's data comes from cc-pm.sh in a
-- background task, one run per project at a time (2026-12-05).
--
-- Adam has no project manager; the stories tab now shows each story's stage. The stage rule lives
-- in cc-pm.sh alone (the /pm skill reads the same answer), and the script reads My List's archive
-- -- 1.4MB on Adam's Mac -- so the panel must never run it on its own thread: Hammerspoon is
-- single-threaded and a synchronous run would freeze every card. The panel asks through
-- FX.planRefresh: an hs.task, one per plan root, its answer kept a few seconds.
--
-- Loads the real claude-dashboard.lua under a stubbed hs whose hs.task RUNS the real cc-pm.sh
-- when the test says so, then posts the panel's own detail-plan messages. Side-effect-free: every
-- file lives in a temp dir, HOME included, and the script is run with that HOME.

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
local function finish() print("-- plan-panel.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

local T
do local p = io.popen('cd "$(mktemp -d 2>/dev/null)" && pwd -P'); T = p and p:read("*l"); if p then p:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
local function write(path, s) local f = io.open(path, "w"); f:write(s); f:close() end
local function exists(path) local f = io.open(path, "r"); if f then f:close(); return true end return false end
local REL = "/spec/product/user-stories.md"

-- shop: a project with a plan (stories that lead with ids, checks in TODO.md, one of them checked
--       off in My List); a session at its main checkout and one in its worktree shop-fix
-- other: a second project, for the run that fails
local SHOP, FIX, OTHER = T .. "/shop", T .. "/shop-fix", T .. "/other"
os.execute('mkdir -p "' .. T .. '/status" "' .. T .. '/.claude" "' .. T .. '/scratch"'
  .. ' "' .. SHOP .. '/.git/worktrees/shop-fix" "' .. SHOP .. '/spec/product" "' .. FIX .. '" "' .. OTHER .. '/spec/product"')
write(SHOP .. "/.git/HEAD", "ref: refs/heads/main\n")
write(SHOP .. "/.git/worktrees/shop-fix/HEAD", "ref: refs/heads/fix/y\n")
write(SHOP .. REL, "# Shop\n\nRoles: the **guest**.\n\n## Checkout\n\n"
  .. "- US-001: As a **guest**, I want to pay, so that I'm booked.\n"
  .. "- US-002: As a **guest**, I want a receipt, so that I have proof.\n")
write(SHOP .. "/TODO.md", "- [x] US-001: A test card payment marks the booking paid (checkout)\n"
  .. "- [x] US-002: A receipt is mailed after payment (mailer)\n")
write(OTHER .. REL, "## A\n\n- US-001: As a **user**, I want a thing, so that I have it.\n")
local function enc(p) return (p:gsub("[^A-Za-z0-9]", "-")) end
write(T .. "/worklist.json", json.encode({ generic = {},
  byProject = { [enc(SHOP)] = { { id = "a1", src = "todo", done = true, doneTs = 1790000000, ts = 1789990000, fileDone = true,
    text = "x", srcText = "US-001: A test card payment marks the booking paid (checkout)" } } },
  todoMeta = { [enc(SHOP)] = { cwd = SHOP, mtime = 1, seen = {} } } }))
-- the scripts the panel runs live in ~/.claude
os.execute('cp "' .. ROOT .. 'cc-pm.sh" "' .. ROOT .. 'cc-lib.sh" "' .. T .. '/.claude/"')

local now = os.time()
local function session(id, name, cwd, launch)
  write(T .. "/status/" .. id .. ".json", json.encode({ status = "idle", session_id = id, name = name, cwd = cwd,
    since = now, updated = now, editor = "vscode",
    transcript_path = T .. "/.claude/projects/" .. enc(launch) .. "/" .. id .. ".jsonl" }))
end
session("main", "shop", SHOP, SHOP)
session("fix", "shop-fix", FIX, FIX)
session("other", "other", OTHER, OTHER)

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json",
              CC_LABELS_FILE = T .. "/labels.json", CC_SCRATCH_DIR = T .. "/scratch", HOME = T }
os.getenv = function(k) if ENV[k] then return ENV[k] end return realGetenv(k) end

-- ---- stubbed hs: git answers for the fixture repos; files exist where written ----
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
-- every command the dashboard runs SYNCHRONOUSLY (hs.execute blocks the whole panel)
local SYNC = {}
-- a plan file's mtime when the test moves it, and how often the dashboard stats a plan file
MTIME, STATS = {}, 0
-- every hs.task it builds; :start() only queues it. finish(task) runs the task's real command
-- with this fixture's HOME and stores, then calls the task's callback -- the test decides when.
local TASKS = {}
local function shq(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function newTask(bin, cb, args)
  -- (done is set here: the catch-all __index below would answer a missing field with a function)
  local t = { bin = bin, cb = cb, args = args or {}, started = false, terminated = false, done = false }
  t.cmd = tostring(bin) .. " " .. table.concat(t.args, " ")
  return setmetatable(t, { __index = function(_, k)
    if k == "start" then return function(self) self.started = true; TASKS[#TASKS + 1] = self; return self end end
    if k == "terminate" then return function(self) self.terminated = true; return self end end
    return function(self) return self end
  end })
end
local function finish_task(t)
  local argv = { shq(t.bin) }
  for _, a in ipairs(t.args) do argv[#argv + 1] = shq(a) end
  local _, _, code = os.execute("HOME=" .. shq(T) .. " CC_WORKLIST_FILE=" .. shq(T .. "/worklist.json")
    .. " CC_STATUS_DIR=" .. shq(T .. "/status")
    .. " CC_CONFIG_FILE=" .. shq(T .. "/cc-config.json") .. " " .. table.concat(argv, " "))
  t.done = true
  t.cb(tonumber(code) or 1, "", "")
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
    attributes = function(path, attr)
      if type(path) == "string" and (path:find("user-stories.md", 1, true) or path:find("flows.md", 1, true)) then
        STATS = STATS + 1
      end
      if type(path) == "string" and exists(path) then
        local m = MTIME[path] or (now - 10)
        if attr == "modification" then return m end
        -- size too: the real hs.fs.attributes has it, and My List's cache (FX._wlCache) needs both
        local f = io.open(path, "r"); local size = f and f:seek("end") or 0; if f then f:close() end
        if attr == "size" then return size end
        if attr == nil then return { mode = "file", modification = m, size = size } end
        return nil
      end
      return nil, "cannot obtain information from file '" .. tostring(path) .. "': No such file or directory"
    end,
    mkdir = function() return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function(cmd)
    cmd = tostring(cmd)
    SYNC[#SYNC + 1] = cmd
    if cmd:find("rev-parse", 1, true) then
      for _, g in ipairs(GIT) do
        -- the folder itself or anything under it, quoted as the dashboard quotes it
        if cmd:find("'" .. g[1] .. "'", 1, true) or cmd:find("'" .. g[1] .. "/", 1, true) then
          if cmd:find("--show-toplevel", 1, true) and not cmd:find("--git-common-dir", 1, true) then
            return (g[2]:match("^([^\n]*)\n")) .. "\n"
          end
          return g[2]
        end
      end
    end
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
-- 2026-12-07: the load stamps each plan's mtime look with the real clock. A load that crossed a
-- second boundary left those stamps a second behind a test clock read from os.time() afterwards,
-- so the 15 s look fell inside the "eight quiet ticks" (a flake in guard-flags' post-merge gate).
-- Pinned here: the load always runs one second behind the wall clock the test starts from.
local realTime = os.time
local LOAD_T = realTime() - 1
os.time = function(t) if t ~= nil then return realTime(t) end return LOAD_T end
local ok, err = quiet(function() dofile(ROOT .. "claude-dashboard.lua") end)
os.time = realTime
check("the dashboard loads and runs its first refresh", ok)
if not ok then print("       " .. tostring(err)); finish() end
check("the panel's message callback was registered", type(CALLBACK) == "function")
if type(CALLBACK) ~= "function" then finish() end

local function post(tbl) return quiet(function() CALLBACK({ body = json.encode(tbl) }) end) end
-- every window.ccStoriesPlan(key, plan) call so far, in order: { key, plan (false for null) }
local function planCalls()
  local out = {}
  for _, s in ipairs(jsCalls) do
    local k, body = s:match("^window%.ccStoriesPlan%((%b\"\"), (.*)%)$")
    if k then out[#out + 1] = { key = json.decode(k), plan = (body ~= "null") and json.decode(body) or false } end
  end
  return out
end
local function pmTasks()
  local out = {}
  for _, t in ipairs(TASKS) do if t.cmd:find("cc-pm.sh", 1, true) then out[#out + 1] = t end end
  return out
end
local function pending()
  local out = {}
  for _, t in ipairs(pmTasks()) do if not t.done then out[#out + 1] = t end end
  return out
end
local function rootsOf(tasks)
  local r = {}
  for _, t in ipairs(tasks) do
    if t.cmd:find(OTHER, 1, true) then r[#r + 1] = "other" elseif t.cmd:find(SHOP, 1, true) then r[#r + 1] = "shop" else r[#r + 1] = "?" end
  end
  table.sort(r)
  return table.concat(r, ",")
end
local function stageOf(plan, id)
  for _, s in ipairs((plan and plan.stories) or {}) do if s.id == id then return tostring(s.stage) .. "/" .. tostring(s.sub or "-") end end
  return "missing"
end

local dash = rawget(_G, "__ccDashboard")
local fx = dash and dash.fx
check("the dashboard exposes its effects", type(fx) == "table" and type(fx.stepPlan) == "function")
if type(fx) ~= "table" or type(fx.stepPlan) ~= "function" then finish() end
-- the test's clock starts at the load's own latest stamp, never at the wall clock (see LOAD_T)
local CLOCK = 0
for _, m in pairs(fx._planTick.mt) do CLOCK = math.max(CLOCK, tonumber(m.at) or 0) end
for _, e in pairs(fx._plan) do CLOCK = math.max(CLOCK, tonumber(e.at) or 0) end
check("the load stamped its plan looks (the clock has something to start from)", CLOCK > 0)
if CLOCK == 0 then CLOCK = os.time() end
fx.now = function() return CLOCK end
local function tiles() return fx._shownItems or {} end
local function tile(key) for _, it in ipairs(tiles()) do if it.key == key then return it end end end
local function chip(key) local it = tile(key); return it and it.plan and it.plan.label or nil end
local function tick() return quiet(function() fx.stepPlan(tiles(), {}) end) end

-- ==== the tick: a chip on the card, and nothing on a quiet tick ====
eq("the first refresh asks cc-pm.sh once per project that has stories (shop's two sessions share one run)",
   rootsOf(pmTasks()), "other,shop")
local t1 = pmTasks()[1]
check("...as a background task: status --json --root <the main checkout>",
  t1 and t1.cmd:find("status", 1, true) ~= nil and t1.cmd:find("--json", 1, true) ~= nil and t1.cmd:find("--root", 1, true) ~= nil)
check("...with no session id handed down (the script lets a session read only its own project)",
  t1 and t1.cmd:find("/usr/bin/env", 1, true) ~= nil and t1.cmd:find("CLAUDE_CODE_SESSION_ID", 1, true) ~= nil
  and t1.cmd:find("-u", 1, true) ~= nil)
local sync = 0
for _, c in ipairs(SYNC) do if c:find("cc-pm", 1, true) then sync = sync + 1 end end
eq("...and never through hs.execute, which would freeze the panel", sync, 0)
eq("no chip before the answer is in", tostring(chip("main")) .. "/" .. tostring(chip("other")), "nil/nil")
for _, t in ipairs(pending()) do finish_task(t) end
check("the next tick runs clean", (tick()))
-- (shop's checked-off item is old, so the panel's own daily sweep has archived it by now: the
-- script finds the mark in the archive, under the same HOME)
eq("the card of a project with a plan shows verified/total", chip("main"), "📐 1/2 ✔")
eq("...on every instance of that project", chip("fix"), "📐 1/2 ✔")
eq("...and another project its own", chip("other"), "📐 0/1 ✔")
check("the chip's tooltip spells it out", (tile("main").plan.tip or ""):find("1 of 2 stories verified", 1, true) ~= nil)
local pushed = {}
for _, c in ipairs(planCalls()) do pushed[c.key] = c.plan end
eq("an answer is pushed to the webview for each session of that project, so an open Plan tab updates by itself",
   stageOf(pushed.main, "US-001") .. " " .. stageOf(pushed.fix, "US-002") .. " " .. stageOf(pushed.other, "US-001"),
   "verified/- toverify/- scoped/-")
eq("...with My List read for this project", pushed.main and pushed.main.mylist, "ok")

-- My List's store was rewritten while that first run was in flight (the load imported shop's
-- TODO.md), so its answer may predate the import: it is asked for once more, then left alone
CLOCK = CLOCK + 6; tick()
eq("a My List change that landed during a run is caught up with by one more", rootsOf(pending()), "other,shop")
for _, t in ipairs(pending()) do finish_task(t) end
tick()
eq("...which leaves the chip as it was", chip("main"), "📐 1/2 ✔")

-- 2026-12-05: Hammerspoon is single-threaded and the tick is 1 Hz. A plan step that ran, or even
-- stat'd, on every tick would be paid by every card, every second.
local n0, s0, c0 = #pmTasks(), STATS, #planCalls()
for i = 1, 8 do CLOCK = CLOCK + 1; tick() end
eq("eight quiet ticks start no run", #pmTasks() - n0, 0)
eq("...stat no plan file", STATS - s0, 0)
eq("...and push nothing", #planCalls() - c0, 0)
eq("...while the chip stays", chip("main"), "📐 1/2 ✔")
CLOCK = CLOCK + 8; tick()
check("past 15 seconds the plan files' mtimes are looked at", STATS - s0 > 0)
eq("...and, unchanged, start no run", #pmTasks() - n0, 0)

-- a plan file changed
MTIME[SHOP .. REL] = now + 100
CLOCK = CLOCK + 16; tick()
eq("a stories file whose mtime moved refreshes that project alone", rootsOf(pending()), "shop")
tick(); tick()
eq("...one run at a time, however many ticks pass meanwhile", #pending(), 1)
for _, t in ipairs(pending()) do finish_task(t) end
tick()

-- My List changed (a click, or a TODO.md import): the store is one file for every project
n0 = #pmTasks()
fx.writeWorklist(fx.readWorklist())
tick()
eq("a My List change refreshes a project at once -- but not the one that just ran (a session's TODO.md edits come in bursts)",
   rootsOf(pending()), "other")
CLOCK = CLOCK + 6; tick()
eq("...which follows a few seconds later: every project with a plan is refreshed", rootsOf(pending()), "other,shop")
for _, t in ipairs(pending()) do finish_task(t) end
tick()
eq("the chip is unchanged by an answer that says the same", chip("main"), "📐 1/2 ✔")

-- ==== the Plan tab asking ====
c0, n0 = #planCalls(), #pmTasks()
post({ a = "detail-plan", v = "main" })
eq("opening the tab right after an answer starts no run", #pmTasks() - n0, 0)
eq("...and is answered at once", #planCalls() - c0, 1)
CLOCK = CLOCK + 16
post({ a = "detail-plan", v = "main" })
eq("opening it once the answer has aged asks again", rootsOf(pending()), "shop")
c0 = #planCalls()
post({ a = "detail-plan", v = "fix" })
eq("...and a second ask for the same project (from its worktree's instance) starts no second run", #pending(), 1)
eq("...nothing is painted before the answer is in", #planCalls() - c0, 0)
for _, t in ipairs(pending()) do finish_task(t) end
local calls = planCalls()
local got = {}
for i = c0 + 1, #calls do got[#got + 1] = calls[i].key end
table.sort(got)
check("the answer reaches both callers", table.concat(got, ","):find("fix", 1, true) ~= nil and table.concat(got, ","):find("main", 1, true) ~= nil)
n0 = #pmTasks()
post({ a = "detail-plan", v = "main", text = "changed" })
eq("after a stories save the cached answer is not trusted: a new run", #pmTasks() - n0, 1)
for _, t in ipairs(pending()) do finish_task(t) end

-- ==== a run that fails leaves no status ====
os.remove(T .. "/.claude/cc-pm.sh")
MTIME[OTHER .. REL] = now + 200
CLOCK = CLOCK + 16; tick()
eq("(a changed file starts the run that will fail)", rootsOf(pending()), "other")
for _, t in ipairs(pending()) do finish_task(t) end
tick()
eq("a project whose run failed shows no chip (never an empty plan that reads as nothing drifted)", chip("other"), nil)
eq("...while the other project keeps its own", chip("main"), "📐 1/2 ✔")
calls = planCalls()
eq("...and its open tab is told there is no status", calls[#calls] and (calls[#calls].key .. "/" .. tostring(calls[#calls].plan)), "other/false")
n0 = #pmTasks()
for i = 1, 5 do CLOCK = CLOCK + 1; tick() end
eq("a failed run is not retried tick after tick", #pmTasks() - n0, 0)
post({ a = "detail-plan", v = "nobody" })
calls = planCalls()
eq("a session that is gone gets no plan and no run", tostring(calls[#calls] and calls[#calls].plan) .. "/" .. (#pmTasks() - n0), "false/0")

finish()
