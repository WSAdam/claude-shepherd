-- native.test.lua : BEHAVIORAL fixture for Claude Code's own prompts answered on the card (2026-11-19).
-- Adam's call (2026-11-19): with native.enabled on, cc-native.sh waits beside the tab's own permission
-- dialog and publishes native_nonce / native_until / native_tool on the status file; the card's Approve
-- and Deny answer it through <NATIVE_DIR>/<key>.<nonce>.answer, bound to the nonce READ FROM DISK, after
-- core.nativeAnswerAllowed says yes. A plan (ExitPlanMode) is approved into a mode, or sent back to
-- planning. Loads the real claude-dashboard.lua under a stubbed hs, with a VS Code session whose window
-- hosts another session (so keystrokes are refused there), and drives the real panel messages.
-- Side-effect-free: every file lives in a temp dir; HOME is pointed there too.

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"
local json = dofile(HERE .. "support/json.lua")

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then print("ok   - " .. name) else failed = failed + 1; print("FAIL - " .. name) end
end
local function finish() print("-- native.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

local T
do local p = io.popen("mktemp -d 2>/dev/null"); T = p and p:read("*l"); if p then p:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
local REPO = T .. "/proj"
local NATIVE = T .. "/native"
-- (the stubbed hs.fs.mkdir creates nothing, so every dir the panel writes into is made here)
os.execute('mkdir -p "' .. T .. '/status" "' .. REPO .. '" "' .. NATIVE .. '" "' .. T .. '/ask" "' .. T .. '/ledger"')
local now = os.time()
local function write(path, s) local f = io.open(path, "w"); f:write(s); f:close() end
local function read(path) local f = io.open(path, "r"); if not f then return nil end local s = f:read("*a"); f:close(); return s end
local function exists(p) local h = io.open(p, "r"); if h then h:close() return true end return false end
local function session(nonce, tool, extra)
  local pending = { tool = tool or "Bash", summary = "git push origin main", message = "git push origin main" }
  for k, v in pairs(extra or {}) do pending[k] = v end
  write(T .. "/status/s1.json", json.encode({ status = "approval", session_id = "s1", name = "proj", cwd = REPO,
    since = now - 5, updated = now - 5, editor = "vscode", host_window = "1051", session_pid = "2000",
    pending = pending, native_nonce = nonce, native_until = now + 600, native_tool = pending.tool }))
end
-- a second Claude session in the SAME VS Code window: Shepherd types into windows, so s1 takes no keystrokes
write(T .. "/status/s2.json", json.encode({ status = "working", session_id = "s2", name = "other", cwd = T .. "/other",
  since = now - 5, updated = now - 5, editor = "vscode", host_window = "1051", session_pid = "2001" }))
session("100.1")

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json",
              CC_LABELS_FILE = T .. "/labels.json", CC_ASK_DIR = T .. "/ask", CC_NATIVE_DIR = NATIVE,
              CC_LEDGER_DIR = T .. "/ledger", HOME = T }
os.getenv = function(k) if ENV[k] then return ENV[k] end return realGetenv(k) end

