-- guard-flags.test.lua : the red-flag scan catches a LOOSENED test, and the open-items Stop guard's
-- core side (2026-12-07, mining round 5). Pure core logic plus source pins on the panel's wiring.
--
-- Adam's rule is "never delete, skip, or loosen a test to get green". core.diffRedFlags (the merge
-- checker's scan, read without a model) caught a deleted test and a new skip/only, but not a test
-- that still runs and proves less: a lint or type check switched off, CI told to skip or to carry
-- on past a failure, a timeout raised or a threshold loosened, a catch that throws the error away,
-- a snapshot rewritten without its test. Five new kinds: suppress, ciBypass, loosened, swallowed,
-- snapshot. Advisory as before: they feed the checker's prompt and the fakeDone Stop guard's one
-- send-back, never a gate.
--
-- tests/fixtures/red-flag-lines.tsv is the one table both scanners answer to (the fakeDone guard's
-- awk port, cc_diff_red_flags, reads it in tests/guard-flags.test.sh), so the two can't drift.
--
-- Usage: lua tests/guard-flags.test.lua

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
local function finish() print("-- guard-flags.test.lua: " .. run .. " run, " .. failed .. " failed --"); os.exit(failed == 0 and 0 or 1) end
local function readFile(p)
  local fh = io.open(p, "rb")
  if not fh then return nil end
  local s = fh:read("a"); fh:close()
  return s
end

