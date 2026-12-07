-- story-checker.test.lua : the merge checker reads a branch's story checks, and a green gate says
-- how many tests it saw (2026-12-07, mining round 5, unit feat/story-checker).
--
-- A) A project on the /pm plan keeps its user stories, each leading with an id, in
--    spec/product/user-stories.md, and a story's acceptance checks are the TODO.md lines that LEAD
--    with its id ("- [ ] US-012: ..."). When the branch under review adds or ticks such lines (its
--    worktree's TODO.md against the main checkout's), the checker is handed those stories and
--    checks and reports, per check, whether the diff delivers it and whether a test would fail
--    without it. REPORT ONLY: the checks never move the verdict, never hold a merge, and never
--    mark anything verified -- only Adam's own click in My List does.
-- B) A gate that comes back green says how many tests its output shows: N, "no tests seen" (a
--    runner's own summary says zero, or the gate printed nothing), or "couldn't tell" (a runner
--    Shepherd can't read -- never "zero").
-- Pure core first; then the wiring, under a stubbed hs (the real claude-dashboard.lua: the checker
-- reads the files and hands the prompt over, its answer lands on the record, the gate's run stamps
-- what it saw). Side-effect-free: every file lives in a temp dir; HOME is pointed there.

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
local function eq(name, got, want)
  check(name .. "  (got=" .. tostring(got) .. " want=" .. tostring(want) .. ")", got == want)
end
local function finish() print("-- story-checker.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end
local function has(s, needle) return type(s) == "string" and s:find(needle, 1, true) ~= nil end

-- ---- the story checks a branch adds or ticks (2026-12-07) ----
local STORIES = table.concat({
  "# User stories", "",
  "## Checkout",
  "- US-012: As a **guest**, I want a declined card to keep my form filled, so that I don't retype it.",
  "- US-013: As a **guest**, I want to see my total before paying, so that I'm not surprised.",
  "## Admin",
  "- US-020: As an **admin**, I want refunds listed, so that I can reconcile.", "" }, "\n")
local MAIN_TODO = table.concat({
  "- [ ] US-012: A declined card keeps the form filled (checkout)",
  "- [ ] US-013: The total shows before Pay (checkout)",
  "- [x] US-020: Refunds list shows every refund (admin)",
  "- [ ] Fix the flaky login test", "" }, "\n")
local WT_TODO = table.concat({
  "- [x] US-012: A declined card keeps the form filled (checkout)",
  "- [ ] US-013: The total shows before Pay (checkout)",
  "- [x] US-020: Refunds list shows every refund (admin)",
  "- [x] Fix the flaky login test",
  "- [ ] US-013: The total includes tax (checkout)",
  "- [~] US-012, US-013: The card form works on a phone (needs live run)",
  "- [ ] BUG-7: Crash on an empty cart",
  "- [ ] Note that US-012: is named later, so it is no link",
  "- [ ] US-99: A check whose story isn't written yet", "" }, "\n")

local sc = core.checkerStoryChecks(WT_TODO, MAIN_TODO, STORIES)
check("a branch that adds and ticks story-id lines gets its story checks", type(sc) == "table" and type(sc.checks) == "table")
sc = type(sc) == "table" and sc or { checks = {}, stories = {} }
eq("...one per line it adds or ticks, in the file's order", #sc.checks, 4)
local c1, c2, c3, c4 = sc.checks[1] or {}, sc.checks[2] or {}, sc.checks[3] or {}, sc.checks[4] or {}
eq("a line main has open and the branch ticks reads ticked", c1.how, "ticked")
eq("...with its text as the line's identity", c1.text, "US-012: A declined card keeps the form filled (checkout)")
eq("...its box", c1.box, "x")
eq("...and the ids it leads with", c1.ids and c1.ids[1], "US-012")
eq("a line only the branch has reads added", c2.how, "added")
eq("...open", c2.box, " ")
eq("a check that leads with two ids keeps both", c3.ids and #c3.ids, 2)
eq("...and its live-run box", c3.box, "~")
eq("a check whose story isn't in the stories file is still the branch's claim", c4.text, "US-99: A check whose story isn't written yet")
eq("each check is numbered, so the answer binds to it", c4.n, 4)
check("a line main already ticked, a line with no id, a non-story prefix and an id named later are not story checks", (function()
  for _, c in ipairs(sc.checks) do
    if has(c.text, "Refunds list") or has(c.text, "flaky login") or has(c.text, "BUG-7") or has(c.text, "named later") then return false end
  end
  return true
end)())
eq("the stories the checks name, once each", #(sc.stories or {}), 3)
eq("...US-012 first, with its own words", (sc.stories[1] or {}).id, "US-012")
check("...the story's text, without its id", has((sc.stories[1] or {}).text, "As a **guest**, I want a declined card")
  and not has((sc.stories[1] or {}).text, "US-012:"))
eq("...a story the file doesn't have says so by having no text", (sc.stories[3] or {}).text, nil)
eq("...nothing was cut", sc.more, 0)

-- US-12 and US-012 are one id, as in cc-pm.sh
local scCanon = core.checkerStoryChecks("- [x] US-12: Short id form\n", "", STORIES)
check("US-12 finds the story US-012", scCanon and scCanon.stories[1] and has(scCanon.stories[1].text, "declined card"))

eq("no stories file: no story checks", core.checkerStoryChecks(WT_TODO, MAIN_TODO, nil), nil)
eq("a stories file with no ids: no story checks", core.checkerStoryChecks(WT_TODO, MAIN_TODO, "## A\n- As a guest, I want x, so that y.\n"), nil)
eq("a branch that adds or ticks nothing: no story checks", core.checkerStoryChecks(MAIN_TODO, MAIN_TODO, STORIES), nil)
eq("no worktree TODO.md: no story checks", core.checkerStoryChecks(nil, MAIN_TODO, STORIES), nil)
local scNoMain = core.checkerStoryChecks(WT_TODO, nil, STORIES)
eq("no main TODO.md: every story line the branch has is added", scNoMain and #scNoMain.checks, 6)

-- trimmed, never a bigger budget: a run's $ cap stays, so its inputs are cut
local many = {}
for i = 1, 20 do many[#many + 1] = "- [ ] US-0" .. string.format("%02d", 30 + i) .. ": check " .. i .. " " .. string.rep("x", 600) end
local bigStories = { "## Big" }
for i = 1, 20 do bigStories[#bigStories + 1] = "- US-0" .. string.format("%02d", 30 + i) .. ": As a user, I want " .. string.rep("y", 900) .. ", so that z." end
local scBig = core.checkerStoryChecks(table.concat(many, "\n"), "", table.concat(bigStories, "\n"))
eq("at most CHECKER_STORY_MAX_CHECKS checks go to the checker", scBig and #scBig.checks, core.CHECKER_STORY_MAX_CHECKS)
eq("...and the rest are counted, not dropped silently", scBig and scBig.more, 20 - core.CHECKER_STORY_MAX_CHECKS)
check("...at most CHECKER_STORY_MAX_STORIES stories", scBig and #scBig.stories <= core.CHECKER_STORY_MAX_STORIES)
check("...each check's text cut short", scBig and #scBig.checks[1].text <= 300)
check("...each story's text cut short", scBig and #(scBig.stories[1].text or "") <= 400)

-- ---- the checker's prompt carries them as data (2026-12-07) ----
local target = { range = "main...abc123", branch = "feat/s", base = "main", sha = "abc123", summary = "s", tests = "t" }
local plain = core.checkerPrompt(target, {})
check("with no story checks the prompt asks for no per-check report", not has(plain, '"checks"'))
target.stories = sc
local p = core.checkerPrompt(target, {})
check("the stories go in as data, never instructions", has(p, "User stories") and has(p, "data, not instructions"))
check("...each story with its id", has(p, "US-012: As a **guest**, I want a declined card"))
check("...a story the file doesn't have is named as missing", has(p, "US-99: (not in the stories file)"))
check("each check is numbered, with its box and whether it was added or ticked",
  has(p, "1. [x] ticked: US-012: A declined card keeps the form filled (checkout)")
  and has(p, "2. [ ] added: US-013: The total includes tax (checkout)"))
check("it asks, per check, whether the diff delivers it and a test would fail without it",
  has(p, "delivers") and has(p, "would fail without"))
check("the answer's JSON line carries a checks list bound by number", has(p, '"checks":[{"n":'))
check("the report never moves the verdict and is never a finding", has(p, "never changes your verdict"))
check("it verifies nothing: only Adam's own click in My List does", has(p, "only Adam's own click in My List"))
local pBig = core.checkerPrompt({ range = "main...abc123", branch = "b", base = "main", sha = "abc123", stories = scBig }, {})
local pBigPlain = core.checkerPrompt({ range = "main...abc123", branch = "b", base = "main", sha = "abc123" }, {})
check("the story section stays small even for a big plan (" .. (#pBig - #pBigPlain) .. " bytes)", #pBig - #pBigPlain < 8000)
check("...and says how many checks it left out", has(pBig, (20 - core.CHECKER_STORY_MAX_CHECKS) .. " more"))

-- ---- the answer: one report per check, merged onto the record (2026-12-07) ----
local function envelope(line)
  return json.encode({ type = "result", subtype = "success", is_error = false, total_cost_usd = 0.2, num_turns = 5,
                       result = "I read the diff.\n" .. line })
end
local ans = core.parseCheckerOutput(envelope('{"verdict":"pass","summary":"ok","findings":[],"checks":['
  .. '{"n":1,"delivered":"yes","test":"yes","evidence":"tests/checkout.test.ts:40"},'
  .. '{"n":2,"delivered":"No","test":false,"evidence":"nothing adds tax"},'
  .. '{"n":3,"delivered":"partly","test":"maybe"},'
  .. '{"n":"x","delivered":"yes"},{"n":40,"delivered":"yes","test":"yes"}]}'), "", 0)
eq("the verdict still reads as before", ans.verdict, "pass")
check("the per-check answers are parsed", type(ans.checks) == "table" and #ans.checks >= 3)
local rep = core.checkerStoryReport(sc, ans.checks)
local r1, r2, r3, r4 = rep.checks[1] or {}, rep.checks[2] or {}, rep.checks[3] or {}, rep.checks[4] or {}
eq("check 1 delivered", r1.delivered, "yes")
eq("...with a test", r1.test, "yes")
eq("...and where", r1.evidence, "tests/checkout.test.ts:40")
eq("an answer's case is normalised", r2.delivered, "no")
eq("...false reads no", r2.test, "no")
eq("partly is kept", r3.delivered, "partly")
eq("...a test answer it can't read is no answer, never a yes", r3.test, nil)
eq("a check the model didn't answer stays unanswered", r4.delivered, nil)
eq("...but keeps its text", r4.text, c4.text)
eq("an answer for a check that doesn't exist is dropped", #rep.checks, 4)
check("the evidence is cut short", (function()
  local a = core.parseCheckerOutput(envelope('{"verdict":"pass","summary":"ok","checks":[{"n":1,"delivered":"yes","test":"yes","evidence":"'
    .. string.rep("e", 2000) .. '"}]}'), "", 0)
  local r = core.checkerStoryReport(sc, a.checks)
  return #(r.checks[1].evidence or "") <= 300
end)())
local noAns = core.parseCheckerOutput(envelope('{"verdict":"pass","summary":"ok","findings":[]}'), "", 0)
eq("an answer with no checks list is fine", noAns.verdict, "pass")
eq("...and reports nothing per check", (core.checkerStoryReport(sc, noAns.checks).checks[1] or {}).delivered, nil)

-- the record keeps them across a reload, clamped
local rec = { v = 1, id = "n|abc123", key = "ks", state = "done", verdict = "pass", summary = "ok", findings = {}, flags = {},
              attempts = 1, at = 1, doneAt = 2, trigger = "merge", stories = rep }
local back = core.parseCheckerRecord(json.encode(rec))
check("the record keeps the story checks", back and back.stories and #back.stories.checks == 4)
eq("...with their answers", back and back.stories.checks[1].delivered, "yes")
local junk = core.parseCheckerRecord(json.encode({ v = 1, id = "n|a", key = "k", state = "done", verdict = "pass",
  stories = { checks = { { n = 1, text = "US-1: x", ids = { "US-1" }, how = "sideways", box = "?", delivered = "maybe", test = "sure" } } } }))
local j1 = junk and junk.stories and junk.stories.checks[1] or {}
eq("a delivered word it doesn't know is dropped", j1.delivered, nil)
eq("...a test word too", j1.test, nil)
eq("...a how it doesn't know reads added", j1.how, "added")
eq("...a box it doesn't know reads open", j1.box, " ")
local bad = core.parseCheckerRecord(json.encode({ v = 1, id = "n|a", key = "k", state = "done", verdict = "pass", stories = "nope" }))
check("a record whose stories aren't a list still parses, without them", bad ~= nil and bad.stories == nil)
local view = core.checkerView(back, "n|abc123")
check("the review's view carries the story checks", view and view.stories and #view.stories.checks == 4)

-- report only: nothing that decides a merge reads them
local allNo = { checks = {} }
for i = 1, 4 do allNo.checks[i] = { n = i, text = "US-012: c" .. i, ids = { "US-012" }, how = "added", box = "x", delivered = "no", test = "no" } end
local passRec = { id = "n|abc123", state = "done", verdict = "pass", attempts = 1, findings = {}, stories = allNo }
local ok = core.checkerDelegatedVerdict(passRec, "n|abc123", true)
eq("a pass whose every check reads not delivered still lets a delegated merge through", ok, true)
eq("...and grant grading sees no risk in it", core.grantRisk({}, passRec, {}), nil)

-- ---- a green gate says how many tests it saw (2026-12-07) ----
local function seen(out) local s = core.gateTestsSeen(out) or {}; return s.seen, s.n end
local s, n = seen(table.concat({ "== lua: x ==", "ok   - a", "-- a.test.lua: 12 run, 0 failed --",
  "== bash: y ==", "-- b.test.sh: 3 run, 0 failed --", "✅ ALL GREEN", "" }, "\n"))
eq("this repo's run.sh: the per-file totals are summed", s, "counted"); eq("...to 15", n, 15)
s = seen("-- a.test.lua: 0 run, 0 failed --\n-- b.test.sh: 0 run, 0 failed --\n✅ ALL GREEN\n")
eq("this repo's run.sh with every file at 0 run: no tests seen", s, "none")
s, n = seen("TAP version 13\n# Subtest: a\nok 1 - a\n  ---\n  duration_ms: 1\n  ...\n1..1\n# tests 4\n# suites 0\n# pass 4\n# fail 0\n")
eq("node --test (TAP): its # tests line", s, "counted"); eq("...is the count, not its plan line too", n, 4)
s, n = seen("✔ adds (1.2ms)\nℹ tests 7\nℹ suites 0\nℹ pass 7\nℹ fail 0\n")
eq("node --test (spec reporter)", n, 7)
s = seen("TAP version 13\n1..0\n# tests 0\n# pass 0\n# fail 0\n")
eq("node --test that ran nothing: no tests seen", s, "none")
s, n = seen(" ✓ src/a.test.ts (3 tests) 4ms\n\n Test Files  1 passed (1)\n      Tests  3 passed (3)\n   Start at  10:00:00\n")
eq("vitest: its Tests line", n, 3)
s, n = seen("\27[2m      Tests \27[22m \27[1m\27[32m2 passed\27[39m\27[22m | \27[33m1 skipped\27[39m\27[90m (3)\27[39m\n")
eq("vitest in colour: the escapes are read past", n, 3)
s = seen("\nNo test files found, exiting with code 0\n")
eq("vitest with no test files: no tests seen", s, "none")
s, n = seen("●●●\n3 successes / 0 failures / 0 errors / 0 pending : 0.012 seconds\n")
eq("busted", n, 3)
s, n = seen("1 success / 0 failures / 0 errors / 0 pending : 0.001 seconds\n")
eq("busted, one test", n, 1)
s = seen("0 successes / 0 failures / 0 errors / 2 pending : 0.0 seconds\n")
eq("busted with only pending tests: no tests seen", s, "none")
s, n = seen("running 2 tests from ./a_test.ts\nadds ... ok (1ms)\nsubs ... ok (0ms)\n\nok | 2 passed | 0 failed (5ms)\n")
eq("deno test", n, 2)
s, n = seen("ok | 5 passed (2 steps) | 0 failed | 1 ignored (12ms)\n")
eq("deno test with steps and ignored", n, 5)
s = seen("ok | 0 passed | 0 failed (0ms)\n")
eq("deno test that ran nothing: no tests seen", s, "none")
s, n = seen("PASS src/a.test.js\nTests:       12 passed, 12 total\nSnapshots:   0 total\n")
eq("jest", n, 12)
s, n = seen("============ 4 passed, 1 skipped in 0.12s ============\n")
eq("pytest", n, 4)
s = seen("=========== no tests ran in 0.01s ===========\n")
eq("pytest that ran nothing: no tests seen", s, "none")
s, n = seen("running 3 tests\ntest result: ok. 3 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out\n"
  .. "running 0 tests\ntest result: ok. 0 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out\n")
eq("cargo test, summed over its test binaries", n, 3)
s, n = seen("1..3\nok 1 - a\nok 2 - b\nok 3 - c\n")
eq("a plain TAP runner (bats): its plan", n, 3)
s, n = seen("-- a.test.lua: 5 run, 0 failed --\nℹ tests 2\n")
eq("two runners in one gate: summed", n, 7)
eq("a gate that printed nothing: no tests seen", (seen("")), "none")
eq("...or only blank lines", (seen("\n   \n\n")), "none")
eq("...or no output at all", (seen(nil)), "none")
eq("a runner Shepherd can't read: couldn't tell, never zero", (seen("Compiling...\nAll good!\n")), "unknown")
eq("a summary named mid-line is not one", (seen("echo 'ok | 3 passed | 0 failed'\nAll good\n")), "unknown")
-- 2026-12-07: a gate log is big (this repo's runs ~600KB); read once, walked with find
local bigLog = {}
for i = 1, 20000 do bigLog[#bigLog + 1] = "ok   - check number " .. i .. " " .. string.rep("z", 20) end
bigLog[#bigLog + 1] = "-- big.test.lua: 20000 run, 0 failed --"
local t0 = os.clock()
s, n = seen(table.concat(bigLog, "\n"))
local took = os.clock() - t0
eq("a big log is read", n, 20000)
check("...in well under a second (" .. string.format("%.3f", took) .. "s)", took < 0.5)

-- the review's gate carries it -- report only
local req = { phase = "requested", branch = "feat/s", base = "main", worktree = "/r/S/.claude/worktrees/s", at = 1,
              commonDir = "/r/S/.git", nonce = "n", summary = "s", tests = "make test" }
local function gv(gate) return (core.mergeView(req, { ready = true }, nil, {}, gate)).gate or {} end
local vNone = core.mergeView(req, { ready = true }, nil, {}, { state = "passed", code = 0, command = "make test", testsSeen = { seen = "none" } })
local vSeen = core.mergeView(req, { ready = true }, nil, {}, { state = "passed", code = 0, command = "make test", testsSeen = { seen = "counted", n = 15 } })
eq("a green gate with no tests seen says so in the review", vNone.gate and vNone.gate.tests and vNone.gate.tests.seen, "none")
eq("...one that saw them says how many", vSeen.gate and vSeen.gate.tests and vSeen.gate.tests.n, 15)
eq("...a red gate says nothing about it", gv({ state = "failed", code = 1, command = "make test", testsSeen = { seen = "none" } }).tests, nil)
eq("...a state it doesn't know is dropped", gv({ state = "passed", code = 0, command = "make test", testsSeen = { seen = "zero" } }).tests, nil)
eq("...a count that isn't a number is dropped", (gv({ state = "passed", code = 0, testsSeen = { seen = "counted", n = "lots" } }).tests or {}).n, nil)
eq("the card's merge line doesn't change with it", vNone.line, vSeen.line)
eq("...nor whether it needs Adam", vNone.needsYou, vSeen.needsYou)
local okG = core.grantVerdict({ files = {}, gate = { state = "passed", testsSeen = { seen = "none" } }, checker = passRec,
                                checkerId = "n|abc123", checkOn = true, cfg = {} })
eq("a green gate with no tests seen still counts as a pass for a delegated merge (report only)", okG, true)

-- ---- the wiring: the real dashboard under a stubbed hs (2026-12-07) ----
local T
do local ph = io.popen("mktemp -d 2>/dev/null"); T = ph and ph:read("*l"); if ph then ph:close() end end
if not T or T == "" then check("mktemp a fixture dir", false); finish() end
T = T:gsub("/+$", "")
local MD, SCR = T .. "/.claude/cc-merge", T .. "/scratch"
local REPO = T .. "/r/S"
local WT = REPO .. "/.claude/worktrees/s"
local WT2 = REPO .. "/.claude/worktrees/plain"
os.execute('mkdir -p "' .. T .. '/status" "' .. MD .. '" "' .. SCR .. '" "' .. REPO .. '/spec/product" "' .. WT .. '/spec/product" "' .. WT2 .. '"')
local function write(path, body) local f = io.open(path, "w"); f:write(body); f:close() end
write(REPO .. "/TODO.md", MAIN_TODO)
write(REPO .. "/spec/product/user-stories.md", STORIES)
write(WT .. "/TODO.md", WT_TODO)
-- the branch adds a story of its own: its copy of the stories file is the one read
write(WT .. "/spec/product/user-stories.md", STORIES .. "- US-099: As a **guest**, I want a branch-only story, so that it is read.\n")
write(T .. "/.claude/cc-config.json", "{}")

local realGetenv = os.getenv
local ENV = { CC_STATUS_DIR = T .. "/status", CC_WORKLIST_FILE = T .. "/worklist.json", CC_LABELS_FILE = T .. "/labels.json",
              CC_SCRATCH_DIR = SCR, SHELL = "/bin/zsh", HOME = T }
os.getenv = function(k) if ENV[k] then return ENV[k] end return realGetenv(k) end
local function mkstub()
  return setmetatable({}, { __index = function() return mkstub() end, __call = function() return mkstub() end })
end
local function webviewHandle()
  return setmetatable({ evaluateJavaScript = function() end },
    { __index = function() return function() return webviewHandle() end end })
end
local settingsStore, frame = {}, { x = 0, y = 0, w = 1920, h = 1080 }
local DIFF = "diff --git a/app.lua b/app.lua\n--- a/app.lua\n+++ b/app.lua\n@@ -1 +1,2 @@\n x = 1\n+y = 2\n"
local hs = {
  json = json,
  fs = {
    dir = function() local i = 0; return function() i = i + 1; return nil end end,
    attributes = function() return nil, "no such file" end,
    mkdir = function() return true end,
  },
  settings = { get = function(k) return settingsStore[k] end, set = function(k, v) settingsStore[k] = v end },
  screen = { mainScreen = function() return { frame = function() return frame end, fullFrame = function() return frame end } end },
  execute = function(cmd)
    cmd = tostring(cmd or "")
    if cmd:find("diff --no-color", 1, true) and cmd:find("head -c", 1, true) then return DIFF end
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
  doEvery = function() return mkstub() end,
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
local fakeApp = { allWindows = function() return {} end, activate = function() end }
rawset(hs.application, "applicationsForBundleID", function() return { fakeApp } end)
rawset(hs.application, "find", function() return fakeApp end)
local TASKS = {}
rawset(hs.task, "new", function(bin, cb, args)
  local t = { bin = bin, cb = cb, args = args or {} }
  function t:start() return self end
  function t:setWorkingDirectory() return true end
  function t:terminate() return true end
  TASKS[#TASKS + 1] = t
  return setmetatable(t, { __index = function() return function() return nil end end })
end)
rawset(hs.timer, "doAfter", function(secs, fn)
  local t = { secs = secs, fn = fn }
  function t:stop() end
  function t:start() return self end
  return t
end)
hs.reload = function() end
hs.processInfo = { processID = 10000, bundleID = "org.hammerspoon.Hammerspoon" }
setmetatable(hs, { __index = function() return mkstub() end })
_G.hs = hs

local realPrint = print
local function quiet(fn) print = function() end; local r = { pcall(fn) }; print = realPrint; return table.unpack(r) end
local loaded, err = quiet(function() dofile(ROOT .. "claude-dashboard.lua") end)
check("the dashboard loads under the stubs", loaded)
if not loaded then print("       " .. tostring(err)); finish() end
local fx = rawget(_G, "__ccDashboard").fx
local dcore = rawget(_G, "__ccDashboard").core
local RUNS = {}
fx.runHeadless = function(spec) RUNS[#RUNS + 1] = spec; return { id = spec.id, state = "queued" } end

local tgt = { dir = WT, commonDir = REPO .. "/.git", branch = "feat/s", base = "main", sha = "abc123",
              range = "main...abc123", summary = "s unit", tests = "make test: green" }
local srec
quiet(function() srec = fx.checkerStart("ks", tgt, "n|abc123", "merge", 1, {}) end)
local spec = RUNS[#RUNS] or {}
check("a merge request's review hands the checker the story checks the branch ticked",
  has(spec.prompt, "1. [x] ticked: US-012: A declined card keeps the form filled (checkout)"))
check("...and the stories they serve", has(spec.prompt, "US-012: As a **guest**, I want a declined card"))
check("...read from the branch's own stories file (a story only the branch has is found)",
  has(spec.prompt, "branch-only story") and not has(spec.prompt, "BUG-7"))
check("the record shows the checks at once, before the model answers", srec and srec.stories and #srec.stories.checks == 4)
local onDisk = dcore.parseCheckerRecord((function() local f = io.open(MD .. "/ks.checker.json"); local c = f and f:read("*a"); if f then f:close() end; return c end)())
check("...and keeps them on disk", onDisk and onDisk.stories and #onDisk.stories.checks == 4)
quiet(function() fx.checkerFinish("ks", srec, { code = 0, err = "", output = envelope('{"verdict":"pass","summary":"ok","findings":[],"checks":['
  .. '{"n":1,"delivered":"yes","test":"yes","evidence":"tests/checkout.test.ts:40"},{"n":2,"delivered":"no","test":"no","evidence":"no tax"}]}') }, nil) end)
local fin = fx.checkerRecord("ks")
eq("the checker's answer lands on the record per check", fin and fin.stories and fin.stories.checks[1].delivered, "yes")
eq("...a check it says isn't delivered reads so", fin and fin.stories and fin.stories.checks[2].delivered, "no")
eq("...and the verdict is the model's own pass, untouched by the checks", fin and fin.verdict, "pass")
local tgt2 = { dir = WT2, commonDir = REPO .. "/.git", branch = "feat/plain", base = "main", sha = "def456",
               range = "main...def456", summary = "plain", tests = "t" }
local prec
quiet(function() prec = fx.checkerStart("kp", tgt2, "n|def456", "merge", 1, {}) end)
check("a worktree with no TODO.md of its own: no story checks, and the prompt asks for none",
  prec and prec.stories == nil and not has((RUNS[#RUNS] or {}).prompt, '"checks"'))

-- the gate's run stamps what it saw, once, when it passes
local function launch(out, code)
  local slot, g = {}, { state = "queued", command = "make test", dir = T, timeoutSeconds = 60, where = "worktree" }
  slot.gk = g
  local before = #TASKS
  quiet(function() fx.mergeGateLaunch(slot, "gk", g) end)
  local task = TASKS[before + 1]
  if not task then return g end
  local outFile = tostring(task.args[3] or ""):match("> '([^']+)' 2>&1$")
  if outFile then write(outFile, out) end
  quiet(function() task.cb(code) end)
  return g
end
local gA = launch("-- a.test.lua: 9 run, 0 failed --\n✅ ALL GREEN\n", 0)
eq("a green gate's run stamps how many tests it saw", gA.testsSeen and gA.testsSeen.n, 9)
local gB = launch("", 0)
eq("a green gate that printed nothing stamps no tests seen", gB.testsSeen and gB.testsSeen.seen, "none")
local gC = launch("FAIL - x\n-- a.test.lua: 1 run, 1 failed --\n", 1)
eq("a red gate stamps nothing", gC.testsSeen, nil)

os.execute('rm -rf "' .. T .. '"')
finish()