local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
local taps, toasts, panelCb = 0, {}, nil
local function webviewHandle()
  return setmetatable({ evaluateJavaScript = function(_, js)
      local m = tostring(js or ""):match("^ccToast%((.*)%)$")
      if m then toasts[#toasts + 1] = m end
    end },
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
    attributes = function(path)
      return nil, "cannot obtain information from file '" .. tostring(path) .. "': No such file or directory"
    end,
    mkdir = function() return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function() return "" end,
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
    return setmetatable({ setCallback = function(_, fn) panelCb = fn end }, { __index = function() return function() return mkstub() end end })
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
hs.reload = function() end
setmetatable(hs, { __index = function() return mkstub() end })
_G.hs = hs

local realPrint = print
local function quiet(fn) print = function() end; local r = { pcall(fn) }; print = realPrint; return table.unpack(r) end
local ok, err = quiet(function() dofile(ROOT .. "claude-dashboard.lua") end)
check("the dashboard loads and runs its first refresh", ok)
if not ok then print("       " .. tostring(err)); finish() end
local dash = rawget(_G, "__ccDashboard")
local fx = dash.fx
check("the panel's message channel is wired", type(panelCb) == "function")
local function tick() return quiet(function() fx._refreshBody() end) end
local function item() for _, it in ipairs(fx._shownItems or {}) do if it.key == "s1" then return it end end end
local function post(msg) return quiet(function() panelCb({ body = json.encode(msg) }) end) end
local function click(a, v, text) return post({ a = a, v = v or "", text = text or "" }) end
local function lastToast() return toasts[#toasts] or "" end
local function answerFile(nonce) return NATIVE .. "/s1." .. nonce .. ".answer" end

tick(); tick()
local it = item()
check("the session is on the panel", it ~= nil)
if not it then finish() end
check("(its window hosts another session: keystrokes are refused there)", (tonumber(it.sharedWindow) or 0) > 1)
check("a held prompt marks the card", it.nativeHeld == true)
check("...with its view: Approve and Deny both live", it.nativeView and it.nativeView.allow.ok == true and it.nativeView.deny.ok == true)
check("...it needs Adam, answerable right here (no 'answer it in its own tab')",
      it.needsYou == "needs" and it.needsYouSource == "approval" and it.needsYouWhy == nil)

-- Approve on the card: a file bound to the nonce on disk, no keystrokes, even in a shared window
click("approve", "s1")
local body = json.decode(read(answerFile("100.1")) or "null")
check("Approve writes <key>.<nonce>.answer", type(body) == "table")
check("...bound to the nonce on disk, as an allow", body and body.nonce == "100.1" and body.verdict == "allow" and body.mode == nil)
check("...and the toast says the tab's dialog stays up  (" .. lastToast() .. ")", lastToast():find("ignore it", 1, true) ~= nil)
os.remove(answerFile("100.1"))   -- the hook claimed it
click("approve", "s1")
check("a second click writes nothing (that prompt is answered)", not exists(answerFile("100.1")))
tick()
check("the card stops offering it once answered", not item().nativeHeld)

-- Deny with a reason
session("200.2")
tick()
click("deny", "s1", "use git push --dry-run first")
body = json.decode(read(answerFile("200.2")) or "null")
check("Deny writes the refusal with the reason typed beside it",
      body and body.nonce == "200.2" and body.verdict == "deny" and body.note == "use git push --dry-run first")
os.remove(answerFile("200.2"))

-- the nonce on disk moved on (a newer prompt): the card's answer is refused
session("300.3")
tick()
write(T .. "/status/s1.json", (read(T .. "/status/s1.json"):gsub('"300%.3"', '"999.9"')))
click("approve", "s1")
check("an answer for a prompt whose nonce isn't on disk any more is refused", not exists(answerFile("300.3"))
      and not exists(answerFile("999.9")))
check("...and says why", lastToast():find("changed", 1, true) ~= nil)

-- a plan: a bare Approve is refused; a mode button approves into that mode; Keep planning denies
session("400.4", "ExitPlanMode", { summary = "ExitPlanMode", plan = { text = "# Plan\n1. test first", cut = false } })
tick()
it = item()
check("a held plan offers three modes, a bare Approve greyed with why",
      it.nativeView and it.nativeView.plan == true and #it.nativeView.modes == 3 and it.nativeView.allow.ok == false)
check("...and its text", it.nativeView and it.nativeView.planText == "# Plan\n1. test first")
click("approve", "s1")
check("a plan's bare Approve writes nothing (Claude Code would ignore it)", not exists(answerFile("400.4")))
check("...and says to pick a mode  (" .. lastToast() .. ")", lastToast():find("Accept edits", 1, true) ~= nil)
post({ a = "bulk", v = "approve", text = "", keys = { "s1" } })
check("Approve all leaves a held plan alone", not exists(answerFile("400.4")))
click("approve", "s1", "acceptEdits")
body = json.decode(read(answerFile("400.4")) or "null")
check("Approve · Accept edits writes an allow carrying that mode", body and body.verdict == "allow" and body.mode == "acceptEdits")
check("...and the toast names the mode it carries on in", lastToast():find("Accept edits", 1, true) ~= nil)
os.remove(answerFile("400.4"))
session("500.5", "ExitPlanMode", { summary = "ExitPlanMode", plan = { text = "# Plan", cut = false } })
tick()
click("deny", "s1", "split step 2")
body = json.decode(read(answerFile("500.5")) or "null")
check("Keep planning writes a deny with the reason", body and body.verdict == "deny" and body.note == "split step 2")
os.remove(answerFile("500.5"))

-- Approve all answers an ordinary held prompt in a shared window
session("600.6")
tick()
post({ a = "bulk", v = "approve", text = "", keys = { "s1", "s2" } })
body = json.decode(read(answerFile("600.6")) or "null")
check("Approve all answers a held prompt, even in a shared window", body and body.verdict == "allow")
os.remove(answerFile("600.6"))

check("no keystroke anywhere", taps == 0)
-- the ledger is off unless ledger.enabled; when it is on, each card answer is a native_answer event
os.execute('mkdir -p "' .. T .. '/.claude"')
write(T .. "/.claude/cc-config.json", '{"ledger":{"enabled":true}}')
session("700.7")
tick()
click("approve", "s1")
local ledgerText = ""
for _, name in ipairs((function() local o, p = {}, io.popen('ls -1 "' .. T .. '/ledger" 2>/dev/null')
  if p then for l in p:lines() do o[#o + 1] = l end; p:close() end return o end)()) do
  ledgerText = ledgerText .. (read(T .. "/ledger/" .. name) or "")
end
check("with the ledger on, a card answer is ledgered as native_answer",
      ledgerText:find('"native_answer"', 1, true) ~= nil and ledgerText:find('"allow"', 1, true) ~= nil)

os.execute('rm -rf "' .. T .. '"')
finish()
