-- new-project-panel.test.lua : BEHAVIORAL fixture -- Start new project's wizard, the Lua side (2026-12-07).
--
-- Adam asked for Start new project to be a small wizard: where the folder goes, its name, and a
-- GitHub repo under his account by default or one of his orgs. The panel checks as he types
-- (np-check: a stat, no process), lists the owners (np-owners: cc-newproject.sh owners in a
-- background task, kept a while) and makes the project (np-create: cc-newproject.sh create in a
-- background task -- gh talks to GitHub, which must never freeze the panel), then starts the
-- session in it. A refusal starts nothing; a repo that couldn't be made after the folder was still
-- starts the session and says so.
--
-- Loads the real claude-dashboard.lua under a stubbed hs whose hs.task RUNS the real
-- cc-newproject.sh when the test says so, against a fake gh that keeps its "GitHub" in a temp dir.
-- Side-effect-free: every file lives in a temp dir, HOME included.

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
local function finish() print("-- new-project-panel.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

local T
do local p = io.popen('cd "$(mktemp -d 2>/dev/null)" && pwd -P'); T = p and p:read("*l"); if p then p:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
local function write(path, s) local f = io.open(path, "w"); f:write(s); f:close() end
local function exists(path) local f = io.open(path, "r"); if f then f:close(); return true end return false end
local function shq(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function sh(cmd) local p = io.popen(cmd); local o = p and p:read("*a") or ""; if p then p:close() end; return o end

local WORK, GH = T .. "/work", T .. "/gh"
os.execute("mkdir -p " .. shq(T .. "/status") .. " " .. shq(T .. "/.claude") .. " " .. shq(T .. "/scratch") .. " "
  .. shq(T .. "/bin") .. " " .. shq(GH .. "/orgs") .. " " .. shq(GH .. "/repos/acme") .. " " .. shq(WORK))
os.execute("cp " .. shq(ROOT .. "cc-newproject.sh") .. " " .. shq(T .. "/.claude/"))
write(T .. "/gitconfig", "[user]\n\temail = me@example.invalid\n\tname = Me\n")

-- the fake gh (the same contract tests/newproject.test.sh's fake keeps)
write(T .. "/bin/gh", [=[#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_GH/calls"
case "$1" in
  api)
    case "$2" in
      user) cat "$FAKE_GH/user.json" ;;
      user/memberships/orgs) cat "$FAKE_GH/memberships.json" ;;
      orgs/*) f="$FAKE_GH/orgs/${2#orgs/}.json"; [ -r "$f" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; cat "$f" ;;
      repos/*) [ -e "$FAKE_GH/repos/${2#repos/}" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; echo '{}' ;;
      *) exit 1 ;;
    esac ;;
  repo)
    repo="$3"; shift 3; src=""; remote=""; vis=""
    while [ $# -gt 0 ]; do
      case "$1" in --private|--public) vis="${1#--}" ;; --source) src="$2"; shift ;; --remote) remote="$2"; shift ;; esac; shift
    done
    if [ -e "$FAKE_GH/createfail" ]; then echo "GraphQL: something broke (createRepository)" >&2; exit 1; fi
    mkdir -p "$FAKE_GH/repos/${repo%/*}" "$FAKE_GH/remotes/${repo%/*}"
    printf '%s\n' "$vis" > "$FAKE_GH/repos/$repo"
    git init -q --bare "$FAKE_GH/remotes/$repo.git"
    git -C "$src" remote add "$remote" "$FAKE_GH/remotes/$repo.git"
    git -C "$src" push -q -u "$remote" HEAD 2>/dev/null
    echo "https://github.com/$repo" ;;
esac
]=])
os.execute("chmod +x " .. shq(T .. "/bin/gh"))
write(GH .. "/user.json", '{"login":"me-dev"}\n')
write(GH .. "/memberships.json", '[{"state":"active","role":"member","organization":{"login":"acme"}}]\n')
write(GH .. "/orgs/acme.json", '{"members_can_create_repositories":true}\n')
write(GH .. "/repos/acme/taken", "private\n")

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_SCRATCH_DIR = T .. "/scratch", HOME = T,
              CC_RECENT_FILE = T .. "/recent.json", CC_LABELS_FILE = T .. "/labels.json",
              CC_WORKLIST_FILE = T .. "/worklist.json" }
os.getenv = function(k) if ENV[k] then return ENV[k] end return realGetenv(k) end

-- ---- stubbed hs ----
local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
local jsCalls, CALLBACK = {}, nil
local function webviewHandle()
  return setmetatable({ evaluateJavaScript = function(_, s) jsCalls[#jsCalls + 1] = tostring(s) end },
    { __index = function() return function() return webviewHandle() end end })
end
local SYNC = {}   -- every command the dashboard runs SYNCHRONOUSLY (hs.execute blocks the whole panel)
local TASKS = {}  -- every hs.task it builds; :start() only queues it, finish_task runs the real command
local function newTask(bin, cb, args)
  local t = { bin = bin, cb = cb, args = args or {}, started = false, terminated = false, done = false }
  t.cmd = tostring(bin) .. " " .. table.concat(t.args, " ")
  return setmetatable(t, { __index = function(_, k)
    if k == "start" then return function(self) self.started = true; TASKS[#TASKS + 1] = self; return self end end
    if k == "terminate" then return function(self) self.terminated = true; return self end end
    return function(self) return self end
  end })
end
local function finish_task(t)
  if not t then return end   -- (a missing task is already a failed check; don't crash the suite)
  local argv = { shq(t.bin) }
  for _, a in ipairs(t.args) do argv[#argv + 1] = shq(a) end
  local _, _, code = os.execute("HOME=" .. shq(T) .. " CC_GH=" .. shq(T .. "/bin/gh") .. " FAKE_GH=" .. shq(GH)
    .. " GIT_CONFIG_GLOBAL=" .. shq(T .. "/gitconfig") .. " GIT_CONFIG_NOSYSTEM=1 " .. table.concat(argv, " "))
  t.done = true
  t.cb(tonumber(code) or 1, "", "")
end
local settingsStore, frame = {}, { x = 0, y = 0, w = 1920, h = 1080 }
local function modeOf(path)
  local o = sh("p=" .. shq(path) .. "; if [ -L \"$p\" ]; then echo link; elif [ -d \"$p\" ]; then echo directory; "
    .. "elif [ -e \"$p\" ]; then echo file; fi")
  o = o:gsub("%s+$", "")
  return o ~= "" and o or nil
end
local hs = {
  json = json,
  fs = {
    -- like the real one: an iterator, then the dir object (which can be closed early)
    dir = function(path)
      local files, p = { ".", ".." }, io.popen("ls -1A " .. shq(path) .. " 2>/dev/null")
      if p then for line in p:lines() do files[#files + 1] = line end; p:close() end
      local i = 0
      return function() i = i + 1; return files[i] end, { close = function() end }
    end,
    attributes = function(path, attr)
      if type(path) ~= "string" then return nil end
      local m = modeOf(path)
      if not m then return nil, "No such file or directory" end
      if attr == "mode" then return (m == "link") and "file" or m end
      if attr == nil then return { mode = m, modification = os.time(), size = 0 } end
      if attr == "modification" then return os.time() end
      if attr == "size" then return 0 end
      return nil
    end,
    symlinkAttributes = function(path, attr)
      if type(path) ~= "string" then return nil end
      local m = modeOf(path)
      if attr == "mode" then return m end
      return m and { mode = m } or nil
    end,
    mkdir = function() return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function(cmd) SYNC[#SYNC + 1] = tostring(cmd); return "" end,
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
local dash = rawget(_G, "__ccDashboard")
local fx = dash and dash.fx
check("the dashboard exposes its effects", type(fx) == "table")
if type(fx) ~= "table" then finish() end

local SPAWNS, TOASTS = {}, {}
fx.spawnSession = function(...) SPAWNS[#SPAWNS + 1] = table.pack(...); return true end
fx.alert = function(msg) TOASTS[#TOASTS + 1] = tostring(msg) end

local function post(tbl) return quiet(function() CALLBACK({ body = json.encode(tbl) }) end) end
local function calls(fname)
  local out = {}
  for _, s in ipairs(jsCalls) do
    local body = s:match("^" .. fname .. "%((.*)%)$")
    if body then out[#out + 1] = json.decode(body) end
  end
  return out
end
local function last(fname) local c = calls(fname); return c[#c] end
local function npTasks(word)
  local out = {}
  for _, t in ipairs(TASKS) do
    if t.cmd:find("cc-newproject.sh", 1, true) and (not word or t.cmd:find(word, 1, true)) then out[#out + 1] = t end
  end
  return out
end
local function create(p) return post({ a = "np-create", text = json.encode(p) }) end
local function lastToast() return TOASTS[#TOASTS] or "" end

-- ==== np-check: as he types -- a stat, never a process ====
post({ a = "np-check", text = json.encode({ seq = 1, parent = WORK, name = "Alpha App" }) })
local c = last("ccNpCheck") or {}
eq("np-check answers with the folder the project will be", c.dir, WORK .. "/Alpha App")
check("...free, so he may go on", c.ok == true)
eq("...the repo name it will get", c.repo, "Alpha-App")
eq("...and his sequence number, so a late answer can't overwrite a newer one", c.seq, 1)
os.execute("mkdir -p " .. shq(WORK .. "/full")); write(WORK .. "/full/notes.txt", "keep\n")
post({ a = "np-check", text = json.encode({ seq = 2, parent = WORK, name = "full" }) })
c = last("ccNpCheck") or {}
check("a folder that already has files is not ok, and says so  (" .. tostring(c.why) .. ")",
  c.ok == false and tostring(c.why):find("already has files", 1, true) ~= nil)
os.execute("mkdir -p " .. shq(WORK .. "/empty"))
post({ a = "np-check", text = json.encode({ seq = 3, parent = WORK, name = "empty" }) })
c = last("ccNpCheck") or {}
check("an empty folder that exists is fine, and the check says it exists  (" .. tostring(c.folder) .. ")",
  c.ok == true and c.folder == "empty")
eq("the checks ran no background task", #npTasks(), 0)
local syncNp = 0
for _, s in ipairs(SYNC) do if s:find("newproject", 1, true) or s:find(WORK, 1, true) then syncNp = syncNp + 1 end end
eq("...and nothing through hs.execute", syncNp, 0)

-- ==== np-owners: one background run, kept a while ====
post({ a = "np-owners" })
eq("np-owners starts one background run of cc-newproject.sh owners", #npTasks("owners"), 1)
post({ a = "np-owners" })
eq("...a second ask while it runs waits on the same run", #npTasks("owners"), 1)
eq("...nothing answers before it finishes", #calls("ccNpOwners"), 0)
local syncOwners = 0
for _, s in ipairs(SYNC) do if s:find("cc-newproject", 1, true) then syncOwners = syncOwners + 1 end end
eq("...never through hs.execute (gh talks to GitHub)", syncOwners, 0)
finish_task(npTasks("owners")[1])
eq("both asks are answered once it finishes", #calls("ccNpOwners"), 2)
local o = last("ccNpOwners") or {}
check("...with the account and its orgs  (" .. tostring(o.user) .. ")", o.ok == true and o.user == "me-dev"
  and type(o.orgs) == "table" and o.orgs[1] and o.orgs[1].login == "acme")
post({ a = "np-owners" })
eq("a later ask is answered from what it kept, without running gh again", #npTasks("owners"), 1)
eq("...but answered", #calls("ccNpOwners"), 3)
post({ a = "np-owners", v = "force" })
eq("Retry runs it again", #npTasks("owners"), 2)
finish_task(npTasks("owners")[2])

-- ==== np-create: made, then the session starts in it ====
create({ parent = WORK, name = "Alpha App", github = { owner = "acme", repo = "alpha-app", visibility = "private" },
         pm = true, task = "a booking app", editor = "vscode", permMode = "" })
local creates = npTasks("create")
eq("np-create starts one background run of cc-newproject.sh create", #creates, 1)
check("...for the folder and the repo he picked", creates[1] and creates[1].cmd:find("acme/alpha-app", 1, true) ~= nil
  and creates[1].cmd:find("Alpha App", 1, true) ~= nil and creates[1].cmd:find("private", 1, true) ~= nil)
eq("...and starts no session before it's made", #SPAWNS, 0)
create({ parent = WORK, name = "Second", editor = "vscode" })
local r = last("ccNpResult") or {}
check("a second create while one runs is refused at once  (" .. tostring(r.why) .. ")", r.ok == false
  and tostring(r.why):find("already", 1, true) ~= nil)
eq("...without a second run", #npTasks("create"), 1)
finish_task(creates[1])
check("the project is made: its folder, a first commit on main", exists(WORK .. "/Alpha App/README.md")
  and sh("git -C " .. shq(WORK .. "/Alpha App") .. " symbolic-ref --short HEAD 2>/dev/null"):match("^main") ~= nil)
check("...and its private repo", sh("cat " .. shq(GH .. "/repos/acme/alpha-app") .. " 2>/dev/null"):match("^private") ~= nil)
eq("one session starts in it", #SPAWNS, 1)
local sp = SPAWNS[1] or {}
eq("...in the editor he picked", sp[1], "vscode")
eq("...in the new folder", sp[2], WORK .. "/Alpha App")
check("...on /pm init, with his task after it  (" .. tostring(sp[3]) .. ")",
  tostring(sp[3]):find("/pm init", 1, true) ~= nil and tostring(sp[3]):find("a booking app", 1, true) ~= nil)
eq("...as a NEW project (the cold-start timing)", sp[7], true)
check("the toast names the repo  (" .. lastToast() .. ")", lastToast():find("✅", 1, true) == 1
  and lastToast():find("acme/alpha-app", 1, true) ~= nil)
r = last("ccNpResult") or {}
check("the wizard is told it's made, so it closes", r.ok == true)
check("the folder joins Recent", sh("cat " .. shq(T .. "/recent.json") .. " 2>/dev/null"):find(WORK .. "/Alpha App", 1, true) ~= nil)

-- ==== a refusal: nothing made, nothing started ====
create({ parent = WORK, name = "taken", github = { owner = "acme", repo = "taken" }, editor = "vscode" })
finish_task(npTasks("create")[#npTasks("create")])
r = last("ccNpResult") or {}
check("a taken repo name: refused, and the wizard goes back to the GitHub step  (" .. tostring(r.why) .. ")",
  r.ok == false and r.step == 3 and tostring(r.why):find("already exists", 1, true) ~= nil)
check("...no folder", not exists(WORK .. "/taken/README.md") and modeOf(WORK .. "/taken") == nil)
eq("...no session", #SPAWNS, 1)

create({ parent = "relative/x", name = "y", editor = "vscode" })
r = last("ccNpResult") or {}
check("a folder that isn't absolute is refused at once, back to the Where step", r.ok == false and r.step == 1)
eq("...without a run", #npTasks("create"), 2)

-- ==== the repo can't be made after the folder was: the session still starts, the toast says why ====
write(GH .. "/createfail", "")
create({ parent = WORK, name = "gamma", github = { owner = "acme", repo = "gamma" }, editor = "terminal" })
finish_task(npTasks("create")[#npTasks("create")])
os.remove(GH .. "/createfail")
eq("the session starts in the local project", #SPAWNS, 2)
check("...and the toast says the repo wasn't made, in GitHub's words  (" .. lastToast() .. ")",
  lastToast():find("⚠️", 1, true) == 1 and lastToast():find("something broke", 1, true) ~= nil)
check("...the wizard closes (the project exists)", (last("ccNpResult") or {}).ok == true)

-- ==== closed while it was being made: made, but no session he no longer expects ====
create({ parent = WORK, name = "delta", editor = "vscode" })
post({ a = "np-cancel" })
finish_task(npTasks("create")[#npTasks("create")])
check("closing the dialog doesn't stop the project being made", exists(WORK .. "/delta/README.md"))
eq("...but no session starts", #SPAWNS, 2)
check("...and the toast says so  (" .. lastToast() .. ")", lastToast():find("no session", 1, true) ~= nil)
create({ parent = WORK, name = "epsilon", editor = "vscode" })
finish_task(npTasks("create")[#npTasks("create")])
eq("the next create after a closed one starts its session again", #SPAWNS, 3)

os.execute("rm -rf " .. shq(T))
finish()
