-- claude-drift.test.lua : Diagnostics says when the headless claude is older than the sessions'
-- (2026-12-07, mining round 5).
-- 2026-12-07: Shepherd's headless jobs (merge checker, coach, find-only audit, MCP Re-check) run
-- the claude on the login shell's PATH -- ~/.local/bin/claude, 2.1.175 on Adam's Mac -- while his
-- VS Code sessions run the extension's bundled 2.1.337 (autoUpdates is off in ~/.claude.json, so
-- the CLI never moves). Nothing said so: a headless run quietly lacked whatever the sessions had.
-- The sessions' version is read from ~/.claude/sessions/<pid>.json (`version`, read anyway, no
-- process, no tokens), else the newest installed extension folder's name; the headless one from
-- `<bin> --version`, run once per binary (size + mtime) in a background hs.task, never on the tick.
-- Pure rows in core on literal facts; the version check through the real FX functions under a
-- stubbed Hammerspoon in a temp HOME.

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then print("ok   - " .. name) else failed = failed + 1; print("FAIL - " .. name) end
end
local function eq(name, got, want)
  check(name .. "  (got=" .. tostring(got) .. " want=" .. tostring(want) .. ")", got == want)
end
local function has(name, s, needle)
  check(name .. "  (in: " .. tostring(s) .. ")", type(s) == "string" and s:find(needle, 1, true) ~= nil)
end