-- The kinds both scanners report (the checker's markers and testChanged are its own).
local BOTH = { testDeleted = true, skipOnly = true, stub = true, swallowed = true, snapshot = true,
               loosened = true, ciBypass = true, suppress = true }
local function kinds(diff)
  local t = {}
  for _, f in ipairs(core.diffRedFlags(diff).flags) do
    if BOTH[f.kind] then t[#t + 1] = f.kind end
  end
  return #t > 0 and table.concat(t, ",") or "-"
end
local function split(s)
  local out = {}
  if s == "" then return out end
  s = s:gsub("\\n", "\n")
  local i = 1
  while true do
    local j = s:find("\n", i, true)
    out[#out + 1] = s:sub(i, j and (j - 1) or #s)
    if not j then break end
    i = j + 1
  end
  return out
end
-- The one-file diff a table row stands for: its removed lines, then its added lines.
local function rowDiff(path, removed, added)
  local r, a = split(removed), split(added)
  local d = { "diff --git a/" .. path .. " b/" .. path, "--- a/" .. path, "+++ b/" .. path,
              "@@ -1," .. #r .. " +1," .. #a .. " @@" }
  for _, l in ipairs(r) do d[#d + 1] = "-" .. l end
  for _, l in ipairs(a) do d[#d + 1] = "+" .. l end
  return table.concat(d, "\n") .. "\n"
end

-- ---- the shared table: one changed file a row (2026-12-07) ----
do
  local tsv = readFile(HERE .. "fixtures/red-flag-lines.tsv")
  check("tests/fixtures/red-flag-lines.tsv is there", tsv ~= nil)
  local n, seen = 0, {}
  for line in (tsv or ""):gmatch("([^\n]*)\n") do
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local cols, from = {}, 1
      while true do
        local t = line:find("\t", from, true)
        cols[#cols + 1] = line:sub(from, t and (t - 1) or #line)
        if not t then break end
        from = t + 1
      end
      local want, path, removed, added = cols[1], cols[2], cols[3] or "", cols[4] or ""
      check("red-flag-lines.tsv: a well-formed row: " .. line, #cols >= 3 and #cols <= 4 and want ~= "" and path ~= "")
      if #cols >= 3 then
        n = n + 1
        for k in want:gmatch("[^,]+") do seen[k] = true end
        eq("red-flag-lines.tsv: " .. path .. "  -[" .. removed .. "] +[" .. added .. "]", kinds(rowDiff(path, removed, added)), want)
      end
    end
  end
  check("the table holds a real number of cases", n >= 60)
  for _, k in ipairs({ "suppress", "ciBypass", "loosened", "swallowed", "snapshot" }) do
    check("the table has a case for every new kind: " .. k, seen[k] == true)
  end
end

-- ---- a snapshot is judged against the whole diff: its own test changed beside it, or not ----
do
  local diff = readFile(HERE .. "fixtures/red-flags/snapshots.diff")
  check("tests/fixtures/red-flags/snapshots.diff is there", diff ~= nil)
  local got = {}
  for _, f in ipairs(core.diffRedFlags(diff or "").flags) do
    if f.kind == "snapshot" or f.kind == "testDeleted" then got[#got + 1] = f.kind .. " " .. f.file .. " " .. tostring(f.count) end
  end
  table.sort(got)
  eq("snapshot: rewritten with no change to its test, or deleted, flags; one whose test changed too, a new one and a syrupy .ambr beside its test_*.py don't",
     table.concat(got, " | "),
     "snapshot tests/__snapshots__/cart.test.js.snap 2 | snapshot ui/__snapshots__/old.test.js.snap 2 | testDeleted ui/__snapshots__/old.test.js.snap 2")
end

-- ---- what each new flag says, in the review and the Stop guard ----
do
  local function f(kind, file, count, sample) return { kind = kind, file = file, count = count, samples = { sample } } end
  eq("redFlagLine: a suppression", core.redFlagLine(f("suppress", "src/app.ts", 1, "// @ts-ignore")),
     "lint/type check switched off in src/app.ts: // @ts-ignore")
  eq("redFlagLine: a CI bypass", core.redFlagLine(f("ciBypass", ".github/workflows/ci.yml", 1, "continue-on-error: true")),
     "CI bypass in .github/workflows/ci.yml: continue-on-error: true")
  eq("redFlagLine: a raised timeout, old -> new", core.redFlagLine(f("loosened", "tests/a.test.js", 1, "jest.setTimeout(5000); -> jest.setTimeout(30000);")),
     "timeout raised or threshold loosened in tests/a.test.js: jest.setTimeout(5000); -> jest.setTimeout(30000);")
  eq("redFlagLine: a swallowed error", core.redFlagLine(f("swallowed", "tests/a.test.js", 1, "} catch (e) {}")),
     "error swallowed in test tests/a.test.js: } catch (e) {}")
  eq("redFlagLine: a snapshot without its test", core.redFlagLine({ kind = "snapshot", file = "tests/__snapshots__/a.test.js.snap", count = 2, samples = {} }),
     "snapshot changed without its test: tests/__snapshots__/a.test.js.snap (2 line(s))")
  -- the loosened sample is the pair, so the review shows what the number was
  local loose
  for _, fl in ipairs(core.diffRedFlags(rowDiff("tests/a.test.js", "  jest.setTimeout(5000);", "  jest.setTimeout(30000);")).flags) do
    if fl.kind == "loosened" then loose = fl end
  end
  eq("loosened: the sample is the removed line, an arrow, then the added one (each trimmed)",
     loose and loose.samples[1], "jest.setTimeout(5000); -> jest.setTimeout(30000);")
end

-- ---- order: what weakens a test first, stubs last ----
do
  local d = rowDiff("tests/a.test.js", "jest.setTimeout(5000);", "jest.setTimeout(30000);")
    .. rowDiff("src/b.ts", "", "// TODO: later // eslint-disable-line")
    .. rowDiff("tests/c.test.js", "", "it.only('x', fn); } catch (e) {}")
    .. rowDiff("scripts/r.sh", "", "git push --no-verify")
  local ks = {}
  for _, fl in ipairs(core.diffRedFlags(d).flags) do ks[#ks + 1] = fl.kind end
  eq("flags come most severe first: a changed test, skip/only, swallowed, loosened, CI bypass, suppression, stub",
     table.concat(ks, ","), "testChanged,skipOnly,swallowed,loosened,ciBypass,suppress,stub")
end

-- ---- the checker's prompt names what the scan looks for ----
do
  local p = core.checkerPrompt({ dir = "/r/x", from = "abc123", branch = "feat/x", base = "main" }, {})
  check("checkerPrompt: with no flags it says the scan also looked for loosened tests",
        p:find("lint/type suppressions", 1, true) ~= nil and p:find("raised timeouts", 1, true) ~= nil
        and p:find("swallowed errors", 1, true) ~= nil and p:find("snapshots", 1, true) ~= nil
        and p:find("CI bypasses", 1, true) ~= nil)
end

-- ---- the open-items Stop guard's switch (2026-12-07) ----
do
  local keeps = {}
  for _, k in ipairs(core.SETTINGS_KEEP_SUBKEYS.stopGuards or {}) do keeps[k] = true end
  check("open items: stopGuards.openItems is in SETTINGS_KEEP_SUBKEYS beside the other guards'",
        keeps.openItems == true and keeps.question == true and keeps.fakeDone == true and keeps.unfinished == true)
  local cfg = core.overlayConfig({ stopGuards = { question = true, openItems = true } }, { stopGuards = { question = false } })
  eq("open items: a Save that doesn't send the switch keeps it", cfg.stopGuards.openItems, true)
  local feat, fake
  for _, f in ipairs(core.FEATURES) do
    if f.key == "openitems" then feat = f end
    if f.key == "fakedone" then fake = f end
  end
  check("open items: FEATURES lists it, flagged new", feat ~= nil and feat.new == true)
  check("open items: ...naming the switch and that it is off by default",
        feat ~= nil and tostring(feat.what):find("stopGuards.openItems", 1, true) ~= nil
        and tostring(feat.what):find("off by default", 1, true) ~= nil)
  check("fake-completion check: its FEATURES entry now names a loosened test too",
        fake ~= nil and tostring(fake.what):find("timeout", 1, true) ~= nil and tostring(fake.what):find("suppress", 1, true) ~= nil)
end

-- ---- the defaults: off unless Adam turns it on ----
do
  local defaults = core.json.decode(readFile(ROOT .. "defaults/cc-config.json") or "{}") or {}
  check("defaults/cc-config.json doesn't turn openItems on", not (defaults.stopGuards and defaults.stopGuards.openItems == true))
  local example = core.json.decode(readFile(ROOT .. "cc-config.example.json") or "{}") or {}
  eq("cc-config.example.json lists it, off", example.stopGuards and example.stopGuards.openItems, false)
end

-- ---- Settings: every Stop guard has its own switch now (source pins) ----
do
  local src = readFile(ROOT .. "claude-dashboard.lua") or ""
  for _, g in ipairs({ { "question", "s-sg-question" }, { "fakeDone", "s-sg-fakedone" }, { "openItems", "s-sg-openitems" },
                       { "unfinished", "s-sg-unfinished" } }) do
    check("Settings: a checkbox for stopGuards." .. g[1], src:find('<input type="checkbox" id="' .. g[2] .. '">', 1, true) ~= nil)
    check("Settings: ...filled from the config, off when it says nothing (cc-lib.sh's default)",
          src:find('ck("' .. g[2] .. '", cv(cfg,"stopGuards.' .. g[1] .. '",false));', 1, true) ~= nil)
    check("Settings: ...and saved", src:find(g[1] .. ': ck("' .. g[2] .. '")', 1, true) ~= nil)
  end
end

finish()
