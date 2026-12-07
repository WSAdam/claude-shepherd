-- branch-diff.test.lua : what a worktree did since it branched (2026-12-07, mining round 5 #6).
-- Pure core logic, plus one section that runs the scan's real shell program against a real temp
-- git repo with a linked worktree.
--
-- The detail pane's Changes tab showed only uncommitted files (`git status --porcelain`), so a
-- unit's committed work was visible only in a merge review. A session in a linked worktree now gets
-- everything its branch did since it left the base (the main checkout's branch): its commits, and
-- every changed file -- committed, uncommitted or new -- with its +/- line counts, each diffed from
-- the merge-base. Its card and its Instances row carry a "+N −M · K↑" chip. The scan
-- (core.BRANCH_DIFF_SH) runs in the background on a slow cadence, again when the session's status
-- file changes, and at once when the Changes tab opens; never on the tick.
--
-- Usage: lua tests/branch-diff.test.lua

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"
local core = dofile(ROOT .. "cc-core.lua")
core.json = dofile(HERE .. "support/json.lua")

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then print("ok   - " .. name) else failed = failed + 1; print("FAIL - " .. name) end
end
local function eq(name, got, want) check(name .. "  (got=" .. tostring(got) .. " want=" .. tostring(want) .. ")", got == want) end
local function finish() print("-- branch-diff.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end

check("core ships the branch-diff scan", type(core.BRANCH_DIFF_SH) == "string" and type(core.branchDiffArgv) == "function")
check("core ships its parser, chip and Changes payload", type(core.parseBranchDiff) == "function"
      and type(core.branchDiffChip) == "function" and type(core.branchDiffChanges) == "function")
check("core ships the refresh decisions", type(core.branchDiffDue) == "function" and type(core.branchDiffTargets) == "function")
if failed > 0 then finish() end

local NUL = "\0"
local function z(t) return table.concat(t, NUL) .. NUL end
local BASE = "1111111111111111111111111111111111111111"
local HEADA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
local MBA = "cccccccccccccccccccccccccccccccccccccccc"

-- What the scan prints for one worktree: a committed edit, a committed rename, a binary file, an
-- uncommitted edit, and two new files (one counted, one past the counting cap).
local SCAN = table.concat({
  "@@base\tmain\t" .. BASE,
  "@@wt\t/r/main/.claude/worktrees/a\tfeat/a\t" .. HEADA .. "\t" .. MBA,
  "@@ahead\t2",
  "@@commits",
  "abc1234\tAdd the chip",
  "def5678\tWire the tab",
  "@@numstat",
  z({ "10\t2\tapp.lua", "1\t1\t", "old name.txt", "new name.txt", "-\t-\tlogo.png", "3\t0\tREADME.md" }),
  "@@status",
  z({ "M", "app.lua", "R095", "old name.txt", "new name.txt", "A", "logo.png", "M", "README.md" }),
  "@@dirty",
  z({ "README.md" }),
  "@@untracked",
  "4\t0\tnew.lua",
  "?\t?\tbig.log",
  "@@wt\t/r/main/.claude/worktrees/b\tfeat/b\tbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\t" .. BASE,
  "@@ahead\t0",
  "@@commits",
  "@@numstat",
  "",
  "@@status",
  "",
  "@@dirty",
  "",
  "@@untracked",
  "",
}, "\n")

-- ---- parsing the scan (2026-12-07) ----
do
  local p = core.parseBranchDiff(SCAN)
  eq("parse: the base is the main checkout's branch", p.base and p.base.branch, "main")
  eq("parse: ...and its commit", p.base and p.base.sha, BASE)
  local w = p.byPath["/r/main/.claude/worktrees/a"]
  check("parse: each worktree is found by its path", w ~= nil and p.byPath["/r/main/.claude/worktrees/b"] ~= nil)
  if not w then finish() end
  eq("parse: its branch", w.branch, "feat/a")
  eq("parse: its merge-base with the base", w.mb, MBA)
  eq("parse: ...and the base's name rides along", w.base, "main")
  eq("parse: commits ahead of the base", w.ahead, 2)
  eq("parse: the commits, newest first", #w.commits == 2 and (w.commits[1].h .. " " .. w.commits[1].s), "abc1234 Add the chip")
  local byP = {}
  for _, f in ipairs(w.files) do byP[f.path] = f end
  eq("parse: every changed file once (committed, uncommitted, new)", #w.files, 6)
  check("parse: a committed edit keeps its counts", byP["app.lua"] and byP["app.lua"].add == 10 and byP["app.lua"].del == 2
        and byP["app.lua"].st == "M")
  check("parse: a rename is one file with its old path", byP["new name.txt"] and byP["new name.txt"].orig == "old name.txt"
        and byP["new name.txt"].st == "R" and byP["old name.txt"] == nil)
  check("parse: a binary file has no line counts", byP["logo.png"] and byP["logo.png"].bin == true
        and byP["logo.png"].add == 0 and byP["logo.png"].del == 0)
  check("parse: a file with uncommitted changes says so", byP["README.md"] and byP["README.md"].dirty == true
        and not byP["app.lua"].dirty)
  check("parse: a new file is marked new, with its lines", byP["new.lua"] and byP["new.lua"].new == true and byP["new.lua"].add == 4)
  check("parse: a new file past the counting cap is listed with no count", byP["big.log"] and byP["big.log"].new == true
        and byP["big.log"].uncounted == true and byP["big.log"].add == 0)
  eq("parse: lines added in all", w.add, 10 + 1 + 3 + 4)
  eq("parse: lines removed in all", w.del, 2 + 1)
  local b = p.byPath["/r/main/.claude/worktrees/b"]
  check("parse: a worktree with nothing to show parses empty", b and b.ahead == 0 and #b.files == 0 and b.add == 0)
  eq("parse: nothing at all is an empty scan", next(core.parseBranchDiff(nil).byPath), nil)
  eq("parse: a worktree line with no merge-base (an unrelated history) has none",
     core.parseBranchDiff("@@base\tmain\t" .. BASE .. "\n@@wt\t/w\tx\t" .. HEADA .. "\t\n").byPath["/w"].mb, nil)
  -- 2026-12-07: a torn last line (the scan's output can end mid-record) must not throw
  local okTorn = pcall(core.parseBranchDiff, SCAN:sub(1, #SCAN - 3))
  check("parse: a torn scan doesn't throw", okTorn)
end

-- ---- the chip (2026-12-07) ----
do
  local w = core.parseBranchDiff(SCAN).byPath["/r/main/.claude/worktrees/a"]
  local c = core.branchDiffChip(w)
  eq("chip: lines added and removed, then commits ahead", c and c.text, "+18 −3 · 2↑")
  check("chip: its tooltip names the base and the counts", c and c.title:find("main", 1, true) ~= nil
        and c.title:find("2 commits", 1, true) ~= nil and c.title:find("6 files", 1, true) ~= nil)
  check("chip: ...and what isn't committed yet", c and c.title:find("1 with uncommitted changes", 1, true) ~= nil
        and c.title:find("2 new", 1, true) ~= nil)
  eq("chip: nothing done since the fork shows nothing", core.branchDiffChip(core.parseBranchDiff(SCAN).byPath["/r/main/.claude/worktrees/b"]), nil)
  eq("chip: no scan shows nothing", core.branchDiffChip(nil), nil)
  eq("chip: commits only, no ahead count when 0",
     core.branchDiffChip({ ahead = 0, add = 5, del = 0, files = { { path = "x", add = 5, del = 0 } } }).text, "+5 −0")
  eq("chip: a binary-only change counts files",
     core.branchDiffChip({ ahead = 1, add = 0, del = 0, files = { { path = "x", bin = true, add = 0, del = 0 } } }).text, "1 file · 1↑")
  eq("chip: big numbers stay short", core.branchDiffChip({ ahead = 0, add = 12345, del = 987, files = { { path = "x" } } }).text, "+12k −987")
end

-- ---- the Changes tab's payload (2026-12-07) ----
do
  local w = core.parseBranchDiff(SCAN).byPath["/r/main/.claude/worktrees/a"]
  local v = core.branchDiffChanges(w)
  check("changes: a branch view, against the base", v.branch and v.branch.base == "main" and v.branch.head == "feat/a")
  eq("changes: the merge-base, short", v.branch.mb, "ccccccc")
  eq("changes: commits ahead", v.branch.ahead, 2)
  eq("changes: the commit list", #v.branch.commits, 2)
  eq("changes: every file", #v.files, 6)
  local byP = {}
  for _, f in ipairs(v.files) do byP[f.path] = f end
  check("changes: a committed edit is an M with its counts", byP["app.lua"].mark == "M" and byP["app.lua"].cls == "mod"
        and byP["app.lua"].add == 10 and byP["app.lua"].del == 2 and byP["app.lua"].tag == nil)
  check("changes: a rename is an R from its old path", byP["new name.txt"].mark == "R" and byP["new name.txt"].orig == "old name.txt")
  check("changes: an uncommitted file is tagged", byP["README.md"].tag == "uncommitted")
  check("changes: a new file is a ? tagged new", byP["new.lua"].mark == "?" and byP["new.lua"].cls == "untracked" and byP["new.lua"].tag == "new")
  check("changes: a binary file says so", byP["logo.png"].bin == true)
  eq("changes: files are listed by path", v.files[1].path, "README.md")
  eq("changes: the summary counts reuse the plain view's words", v.summary.untracked, 2)
  eq("changes: ...modified", v.summary.modified, 2)
  check("changes: and the totals", v.totals.add == 18 and v.totals.del == 3)
  -- the set detail-diff may diff (core.resolveDiffTarget): every listed path, a rename with its orig
  local allowed = core.branchDiffAllowed(v)
  local okR, origR = core.resolveDiffTarget(allowed, "new name.txt")
  check("changes: a listed rename may be diffed, from its old path", okR and origR == "old name.txt")
  check("changes: a new file may be diffed", (core.resolveDiffTarget(allowed, "new.lua")))
  check("changes: an unlisted path may not", not core.resolveDiffTarget(allowed, "/etc/passwd"))
  eq("changes: no scan, no payload", core.branchDiffChanges(nil), nil)
  -- the list is capped; the chip's totals still count every file
  local many = { path = "/w", base = "main", mb = MBA, ahead = 1, commits = {}, files = {}, add = 0, del = 0 }
  for i = 1, core.BRANCH_DIFF_MAX_FILES + 5 do many.files[i] = { path = string.format("f%04d", i), st = "M", add = 1, del = 0 }; many.add = many.add + 1 end
  local mv = core.branchDiffChanges(many)
  check("changes: a huge diff lists the cap and says it was cut", #mv.files == core.BRANCH_DIFF_MAX_FILES and mv.branch.cut == true)
  eq("changes: ...while its totals count everything", mv.totals.add, core.BRANCH_DIFF_MAX_FILES + 5)
end

-- ---- which worktrees get scanned, and when (2026-12-07) ----
do
  local LIST = {
    { key = "m", repoKey = "/r/main/.git", mainRoot = "/r/main", wtRoot = "/r/main", isMainWt = true, updated = 5 },
    { key = "a", repoKey = "/r/main/.git", mainRoot = "/r/main", wtRoot = "/r/main/.claude/worktrees/a/", isMainWt = false, updated = 7 },
    { key = "a2", repoKey = "/r/main/.git", mainRoot = "/r/main", wtRoot = "/r/main/.claude/worktrees/a", isMainWt = false, updated = 9 },
    { key = "s", repoKey = "/r/main/.git", mainRoot = "/r/main", wtRoot = "/r/main-sib", isMainWt = false, updated = 3 },
    { key = "x", remote = { host = "box" }, repoKey = "/r/far/.git", mainRoot = "/r/far", wtRoot = "/r/far/w", isMainWt = false },
    { key = "p", projectKey = "-plain", cwd = "/plain" },
  }
  local t = core.branchDiffTargets(LIST)
  local repo = t["/r/main/.git"]
  check("targets: one entry per repo, scanned from its main checkout", repo ~= nil and repo.root == "/r/main")
  local paths = {}
  for _, w in ipairs(repo and repo.items or {}) do paths[#paths + 1] = w.path end
  table.sort(paths)
  eq("targets: each linked worktree once (a sibling folder too), never the main checkout", table.concat(paths, ","),
     "/r/main-sib,/r/main/.claude/worktrees/a")
  local stampA
  for _, w in ipairs(repo.items) do if w.path == "/r/main/.claude/worktrees/a" then stampA = w.stamp end end
  eq("targets: two sessions in one worktree: the newest status write counts", stampA, 9)
  eq("targets: never a remote session's", t["/r/far/.git"], nil)
  check("eligible: a linked-worktree session gets the branch view", core.branchDiffEligible(LIST[2]))
  check("eligible: the main checkout keeps the plain view", not core.branchDiffEligible(LIST[1]))
  check("eligible: so does a folder that isn't a stacked repo", not core.branchDiffEligible(LIST[6]))
  check("eligible: and a remote session", not core.branchDiffEligible(LIST[5]))

  local O = { ttl = 120, minGap = 20, deadline = 60, retryTtl = 30 }
  local function due(entry, now, stamp)
    local o = {}; for k, v in pairs(O) do o[k] = v end; o.stamp = stamp
    return core.branchDiffDue(entry, now, o)
  end
  eq("due: never scanned: scan", due(nil, 1000, 1).act, "start")
  eq("due: a fresh scan holds", due({ cache = { ts = 990, data = {} }, stamp = 1 }, 1000, 1).act, "skip")
  eq("due: past the refresh interval: scan again", due({ cache = { ts = 800, data = {} }, stamp = 1 }, 1000, 1).act, "start")
  eq("due: its status file changed: scan again once the gap has passed",
     due({ cache = { ts = 970, data = {} }, stamp = 1 }, 1000, 2).act, "start")
  eq("due: ...but not within the gap (a burst of hook writes is one scan)",
     due({ cache = { ts = 990, data = {} }, stamp = 1 }, 1000, 2).act, "skip")
  eq("due: one scan at a time", due({ cache = { ts = 100, data = {} }, inflight = { ts = 990 }, stamp = 1 }, 1000, 2).act, "skip")
  local hung = due({ cache = { ts = 100, data = {} }, inflight = { ts = 900 }, stamp = 1 }, 1000, 1)
  check("due: a scan hung past the deadline is reclaimed", hung.act == "start" and hung.killStale == true)
  eq("due: a scan that found nothing retries sooner than a good one",
     due({ cache = { ts = 960, data = nil }, stamp = 1 }, 1000, 1).act, "start")
end

-- ---- the Instances row carries the chip (2026-12-07) ----
do
  local chip = { text = "+18 −3 · 2↑", title = "since main" }
  local ip = core.instancesPayload("repo:/r/main/.git",
    { { key = "s1", wtRoot = "/r/main/.claude/worktrees/a", branch = "feat/a", status = "working", branchDiff = chip },
      { key = "s0", wtRoot = "/r/main", branch = "main", status = "idle", isMainWt = true } }, {}, {}, { mainRoot = "/r/main" })
  local r1, r0
  for _, r in ipairs(ip.members) do if r.key == "s1" then r1 = r elseif r.key == "s0" then r0 = r end end
  check("instances: a worktree row carries its chip", r1 and r1.diff and r1.diff.text == "+18 −3 · 2↑" and r1.diff.title == "since main")
  eq("instances: the main checkout's row has none", r0 and r0.diff, nil)
end

-- ---- the real shell program, against a real repo (2026-12-07) ----
do
  local T
  do local p = io.popen('cd "$(mktemp -d 2>/dev/null)" && pwd -P'); T = p and p:read("*l"); if p then p:close() end end
  T = (T or ""):gsub("/+$", "")
  local function sh(cmd) local ok = os.execute(cmd .. " >/dev/null 2>&1"); return ok == true or ok == 0 end
  local R = T .. "/repo"
  local A = R .. "/.claude/worktrees/a"
  local G = "git -C '" .. R .. "' -c user.email=t@example.invalid -c user.name=t "
  local GA = "git -C '" .. A .. "' -c user.email=t@example.invalid -c user.name=t "
  -- files are written from Lua: sh() appends >/dev/null, which would override a `printf > file`
  local function put(path, s, mode) local fh = io.open(path, mode or "w"); if not fh then return false end; fh:write(s); fh:close(); return true end
  local okSetup = sh("git init -q -b main '" .. R .. "'")
    and put(R .. "/app.lua", "a\nb\nc\n") and put(R .. "/old name.txt", "x\ny\n") and put(R .. "/README.md", "r\n")
    and sh(G .. "add -A") and sh(G .. "commit -qm base")
    and sh(G .. "worktree add -q -b feat/a '" .. A .. "'")
    -- the unit: two commits (an edit, then a rename), an uncommitted edit, a new file
    and put(A .. "/app.lua", "a\nB\nc\nd\n") and sh(GA .. "commit -qam 'Edit app'")
    and sh(GA .. "mv 'old name.txt' 'new name.txt'") and sh(GA .. "commit -qm 'Rename the notes'")
    and put(A .. "/README.md", "more\n", "a")
    and put(A .. "/new.lua", "n1\nn2\nn3\n")
    -- main moves on after the fork: none of that is the unit's
    and put(R .. "/later.lua", "main\n") and sh(G .. "add -A") and sh(G .. "commit -qm 'Main moves'")
  check("real repo: a linked worktree set up", okSetup)
  local out = T .. "/bdiff.out"
  local cmd = core.folderScanShellCommand(core.branchDiffArgv(R, { A }), out)
  sh("/bin/sh -c " .. "'" .. cmd:gsub("'", "'\\''") .. "'")
  local f = io.open(out, "r"); local text = f and f:read("*a") or ""; if f then f:close() end
  local p = core.parseBranchDiff(text)
  eq("real repo: the base is main", p.base and p.base.branch, "main")
  local w = p.byPath[core.normDir(A)]
  check("real repo: the worktree was scanned", w ~= nil)
  if w then
    eq("real repo: two commits ahead", w.ahead, 2)
    eq("real repo: ...newest first", w.commits[1] and w.commits[1].s, "Rename the notes")
    local byP, names = {}, {}
    for _, x in ipairs(w.files) do byP[x.path] = x; names[#names + 1] = x.path end
    table.sort(names)
    eq("real repo: committed, uncommitted and new files -- never main's later file", table.concat(names, ","),
       "README.md,app.lua,new name.txt,new.lua")
    if table.concat(names, ",") ~= "README.md,app.lua,new name.txt,new.lua" then
      print("       the scan printed:\n" .. (text:gsub("%z", "<NUL>"):gsub("\n", "\n       ")))
    end
    check("real repo: the committed edit's counts", byP["app.lua"] and byP["app.lua"].add == 2 and byP["app.lua"].del == 1)
    check("real repo: the rename, from its old path", byP["new name.txt"] and byP["new name.txt"].orig == "old name.txt")
    check("real repo: the uncommitted edit", byP["README.md"] and byP["README.md"].dirty == true and byP["README.md"].add == 1)
    check("real repo: the new file, its lines counted", byP["new.lua"] and byP["new.lua"].new == true and byP["new.lua"].add == 3)
    local c = core.branchDiffChip(w)
    eq("real repo: the chip", c and c.text, "+6 −1 · 2↑")
  end
  -- with no worktree named, every linked worktree is scanned
  local out2 = T .. "/bdiff2.out"
  local cmd2 = core.folderScanShellCommand(core.branchDiffArgv(R, {}), out2)
  sh("/bin/sh -c " .. "'" .. cmd2:gsub("'", "'\\''") .. "'")
  local f2 = io.open(out2, "r"); local text2 = f2 and f2:read("*a") or ""; if f2 then f2:close() end
  local n = 0
  for _ in pairs(core.parseBranchDiff(text2).byPath) do n = n + 1 end
  eq("real repo: no worktree named: every linked one, never the main checkout", n, 1)
  -- the scan takes no lock in the unit's worktree (its own rebase needs index.lock)
  check("real repo: the program runs git without optional locks", core.BRANCH_DIFF_SH:find("GIT_OPTIONAL_LOCKS=0", 1, true) ~= nil)
  os.execute("rm -r '" .. T .. "' 2>/dev/null")
end

finish()
