-- plan-root.test.lua : BEHAVIORAL fixture -- a project's plan is its main checkout's, whichever
-- instance you look at (2026-12-05).
--
-- 2026-12-05: the User Stories tab read <session cwd>/spec/product/user-stories.md. Shepherd's
-- own sessions cd into subfolders and sit in worktrees, so one project card showed the stories on
-- one instance and no tab on the next, and a save from a worktree's instance edited that
-- worktree's copy. The tab now reads the plan root (core.planRoot via FX.planRootOf): the repo's
-- main checkout, else the launch folder; stories that exist only on a worktree's branch are still
-- shown, flagged.
--
-- Loads the real claude-dashboard.lua under a stubbed hs whose `git` answers for throwaway
-- repos, then posts the panel's own detail-stories / stories-save messages. Side-effect-free:
-- every file lives in a temp dir, HOME included.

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
local function finish() print("-- plan-root.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

local T
do local p = io.popen("mktemp -d 2>/dev/null"); T = p and p:read("*l"); if p then p:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
local function write(path, s) local f = io.open(path, "w"); f:write(s); f:close() end
local function read(path) local f = io.open(path, "r"); if not f then return nil end local s = f:read("*a"); f:close(); return s end
local function exists(path) local f = io.open(path, "r"); if f then f:close(); return true end return false end
local REL = "/spec/product/user-stories.md"

-- shop: a repo whose MAIN checkout has the stories; a worktree (shop-fix) with an older copy;
--       a session that launched at the main checkout and has cd'd into src/deep
-- solo: a repo whose stories exist only on the branch of its worktree (solo-new)
-- plain: no repo at all; the session launched in it and cd'd into notes/
-- bare-ish empty: a repo with no stories anywhere
local SHOP, FIX, SOLO, NEW, PLAIN, EMPTY = T .. "/shop", T .. "/shop-fix", T .. "/solo", T .. "/solo-new", T .. "/plain", T .. "/empty"
os.execute('mkdir -p "' .. T .. '/status" "' .. T .. '/.claude"'
  .. ' "' .. SHOP .. '/.git/worktrees/shop-fix" "' .. SHOP .. '/src/deep" "' .. SHOP .. '/spec/product"'
  .. ' "' .. FIX .. '/spec/product"'
  .. ' "' .. SOLO .. '/.git/worktrees/solo-new" "' .. NEW .. '/spec/product"'
  .. ' "' .. PLAIN .. '/spec/product" "' .. PLAIN .. '/notes" "' .. EMPTY .. '/.git"')
write(SHOP .. "/.git/HEAD", "ref: refs/heads/main\n")
write(SHOP .. "/.git/worktrees/shop-fix/HEAD", "ref: refs/heads/fix/y\n")
write(SOLO .. "/.git/HEAD", "ref: refs/heads/main\n")
write(SOLO .. "/.git/worktrees/solo-new/HEAD", "ref: refs/heads/feat/plan\n")
write(EMPTY .. "/.git/HEAD", "ref: refs/heads/main\n")
local MAIN_STORIES = "# Shop\n\nRoles: the **guest**.\n\n## Checkout\n\n- US-001: As a **guest**, I want to pay, so that I'm booked.\n"
write(SHOP .. REL, MAIN_STORIES)
write(FIX .. REL, "# Shop\n\n## Checkout\n\n- US-001: As a **guest**, I want the OLD wording, so that it is stale.\n")
write(NEW .. REL, "# Solo\n\n## New\n\n- US-001: As a **dev**, I want a plan, so that it is tracked.\n")
write(PLAIN .. REL, "# Plain\n\n## Notes\n\n- US-001: As a **writer**, I want notes, so that I keep them.\n")

local function enc(p) return (p:gsub("[^A-Za-z0-9]", "-")) end
local now = os.time()
local function session(id, name, cwd, launch)
  write(T .. "/status/" .. id .. ".json", json.encode({ status = "idle", session_id = id, name = name, cwd = cwd,
    since = now, updated = now, editor = "vscode",
    transcript_path = T .. "/.claude/projects/" .. enc(launch) .. "/" .. id .. ".jsonl" }))
end
session("deep", "shop", SHOP .. "/src/deep", SHOP)   -- launched at the main checkout, cd'd into a subfolder
session("fix", "shop-fix", FIX, FIX)                 -- sits in a worktree
session("new", "solo-new", NEW, NEW)                 -- a worktree whose branch alone has stories
session("plain", "plain", PLAIN .. "/notes", PLAIN)  -- no repo; cd'd into notes/
session("empty", "empty", EMPTY, EMPTY)              -- a repo with no stories

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json",
              CC_LABELS_FILE = T .. "/labels.json", HOME = T }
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
  { NEW, NEW .. "\n" .. SOLO .. "/.git\n" .. SOLO .. "/.git/worktrees/solo-new\n" },
  { SHOP, SHOP .. "\n" .. SHOP .. "/.git\n" .. SHOP .. "/.git\n" },
  { SOLO, SOLO .. "\n" .. SOLO .. "/.git\n" .. SOLO .. "/.git\n" },
  { EMPTY, EMPTY .. "\n" .. EMPTY .. "/.git\n" .. EMPTY .. "/.git\n" },
}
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
  "keycodes", "canvas", "image", "sound", "notify", "osascript", "dialog", "http", "task", "base", "console" }) do
  hs[ns] = mkstub()
