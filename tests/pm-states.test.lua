-- pm-states.test.lua : a story that waits, is dropped or is parked, Lua side (mining round 5).
-- cc-pm.sh reads a story's _(after ...)_, _(dropped ...)_ and _(parked ...)_ notes; the panel only
-- passes its answer on. core.parsePlanStatus clamps the new fields before they reach the webview,
-- and core.planBadge (the card chip) leaves dropped and parked stories out of its count.
--
-- Usage: lua tests/pm-states.test.lua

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
local function finish() print("-- pm-states.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end
local function J(t) return core.json.encode(t) end
local function join(t) return type(t) == "table" and table.concat(t, ",") or tostring(t) end

-- ---- story states through core.parsePlanStatus (2026-12-07) ----
do
  local p = core.parsePlanStatus(J({ v = 1, root = "/r/shop", plan = "ok", mylist = "ok",
    stories = {
      { id = "US-001", area = "A", text = "t", stage = "planned", state = "waiting", after = { "US-002", "US-999" },
        waitingOn = { "US-002", "US-999" }, afterUnknown = { "US-999" }, stateNote = "", rows = {} },
      { id = "US-002", area = "A", text = "t", stage = "scoped", state = "dropped", after = {},
        waitingOn = {}, afterUnknown = {}, stateNote = "nobody asked <b>", stateDate = "2026-12-07", rows = {} },
      { id = "US-003", area = "A", text = "t", stage = "scoped", state = "parked", stateNote = "when X ships",
        stateDate = "next week", rows = {} },
      { id = "US-004", area = "A", text = "t", stage = "scoped", state = "<img src=x>",
        after = { "US-1", "not an id", 7, 'US-2"><b>' }, waitingOn = { "x y" }, stateNote = 42, rows = {} },
      { id = "US-005", area = "A", text = "t", stage = "scoped", stateNote = string.rep("é", 400), state = "dropped", rows = {} },
    },
    counts = { stories = 2, waiting = 1, parked = 1, dropped = 2 },
    afterUnknown = { { id = "US-999", story = "US-001" }, { id = "<b>", story = "US-001" }, "junk" } }))
  check("an answer with story states parses", type(p) == "table")
  p = p or { stories = {}, counts = {} }
  local s = p.stories
  eq("a waiting story keeps its state", s[1] and s[1].state, "waiting")
  eq("...the ids it waits after", join(s[1] and s[1].after), "US-002,US-999")
  eq("...the ones it still waits on", join(s[1] and s[1].waitingOn), "US-002,US-999")
  eq("...and the one no story declares", join(s[1] and s[1].afterUnknown), "US-999")
  eq("a dropped story keeps its state", s[2] and s[2].state, "dropped")
  eq("...its why as text (the panel escapes it)", s[2] and s[2].stateNote, "nobody asked <b>")
  eq("...and its date", s[2] and s[2].stateDate, "2026-12-07")
  eq("a parked story keeps its state and its when", tostring(s[3] and s[3].state) .. "/" .. tostring(s[3] and s[3].stateNote), "parked/when X ships")
  eq("...a date that isn't one is dropped", s[3] and s[3].stateDate, nil)
  eq("a state the panel has no word for reads active", s[4] and s[4].state, "active")
  eq("...only real ids survive in after", join(s[4] and s[4].after), "US-1")
  eq("...and in waitingOn", join(s[4] and s[4].waitingOn), "")
  eq("...a note that isn't text reads empty", s[4] and s[4].stateNote, "")
  check("a long note is cut to 500 bytes, on a character boundary",
        s[5] and #s[5].stateNote <= 500 and #s[5].stateNote >= 490 and utf8.len(s[5].stateNote) ~= nil)
  eq("the new counts come through", tostring(p.counts.waiting) .. "/" .. tostring(p.counts.parked) .. "/" .. tostring(p.counts.dropped), "1/1/2")
  eq("an answer without them reads 0", core.parsePlanStatus(J({ v = 1, plan = "ok", stories = {} })).counts.waiting, 0)
  eq("an id waited on that no story declares is listed, real ids only", #p.afterUnknown, 1)
  eq("...with the story waiting on it", p.afterUnknown[1] and (p.afterUnknown[1].story .. ">" .. p.afterUnknown[1].id), "US-001>US-999")
  local old = core.parsePlanStatus(J({ v = 1, plan = "ok", stories = { { id = "US-001", stage = "scoped", rows = {} } } }))
  eq("an answer from before story states: the story reads active", old.stories[1].state, "active")
  eq("...waiting on nothing", #old.stories[1].waitingOn, 0)
end

-- ---- the card chip leaves dropped and parked stories out (2026-12-07) ----
do
  local NOW, DAY = 1790691200, 86400
  local function story(id, stage, state, last)
    return { id = id, stage = stage, state = state or "active", last = last, rows = {} }
  end
  local plan = { plan = "ok", orphans = {}, stories = {
    story("US-001", "verified"),
    story("US-002", "progress", "waiting", NOW - 10 * DAY),
    story("US-003", "progress", "active", NOW - 10 * DAY),
    story("US-004", "progress", "parked", NOW - 10 * DAY),
    story("US-005", "verified", "dropped"),
    story("US-006", "scoped", "dropped"),
  } }
  local b = core.planBadge(plan, NOW, 7)
  eq("dropped and parked stories leave the chip's count; a waiting one stays", b and b.label, "📐 1/3 ✔ · 1 stalled")
  check("...the tip says how many wait", b and b.tip:find("1 waiting", 1, true) ~= nil)
  check("...and how many are parked", b and b.tip:find("1 parked", 1, true) ~= nil)
  check("...and never names the dropped ones", b and b.tip:find("dropped", 1, true) == nil)
  check("...nor a waiting or parked story as stalled", b and b.tip:find("US-002", 1, true) == nil and b.tip:find("US-004", 1, true) == nil)
  eq("a plan whose every tracked story is dropped or parked: no chip",
     core.planBadge({ plan = "ok", stories = { story("US-001", "scoped", "dropped"), story("US-002", "planned", "parked") } }, NOW, 7), nil)
end

-- ---- the Plan tab draws them (source pins, 2026-12-07) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local function has(s) return src:find(s, 1, true) ~= nil end
  check("an area's roll-up counts only what planCounted counts (no dropped, parked or baseline story)",
        has("if(planCounted(gp)){ tot++;"))
  check("a dropped or parked story's row is dimmed like a baseline one",
        has('ps && (ps.stage === "baseline" || ps.state === "dropped" || ps.state === "parked")'))
  check("its note is escaped where it is drawn", has("'<span class=\"pl-snote\">' + esc(sNote) + '</span>'"))
  check("a journey names a dropped or parked story it crosses by its state",
        has('if(fp && (fp.state === "dropped" || fp.state === "parked")){ return esc(id) + " " + esc(PLAN_STATE'))
end

finish()
