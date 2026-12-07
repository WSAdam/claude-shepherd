-- phone-spawn.test.lua : start new sessions from the phone (2026-12-07, mining round 5 #17).
-- Adam drives sessions from the Claude app with Remote Control, but couldn't START one there.
-- `claude remote-control` (2.1.337) runs a server that takes new sessions from the app
-- (--spawn same-dir, Adam's call 2026-12-07). A project Adam turns it on for keeps ONE such
-- server, owned by Shepherd: restarted with backoff when it exits on its own, stopped when he
-- turns it off, found again after a reload (pid file) so a reload never starts a second one.
-- Part 1: the pure pieces in cc-core.lua, plus the shell scripts they build run for real
-- (a fake claude, real processes for the stop script). Part 2: the real claude-dashboard.lua
-- under a stubbed hs, every hs.task recorded and every ps probe answered by the test.
-- Side-effect-free: every file lives in a temp dir; HOME is pointed there too.

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"
local json = dofile(HERE .. "support/json.lua")
local core = dofile(ROOT .. "cc-core.lua")
core.json = json

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then print("ok   - " .. name) else failed = failed + 1; print("FAIL - " .. name) end
end
local function eq(name, got, want) check(name .. "  (got=" .. tostring(got) .. " want=" .. tostring(want) .. ")", got == want) end
local function finish() print("-- phone-spawn.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end
local function has(s, needle) return type(s) == "string" and s:find(needle, 1, true) ~= nil end
local function sh(cmd) local p = io.popen(cmd); local out = p and p:read("*a") or ""; if p then p:close() end; return (out:gsub("%s+$", "")) end

local T = sh("mktemp -d 2>/dev/null")
if T == "" then check("mktemp a fixture dir", false); finish() end
local function write(path, s) local f = io.open(path, "w"); f:write(s); f:close() end
local function read(path) local f = io.open(path, "r"); if not f then return nil end; local s = f:read("*a"); f:close(); return s end
local function exists(p) local h = io.open(p, "r"); if h then h:close() return true end return false end
local function alive(pid) return sh("kill -0 " .. pid .. " 2>/dev/null && echo yes") == "yes" end

-- ---- phone spawn: the server's identity, command and script (2026-12-07) ----
do
  local a, b = core.phoneServerId("/Users/u/Programming/shop"), core.phoneServerId("/Users/u/Work/shop")
  check("a project's server id is file-name safe and starts with its folder  (" .. tostring(a) .. ")",
        type(a) == "string" and a:match("^shop%-[%w]+$") ~= nil)
  check("two projects with the same folder name get different ids", a ~= b)
  eq("the same root always gets the same id (a reload finds its pid file)", core.phoneServerId("/Users/u/Programming/shop"), a)
  eq("a trailing slash is the same project", core.phoneServerId("/Users/u/Programming/shop/"), a)
  check("a name with spaces and quotes still makes a safe id", (core.phoneServerId("/x/My 'odd' repo") or ""):match("^[%w._%-]+$") ~= nil)
  eq("no root, no id", core.phoneServerId(""), nil)
  eq("a relative path is not a project root", core.phoneServerId("shop"), nil)
end

do
  local args = core.phoneServerArgs({ name = "shop" })
  eq("the server runs remote-control, same-dir (Adam's call), named for the project",
     table.concat(args, " "), "remote-control --spawn same-dir --name shop")
  local noPre = table.concat(core.phoneServerArgs({ name = "shop", preCreate = false }), " ")
  check("phoneSpawn.preCreate=false asks for no pre-created session", has(noPre, "--no-create-session-in-dir"))
  local cap = table.concat(core.phoneServerArgs({ name = "shop", capacity = 4 }), " ")
  check("a capacity is passed on", has(cap, "--capacity 4"))
  local bad = table.concat(core.phoneServerArgs({ name = "shop", capacity = "lots" }), " ")
  check("a capacity that isn't a whole number is left to Claude's default", not has(bad, "--capacity"))
  for _, s in ipairs({ args, core.phoneServerArgs({ name = "shop", preCreate = false, capacity = 2 }) }) do
    check("never worktree or session mode", not has(table.concat(s, " "), "worktree") and not has(table.concat(s, " "), " session "))
  end
end

-- the script the supervisor runs, run for real with a fake claude
local FAKE = T .. "/fakebin"
os.execute('mkdir -p "' .. FAKE .. '"')
write(FAKE .. "/claude", '#!/bin/sh\necho "fake claude $*"\nsleep 0.3\nexit 3\n')
os.execute('chmod +x "' .. FAKE .. '/claude"')
do
  local REPO = T .. "/it's a repo"
  os.execute('mkdir -p "' .. REPO .. '"')
  local pidFile, logFile = T .. "/s.pid", T .. "/s.log"
  local script = core.phoneServerScript({ bin = FAKE .. "/claude", args = core.phoneServerArgs({ name = "it's a repo" }),
                                          root = REPO, pidFile = pidFile, logFile = logFile })
  check("the supervisor script is built", type(script) == "string")
  local f = io.open(T .. "/run.sh", "w"); f:write(script or "exit 99"); f:close()
  local _, _, code = os.execute('/bin/sh "' .. T .. '/run.sh"')
  eq("the supervisor exits with the server's own code", code, 3)
  local log = read(logFile) or ""
  check("the server's output goes to the project's log  (" .. log:gsub("\n", " | ") .. ")",
        has(log, "fake claude remote-control --spawn same-dir --name it's a repo"))
  local pf = read(pidFile)
  local ok, rec = pcall(json.decode, pf or "")
  check("the pid file is JSON with the server's pid and the project root  (" .. tostring(pf):gsub("%s+$", "") .. ")",
        ok and type(rec) == "table" and tonumber(rec.pid) ~= nil and rec.root == REPO)
  check("...written whole (no temp file left behind)", not exists(pidFile .. ".tmp"))
  -- a second run appends: the last crash's output isn't lost by the restart
  os.execute('/bin/sh "' .. T .. '/run.sh"')
  local _, n = (read(logFile) or ""):gsub("fake claude", "")
  eq("a restart appends to the log", n, 2)
  check("no script without a binary", core.phoneServerScript({ args = {}, root = REPO, pidFile = pidFile, logFile = logFile }) == nil)
  local bad = core.phoneServerScript({ bin = FAKE .. "/claude", args = {}, root = T .. "/missing", pidFile = T .. "/m.pid", logFile = T .. "/m.log" })
  local _, _, mcode = os.execute("/bin/sh -c " .. "'" .. bad:gsub("'", "'\\''") .. "' 2>/dev/null")
  check("a project folder that's gone: the script stops before starting anything  (code " .. tostring(mcode) .. ")",
        mcode ~= 0 and not exists(T .. "/m.pid"))
end

-- ---- phone spawn: restart backoff and giving up (2026-12-07) ----
do
  eq("first restart after 5s", core.phoneBackoff(1), 5)
  eq("then doubles", core.phoneBackoff(3), 20)
  eq("capped at 5 minutes", core.phoneBackoff(20), 300)
  local rec = core.phoneAfterExit({ state = "running", startedAt = 1000 }, 1030)
  check("a server that exits on its own waits to restart  (" .. tostring(rec.state) .. " at " .. tostring(rec.retryAt) .. ")",
        rec.state == "waiting" and rec.failures == 1 and rec.retryAt == 1035)
  rec.startedAt = 1035
  core.phoneAfterExit(rec, 1040)
  check("a second quick exit waits longer", rec.failures == 2 and rec.retryAt == 1050)
  rec.startedAt = 1050
  core.phoneAfterExit(rec, 1050 + core.PHONE.healthyRun)
  check("a run that lasted 10 minutes starts the count again", rec.failures == 1 and rec.state == "waiting")
  local r2 = { state = "running", startedAt = 0, failures = core.PHONE.giveUpAfter - 1 }
  core.phoneAfterExit(r2, 10)
  check("after " .. core.PHONE.giveUpAfter .. " exits in a row with no healthy run, it stops retrying", r2.state == "failed" and r2.retryAt == nil)
end

-- ---- phone spawn: which process is Shepherd's server (D-3) (2026-12-07) ----
-- a real `ps -o pid=,lstart=,command=` line (this Mac, 2026-12-07)
do
  local ps = core.phoneParsePs("64207 Mon Dec  7 12:03:11 2026     /Users/u/.vscode/extensions/anthropic.claude-code-2.1.337-darwin-arm64/resources/native-binary/claude remote-control --spawn same-dir --name shop\n"
    .. "  512 Sun Nov 29  9:01:02 2026 /bin/sleep 301\n")
  check("ps lines parse by pid", ps["64207"] and ps["512"])
  eq("its start time, spaces normalised", ps["64207"] and ps["64207"].lstart, "Mon Dec 7 12:03:11 2026")
  check("...and its command", has(ps["64207"] and ps["64207"].command, "remote-control --spawn same-dir"))
  check("the server's command is recognised", core.phoneIsServer(ps["64207"].command))
  check("any other process is not", not core.phoneIsServer(ps["512"].command))
  check("nor a path that only mentions remote-control", not core.phoneIsServer("/Users/u/remote-control/bin/tool --x"))
  check("a recorded server is alive when ps shows it", core.phoneAlive({ pid = 64207, lstart = "Mon Dec 7 12:03:11 2026" }, ps))
  check("...and with no start time recorded yet", core.phoneAlive({ pid = "64207" }, ps))
  check("...not when its pid now belongs to another start (pid reuse)", not core.phoneAlive({ pid = 64207, lstart = "Tue Dec 8 01:00:00 2026" }, ps))
  check("...not when the pid runs something else", not core.phoneAlive({ pid = 512 }, ps))
  check("...not when ps doesn't show it", not core.phoneAlive({ pid = 9 }, ps))
  eq("empty ps output parses to nothing", next(core.phoneParsePs("")), nil)
end

-- the stop script, against real processes: only Shepherd's own server ever gets the signal
do
  write(FAKE .. "/claude-server", '#!/bin/sh\nwhile :; do sleep 0.2; done\n')
  local server = sh('/bin/sh "' .. FAKE .. '/claude-server" remote-control --spawn same-dir --name shop >/dev/null 2>&1 & echo $!')
  local decoy = sh('sleep 30 >/dev/null 2>&1 & echo $!')
  sh("sleep 0.3")
  local ps = core.phoneParsePs(sh("ps -o pid=,lstart=,command= -p " .. server .. "," .. decoy))
  local sl, dl = ps[server] and ps[server].lstart, ps[decoy] and ps[decoy].lstart
  check("a real fake server shows in ps as a server", ps[server] and core.phoneIsServer(ps[server].command))
  eq("no stop script for a pid that isn't a number", core.phoneKillScript("12; rm -rf /", sl), nil)
  os.execute(core.phoneKillScript(server, "Mon Jan 1 00:00:00 2001"))
  sh("sleep 0.3")
  check("the stop script leaves a server that started at another time alone (pid reuse)", alive(server))
  os.execute(core.phoneKillScript(decoy, dl))
  sh("sleep 0.3")
  check("...and a process that isn't a remote-control server (D-3)", alive(decoy))
  os.execute(core.phoneKillScript(server, sl))
  sh("sleep 0.5")
  check("it stops Shepherd's own server", not alive(server))
  os.execute("kill " .. decoy .. " 2>/dev/null")
end

-- ---- phone spawn: the chip, the opt-in file, the log line (2026-12-07) ----
do
  local now = 5000
  local running = core.phoneChip({ state = "running", pid = 42, startedAt = now - 3600 }, now)
  check("a running server: a quiet 📱 chip  (" .. tostring(running and running.label) .. ")", running and has(running.label, "📱"))
  check("...whose tooltip says the app can start sessions here, and who can", has(running.tip, "Claude app") and has(running.tip, "claude.ai"))
  local waiting = core.phoneChip({ state = "waiting", retryAt = now + 20, failures = 2 }, now)
  check("a server waiting to restart says when  (" .. tostring(waiting and waiting.label) .. ")", waiting and has(waiting.label, "20s"))
  local failedChip = core.phoneChip({ state = "failed", lastLine = "You must be logged in" }, now)
  check("a server that stopped retrying says so, with its last line", failedChip and has(failedChip.label, "failed") and has(failedChip.tip, "You must be logged in"))
  check("starting and stopping are chips too", core.phoneChip({ state = "starting" }, now) and core.phoneChip({ state = "stopping" }, now))
  eq("no record, no chip", core.phoneChip(nil, now), nil)

  local set = core.phoneProjectsParse(core.phoneProjectsEncode({ ["/a/b"] = true, ["/c"] = true }))
  check("the opt-in list round-trips", set["/a/b"] and set["/c"])
  eq("a garbled file is no projects", next(core.phoneProjectsParse("{nope")), nil)
  eq("a relative path in the file is ignored", next(core.phoneProjectsParse('{"v":1,"projects":["rel/x"]}')), nil)
  eq("the log's last line, without colour codes", core.phoneLogLine("Starting\n\27[31mError: not logged in\27[0m\n\n"), "Error: not logged in")
  eq("an empty log has no line", core.phoneLogLine(""), nil)
  check("a very long line is capped", #(core.phoneLogLine(string.rep("x", 900)) or "") <= 200)
  local live = core.phoneLivePids({ ["/a"] = { state = "running", pid = 42 }, ["/b"] = { state = "waiting", pid = 43 }, ["/c"] = { state = "stopping", pid = 44 } })
  check("the live server pids are running and stopping servers", live["42"] and live["44"] and not live["43"])
  -- the side that blocks keystrokes: a server found after a reload is not checked yet, but its
  -- sessions still have no window
  local live2 = core.phoneLivePids({ ["/a"] = { state = "adopting", pid = 45 }, ["/b"] = { state = "starting", pid = 46 }, ["/c"] = { state = "failed" } })
  check("...and a server being re-checked after a reload, or just starting", live2["45"] and live2["46"])
  check("a pid read back as a float still names the process", core.phoneLivePids({ ["/a"] = { state = "running", pid = 47.0 } })["47"])
end

-- ---- phone spawn: a session the server started gets no keystrokes (2026-12-07) ----
-- It has no window on this Mac: its host_window is the server's pid, and a keystroke meant for it
-- would land in whatever VS Code window has its folder open.
check("a phone-started session is keystroke-blocked", core.keystrokeBlocked({ key = "p", editor = "vscode", phoneSpawned = true }))
check("...whatever editor the hook guessed", core.keystrokeBlocked({ key = "p", editor = "terminal", phoneSpawned = true }))
check("a lone VS Code session still isn't", not core.keystrokeBlocked({ key = "v", editor = "vscode" }))

-- ======================================================================================
-- Part 2: the real panel, under a stubbed hs
-- ======================================================================================
local MAIN = T .. "/shop"
local PHONE = T .. "/.claude/cc-phone"
os.execute('mkdir -p "' .. T .. '/status" "' .. T .. '/.claude" "' .. MAIN .. '" "' .. PHONE .. '"')
write(T .. "/.claude/cc-config.json", json.encode({ bridge = { enabled = false }, phoneSpawn = { claudeBin = FAKE .. "/claude" } }))
local now = os.time()
-- a session the server started (its host_window is the server's pid) and one in an ordinary tab
write(T .. "/status/p1.json", string.format(
  '{"status":"done","session_id":"p1","name":"shop","cwd":"%s","since":%d,"updated":%d,"editor":"vscode","host_window":"4242","session_pid":"4250"}', MAIN, now, now))
write(T .. "/status/v1.json", string.format(
  '{"status":"done","session_id":"v1","name":"shop","cwd":"%s","since":%d,"updated":%d,"editor":"vscode","host_window":"900","session_pid":"901"}', MAIN, now, now))

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json",
              CC_LABELS_FILE = T .. "/labels.json", HOME = T, SHELL = "/bin/zsh" }
os.getenv = function(k) if ENV[k] then return ENV[k] end return realGetenv(k) end

local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
local taps, alerts, tasks = 0, {}, {}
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
    attributes = function(path, field)
      local f = io.open(tostring(path), "r")
      if not f then return nil, "No such file or directory" end
      local size = f:seek("end") or 0; f:close()
      local a = { mode = "file", size = size, modification = 0 }
      if field then return a[field] end
      return a
    end,
    mkdir = function(p) os.execute('mkdir -p "' .. tostring(p) .. '"'); return true end,
    pathToAbsolute = function(p) return p end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function() return "" end,
  hotkey = { bind = function() return mkstub() end },
  pathwatcher = { new = function() return mkstub() end },
  menubar = { new = function() return mkstub() end },
  autoLaunch = function() return false end,
  alert = { show = function(s) alerts[#alerts + 1] = tostring(s) end },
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
  usercontent = { new = function() return mkstub() end },
}, { __index = function() return function() return mkstub() end end })
hs.drawing = setmetatable({
  windowLevels    = setmetatable({}, { __index = function() return 0 end }),
  windowBehaviors = setmetatable({}, { __index = function() return 0 end }),
}, { __index = function() return function() return mkstub() end end })
for _, ns in ipairs({ "eventtap", "streamdeck", "urlevent", "mouse", "application", "window", "pasteboard",
  "keycodes", "canvas", "image", "sound", "notify", "osascript", "dialog", "http", "base", "console" }) do
  hs[ns] = mkstub()
end
-- every hs.task is recorded; none runs
hs.task = setmetatable({
  new = function(bin, cb, args)
    local t = { bin = bin, cb = cb, args = args or {}, started = false, terminated = false }
    t.start = function(self) self.started = true; return self end
    t.terminate = function(self) self.terminated = true end
    t.setWorkingDirectory = function(self, d) self.wd = d; return true end
    t.isRunning = function(self) return self.started and not self.terminated end
    t.pid = function() return 777 end
    setmetatable(t, { __index = function() return function() return t end end })
    tasks[#tasks + 1] = t
    return t
  end,
}, { __index = function() return function() return mkstub() end end })
rawset(hs.eventtap, "keyStroke", function() taps = taps + 1 end)
rawset(hs.eventtap, "keyStrokes", function() taps = taps + 1 end)
local fakeApp = { allWindows = function() return { { title = function() return "x — shop" end, focus = function() end } } end,
                  activate = function() end }
rawset(hs.application, "applicationsForBundleID", function() return { fakeApp } end)
rawset(hs.application, "find", function() return fakeApp end)
hs.reload = function() end
setmetatable(hs, { __index = function() return mkstub() end })
_G.hs = hs

local realPrint = print
local logs = {}
local function quietOn() logs = {}; print = function(...) local parts = {} for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end; logs[#logs + 1] = table.concat(parts, " ") end end
local function quietOff() print = realPrint end
quietOn()
local ok, err = pcall(dofile, ROOT .. "claude-dashboard.lua")
quietOff()
check("the dashboard loads and runs its first refresh", ok)
if not ok then print("       " .. tostring(err)); finish() end
local dash = rawget(_G, "__ccDashboard")
local fx = dash.fx
local dcore = dash.core
do local real = fx.alert; fx.alert = function(m, s) alerts[#alerts + 1] = tostring(m); return real(m, s) end end
local clock = os.time()
fx.now = function() return clock end
-- background commands (the ps probe, the stop script) are answered by the test
local bg = {}
fx.taskToFiles = function(bin, cb, args)
  local r = { bin = bin, cb = cb, args = args or {} }
  r.start = function() r.started = true; return r end
  r.terminate = function() end
  bg[#bg + 1] = r
  return r
end
local function quiet(fn) quietOn(); local r = { pcall(fn) }; quietOff(); if not r[1] then print("       error: " .. tostring(r[2])) end; return table.unpack(r) end
local function logged(needle) for _, l in ipairs(logs) do if l:find(needle, 1, true) then return true end end return false end
local function servers()
  local out = {}
  for _, t in ipairs(tasks) do if has(table.concat(t.args, " "), "remote-control") then out[#out + 1] = t end end
  return out
end
local function probes()
  local out = {}
  for _, r in ipairs(bg) do if r.bin == "/bin/ps" and not r.answered then out[#out + 1] = r end end
  return out
end
local function kills()
  local out = {}
  for _, r in ipairs(bg) do if has(table.concat(r.args, " "), "kill -TERM") then out[#out + 1] = r end end
  return out
end
local LSTART = "Mon Dec 7 12:03:11 2026"
local SERVER_PS = "4242 Mon Dec  7 12:03:11 2026 " .. FAKE .. "/claude remote-control --spawn same-dir --name shop\n"
local function answerProbes(out)
  for _, r in ipairs(probes()) do r.answered = true; r.cb(0, out, "") end
end
-- a probe a section left unanswered is dropped (a reload forgets it; its answer would come to nothing)
local function dropProbes() for _, r in ipairs(probes()) do r.answered = true end end
local item = { key = "v1", mainRoot = MAIN, stackKey = "shop" }
local function step() quiet(function() fx.stepPhone({ item }, {}) end) end

-- ---- phone spawn: off by default; one server once Adam turns it on (2026-12-07) ----
step()
eq("off by default: no server is started", #servers(), 0)
check("...and the card has no chip", item.phone == nil)
quiet(function() fx.phoneSetProject(MAIN, true) end)
local opt = core.phoneProjectsParse(read(PHONE .. "/projects.json") or "")
check("turning it on records the project in Shepherd's own file", opt[MAIN] == true)
step()
local s1 = servers()[1]
eq("one server is started", #servers(), 1)
check("...through the login shell, so its sessions get Adam's PATH  (" .. tostring(s1 and s1.bin) .. " " .. tostring(s1 and s1.args[1]) .. ")",
      s1 and s1.bin == "/bin/zsh" and s1.args[1] == "-l" and s1.args[2] == "-c")
check("...in the project's main checkout", s1 and s1.wd == MAIN)
check("...running claude remote-control --spawn same-dir", s1 and has(s1.args[3], "remote-control' '--spawn' 'same-dir'"))
check("...with the configured claude", s1 and has(s1.args[3], FAKE .. "/claude"))
check("...and the task was started and is retained", s1 and s1.started and fx.phoneState().recs[MAIN].task == s1)
check("the card shows it starting", item.phone and has(item.phone.label, "📱"))
step(); step()
eq("a tick later there's still only one", #servers(), 1)

-- the script wrote its pid; the probe confirms it
write(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid", json.encode({ pid = 4242, root = MAIN }))
clock = clock + 11
step()
check("a probe asks ps about the server's pid", #probes() == 1 and has(table.concat(probes()[1].args, " "), "4242"))
quiet(function() answerProbes(SERVER_PS) end)
eq("ps shows it: the server is running", fx.phoneState().recs[MAIN].state, "running")
local pf = json.decode(read(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid") or "{}")
eq("...and its start time is kept in the pid file (a reload checks it)", pf.lstart, LSTART)
step()
check("the card's chip says it's on", item.phone and has(item.phone.label, "📱") and not has(item.phone.label, "starting"))

-- ---- phone spawn: the sessions it starts get no keystrokes (2026-12-07) ----
quiet(function() fx._refreshBody() end)
local byK = {}
for _, it in ipairs(fx._shownItems or {}) do byK[it.key] = it end
check("a session whose host is the server is marked as started from the phone", byK.p1 and byK.p1.phoneSpawned == true)
check("an ordinary tab in the same folder isn't", byK.v1 and not byK.v1.phoneSpawned)
if byK.p1 then
  alerts = {}
  local _, acted = quiet(function() return dcore.handleAction(fx, byK.p1, "nudge", "hello") end)
  check("a nudge to it is refused before any keystroke", acted == nil and taps == 0)
  local _, pasted = quiet(function() return fx.pasteIntoWindow(fx.targetFor(byK.p1), { text = "x" }) end)
  check("a direct paste reports not delivered", pasted == false and taps == 0)
  check("...and the toast says why  (" .. table.concat(alerts, " | ") .. ")", has(table.concat(alerts, " "), "no window"))
end

-- ---- phone spawn: an unexpected exit restarts it, with backoff (2026-12-07) ----
quiet(function() s1.cb(1) end)
check("the supervisor's exit asks ps whether the server really went", #probes() == 1)
quiet(function() answerProbes("") end)
local rec = fx.phoneState().recs[MAIN]
check("gone: it waits to restart  (" .. tostring(rec.state) .. ")", rec.state == "waiting" and rec.retryAt == clock + 5)
check("...and its pid file is removed", not exists(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid"))
step()
eq("no restart before the backoff is up", #servers(), 1)
clock = clock + 5
step()
eq("restarted once it is", #servers(), 2)
local s2 = servers()[2]

-- the supervisor goes but the server doesn't (its shell was ended): never a second server
write(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid", json.encode({ pid = 4242, root = MAIN }))
clock = clock + 11
step()
quiet(function() answerProbes(SERVER_PS) end)
quiet(function() s2.cb(143) end)
quiet(function() answerProbes(SERVER_PS) end)
eq("a supervisor that exits while the server lives: the server is kept, nothing restarts", fx.phoneState().recs[MAIN].state, "running")
clock = clock + 400
step()
eq("...even minutes later", #servers(), 2)

-- ---- phone spawn: a reload finds the server again and never starts a second (2026-12-07) ----
dropProbes()
fx._phone = nil          -- what a reload loses: every bit of in-memory state
step()
eq("after a reload, the pid file's server is checked before anything starts", #servers(), 2)
check("...with a probe for its pid", #probes() == 1 and has(table.concat(probes()[1].args, " "), "4242"))
quiet(function() answerProbes(SERVER_PS) end)
eq("ps shows it: adopted, still running", fx.phoneState().recs[MAIN].state, "running")
step()
eq("...and no second server", #servers(), 2)

fx._phone = nil
step()
quiet(function() answerProbes("4242 Tue Dec  8 09:00:00 2026 /bin/sleep 9\n") end)
eq("after a reload, a pid now used by something else: a new server starts", #servers(), 3)
eq("...and nothing was signalled (D-3)", #kills(), 0)

-- ---- phone spawn: turning it off stops Shepherd's own server, and only it (2026-12-07) ----
write(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid", json.encode({ pid = 4242, root = MAIN }))
clock = clock + 11
step()
quiet(function() answerProbes(SERVER_PS) end)
quiet(function() fx.phoneSetProject(MAIN, false) end)
step()
local k = kills()[1]
check("turning it off sends one stop script", #kills() == 1)
check("...for the server's pid, checked against its start time and command",
      k and has(k.args[#k.args], "4242") and has(k.args[#k.args], LSTART) and has(k.args[#k.args], "remote-control"))
eq("the card says it's stopping", fx.phoneState().recs[MAIN].state, "stopping")
local s3 = servers()[3]
quiet(function() s3.cb(0) end)
quiet(function() answerProbes("") end)
check("once gone, its record and pid file go", fx.phoneState().recs[MAIN] == nil and not exists(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid"))
clock = clock + 600
step()
eq("...and nothing restarts it", #servers(), 3)
check("...and the card has no chip", item.phone == nil)

-- a leftover server for a project that is off (found after a reload): stopped, never adopted
dropProbes()
write(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid", json.encode({ pid = 4242, root = MAIN, lstart = LSTART }))
fx._phone = nil
step()
quiet(function() answerProbes(SERVER_PS) end)
step()
eq("a leftover server of a project that's off is stopped", #kills(), 2)
eq("...and no server is started for it", #servers(), 3)

-- ---- phone spawn: it stops retrying after repeated failures, and says so once (2026-12-07) ----
dropProbes()
fx._phone = nil
os.remove(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".pid")
write(PHONE .. "/" .. core.phoneServerId(MAIN) .. ".log", "Remote Control\nError: You must be logged in to use Remote Control\n")
quiet(function() fx.phoneSetProject(MAIN, true) end)
alerts = {}
for _ = 1, core.PHONE.giveUpAfter do
  clock = clock + 400
  step()
  local s = servers()[#servers()]
  quiet(function() s.cb(1) end)
  quiet(function() answerProbes("") end)
end
local before = #servers()
eq("it gave up", fx.phoneState().recs[MAIN].state, "failed")
clock = clock + 4000
step()
eq("...starts nothing more", #servers(), before)
check("...the card says it failed, with the server's last line",
      item.phone and has(item.phone.label, "failed") and has(item.phone.tip, "You must be logged in"))
local gaveUp = 0
for _, a in ipairs(alerts) do if has(a, "stopped retrying") then gaveUp = gaveUp + 1 end end
eq("...and one toast said so", gaveUp, 1)
quiet(function() fx.phoneSetProject(MAIN, false) end)
step()
quiet(function() fx.phoneSetProject(MAIN, true) end)
step()
eq("off and on again tries afresh", #servers(), before + 1)

-- ---- phone spawn: the card's menu item and the badge (2026-12-07) ----
local src = read(ROOT .. "claude-dashboard.lua") or ""
check("the card menu offers it, default off, with the warning in the confirm",
      has(src, '"Phone can start sessions here"') and has(src, "anyone signed in to your claude.ai account"))
check("the card's badges row includes the phone chip", (src:match("function badgesHtml%(it%)(.-)\n    }") or ""):find("phoneBadge(it)", 1, true) ~= nil)

finish()
