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
-- every hs.task it builds; :start() only queues it. finish(task) runs the task's real command
-- with this fixture's HOME and stores, then calls the task's callback -- the test decides when.
local TASKS = {}
local function shq(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function newTask(bin, cb, args)
  local t = { bin = bin, cb = cb, args = args or {}, started = false, terminated = false }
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
      if type(path) == "string" and exists(path) then
        if attr == "modification" then return now - 10 end
        if attr == nil then return { mode = "file", modification = now - 10 } end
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
local ok, err = quiet(function() dofile(ROOT .. "claude-dashboard.lua") end)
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
local function stageOf(plan, id)
  for _, s in ipairs((plan and plan.stories) or {}) do if s.id == id then return tostring(s.stage) .. "/" .. tostring(s.sub or "-") end end
  return "missing"
end

-- ---- asking: one background run, never a synchronous one ----
post({ a = "detail-plan", v = "main" })
eq("opening the Plan tab starts one cc-pm.sh run", #pmTasks(), 1)
local t1 = pmTasks()[1]
check("...as a background task for the project's main checkout",
  t1 and t1.cmd:find("status", 1, true) ~= nil and t1.cmd:find("--json", 1, true) ~= nil
  and t1.cmd:find("--root", 1, true) ~= nil and t1.cmd:find(SHOP, 1, true) ~= nil)
check("...with no session id handed down (the script lets a session read only its own project)",
  t1 and t1.cmd:find("/usr/bin/env", 1, true) ~= nil and t1.cmd:find("CLAUDE_CODE_SESSION_ID", 1, true) ~= nil
  and t1.cmd:find("-u", 1, true) ~= nil)
local sync = 0
for _, c in ipairs(SYNC) do if c:find("cc-pm", 1, true) then sync = sync + 1 end end
eq("...and never through hs.execute, which would freeze the panel", sync, 0)
eq("nothing is painted before the answer is in", #planCalls(), 0)
post({ a = "detail-plan", v = "fix" })
eq("asking again for the same project (from its worktree's instance) starts no second run", #pmTasks(), 1)

-- ---- the answer ----
finish_task(t1)
local calls = planCalls()
eq("the answer reaches both callers", #calls, 2)
local plan = calls[1] and calls[1].plan or nil
eq("...as the plan cc-pm.sh computed", plan and plan.plan, "ok")
eq("...with My List read for this project", plan and plan.mylist, "ok")
-- (that item was checked off long ago, so the panel's own daily sweep has moved it into the
-- archive by now: the script finds the mark there, under the same HOME)
eq("a story whose only check Adam checked off reads Verified", stageOf(plan, "US-001"), "verified/-")
eq("a story whose check a session ticked reads To verify", stageOf(plan, "US-002"), "toverify/-")
eq("the worktree's instance got the same plan", stageOf(calls[2] and calls[2].plan, "US-001"), "verified/-")
eq("...addressed to its own key", calls[2] and calls[2].key, "fix")

-- ---- kept for a few seconds ----
post({ a = "detail-plan", v = "main" })
eq("asking again right away starts no run", #pmTasks(), 1)
eq("...and is answered at once, from the answer just given", #planCalls(), 3)
post({ a = "detail-plan", v = "main", text = "changed" })
eq("after a stories save the cached answer is not trusted: a new run", #pmTasks(), 2)
finish_task(pmTasks()[2])
eq("...whose answer is painted", #planCalls(), 4)

-- ---- a run that fails leaves no status ----
os.remove(T .. "/.claude/cc-pm.sh")
post({ a = "detail-plan", v = "other" })
eq("another project gets its own run", #pmTasks(), 3)
finish_task(pmTasks()[3])
calls = planCalls()
eq("a run that fails answers with no plan (never an empty one)", calls[#calls] and calls[#calls].plan, false)
post({ a = "detail-plan", v = "other" })
eq("...and is not retried on the next ask", #pmTasks(), 3)
post({ a = "detail-plan", v = "nobody" })
calls = planCalls()
eq("a session that is gone gets no plan and no run", tostring(calls[#calls] and calls[#calls].plan) .. "/" .. #pmTasks(), "false/3")

finish()