end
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
-- the newest window.<fn>(key, payload) call for `key`
local function lastCall(fn, key)
  local found
  for _, s in ipairs(jsCalls) do
    local k, body = s:match("^window%." .. fn .. "%((%b\"\"), (.*)%)$")
    if k and json.decode(k) == key then found = json.decode(body) end
  end
  return found
end
local function storyTexts(reply)
  local out = {}
  for _, b in ipairs((reply and reply.blocks) or {}) do if b.raw == nil then out[#out + 1] = b.text end end
  return table.concat(out, " | ")
end

-- ---- which sessions get the tab ----
local dash = rawget(_G, "__ccDashboard")
local shown = dash and dash.fx and dash.fx._shownItems or nil
check("the first refresh listed the five sessions", type(shown) == "table" and #shown == 5)
local flag = {}
for _, it in ipairs(shown or {}) do flag[it.key] = it.has_user_stories end
eq("a session that cd'd into a subfolder still has the stories tab", flag.deep, true)
eq("a session in a worktree has it too", flag.fix, true)
eq("a session whose branch alone has stories has it", flag.new, true)
eq("a session in a plain folder, cd'd into a subfolder, has it", flag.plain, true)
eq("a repo with no stories anywhere has no tab", flag.empty, nil)

-- ---- what each one reads ----
post({ a = "detail-stories", v = "deep" })
local r = lastCall("ccStories", "deep")
eq("from src/deep: the main checkout's stories", storyTexts(r), "US-001: As a **guest**, I want to pay, so that I'm booked.")
eq("...not flagged as branch-only", r and r.branchOnly, nil)
post({ a = "detail-stories", v = "fix" })
r = lastCall("ccStories", "fix")
eq("from the worktree: the MAIN checkout's stories, not the worktree's older copy",
   storyTexts(r), "US-001: As a **guest**, I want to pay, so that I'm booked.")
post({ a = "detail-stories", v = "new" })
r = lastCall("ccStories", "new")
eq("stories only on a worktree's branch are shown from that worktree",
   storyTexts(r), "US-001: As a **dev**, I want a plan, so that it is tracked.")
eq("...flagged with the branch they wait on", r and r.branchOnly, "feat/plan")
post({ a = "detail-stories", v = "plain" })
eq("in a plain folder: the launch folder's stories", storyTexts(lastCall("ccStories", "plain")),
   "US-001: As a **writer**, I want notes, so that I keep them.")
post({ a = "detail-stories", v = "empty" })
eq("no stories anywhere: missing", (lastCall("ccStories", "empty") or {}).missing, true)

-- ---- a save lands in the file that was loaded ----
post({ a = "detail-stories", v = "fix" })
r = lastCall("ccStories", "fix")
local blocks = r.blocks
for _, b in ipairs(blocks) do
  if b.raw == nil then b.text = "US-001: As a **guest**, I want to pay by card, so that I'm booked."; b.dirty = true end
end
local fixBefore = read(FIX .. REL)
post({ a = "stories-save", v = "fix", hash = r.hash, blocks = blocks })
local saved = lastCall("ccStoriesSaved", "fix")
eq("a save from the worktree's instance succeeds", saved and saved.ok, true)
check("...and edits the main checkout's file", (read(SHOP .. REL) or ""):find("I want to pay by card", 1, true) ~= nil)
eq("...leaving the worktree's own copy byte for byte", read(FIX .. REL), fixBefore)
-- a stale panel can't clobber: the hash it loaded no longer matches
post({ a = "stories-save", v = "deep", hash = r.hash, blocks = blocks })
eq("a save on a hash the file has moved past is refused", (lastCall("ccStoriesSaved", "deep") or {}).error, "changed")

finish()
