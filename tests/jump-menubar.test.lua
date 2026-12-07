-- jump-menubar.test.lua : two ways to get around the fleet (mining round 5, 2026-12-07).
--   A) one global hotkey opens a fuzzy chooser of every session; Return jumps to it.
--   B) the 🐑 menu-bar item carries the number of sessions that need Adam.
-- Part 1 pins the pure logic in cc-core; part 2 loads the real claude-dashboard.lua under a
-- stubbed hs (captured hotkeys, menu bar and chooser) over three fixture sessions and drives it.
-- Side-effect-free: every file lives in a temp dir, and HOME points there too.
-- Run with plain `lua` (tests/run.sh runs it with HOME set to a temp dir).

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
local function finish()
  print("-- jump-menubar.test.lua: " .. run .. " run, " .. failed .. " failed --")
  os.exit(failed == 0 and 0 or 1)
end

local core = dofile(ROOT .. "cc-core.lua")
core.json = json

local function texts(rows)
  local out = {}
  for i, r in ipairs(rows or {}) do out[i] = r.text end
  return table.concat(out, " | ")
end

-- ---- Jump by typing: the chooser's rows (2026-12-07) ----
do
  local NOW = 100000
  local list = {
    { key = "done1", name = "notes", stackName = "notes", status = "done", since = NOW - 7200, updated = NOW - 7200, needsYou = "no" },
    { key = "work1", name = "shepherd", stackName = "shepherd", status = "working", since = NOW - 90, updated = NOW - 5, needsYou = "no" },
    { key = "need2", name = "api", stackName = "api", status = "approval", since = NOW - 30, updated = NOW - 30, needsYou = "needs", needsYouSource = "approval" },
    { key = "work2", name = "site", stackName = "site", status = "working", since = NOW - 600, updated = NOW - 60, needsYou = "no" },
    { key = "need1", name = "billing", stackName = "billing", status = "done", since = NOW - 400, updated = NOW - 400,
      needsYou = "needs", needsYouSource = "ask", askHeld = true },
    { key = "fyi1", name = "docs", stackName = "docs", status = "error", since = NOW - 50, updated = NOW - 50,
      needsYou = "fyi", needsYouSource = "error", retrying = true },
  }
  local rows = core.jumpChooserRows(list, NOW)
  eq("jump rows: one row per session", #rows, 6)
  -- needs-you first (longest waiting first), then working (most recently active first), then the rest
  eq("jump rows: the longest-waiting needs-you session leads", rows[1].key, "need1")
  eq("jump rows: the other needs-you session comes second", rows[2].key, "need2")
  eq("jump rows: the most recently active working session follows the needs-you ones", rows[3].key, "work1")
  eq("jump rows: the other working session comes next", rows[4].key, "work2")
  check("jump rows: heads-up and finished sessions come last", (rows[5].key == "fyi1" or rows[5].key == "done1")
    and (rows[6].key == "fyi1" or rows[6].key == "done1"))
  -- what a row says: the project, then its status word and how long
  eq("jump rows: the text names the project", rows[1].text, "billing")
  eq("jump rows: a needs-you row says Needs you and how long", rows[1].subText, "Needs you · 6m")
  eq("jump rows: a working row says Working and how long", rows[3].subText, "Working · 1m")
  local byKey = {}
  for _, r in ipairs(rows) do byKey[r.key] = r end
  eq("jump rows: a finished row says Ready for you", byKey.done1.subText, "Ready for you · 2h")
  eq("jump rows: a heads-up the session retries says Retrying", byKey.fyi1.subText, "Retrying · 50s")
  -- a heads-up is NEVER ranked with the needs-you rows (the verdict, not the raw status)
  check("jump rows: a heads-up never ranks above a working session", rows[3].key ~= "fyi1" and rows[1].key ~= "fyi1")
end

do
  local NOW = 5000
  -- two sessions in one repo: the card name is the repo, the row says which chat/branch it is
  local a = { key = "a", name = "repo", stackName = "Shepherd", label = "", sessTitle = "Fix the menu bar",
              branch = "feat/menubar", isMainWt = false, status = "working", since = NOW - 10, updated = NOW }
  local b = { key = "b", name = "repo", stackName = "Shepherd", branch = "main", isMainWt = true,
              status = "idle", since = NOW - 10, updated = NOW - 100 }
  local c = { key = "c", name = "scratch", label = "Scratch pad", status = "idle", since = NOW, updated = NOW - 200 }
  local rows = core.jumpChooserRows({ a, b, c }, NOW)
  eq("jump rows: a doubled-up session adds its chat title after the project", rows[1].text, "Shepherd · Fix the menu bar")
  eq("jump rows: a worktree session names its branch after the time", rows[1].subText, "Working · 10s · feat/menubar")
  eq("jump rows: the main checkout's branch is not repeated", rows[2].subText, "Idle · 10s")
  eq("jump rows: a relabelled session with no stack shows its label", rows[3].text, "Scratch pad")
  eq("jump rows: a status with no since shows no age", core.jumpChooserRows({ { key = "x", name = "x", status = "idle" } }, NOW)[1].subText, "Idle")
  eq("jump rows: an empty or missing list gives no rows", #core.jumpChooserRows(nil, NOW), 0)
  -- the verdict decides, stamped or not: an unstamped approval still ranks as needs-you
  local un = core.jumpChooserRows({ c, { key = "u", name = "u", status = "approval", since = NOW - 5, updated = NOW } }, NOW)
  eq("jump rows: an unstamped approval asks the needs-you predicate and leads", un[1].key, "u")
end

-- ---- Jump by typing: fuzzy filtering (2026-12-07) ----
do
  local rows = {
    { key = "1", text = "claude-instance-manager · jump-menubar", subText = "Needs you · 2m" },
    { key = "2", text = "billing", subText = "Working · 5m" },
    { key = "3", text = "Chargeback Sentinel", subText = "Working · 1h" },
    { key = "4", text = "notes", subText = "Ready for you · 3h" },
  }
  eq("jump filter: an empty query keeps every row in its order", texts(core.jumpChooserFilter(rows, "")), texts(rows))
  eq("jump filter: a nil query keeps every row", #core.jumpChooserFilter(rows, nil), 4)
  -- Return takes the top row, so "a few letters then Return" means the intended session ranks first
  eq("jump filter: a few letters in order put that session first (bil -> billing)", core.jumpChooserFilter(rows, "bil")[1].text, "billing")
  check("jump filter: a straight match outranks a scattered one (bil: billing over chargeBack sentInel)",
     #core.jumpChooserFilter(rows, "bil") >= 1 and core.jumpChooserFilter(rows, "bil")[1].key == "2")
  eq("jump filter: letters spread across the words still match (cbs -> Chargeback Sentinel)",
     core.jumpChooserFilter(rows, "cbs")[1].key, "3")
  eq("jump filter: case does not matter", core.jumpChooserFilter(rows, "NOTES")[1].key, "4")
  eq("jump filter: letters that never occur in order match nothing", #core.jumpChooserFilter(rows, "zqx"), 0)
  eq("jump filter: the status word is searchable (needs -> the needs-you row)", core.jumpChooserFilter(rows, "needs")[1].key, "1")
  eq("jump filter: two words must both match", texts(core.jumpChooserFilter(rows, "jump menu")), "claude-instance-manager · jump-menubar")
  -- a run of adjacent letters beats the same letters scattered
  local tie = {
    { key = "s", text = "a-b-c scattered", subText = "" },
    { key = "c", text = "abc", subText = "" },
  }
  eq("jump filter: a contiguous match outranks a scattered one", core.jumpChooserFilter(tie, "abc")[1].key, "c")
  -- equal matches keep the needs-you-first order
  local same = {
    { key = "first", text = "shepherd · one", subText = "Needs you" },
    { key = "second", text = "shepherd · two", subText = "Working" },
  }
  eq("jump filter: equally good matches keep the ranked order", core.jumpChooserFilter(same, "shep")[1].key, "first")
  check("jump filter: never edits the rows it was given", rows[1].text == "claude-instance-manager · jump-menubar" and #rows == 4)
end

-- ---- Jump by typing: its hotkey (2026-12-07) ----
do
  local function combo(hk) return core.fmtHotkey(hk[1], hk[2]) end
  eq("jump hotkey: the default is ⌘⌥G", combo(core.resolveHotkeys({}).jumpTo), "⌥⌘G")
  eq("jump hotkey: configurable under hotkeys.jumpTo",
     combo(core.resolveHotkeys({ hotkeys = { jumpTo = { mods = { "ctrl", "alt" }, key = "space" } } }).jumpTo), "⌃⌥Space")
  eq("jump hotkey: a malformed entry keeps the default",
     combo(core.resolveHotkeys({ hotkeys = { jumpTo = { mods = { "hyper" }, key = "k" } } }).jumpTo), "⌥⌘G")
  -- it must not collide with Shepherd's other global hotkeys
  local d, seen, clash = core.resolveHotkeys({}), {}, false
  for _, hk in pairs(d) do
    local c = combo(hk)
    if seen[c] then clash = true end
    seen[c] = true
  end
  check("jump hotkey: no two default global hotkeys share a combo", not clash)
end

-- ---- The menu bar's needs-you count (2026-12-07) ----
do
  local list = {
    { key = "a", status = "approval", needsYou = "needs" },
    { key = "b", status = "done", needsYou = "needs", askHeld = true },
    { key = "c", status = "error", needsYou = "fyi" },        -- a heads-up never counts
    { key = "d", status = "working", needsYou = "no" },
    { key = "e", status = "approval" },                        -- unstamped: the predicate decides
  }
  eq("menubar: counts every session whose verdict is needs-you, never heads-ups", core.needsYouCount(list), 3)
  eq("menubar: a stamped 'no' wins over a raw approval status",
     core.needsYouCount({ { key = "x", status = "approval", needsYou = "no" } }), 0)
  eq("menubar: no list counts nothing", core.needsYouCount(nil), 0)
  eq("menubar: zero shows the bare sheep", core.menubarTitle(0), "🐑")
  eq("menubar: a count rides beside the sheep", core.menubarTitle(3), "🐑 3")
  local _, tip1 = core.menubarTitle(1)
  local _, tip0 = core.menubarTitle(0)
  eq("menubar: the tooltip says how many need you (one)", tip1, "Claude Shepherd — 1 session needs you")
  eq("menubar: the tooltip at zero is the plain one", tip0, "Claude Shepherd — Claude sessions")
  eq("menubar: the title only changes when the number does (same -> nil)", core.menubarUpdate(2, 2), nil)
  eq("menubar: a new number gives the new title", core.menubarUpdate(2, 3), "🐑 3")
  eq("menubar: back to zero gives the bare sheep", core.menubarUpdate(1, 0), "🐑")
end

-- =============================================================================================
-- Part 2: the real dashboard under a stubbed hs
-- =============================================================================================
local T
do local p = io.popen("mktemp -d 2>/dev/null"); T = p and p:read("*l"); if p then p:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
os.execute('mkdir -p "' .. T .. '/status" "' .. T .. '/.claude" "' .. T .. '/alpha" "' .. T .. '/beta" "' .. T .. '/gamma"')
local now = os.time()
local function write(path, s) local f = io.open(path, "w"); f:write(s); f:close() end
local function session(id, name, status, since)
  write(T .. "/status/" .. id .. ".json", string.format(
    '{"status":"%s","session_id":"%s","name":"%s","cwd":"%s/%s","since":%d,"updated":%d,"editor":"terminal"}',
    status, id, name, T, name, since, since))
end
session("s-alpha", "alpha", "approval", now - 120)
session("s-beta", "beta", "working", now - 30)
session("s-gamma", "gamma", "done", now - 3600)

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json",
              CC_LABELS_FILE = T .. "/labels.json", HOME = T }
os.getenv = function(k) if ENV[k] then return ENV[k] end return realGetenv(k) end

local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
-- a recorder: every method call is logged by name, and named methods can be overridden
local function recorder(log, over)
  return setmetatable({}, { __index = function(self, k)
    if over and over[k] then return over[k] end
    return function(_, ...) log[#log + 1] = { k, ... }; return self end
  end })
end
local binds, menubarLog, chooserLog, chooserMade = {}, {}, {}, {}
local function webviewHandle()
  return setmetatable({ evaluateJavaScript = function() end },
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
    attributes = function() return nil end,
    mkdir = function() return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function() return "" end,
  hotkey = { bind = function(mods, key, fn) binds[#binds + 1] = { mods = mods, key = key, fn = fn }; return mkstub() end },
  pathwatcher = { new = function() return mkstub() end },
  menubar = { new = function(inBar) if inBar == false then return mkstub() end; return recorder(menubarLog) end },
  chooser = { new = function(fn)
    local c = { completion = fn, log = chooserLog }
    chooserMade[#chooserMade + 1] = c
    c.obj = recorder(chooserLog, {
      choices = function(self, rows) c.rows = rows; chooserLog[#chooserLog + 1] = { "choices" }; return self end,
      queryChangedCallback = function(self, f) c.onQuery = f; return self end,
      show = function(self) c.shown = (c.shown or 0) + 1; return self end,
      isVisible = function() return false end,
    })
    return c.obj
  end },
  autoLaunch = function() return false end,
  alert = { show = function() end },
}
hs.timer = setmetatable({
  secondsSinceEpoch = function() return os.time() end,
  absoluteTime = function() return os.time() * 1e9 end,
  doEvery = function(_, fn) return setmetatable({ fire = fn }, { __index = function() return function() end end }) end,
  doAfter = function() return mkstub() end,
  new = function() return mkstub() end, usleep = function() end,
}, { __index = function() return function() return mkstub() end end })
hs.webview = setmetatable({
  windowMasks  = setmetatable({}, { __index = function() return 0 end }),
  windowLevels = setmetatable({}, { __index = function() return 0 end }),
  new = function() return webviewHandle() end,
  usercontent = { new = function() return mkstub() end },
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
print = function() end
local ok, err = pcall(dofile, ROOT .. "claude-dashboard.lua")
print = realPrint
check("dashboard: loads and runs its first refresh under the stubbed hs" .. (ok and "" or (": " .. tostring(err))), ok)
if not ok then finish() end

local D = _G.__ccDashboard
local function tick() print = function() end; local okT, e = pcall(D.module.timer.fire); print = realPrint; return okT, e end
local function titles()
  local out = {}
  for _, e in ipairs(menubarLog) do if e[1] == "setTitle" then out[#out + 1] = tostring(e[2]) end end
  return out
end

-- ---- The menu bar's needs-you count, live (2026-12-07) ----
do
  local t = titles()
  eq("menubar live: after the first tick the sheep carries the one session that needs Adam", t[#t], "🐑 1")
  local before = #t
  tick(); tick()
  eq("menubar live: an unchanged count sets no title on later ticks", #titles(), before)
  local tips = {}
  for _, e in ipairs(menubarLog) do if e[1] == "setTooltip" then tips[#tips + 1] = tostring(e[2]) end end
  eq("menubar live: the tooltip says one session needs you", tips[#tips], "Claude Shepherd — 1 session needs you")
end

-- ---- Jump by typing, live (2026-12-07) ----
local jumpBind
for _, b in ipairs(binds) do
  local m = table.concat(b.mods or {}, "+")
  if b.key == "g" and m == "cmd+alt" then jumpBind = b end
end
check("jump live: a global hotkey is bound on ⌘⌥G", jumpBind ~= nil)
if jumpBind then
  print = function() end
  local okP, e = pcall(jumpBind.fn)
  print = realPrint
  check("jump live: pressing the hotkey runs clean" .. (okP and "" or (": " .. tostring(e))), okP)
  local c = chooserMade[#chooserMade]
  check("jump live: pressing the hotkey shows a chooser", c ~= nil and (c.shown or 0) == 1)
  if c then
    local rows = c.rows or {}
    eq("jump live: the chooser lists every session", #rows, 3)
    eq("jump live: the session that needs Adam is first", rows[1] and rows[1].text, "alpha")
    eq("jump live: the working session is second", rows[2] and rows[2].text, "beta")
    eq("jump live: the finished session is last", rows[3] and rows[3].text, "gamma")
    check("jump live: typing goes through Shepherd's own fuzzy filter", type(c.onQuery) == "function")
    if c.onQuery then
      c.onQuery("bet")
      eq("jump live: typing 'bet' narrows the list to beta", c.rows and #c.rows == 1 and c.rows[1].text, "beta")
      c.onQuery("")
      eq("jump live: clearing the query brings every session back", c.rows and #c.rows, 3)
    end
    -- Return on a row jumps through the existing Jump path (core.handleAction "focus")
    local jumped = {}
    local realHandle = D.core.handleAction
    D.core.handleAction = function(_, it, action) jumped[#jumped + 1] = { key = it and it.key, action = action } end
    print = function() end
    local okC, eC = pcall(c.completion, { text = "beta", key = rows[2] and rows[2].key })
    print = realPrint
    D.core.handleAction = realHandle
    check("jump live: choosing a row runs clean" .. (okC and "" or (": " .. tostring(eC))), okC)
    eq("jump live: choosing beta focuses beta (one Jump)", #jumped == 1 and jumped[1].action, "focus")
    eq("jump live: the Jump lands on beta's session", jumped[1] and jumped[1].key, rows[2] and rows[2].key)
    jumped = {}
    D.core.handleAction = function(_, it, action) jumped[#jumped + 1] = { key = it and it.key, action = action } end
    print = function() end
    pcall(c.completion, nil)   -- Esc
    pcall(c.completion, { text = "gone", key = "no-such-session" })
    print = realPrint
    D.core.handleAction = realHandle
    eq("jump live: Esc, or a session that has gone, jumps nowhere", #jumped, 0)
    -- a second press reuses the one chooser and shows fresh rows
    print = function() end
    pcall(jumpBind.fn)
    print = realPrint
    eq("jump live: a second press reuses the same chooser", #chooserMade, 1)
    eq("jump live: ...and shows it again", c.shown, 2)
  end
end

-- ---- The count follows the sessions (2026-12-07) ----
do
  session("s-alpha", "alpha", "working", now)
  local okT, e = tick()
  check("menubar live: the tick after a change runs clean" .. (okT and "" or (": " .. tostring(e))), okT)
  local t = titles()
  eq("menubar live: when nothing needs Adam the sheep stands alone", t[#t], "🐑")
  session("s-beta", "beta", "approval", now)
  session("s-gamma", "gamma", "approval", now)
  tick()
  t = titles()
  eq("menubar live: two sessions needing Adam read 2", t[#t], "🐑 2")
end

finish()