local function sh(cmd) local p = io.popen(cmd); local out = p and p:read("*a") or ""; if p then p:close() end; return out end
local function q(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local HOME = sh("mktemp -d 2>/dev/null"):gsub("%s+$", "")
assert(HOME ~= "", "could not mktemp a HOME")
local function writeFile(path, s) local f = assert(io.open(path, "w")); f:write(s); f:close() end
local function finish()
  sh("rm -rf " .. q(HOME))
  print(string.format("-- claude-drift.test.lua: %d run, %d failed --", run, failed))
  os.exit(failed == 0 and 0 or 1)
end

local core = dofile(ROOT .. "cc-core.lua")
local json = dofile(HERE .. "support/json.lua")
core.json = core.json or json

local function hasFn(n) return type(core[n]) == "function" end
check("core ships the drift check", hasFn("claudeDriftRow") and hasFn("sessionsClaudeVersion")
      and hasFn("claudeVersionFromOutput") and hasFn("claudeVersionNewer"))
if not (hasFn("claudeDriftRow") and hasFn("sessionsClaudeVersion") and hasFn("claudeVersionFromOutput")
        and hasFn("claudeVersionNewer")) then finish() end

-- ---- reading versions (2026-12-07) ----------------------------------------------------------------
eq("`claude --version` output reads as its version", core.claudeVersionFromOutput("2.1.175 (Claude Code)\n"), "2.1.175")
eq("...past a warning line printed before it", core.claudeVersionFromOutput("Warning: something\n2.1.337 (Claude Code)\n"), "2.1.337")
eq("no output is no version", core.claudeVersionFromOutput(""), nil)
eq("an error is no version", core.claudeVersionFromOutput("zsh: command not found: claude\n"), nil)
eq("nil is no version", core.claudeVersionFromOutput(nil), nil)

check("2.1.337 is newer than 2.1.175", core.claudeVersionNewer("2.1.337", "2.1.175") == true)
check("2.1.175 is not newer than 2.1.337", core.claudeVersionNewer("2.1.175", "2.1.337") == false)
check("versions compare by number, not text (2.10.0 > 2.9.9)", core.claudeVersionNewer("2.10.0", "2.9.9") == true)
check("a version is not newer than itself", core.claudeVersionNewer("2.1.175", "2.1.175") == false)

local function entry(pid, version) return { pid = pid, sessionId = "sid-" .. pid, version = version, kind = "interactive" } end
local sv = core.sessionsClaudeVersion({ ["1"] = entry(1, "2.1.175"), ["2"] = entry(2, "2.1.337"), ["3"] = entry(3, "2.1.300") }, {})
eq("the sessions' version is the newest any session file carries", sv and sv.version, "2.1.337")
eq("...read from the session files", sv and sv.source, "sessions")
local exts = { "anthropic.claude-code-2.1.300-darwin-arm64", "anthropic.claude-code-2.1.337-darwin-arm64", "ms-python.python-2024.1.0" }
sv = core.sessionsClaudeVersion({}, exts)
eq("no live session: the newest installed extension folder's version", sv and sv.version, "2.1.337")
eq("...read from the extension folder", sv and sv.source, "extension")
sv = core.sessionsClaudeVersion({ ["1"] = entry(1, "2.1.300") }, exts)
eq("a live session's version wins over a newer folder the editor hasn't loaded", sv and sv.version, "2.1.300")
eq("no session, no extension: unknown", core.sessionsClaudeVersion({}, { "ms-python.python-2024.1.0" }), nil)
eq("nothing at all: unknown", core.sessionsClaudeVersion(nil, nil), nil)

-- ---- the Diagnostics row (2026-12-07) -----------------------------------------------------------
local BIN = "/Users/u/.local/bin/claude"
local r = core.claudeDriftRow({ bin = BIN, version = "2.1.175", sessions = { version = "2.1.337", source = "sessions" } })
eq("an older headless claude is a warning", r and r.status, "warn")
has("...naming the headless version", r and r.label, "2.1.175")
has("...and the sessions' version", r and r.label, "2.1.337")
has("...and the binary the jobs run", r and r.detail, BIN)
has("...and which jobs run it (the merge checker)", r and r.detail, "merge checker")
has("...(the coach)", r and r.detail, "coach")
has("...(the find-only audit)", r and r.detail, "audit")
has("...with the fix: update that CLI", r and r.fix, BIN .. " update")
eq("...in the general rows, not the compatibility section", r and r.section, nil)

r = core.claudeDriftRow({ bin = BIN, version = "2.1.175", sessions = { version = "2.1.337", source = "extension" } })
eq("older than the installed extension (no live session) is a warning too", r and r.status, "warn")
has("...saying the version is the extension's", r and r.detail, "extension")

r = core.claudeDriftRow({ bin = BIN, version = "2.1.337", sessions = { version = "2.1.337", source = "sessions" } })
eq("the same version is fine", r and r.status, "ok")
has("...and says which", r and r.label, "2.1.337")
r = core.claudeDriftRow({ bin = BIN, version = "2.1.400", sessions = { version = "2.1.337", source = "sessions" } })
eq("a newer headless claude is fine", r and r.status, "ok")

r = core.claudeDriftRow({ bin = BIN, checking = true, sessions = { version = "2.1.337", source = "sessions" } })
eq("while `--version` runs: an info row", r and r.status, "info")
has("...that says it's checking", r and r.label, "Checking")
r = core.claudeDriftRow({ bin = BIN, failed = "exit 1", sessions = { version = "2.1.337", source = "sessions" } })
eq("a `--version` that gave no version is a warning", r and r.status, "warn")
has("...with the command to try by hand", r and r.fix, BIN .. " --version")
r = core.claudeDriftRow({ bin = nil, sessions = { version = "2.1.337", source = "sessions" } })
eq("no claude for the headless jobs at all is a warning", r and r.status, "warn")
has("...pointing at spawn.claudeBin", r and r.fix, "spawn.claudeBin")
r = core.claudeDriftRow({ bin = BIN, version = "2.1.175" })
eq("sessions' version unknown: info, never a guess", r and r.status, "info")
has("...still showing the headless version", r and r.label, "2.1.175")
eq("no facts: no row", core.claudeDriftRow(nil), nil)

local rows = core.doctorChecks({ jq = true, sessions = 3,
  claudeDrift = { bin = BIN, version = "2.1.175", sessions = { version = "2.1.337", source = "sessions" } } })
local driftAt, sessAt
for i, row in ipairs(rows) do
  if row.label:find("older than your sessions", 1, true) then driftAt = i end
  if row.label:find("live session", 1, true) then sessAt = i end
end
check("Diagnostics carries the drift row", driftAt ~= nil)
check("...just before the live-session count", driftAt and sessAt and driftAt < sessAt)
local none = core.doctorChecks({ jq = true, sessions = 3 })
local found = false
for _, row in ipairs(none) do if row.label:find("eadless claude", 1, true) then found = true end end
check("no drift facts: no row (Diagnostics as before)", not found)

-- ---- the real FX functions under a stubbed Hammerspoon --------------------------------------------
local realGetenv = os.getenv
os.getenv = function(k)
  if k == "HOME" then return HOME end
  if k == "CC_STATUS_DIR" then return HOME .. "/status" end
  if k == "CC_SESSIONS_DIR" then return HOME .. "/sessions" end
  if k == "CC_PROJECTS_DIR" then return HOME .. "/projects" end
  if k:sub(1, 3) == "CC_" then return nil end
  return realGetenv(k)
end
sh("mkdir -p " .. q(HOME .. "/.claude/cc-scratch") .. " " .. q(HOME .. "/.claude/cc-ledger") .. " "
   .. q(HOME .. "/status") .. " " .. q(HOME .. "/sessions") .. " " .. q(HOME .. "/bin") .. " "
   .. q(HOME .. "/.vscode/extensions/anthropic.claude-code-2.1.337-darwin-arm64"))
local FAKE = HOME .. "/bin/claude"
local function fakeClaude(body) writeFile(FAKE, "#!/bin/sh\n" .. body .. "\n"); sh("chmod +x " .. q(FAKE)) end
fakeClaude('echo "2.1.175 (Claude Code)"')
-- spawn.claudeBin pins the headless binary to the fake one (never a real claude on this machine)
writeFile(HOME .. "/.claude/cc-config.json", json.encode({ spawn = { claudeBin = FAKE } }))
writeFile(HOME .. "/.claude/settings.json", "{}")
writeFile(HOME .. "/sessions/111.json", json.encode(entry(111, "2.1.337")))

local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
local evaluated = {}
local function webviewHandle()
  return setmetatable({ evaluateJavaScript = function(_, js) evaluated[#evaluated + 1] = tostring(js) end },
    { __index = function() return function() return webviewHandle() end end })
end
local function attributes(p, k)
  local out = sh("stat -c '%F|%Y|%s' " .. q(p) .. " 2>/dev/null || stat -f '%HT|%m|%z' " .. q(p) .. " 2>/dev/null")
  local kind, mtime, size = out:match("^([^|]+)|(%d+)|(%d+)")
  if not kind then return nil end
  local a = { mode = kind:lower():find("directory", 1, true) and "directory" or "file", modification = tonumber(mtime), size = tonumber(size) }
  if k then return a[k] end
  return a
end
local settingsStore, frame, executed, tasks, timers = {}, { x = 0, y = 0, w = 1920, h = 1080 }, {}, {}, {}
local hs = {
  json = json,
  fs = {
    dir = function(path)
      local files, p = {}, io.popen("ls -1a " .. q(path) .. " 2>/dev/null")
      if p then for line in p:lines() do files[#files + 1] = line end; p:close() end
      local i = 0; return function() i = i + 1; return files[i] end
    end,
    attributes = attributes,
    symlinkAttributes = function() return nil end,
    pathToAbsolute = function(p) return p end,
    mkdir = function(p) sh("mkdir " .. q(p) .. " 2>/dev/null"); return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function(cmd) executed[#executed + 1] = cmd; return "" end,
  -- hs.task: queued, run by the test when it says so (the check is async in the panel)
  task = { new = function(bin, cb, args)
    local t = { bin = bin, cb = cb, args = args, terminated = false }
    t.start = function(self) tasks[#tasks + 1] = self; return self end
    t.isRunning = function() return false end
    t.terminate = function(self) self.terminated = true end
    return t
  end },
  hotkey = { bind = function() return mkstub() end },
  pathwatcher = { new = function() return mkstub() end },
  menubar = { new = function() return mkstub() end },
  autoLaunch = function() return false end,
  alert = { show = function() end },
}
local function runTasks()
  while #tasks > 0 do
    local t = table.remove(tasks, 1)
    if not t.terminated then
      local c = q(t.bin)
      for _, a in ipairs(t.args or {}) do c = c .. " " .. q(a) end
      local o = sh(c .. "; echo \"@@rc:$?\"")
      local rc = tonumber(o:match("@@rc:(%d+)%s*$")) or 1
      local out = o:gsub("@@rc:%d+%s*$", "")
      if t.cb then t.cb(rc, out, "") end
    end
  end
end
hs.timer = setmetatable({
  secondsSinceEpoch = function() return os.time() end,
  absoluteTime = function() return os.time() * 1e9 end,
  doEvery = function() return mkstub() end,
  -- doAfter: recorded, fired by the test (the version check's backstop)
  doAfter = function(secs, fn)
    local t = { secs = secs, fn = fn, stopped = false }
    t.stop = function(self) self.stopped = true end
    timers[#timers + 1] = t
    return t
  end,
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
hs.reload = function() end
setmetatable(hs, { __index = function() return mkstub() end })
_G.hs = hs

local ok, err = pcall(dofile, ROOT .. "claude-dashboard.lua")
check("the dashboard loads under the stub", ok)
if not ok then print("       " .. tostring(err)); finish() end
local FX = _G.__ccDashboard.fx
core = _G.__ccDashboard.core
check("FX ships the version check", type(FX.headlessClaudeVersion) == "function" and type(FX.claudeDriftFacts) == "function")
if not (type(FX.headlessClaudeVersion) == "function" and type(FX.claudeDriftFacts) == "function") then finish() end
local clock = 5000000
FX.now = function() return clock end
FX._headlessBin = nil
-- the compatibility check the panel starts at load is another test's business
FX._compat.job = nil
FX._compat.nextCheck = math.huge
tasks = {}
for _, tm in ipairs(timers) do tm.stopped = true end
timers = {}

local function driftRow()
  for _, row in ipairs(FX.doctorStatus()) do
    if row.label:find("eadless claude", 1, true) then return row end
  end
end
local function versionTasks()
  local n = 0
  for _, t in ipairs(tasks) do
    if t.args and t.args[1] == "--version" then n = n + 1 end
  end
  return n
end
local function ranVersionSync()
  for _, c in ipairs(executed) do if c:find("--version", 1, true) then return true end end
  return false
end

-- first open of Diagnostics: one background `--version`, nothing run synchronously
local row = driftRow()
eq("opening Diagnostics starts one background `claude --version`", versionTasks(), 1)
eq("...of the binary the headless jobs run", tasks[1] and tasks[1].bin, FAKE)
check("...never through hs.execute (the panel is single-threaded)", not ranVersionSync())
eq("...and the row says it's checking", row and row.status, "info")
check("...with a retained backstop timer", #timers >= 1 and type(timers[#timers].fn) == "function")
driftRow()
eq("opening it again while that runs starts no second one", versionTasks(), 1)

local evalBefore = #evaluated
runTasks()
local refreshed = false
for i = evalBefore + 1, #evaluated do if evaluated[i]:find("ccDoctorRefresh", 1, true) then refreshed = true end end
check("when it finishes, an open Diagnostics is refreshed", refreshed)
local cached = settingsStore[FX.CLAUDE_VERSION_KEY]
eq("...and the version is kept (hs.settings), keyed to the binary", cached and cached.version, "2.1.175")
eq("...its path", cached and cached.path, FAKE)

row = driftRow()
eq("next open: no new run for the same binary", versionTasks(), 0)
eq("...an older headless claude is a warning", row and row.status, "warn")
has("...with both versions", row and row.label, "2.1.175")
has("...(the sessions')", row and row.label, "2.1.337")
has("...and the fix", row and row.fix, FAKE .. " update")

-- the CLI is updated: a new binary (size changes) is checked again
fakeClaude('echo "2.1.337 (Claude Code)"   # updated')
row = driftRow()
eq("an updated binary is checked again", versionTasks(), 1)
runTasks()
row = driftRow()
eq("...and now matches the sessions", row and row.status, "ok")

-- a binary that gives no version: a warning, not retried on every open
fakeClaude('echo "boom"; exit 1  # broken, a longer file')
driftRow()
runTasks()
row = driftRow()
eq("a `--version` with no version reads as a warning", row and row.status, "warn")
has("...that says so", row and row.label, "Can't read")
eq("...and isn't run again on the next open", versionTasks(), 0)
clock = clock + core.CLAUDE_DRIFT.retrySeconds + 1
driftRow()
eq("...but is tried again later", versionTasks(), 1)

-- a hung `--version`: the backstop ends it
tasks = {}
FX._claudeVersion.job = nil
settingsStore[FX.CLAUDE_VERSION_KEY] = nil
FX._claudeVersion.failed = nil
fakeClaude('sleep 30  # hangs')
timers = {}
driftRow()
local hung = tasks[#tasks]
check("a version check is running", hung ~= nil and versionTasks() == 1)
local backstop = timers[#timers]
check("...with its backstop timer", backstop ~= nil)
if backstop then backstop.fn() end
check("the backstop ends a hung `--version`", hung and hung.terminated)
row = driftRow()
eq("...and the row says the version couldn't be read", row and row.status, "warn")
tasks = {}

-- the sessions' version, from the session files the panel reads anyway
sh("rm -f " .. q(HOME .. "/sessions/111.json"))
local f = FX.claudeDriftFacts()
eq("no live session: the installed extension folder gives the sessions' version", f and f.sessions and f.sessions.version, "2.1.337")
eq("...marked as the extension's", f and f.sessions and f.sessions.source, "extension")

-- ---- source pins (2026-12-07) --------------------------------------------------------------------
local src = (function() local fh = assert(io.open(ROOT .. "claude-dashboard.lua")); local s = fh:read("*a"); fh:close(); return s end)()
local calls = 0
for _ in src:gmatch("FX%.headlessClaudeVersion%(") do calls = calls + 1 end
calls = calls - select(2, src:gsub("function FX%.headlessClaudeVersion%(", ""))
eq("the version check has one caller (Diagnostics' facts, never the tick)", calls, 1)
check("the webview refreshes Diagnostics only while it is open", src:find(
    'window.ccDoctorRefresh = function(){ var d = document.getElementById("doctor"); if(d && d.classList.contains("show")) send("open-doctor-view"); };',
    1, true) ~= nil)

finish()
