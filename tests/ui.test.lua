-- ui.test.lua : standalone unit tests for the panel-UX logic added to cc-core
-- (window geometry, ephemeral relabels, close routing, image data-URLs). Run
-- with plain `lua`. No Hammerspoon, no side effects: JSON via the vendored
-- parser, effects via the recorder. Exits nonzero if any check fails.

local HERE = debug.getinfo(1, "S").source:sub(2):match("(.*/)") or "./"
local ROOT = HERE .. "../"

local core = dofile(ROOT .. "cc-core.lua")
core.json = dofile(HERE .. "support/json.lua")
local newRecorder = dofile(HERE .. "support/fx_recorder.lua")

local run, failed = 0, 0
local function check(name, cond)
  run = run + 1
  if cond then
    print("ok   - " .. name)
  else
    failed = failed + 1
    print("FAIL - " .. name)
  end
end
local function eq(name, got, want)
  check(name .. "  (got=" .. tostring(got) .. " want=" .. tostring(want) .. ")", got == want)
end

-- ---- resolvePanelRect: restore a sane saved frame, else the default --------
do
  local screen   = { x = 0, y = 0, w = 1920, h = 1080 }
  local defaults = { w = 580, h = 320 }
  local function defaultRect()
    return { x = screen.x + screen.w - defaults.w - 20, y = screen.y + 40, w = defaults.w, h = defaults.h }
  end

  -- nil saved -> default top-right rect
  local d = core.resolvePanelRect(nil, screen, defaults)
  eq("rect: nil saved -> default x", d.x, defaultRect().x)
  eq("rect: nil saved -> default y", d.y, defaultRect().y)
  eq("rect: nil saved -> default w", d.w, defaults.w)
  eq("rect: nil saved -> default h", d.h, defaults.h)

  -- a valid, on-screen saved frame is returned as-is
  local saved = { x = 100, y = 100, w = 700, h = 500 }
  local g = core.resolvePanelRect(saved, screen, defaults)
  eq("rect: valid saved -> kept w", g.w, 700)
  eq("rect: valid saved -> kept h", g.h, 500)
  eq("rect: valid saved -> kept x", g.x, 100)

  -- garbage / missing fields -> default
  eq("rect: non-table saved -> default w", core.resolvePanelRect("nope", screen, defaults).w, defaults.w)
  eq("rect: partial saved -> default w", core.resolvePanelRect({ x = 1, y = 2 }, screen, defaults).w, defaults.w)
  eq("rect: zero-size saved -> default h", core.resolvePanelRect({ x = 0, y = 0, w = 0, h = 0 }, screen, defaults).h, defaults.h)

  -- fully off-screen saved -> default (window would be unreachable)
  eq("rect: off-screen saved -> default w",
     core.resolvePanelRect({ x = 5000, y = 5000, w = 600, h = 400 }, screen, defaults).w, defaults.w)
end

-- ---- applyLabels: display override only, never the real name ---------------
do
  local list = { { key = "a", name = "alpha" }, { key = "b", name = "bravo" } }
  core.applyLabels(list, { a = "Renamed A" })
  eq("labels: sets display label", list[1].label, "Renamed A")
  eq("labels: leaves real name untouched", list[1].name, "alpha")
  eq("labels: unlabeled item has no label", list[2].label, nil)
  eq("labels: unlabeled item keeps name", list[2].name, "bravo")
  -- nil labels table is a no-op
  core.applyLabels(list, nil)
  eq("labels: nil table is a no-op", list[1].label, nil)
end

-- ---- applyLabelsByCwd: persistent display override keyed by project path ----
do
  local list = {
    { key = "s1", name = "frontend", cwd = "/Users/a/proj" },
    { key = "s2", name = "rune",     cwd = "/Users/a/rune" },
  }
  core.applyLabelsByCwd(list, { ["/Users/a/proj"] = "Web UI" })
  eq("labels-cwd: sets display label by cwd", list[1].label, "Web UI")
  eq("labels-cwd: real name untouched", list[1].name, "frontend")
  eq("labels-cwd: unmatched cwd has no label", list[2].label, nil)

  -- a brand-new session (different key) in the SAME folder inherits the label
  local fresh = { { key = "s3", name = "frontend", cwd = "/Users/a/proj" } }
  core.applyLabelsByCwd(fresh, { ["/Users/a/proj"] = "Web UI" })
  eq("labels-cwd: new session same cwd inherits", fresh[1].label, "Web UI")

  -- nil map and a missing cwd are both no-ops (no crash, AND no label applied)
  local safe = { { key = "x", name = "n" } }
  core.applyLabelsByCwd(safe, nil)
  eq("labels-cwd: nil map / missing cwd is a safe no-op (no label added)", safe[1].label, nil)
end

-- ---- projectKey: stable label key from transcript_path (immune to cwd drift) -
do
  local tp = "/Users/a/.claude/projects/-Users-a-proj/sess-1.jsonl"
  eq("projectKey: from transcript_path",
     core.projectKey({ transcript_path = tp, cwd = "/Users/a/proj/sub" }), "-Users-a-proj")
  eq("projectKey: falls back to cwd when no transcript",
     core.projectKey({ cwd = "/Users/a/proj" }), "/Users/a/proj")

  -- the label must stick to projectKey even after cwd drifts to a subfolder, AND
  -- win over a stale cwd-keyed entry for that drifted cwd.
  local list = { { key = "s1", name = "sub", cwd = "/Users/a/proj/sub", projectKey = "-Users-a-proj" } }
  core.applyLabelsByCwd(list, { ["-Users-a-proj"] = "Web UI", ["/Users/a/proj/sub"] = "Stale" })
  eq("labels-key: projectKey beats drifted cwd", list[1].label, "Web UI")

  -- R2-B: a session WITH a projectKey never falls back to a cwd-keyed entry, even when
  -- its projectKey is unlabeled -- otherwise a drifted cwd could grab a stale entry (the
  -- cd-drift immunity this keying exists for, cf. the "beats drifted cwd" case above).
  local pk = { { key = "s2", name = "proj", cwd = "/Users/a/proj", projectKey = "-Users-a-proj" } }
  core.applyLabelsByCwd(pk, { ["/Users/a/proj"] = "Legacy" })
  eq("labels-key: projectKey'd-but-unlabeled session ignores cwd entry", pk[1].label, nil)
  -- the legacy cwd fallback still resolves for a session that has NO projectKey at all
  local keyless = { { key = "s3", name = "proj", cwd = "/Users/a/proj" } }
  core.applyLabelsByCwd(keyless, { ["/Users/a/proj"] = "Legacy" })
  eq("labels-key: legacy cwd fallback resolves when there's no projectKey", keyless[1].label, "Legacy")
end

-- ---- repoFromRemote: git remote URL -> owner/repo (mirrors /improve sed) -----
do
  eq("repo: ssh form", core.repoFromRemote("git@github.com:adam/claude-instance-manager.git"),
     "adam/claude-instance-manager")
  eq("repo: https form", core.repoFromRemote("https://github.com/adam/claude-instance-manager.git"),
     "adam/claude-instance-manager")
  eq("repo: no .git suffix", core.repoFromRemote("git@gitlab.com:org/sub/proj"), "org/sub/proj")
  eq("repo: trailing newline trimmed", core.repoFromRemote("git@github.com:a/b.git\n"), "a/b")
  eq("repo: empty -> empty", core.repoFromRemote(nil), "")
end

-- ---- improvePrompt: review-first prompt embeds each card, never wholesale ----
do
  local p = core.improvePrompt({ { text = "[Simplicity] extract helper X" },
                                 { text = "[Perf] memoize Y" } })
  check("improve: counts cards", p:find("2 reflected improvement", 1, true) ~= nil)
  check("improve: review framing", p:find("give suggestions where applicable", 1, true) ~= nil)
  check("improve: not wholesale", p:find("Do NOT apply them wholesale", 1, true) ~= nil)
  check("improve: includes card 1", p:find("extract helper X", 1, true) ~= nil)
  check("improve: includes card 2", p:find("memoize Y", 1, true) ~= nil)
  check("improve: numbered list", p:find("1. [Simplicity]", 1, true) ~= nil)
  -- accepts plain-string cards too, and an empty list is safe
  check("improve: plain string card", core.improvePrompt({ "raw tip" }):find("raw tip", 1, true) ~= nil)
  check("improve: empty list safe", core.improvePrompt({}):find("0 reflected", 1, true) ~= nil)
end

-- ---- setLabel: immutable set / clear-on-blank / clear-on-equals-name --------
do
  local m = core.setLabel({}, "/p", "Nice Name", "p")
  eq("setLabel: sets value", m["/p"], "Nice Name")

  -- input table is never mutated
  local src = {}
  core.setLabel(src, "/p", "x", "p")
  eq("setLabel: input untouched", next(src), nil)

  eq("setLabel: trims whitespace", core.setLabel({}, "/p", "  Spaced  ", "p")["/p"], "Spaced")
  eq("setLabel: blank clears", core.setLabel({ ["/p"] = "x" }, "/p", "  ", "p")["/p"], nil)
  eq("setLabel: equals folder name clears", core.setLabel({ ["/p"] = "x" }, "/p", "p", "p")["/p"], nil)
  eq("setLabel: nil cwd is a no-op (returns copy)", core.setLabel({ ["/p"] = "x" }, nil, "y", "z")["/p"], "x")
end

-- ---- handleAction: nudge pastes (newline-safe), close stops + removes -------
do
  local normal = { key = "n1", name = "proj-n" }

  local r = newRecorder()
  core.handleAction(r.fx, normal, "nudge", "line one\nline two")
  eq("nudge: routes to pasteIntoWindow", r.last().op, "pasteIntoWindow")
  eq("nudge: targets the window name", r.last().a, "proj-n")
  eq("nudge: passes the multi-line text", r.last().b.text, "line one\nline two")

  r = newRecorder()
  core.handleAction(r.fx, normal, "nudge", "")
  eq("nudge: empty text is a no-op", r.count(), 0)

  r = newRecorder()
  core.handleAction(r.fx, normal, "close")
  eq("close: first effect closes the window", r.calls[1].op, "closeWindow")
  eq("close: closeWindow targets the name", r.calls[1].a, "proj-n")
  eq("close: then removes the status tile", r.calls[2].op, "removeStatus")
  eq("close: removeStatus targets the key", r.calls[2].a, "n1")
  eq("close: exactly two effects", r.count(), 2)
end

-- ---- parseDataUrl: pull mime/ext/base64 out of a clipboard image -----------
do
  local png = core.parseDataUrl("data:image/png;base64,iVBORw0KGgo=")
  eq("dataurl: png mime", png.mime, "image/png")
  eq("dataurl: png ext", png.ext, "png")
  eq("dataurl: png payload", png.b64, "iVBORw0KGgo=")

  local jpg = core.parseDataUrl("data:image/jpeg;base64,/9j/4AAQ=")
  eq("dataurl: jpeg ext normalized to jpg", jpg.ext, "jpg")

  eq("dataurl: non-image rejected", core.parseDataUrl("data:text/plain;base64,aGk="), nil)
  eq("dataurl: garbage rejected", core.parseDataUrl("not a data url"), nil)
  eq("dataurl: nil rejected", core.parseDataUrl(nil), nil)

  -- tolerate intermediate params (charset) between mime and ;base64,
  local svg = core.parseDataUrl("data:image/svg+xml;charset=utf-8;base64,PHN2Zz4=")
  eq("dataurl: svg+params mime", svg and svg.mime, "image/svg+xml")
  eq("dataurl: svg ext normalized to svg", svg and svg.ext, "svg")
  eq("dataurl: svg payload", svg and svg.b64, "PHN2Zz4=")
end

-- ---- tempImagePath: deterministic, key/ext-derived path --------------------
do
  eq("temppath: builds under dir with key + ext",
     core.tempImagePath("/tmp", "sess-1", "png"), "/tmp/cc-paste-sess-1.png")
  -- a key with path separators is sanitized so it can't escape the dir
  eq("temppath: sanitizes slashes in key",
     core.tempImagePath("/tmp", "a/b", "jpg"), "/tmp/cc-paste-a_b.jpg")
end

-- ---- staleDuplicateKeys: prune /clear ghosts, keep live + lone tiles -------
do
  -- old sms-bot went stale after /clear; a fresh sms-bot in the SAME kitty window
  -- (same projectKey AND same terminal identity -- /clear reuses the window) is
  -- live -> prune the old. The shared terminal is the death evidence; staleness
  -- alone isn't (every alive session dims ~90s after its turn).
  local sock = "unix:/tmp/cc-kitty-100"
  local list = {
    { key = "old", name = "sms-bot", projectKey = "p-sms",    stale = true,
      kitty_listen_on = sock, kitty_window_id = "7" },
    { key = "new", name = "sms-bot", projectKey = "p-sms",    stale = false,
      kitty_listen_on = sock, kitty_window_id = "7" },
    { key = "solo", name = "rune",   projectKey = "p-rune",   stale = true,
      kitty_listen_on = sock, kitty_window_id = "3" },   -- no live twin -> keep
    { key = "live", name = "canary", projectKey = "p-canary", stale = false },
  }
  local ghosts = core.staleDuplicateKeys(list)
  eq("ghost: exactly one pruned", #ghosts, 1)
  eq("ghost: prunes the stale duplicate", ghosts[1], "old")

  -- two live tiles for the same project (legit parallel sessions) -> prune none
  local twoLive = {
    { key = "a", name = "sms-bot", projectKey = "p-sms", stale = false,
      kitty_listen_on = sock, kitty_window_id = "1" },
    { key = "b", name = "sms-bot", projectKey = "p-sms", stale = false,
      kitty_listen_on = sock, kitty_window_id = "2" },
  }
  eq("ghost: two live same project -> none pruned", #core.staleDuplicateKeys(twoLive), 0)

  -- parallel sessions in one folder occupy DISTINCT windows: the resting twin
  -- (stale `done`, but ALIVE and holding its result) must survive while the
  -- other is driven -- pruning it would delete a live session's tile.
  local parallel = {
    { key = "resting", name = "sms-bot", projectKey = "p-sms", status = "done",
      stale = true,  kitty_listen_on = sock, kitty_window_id = "1" },
    { key = "driving", name = "sms-bot", projectKey = "p-sms", status = "working",
      stale = false, kitty_listen_on = sock, kitty_window_id = "2" },
  }
  eq("ghost: alive-but-quiet twin in another window -> NOT pruned",
     #core.staleDuplicateKeys(parallel), 0)

  -- no window identity at all (no kitty handles AND no host_window) -> no death
  -- evidence, never prune here; the 24h shouldPrune backstop owns that cleanup.
  local noId = {
    { key = "p", name = "api", projectKey = "p-api", stale = true },
    { key = "q", name = "api", projectKey = "p-api", stale = false },
  }
  eq("ghost: no window identity -> NOT pruned", #core.staleDuplicateKeys(noId), 0)

  -- VS Code/Cursor have no kitty handles: the host_window pid (the claude process's
  -- parent) is the per-window id. A /clear leaves the retired tile under the SAME editor
  -- window -> old (ghost) + new share host_window -> prune the stale one. THIS is the
  -- bug that left a duplicate ChargebackSentinel tile lingering up to 24h. These tiles
  -- carry no session_pid (status files from before it was recorded), so host_window
  -- alone decides for them.
  -- (2026-09-10, requirement change: the BOUNDARY that stood here -- "never pin the claude
  -- pid, a /clear spawns a new process", accepting that a resting tab in a shared window
  -- gets pruned -- rested on a premise c16cd0c disproved: /clear keeps the pid. Tabs in
  -- one window share host_window but never session_pid; see the tabs block below.)
  local vsGhost = {
    { key = "vold", name = "cbs", projectKey = "p-cbs", stale = true,  host_window = "1301" },
    { key = "vnew", name = "cbs", projectKey = "p-cbs", stale = false, host_window = "1301" },
  }
  eq("ghost: VS Code /clear ghost (same host_window) -> prune the stale one",
     core.staleDuplicateKeys(vsGhost)[1], "vold")
  eq("ghost: VS Code prunes exactly one", #core.staleDuplicateKeys(vsGhost), 1)

  -- both twins stale (e.g. two /clears in quick succession, neither alive yet) -> no
  -- live tile to serve as death evidence -> prune NOTHING here; the 24h shouldPrune
  -- backstop owns that cleanup. Guards against a refactor that prunes any stale
  -- duplicate sharing a termId regardless of whether the twin is actually live.
  local staleBothDead = {
    { key = "d1", name = "cbs", projectKey = "p-cbs", stale = true, host_window = "1301" },
    { key = "d2", name = "cbs", projectKey = "p-cbs", stale = true, host_window = "1301" },
  }
  eq("ghost: both stale (no live twin) -> none pruned", #core.staleDuplicateKeys(staleBothDead), 0)

  -- a HALF-present host id (only one side has it) is NO identity -- same safe-side rule
  -- as the kitty half-identity. The side without host_window has a nil termId, so
  -- neither orientation can match. (Realistic: a fresh /clear session's first event can
  -- land BEFORE host_window is captured, so transient one-sided ids do occur.)
  local vsHalfA = {
    { key = "ha", name = "cbs", projectKey = "p-cbs", stale = true,  host_window = "1301" },
    { key = "hb", name = "cbs", projectKey = "p-cbs", stale = false },
  }
  eq("ghost: stale has host_window, live lacks it -> NOT pruned", #core.staleDuplicateKeys(vsHalfA), 0)
  local vsHalfB = {
    { key = "hc", name = "cbs", projectKey = "p-cbs", stale = true },
    { key = "hd", name = "cbs", projectKey = "p-cbs", stale = false, host_window = "1301" },
  }
  eq("ghost: live has host_window, stale lacks it -> NOT pruned", #core.staleDuplicateKeys(vsHalfB), 0)

  -- two VS Code windows on the same project occupy DISTINCT host_window pids: the
  -- resting one is a real parallel session, not a /clear ghost -> keep both.
  local vsParallel = {
    { key = "wa", name = "cbs", projectKey = "p-cbs", stale = true,  host_window = "1301" },
    { key = "wb", name = "cbs", projectKey = "p-cbs", stale = false, host_window = "1302" },
  }
  eq("ghost: VS Code parallel windows (distinct host_window) -> NOT pruned",
     #core.staleDuplicateKeys(vsParallel), 0)

  -- the kitty/host namespaces don't cross-collide: a stale kitty tile whose bare wid
  -- equals a live VS Code tile's host_window must NOT read as its twin.
  local mixed = {
    { key = "kx", name = "cbs", projectKey = "p-cbs", stale = true,
      kitty_listen_on = sock, kitty_window_id = "1301" },
    { key = "hx", name = "cbs", projectKey = "p-cbs", stale = false, host_window = "1301" },
  }
  eq("ghost: kitty wid vs vscode host_window don't cross-match", #core.staleDuplicateKeys(mixed), 0)

  -- a window id WITHOUT the socket is a HALF identity, i.e. NO identity: kitty
  -- exports KITTY_WINDOW_ID always but KITTY_LISTEN_ON only with remote control
  -- configured, and window ids are a per-INSTANCE counter from 1 -- so two
  -- default-config kitty instances both carry window "1". The resting parallel
  -- session must NOT read as the live one's twin.
  local sockless = {
    { key = "resting2", name = "sms-bot", projectKey = "p-sms", stale = true,
      kitty_window_id = "1" },
    { key = "driving2", name = "sms-bot", projectKey = "p-sms", stale = false,
      kitty_window_id = "1" },
  }
  eq("ghost: sock-less same wid (two kitty instances) -> NOT pruned",
     #core.staleDuplicateKeys(sockless), 0)
  -- socket without a window id is equally half an identity
  local widless = {
    { key = "a2", name = "api", projectKey = "p-api", stale = true, kitty_listen_on = sock },
    { key = "b2", name = "api", projectKey = "p-api", stale = false, kitty_listen_on = sock },
  }
  eq("ghost: socket-only identity -> NOT pruned", #core.staleDuplicateKeys(widless), 0)

  -- a lone stale tile (no fresher twin) -> keep (handled by the 24h backstop instead)
  eq("ghost: lone stale -> none pruned",
     #core.staleDuplicateKeys({ { key = "x", name = "rune", projectKey = "p-rune", stale = true,
                                  kitty_listen_on = sock, kitty_window_id = "9" } }), 0)

  -- F-004 (bug sweep): two sessions in DIFFERENT folders that merely share a basename
  -- `name` must NOT cross-prune (different projectKeys) -- else the stale one's
  -- auto-respawn is silently swallowed. (Same terminal identity on both makes this a
  -- strict projectKey check.)
  local crossProject = {
    { key = "dead",  name = "shepherd", projectKey = "-Users-me-work-shepherd",    stale = true,
      kitty_listen_on = sock, kitty_window_id = "5" },
    { key = "alive", name = "shepherd", projectKey = "-Users-me-scratch-shepherd", stale = false,
      kitty_listen_on = sock, kitty_window_id = "5" },
  }
  eq("ghost: same basename, different project -> NOT pruned", #core.staleDuplicateKeys(crossProject), 0)

  -- legacy cwd-fallback (tiles without a projectKey) still prunes a same-folder
  -- same-window ghost
  local legacy = {
    { key = "o", name = "api", cwd = "/x/api", stale = true,
      kitty_listen_on = sock, kitty_window_id = "4" },
    { key = "n", name = "api", cwd = "/x/api", stale = false,
      kitty_listen_on = sock, kitty_window_id = "4" },
  }
  eq("ghost: legacy cwd-keyed same-folder ghost pruned", core.staleDuplicateKeys(legacy)[1], "o")
end

-- ---- Tabs in one VS Code window are not /clear ghosts (2026-09-10) ----
do
  -- 2026-09-10: every tab in a VS Code window shares host_window (the extension host), so
  -- staleDuplicateKeys took a finished tab for a /clear ghost and deleted its status file.
  local tabs = {
    { key = "resting", name = "shepherd", projectKey = "p-shep", status = "done", stale = true,
      host_window = "73020", session_pid = "75476" },
    { key = "driving", name = "shepherd", projectKey = "p-shep", status = "working", stale = false,
      host_window = "73020", session_pid = "80111" },
  }
  eq("tabs: a finished tab survives while another tab in its window works",
     #core.staleDuplicateKeys(tabs), 0)

  -- a /clear keeps the claude process (c16cd0c): same pid, new session id -> still a ghost
  local cleared = {
    { key = "retired", name = "shepherd", projectKey = "p-shep", stale = true,
      host_window = "73020", session_pid = "75476" },
    { key = "fresh", name = "shepherd", projectKey = "p-shep", stale = false,
      host_window = "73020", session_pid = "75476" },
  }
  eq("tabs: a /clear in a tab still prunes the retired tile", core.staleDuplicateKeys(cleared)[1], "retired")
  eq("tabs: a /clear in a tab prunes exactly one", #core.staleDuplicateKeys(cleared), 1)

  -- a pid-less tile (written before session_pid was recorded) is no evidence against a tab
  -- that has one: keep it -- the 24h backstop owns it, the same safe side as a half identity
  local mixedPid = {
    { key = "legacy", name = "shepherd", projectKey = "p-shep", stale = true, host_window = "73020" },
    { key = "tab", name = "shepherd", projectKey = "p-shep", stale = false,
      host_window = "73020", session_pid = "80111" },
  }
  eq("tabs: a pid-less stale tile never pairs with a tab that has a pid",
     #core.staleDuplicateKeys(mixedPid), 0)
end

-- ---- effort: /effort slash command building + routing --------------------
do
  eq("effort: valid level -> command", core.effortCommand("high"), "/effort high")
  eq("effort: uppercase normalized", core.effortCommand("XHigh"), "/effort xhigh")
  eq("effort: invalid level -> nil", core.effortCommand("turbo"), nil)
  eq("effort: empty -> nil", core.effortCommand(""), nil)

  local r = newRecorder()
  core.handleAction(r.fx, { key = "k", name = "proj" }, "effort", "medium")
  eq("effort: types the command", r.last().op, "typeIntoWindow")
  eq("effort: command text", r.last().b, "/effort medium")

  r = newRecorder()
  core.handleAction(r.fx, { key = "k", name = "proj" }, "effort", "bogus")
  eq("effort: invalid level is a no-op", r.count(), 0)
end

-- ---- answer: select an AskUserQuestion option by driving picker keys --------
do
  local k0 = core.answerKeys(0)
  eq("answer: option 0 -> just Return", #k0, 1)
  eq("answer: option 0 key is return", k0[1].key, "return")

  local k2 = core.answerKeys(2)
  eq("answer: option 2 -> down,down,return (3 keys)", #k2, 3)
  eq("answer: first key is down", k2[1].key, "down")
  eq("answer: last key is return", k2[3].key, "return")
  eq("answer: negative clamps to 0 (just return)", #core.answerKeys(-5), 1)

  -- kitty session: drives the picker via keys
  local r = newRecorder()
  core.handleAction(r.fx, { key = "k", name = "proj", editor = "kitty" }, "answer", "1")
  eq("answer(kitty): routes to sendKeys", r.last().op, "sendKeys")
  eq("answer(kitty): targets the window", r.last().a, "proj")
  eq("answer(kitty): sends down,return for option 1", #r.last().b, 2)

  -- vscode session: picker is mouse-only, so just jump to it
  r = newRecorder()
  core.handleAction(r.fx, { key = "k", name = "proj", cwd = "/p", editor = "vscode" }, "answer", "1")
  eq("answer(vscode): jumps instead of sending keys", r.last().op, "focusWindow")

  -- kitty + MULTI-select picker: down*N+Enter can't drive it, so jump instead
  local multiItem = { key = "k", name = "proj", cwd = "/p", editor = "kitty",
    pending = { ask = { { question = "Pick", multiSelect = true, options = {} } } } }
  r = newRecorder()
  core.handleAction(r.fx, multiItem, "answer", "1")
  eq("answer(kitty multi): jumps, not sendKeys", r.last().op, "focusWindow")
  check("askIsMulti: true for multiSelect", core.askIsMulti(multiItem) == true)
  check("askIsMulti: false for single-select", core.askIsMulti({ pending = { ask = { { multiSelect = false } } } }) == false)
  check("askIsMulti: false when no pending ask", core.askIsMulti({ name = "x" }) == false)
end

-- ---- Part A: kitty effect routing carries the target (headless) ------------
do
  local kitty = { key = "k1", name = "proj", cwd = "/p", editor = "kitty",
    kitty_window_id = "7", kitty_listen_on = "unix:/tmp/k" }

  -- ungated approve on kitty -> actOnWindow with the kitty target (becomes a
  -- headless send-key "enter" in the FX layer; no focus).
  local r = newRecorder()
  core.handleAction(r.fx, kitty, "approve")
  eq("kitty approve: actOnWindow", r.last().op, "actOnWindow")
  eq("kitty approve: target editor kitty", r.last().tgt.editor, "kitty")
  eq("kitty approve: target window id", r.last().tgt.kittyWindowId, "7")
  eq("kitty approve: key is return", r.last().b.key, "return")

  -- close routes with the kitty target (socket carried through)
  r = newRecorder()
  core.handleAction(r.fx, kitty, "close")
  eq("kitty close: closeWindow first", r.calls[1].op, "closeWindow")
  eq("kitty close: target carries socket", r.calls[1].tgt.kittyListenOn, "unix:/tmp/k")

  -- set-mode default->plan = 2 Shift+Tab via sendKeys (Part C)
  r = newRecorder()
  core.handleAction(r.fx, { key = "k", name = "p", editor = "kitty", permission_mode = "default" }, "set-mode", "plan")
  eq("set-mode: routes to sendKeys", r.last().op, "sendKeys")
  eq("set-mode: 2 shift-tabs", #r.last().b, 2)
  eq("set-mode: key is tab", r.last().b[1].key, "tab")
  eq("set-mode: shift modifier", r.last().b[1].mods[1], "shift")

  -- set-mode no-op when already in the target mode
  r = newRecorder()
  core.handleAction(r.fx, { key = "k", name = "p", permission_mode = "plan" }, "set-mode", "plan")
  eq("set-mode: same mode -> no effect", r.count(), 0)
end

-- ---- window-effect targets carry cwd + editor (focusProject matching) -------
do
  -- The FX layer threads target.cwd/editor into focusProject on EVERY keystroke
  -- path (not just Jump): a subfolder session (name "frontend", window titled
  -- "… — autobottom") is only matchable via the cwd ancestors, and a terminal
  -- session is only findable in Terminal.app. Pin that every window effect
  -- receives the full target, so the FX layer always has them to use.
  local item = { key = "s1", name = "frontend", cwd = "/u/a/autobottom/frontend",
                 editor = "vscode" }
  local r = newRecorder()
  core.handleAction(r.fx, item, "approve")
  eq("target: ungated approve carries cwd", r.last().tgt.cwd, "/u/a/autobottom/frontend")
  eq("target: ungated approve carries editor", r.last().tgt.editor, "vscode")
  r = newRecorder()
  core.handleAction(r.fx, item, "stop")
  eq("target: stop carries cwd", r.last().tgt.cwd, "/u/a/autobottom/frontend")
  r = newRecorder()
  core.handleAction(r.fx, item, "nudge", "hi")
  eq("target: nudge carries cwd", r.last().tgt.cwd, "/u/a/autobottom/frontend")
  r = newRecorder()
  core.handleAction(r.fx, item, "set-mode", "plan")  -- routes to sendKeys
  eq("target: set-mode carries cwd", r.last().tgt.cwd, "/u/a/autobottom/frontend")
  r = newRecorder()
  core.handleAction(r.fx, item, "close")
  eq("target: close carries cwd", r.calls[1].tgt.cwd, "/u/a/autobottom/frontend")
  -- terminal sessions route with their editor kind so the FX layer searches
  -- Terminal.app for the window instead of VS Code (which can't have it)
  r = newRecorder()
  core.handleAction(r.fx, { key = "t1", name = "api", cwd = "/u/a/api", editor = "terminal" }, "stop")
  eq("target: terminal editor kind carried", r.last().tgt.editor, "terminal")
end

-- ---- actionIsHeadless: which bulk dispatches must be staggered --------------
do
  -- The bulk loop fires headless dispatches together but staggers the window-
  -- keystroke ones (each focuses NOW and injects on after() timers, so a
  -- synchronous loop would land every key in the LAST-focused window).
  local kitty = { key = "k", editor = "kitty" }
  local vs    = { key = "v", editor = "vscode" }
  check("headless: kitty always", core.actionIsHeadless(kitty, "stop") == true)
  check("headless: armed-gate approve", core.actionIsHeadless({ key = "g", gate = "waiting" }, "approve") == true)
  check("headless: armed-gate deny", core.actionIsHeadless({ key = "g", gate = "waiting" }, "deny") == true)
  check("headless: ungated vscode approve is NOT", core.actionIsHeadless(vs, "approve") == false)
  check("headless: vscode stop is NOT", core.actionIsHeadless(vs, "stop") == false)
  check("headless: armed gate doesn't cover nudge", core.actionIsHeadless({ key = "g", gate = "waiting" }, "nudge") == false)
  check("headless: nil item safe", core.actionIsHeadless(nil, "stop") == false)
end

-- ---- #10-pin: kitty "focus" is NOT headless (kitty @ focus-window raises) ----
-- `kitty @ send-key/send-text` are focus-neutral, but the jump path runs
-- `kitty @ focus-window`, which RAISES the kitty OS window -- fired un-staggered
-- it hijacks an in-flight chain's pending Cmd+V/Return beats into the kitty
-- session, exactly the hazard the shared injection tail exists to prevent. Same
-- for "answer" when key synthesis can't drive the picker (multi-select /
-- multi-question asks jump via fx.focusWindow instead of sending keys).
do
  local kitty = { key = "k", editor = "kitty" }
  check("#10-pin: kitty focus reserves a tail slot (not headless)",
        core.actionIsHeadless(kitty, "focus") == false)
  local multiSel = { key = "k", editor = "kitty",
    pending = { ask = { { question = "q", multiSelect = true } } } }
  check("#10-pin: kitty answer on a multi-SELECT ask is not headless (jumps)",
        core.actionIsHeadless(multiSel, "answer") == false)
  local multiQ = { key = "k", editor = "kitty",
    pending = { ask = { { question = "q1" }, { question = "q2" } } } }
  check("#10-pin: kitty answer on a multi-QUESTION ask is not headless (jumps)",
        core.actionIsHeadless(multiQ, "answer") == false)
  local singleQ = { key = "k", editor = "kitty",
    pending = { ask = { { question = "q1" } } } }
  check("#10-pin: kitty answer on a single-select ask stays headless (send-key)",
        core.actionIsHeadless(singleQ, "answer") == true)
  -- every other kitty action keeps the focus-neutral `kitty @` fast path
  check("#10-pin: kitty stop still headless", core.actionIsHeadless(kitty, "stop") == true)
  check("#10-pin: kitty approve still headless", core.actionIsHeadless(kitty, "approve") == true)
  -- remote tiles keep the unconditional headless short-circuit (bridge tiles
  -- never focus a local window -- even for "focus")
  check("#10-pin: remote kitty focus stays headless (bridge tile)",
        core.actionIsHeadless({ key = "r", editor = "kitty", remote = { host = "h" } }, "focus") == true)
end

-- ---- set-mode optimistic re-base: return contract + patchedStatus -----------
do
  -- handleAction reports WHAT it did so the dashboard can optimistically persist
  -- the new mode: Shift+Tab fires no hook, so the stored base would go stale and
  -- a re-pick would cycle PAST the target (default->plan twice = acceptEdits).
  local item = { key = "k", name = "p", editor = "kitty", permission_mode = "default" }
  local r = newRecorder()
  eq("set-mode: success returns the action",
     core.handleAction(r.fx, item, "set-mode", "plan"), "set-mode")
  eq("set-mode: no-op returns nil",
     core.handleAction(r.fx, { key = "k", name = "p", permission_mode = "plan" }, "set-mode", "plan"), nil)

  -- patchedStatus merges fields into the status JSON (the pure half of FX.patchStatus)
  local txt = core.patchedStatus('{"status":"done","permission_mode":"default"}',
                                 { permission_mode = "plan" })
  local back = core.json.decode(txt)
  eq("patchedStatus: sets the new mode", back.permission_mode, "plan")
  eq("patchedStatus: keeps other fields", back.status, "done")
  eq("patchedStatus: garbage input -> nil", core.patchedStatus("not json", { x = 1 }), nil)
  eq("patchedStatus: empty input -> nil", core.patchedStatus("", { x = 1 }), nil)

  -- once the dashboard re-bases the item, re-picking the SAME mode is a no-op
  -- (this is the double-apply that used to land in acceptEdits)
  item.permission_mode = "plan"
  r = newRecorder()
  eq("set-mode: re-pick after re-base is a no-op",
     core.handleAction(r.fx, item, "set-mode", "plan"), nil)
  eq("set-mode: re-pick sends no keys", r.count(), 0)
end

-- ---- watcherShouldRefresh: the panel's own heartbeat must not re-trigger ----
do
  -- refresh() writes .panel-alive INTO the watched status dir every tick; if the
  -- pathwatcher refreshed on it, every refresh would schedule the next forever.
  check("watch: heartbeat only -> no refresh",
        core.watcherShouldRefresh({ "/s/.panel-alive" }) == false)
  check("watch: status change -> refresh",
        core.watcherShouldRefresh({ "/s/abc123.json" }) == true)
  check("watch: heartbeat + status change -> refresh",
        core.watcherShouldRefresh({ "/s/.panel-alive", "/s/abc123.json" }) == true)
  check("watch: decision file -> refresh",
        core.watcherShouldRefresh({ "/s/abc123.decision" }) == true)
  check("watch: empty batch -> no refresh (timer covers it)",
        core.watcherShouldRefresh({}) == false)
  check("watch: nil batch safe", core.watcherShouldRefresh(nil) == false)
end

-- ---- set-mode delivery contract: no dispatch -> no optimistic re-base (R2 #4)
do
  local item = { key = "k", name = "p", editor = "vscode", permission_mode = "default" }
  -- FX.sendKeys returns an EXPLICIT false when it skipped (no window match /
  -- dead kitty target). handleAction must then report nil so the bridge never
  -- persists the target mode into the status file -- a lying panel, plus every
  -- re-pick computing a 0-step no-op from the fake base.
  local r = newRecorder()
  r.fx.sendKeys = function(t, keys)
    r.calls[#r.calls + 1] = { op = "sendKeys", a = (t or {}).name, b = keys, tgt = t }
    return false
  end
  eq("set-mode: skipped dispatch returns nil",
     core.handleAction(r.fx, item, "set-mode", "plan"), nil)
  -- the skip logs AFTER the attempt (the `delivered` helper), so the attempt
  -- is the second-to-last recorded call
  eq("set-mode: the skip still ATTEMPTED the keys", r.calls[#r.calls - 1].op, "sendKeys")
  eq("set-mode: the skip is logged", r.last().op, "log")

  -- a delivered dispatch (true) returns the action -> the bridge re-bases
  r = newRecorder()
  r.fx.sendKeys = function() return true end
  eq("set-mode: delivered dispatch returns the action",
     core.handleAction(r.fx, item, "set-mode", "plan"), "set-mode")

  -- a fake returning NOTHING (the recorder default, and the answer path's
  -- contract) still counts as success: only an explicit false means "not sent"
  r = newRecorder()
  eq("set-mode: nil-returning fx keeps the success contract",
     core.handleAction(r.fx, item, "set-mode", "plan"), "set-mode")
end

-- ---- nudge delivery contract: skipped paste -> nil, never ledgered (R3 #1) --
do
  local item = { key = "k", name = "p", editor = "vscode" }
  -- FX.pasteIntoWindow returns an EXPLICIT false when the no-window-match guard
  -- skipped the paste. handleAction must then report nil so the bridge ledgers
  -- nudge_skipped instead of a delivery the session never received.
  local r = newRecorder()
  r.fx.pasteIntoWindow = function(t, payload)
    r.calls[#r.calls + 1] = { op = "pasteIntoWindow", a = (t or {}).name, b = payload, tgt = t }
    return false
  end
  eq("nudge: skipped paste returns nil", core.handleAction(r.fx, item, "nudge", "hi"), nil)
  -- the skip logs AFTER the attempt (the `delivered` helper)
  eq("nudge: the skip still ATTEMPTED the paste", r.calls[#r.calls - 1].op, "pasteIntoWindow")
  eq("nudge: the skip is logged", r.last().op, "log")

  -- a delivered paste (true) returns the action -> the bridge ledgers "nudge"
  r = newRecorder()
  r.fx.pasteIntoWindow = function() return true end
  eq("nudge: delivered paste returns the action",
     core.handleAction(r.fx, item, "nudge", "hi"), "nudge")

  -- a fake returning NOTHING (the recorder default) keeps the success contract:
  -- only an explicit false means "not sent" (same as set-mode/sendKeys)
  r = newRecorder()
  eq("nudge: nil-returning fx keeps the success contract",
     core.handleAction(r.fx, item, "nudge", "hi"), "nudge")
  -- empty text stays a no-op (returns nil WITHOUT attempting a paste)
  r = newRecorder()
  eq("nudge: empty text still a no-op", core.handleAction(r.fx, item, "nudge", ""), nil)
  eq("nudge: empty text attempts nothing", r.count(), 0)
end

-- ---- Panel-JS source tripwires (R2 #11 / #15) -------------------------------
-- The settings JS has no headless runtime in this Lua+bash suite (same rationale
-- as tests/escaping.test.sh), so pin the load-bearing expressions at the source
-- level. Reformatting these lines can false-alarm; re-verify the behavior then.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("js-pin: dashboard source readable", #src > 0)
  -- #15 (the Default provider select's stale-DOM fallback) and #11 (a provider card switched back to
  -- Claude clearing its gateway fields): 2026-11-19, REQUIREMENT CHANGE -- the Settings providers
  -- editor and its Default provider select went with the provider choice; see "Provider choice is gone".
  -- Context bar: the % must live ON the bar (a .pct label), the fill width is still the
  -- pct, and the band classes/colors must cover b0..b6 (mirror of core.contextBand).
  check("js-pin: ctx-bar carries a visible % label",
        src:find('<span class="pct">\'+pct+\'%</span>', 1, true) ~= nil)
  check("js-pin: ctx-bar fill width is still driven by pct",
        src:find("<i style=\"width:'+pct+'%\">", 1, true) ~= nil)
  check("js-pin: barLevel mirrors the 7-band contextBand ramp",
        src:find('f>=0.95?"b6":f>=0.90?"b5"', 1, true) ~= nil)
  check("js-pin: ctx-bar CSS defines the calm band b0", src:find(".ctx-bar.b0 > i", 1, true) ~= nil)
  check("js-pin: ctx-bar CSS defines the critical band b6", src:find(".ctx-bar.b6 > i", 1, true) ~= nil)
  -- R1-20: after() returns a wrapper whose :stop() reaps the pendingTimers entry (an
  -- externally :stop()'d timer never fires, so its entry would otherwise leak forever).
  check("after-pin: after() returns a stop-wrapper that reaps pendingTimers",
        src:find("return { stop = function() pendingTimers[id] = nil;", 1, true) ~= nil)
  -- R1-21: after()'s fired callback runs fn in pcall (per-beat isolation), and the
  -- hand-rolled paste/sendKeys ladders pcall each step so a throw can't strand restore.
  check("after-pin: after() callback runs fn in pcall",
        src:find("local ok, err = pcall(fn)", 1, true) ~= nil)
  check("ladder-pin: pasteIntoWindow pcalls each step + the ⌘V",
        src:find("pcall(steps[i])", 1, true) ~= nil)
  check("ladder-pin: sendKeys pcalls each keystroke",
        src:find("pcall(function() hs.eventtap.keyStroke(k.mods or {}, k.key) end)", 1, true) ~= nil)
  -- 2026-11-19, REQUIREMENT CHANGE: the task queue was removed (see "The task queue, auto-feed and project
  -- routing are gone"); the R1-17 queue-pins (durable writeQueue, readQueue's backup) went with it.
  -- R3-09: the JS actionableKeys twin must mirror core.remoteActionAllowed (remote
  -- approve/deny only when gate=='waiting'). There is NO remote-keystroke transport, so
  -- nudge/stop/clear/compact must NEVER be bulk-eligible for a remote tile -- the JS twin
  -- returns false for them, matching the Lua side after the keystrokes branch was removed.
  check("bulk-pin: actionableKeys gates remote approve/deny on gate=='waiting'",
        src:find('if(action === "approve" || action === "deny") return it.gate === "waiting";', 1, true) ~= nil)
  check("bulk-pin: actionableKeys never bulk-keystrokes a remote tile",
        src:find("if(BRIDGE_KEYSTROKES) return (action === \"nudge\"", 1, true) == nil)
  -- Folder scan must run deadlock-proof: via /bin/sh with stdout redirected to a file (NOT
  -- direct-exec hs.task, which stalls >64KB over a large tree), reading the file on exit,
  -- with a timeout backstop. Reverting to `hs.task.new(argv[1]` would reintroduce the hang.
  check("fscan-pin: scan runs via /bin/sh (not direct-exec)", src:find('hs.task.new("/bin/sh"', 1, true) ~= nil)
  check("fscan-pin: scan command built by core (quoted + redirect)", src:find("core.folderScanShellCommand(argv, outFile)", 1, true) ~= nil)
  check("fscan-pin: scan reads the temp file on exit", src:find("FX.readFile(outFile)", 1, true) ~= nil)
  check("fscan-pin: scan has a timeout backstop", src:find("folder scan timed out", 1, true) ~= nil)
  -- New-project spawn cold-start fix: the VS Code open goes through core.vscodeOpenArgs (so a
  -- cold start gets --disable-workspace-trust), and the extension ladder, on a cold start, is
  -- ADAPTIVE -- it polls until the project window actually appears (focusProject true only on a
  -- real title match), waits a tunable activation buffer, then opens the panel once and pastes
  -- the task. Fixed-delay ⌘Esc was firing into the still-loading Welcome tab and missing.
  check("spawn-pin: VS Code open uses core.vscodeOpenArgs(spec)",
        src:find("core.vscodeOpenArgs(spec)", 1, true) ~= nil)
  check("spawn-pin: cold-start ladder branches on spec.coldStart",
        src:find("if spec.coldStart == true then", 1, true) ~= nil)
  check("spawn-pin: cold-start polls for the window (focusProject false) before opening the panel",
        -- R2-09: the editor is threaded through (spec.editor), never nil, so a Cursor
        -- spawn can't resolve to a VS Code window. REQUIREMENT CHANGE 2026-09-10: the
        -- call also carries spawnMatch (no ancestor folders) -- a spawn waiting for
        -- Dialer-info-Five9 must never accept the parent Dialer window.
        src:find("focusProject(name, proj, spec.editor, false, spawnMatch)", 1, true) ~= nil
        and src:find("local spawnMatch = { ancestors = false }", 1, true) ~= nil
        and src:find("focusProject(name, proj, nil, false)", 1, true) == nil
        and src:find("cold-start: window seen after", 1, true) ~= nil)
  check("spawn-pin: cold-start poll is BOUNDED via pure core.coldStartStep (giveup, can't hang)",
        src:find("core.coldStartStep(focusProject", 1, true) ~= nil
        and src:find('step == "wait"', 1, true) ~= nil      -- ladder reads the helper's decision
        and src:find("never matched after", 1, true) ~= nil)  -- + the give-up log on the bounded path
  check("spawn-pin: cold-start activation buffer is tunable (spec.coldWindowWait / coldActivate, Save-safe)",
        src:find("spec.coldWindowWait", 1, true) ~= nil and src:find("spec.coldActivate", 1, true) ~= nil)
  check("spawn-pin: cold-start pastes the task (not char-typing)",
        src:find("hs.pasteboard.setContents(spec.task)", 1, true) ~= nil)
  -- R1-09: per-window ladder map so concurrent A/B variants don't cancel each other.
  check("spawn-pin: cold-start ladder keyed per window (core.spawnLadderKey)",
        src:find("core.spawnLadderKey(spec)", 1, true) ~= nil
        and src:find("spawnSeqHandlesByKey[ladderKey]", 1, true) ~= nil)
  -- R1-19: the cold-start deliver path is delivery-gated (no paste on a window miss).
  -- 2026-12-07: Free Money's /pm init prompt was pasted on a fixed 2s delay after ⌘Esc, a second
  -- before its session started, and was lost. The paste now waits for the session's own card.
  check("spawn-pin: cold-start waits for the new session before pasting the task (core.coldTaskStep)",
        src:find("core.coldTaskStep(FX._shownItems, proj, spawnedAt, waited", 1, true) ~= nil)
  check("spawn-pin: cold-start no longer pastes on a fixed delay after ⌘Esc",
        src:find("local prevClip = hs.pasteboard.readString()\n            sched(2.0, function()", 1, true) == nil)
  check("spawn-pin: cold-start task is delivery-gated (no paste on window miss)",
        src:find("task NOT delivered", 1, true) ~= nil)
  -- R1-10: the user's clipboard is saved + restored around the cold-start task paste.
  check("spawn-pin: cold-start restores the user's clipboard after the task paste",
        src:find("local prevClip = hs.pasteboard.readString()", 1, true) ~= nil
        and src:find("if prevClip then pcall(function() hs.pasteboard.setContents(prevClip) end) end", 1, true) ~= nil)
  -- 2026-12-07 REQUIREMENT CHANGE: a new project comes from the Start new project wizard (np-create,
  -- FX.npCreate), not the modal's spawn, so the cold-start flag is threaded from there now.
  check("spawn-pin: new-project flag threaded from the wizard's create (FX.npCreate)",
        src:find("FX.spawnSession(editor, r.dir, core.newProjectTask(p.pm == true, p.task), permMode, nil, nil, true)", 1, true) ~= nil)
  check("spawn-pin: Open existing's spawn is never a cold start",
        src:find("      nil, agentOpts, false)", 1, true) ~= nil)
  -- CLI-tools inventory (review of a4bef0c): the absolute-path install rule lives ONCE in
  -- core.isInstalledPath; FX.cliToolStatus calls it and keeps hs.fs.attributes on top (the
  -- on-disk existence check pure core can't do). The prefix gate must precede the stat.
  check("clitool-pin: FX.cliToolStatus uses the shared core.isInstalledPath rule",
        src:find("core.isInstalledPath(p) and hs.fs.attributes(p)", 1, true) ~= nil)
  check("clitool-pin: no duplicate inline '/'-prefix check remains in FX.cliToolStatus",
        src:find('p:sub(1, 1) == "/" and hs.fs.attributes(p)', 1, true) == nil)
  check("fscan-pin: no direct-exec scan remains", src:find("hs.task.new(argv[1], function(_, stdout)", 1, true) == nil)
  -- Toolbar collapse: the ☰ drawer must still wire all five views (search / fleet-search /
  -- insights / audit / notifications) -- a dropped menuPick branch silently buries a view.
  check("js-pin: toolbar drawer exists", src:find('id="toolmenu"', 1, true) ~= nil)
  for _, w in ipairs({ "search", "fsearch", "insights", "audit", "notify" }) do
    check("js-pin: drawer wires menuPick('" .. w .. "')", src:find("menuPick('" .. w .. "')", 1, true) ~= nil)
  end
  check("js-pin: menuPick routes search->toggleSearch", src:find('which === "search") toggleSearch()', 1, true) ~= nil)
  check("js-pin: menuPick routes notify->openNotifications", src:find('which === "notify") openNotifications()', 1, true) ~= nil)
  check("js-pin: notify badge still updated on the collapsed button", src:find('"notify-badge", "tm-notify-badge"', 1, true) ~= nil)
end

-- ---- Injection-tail chokepoint + delivery-gated alerts (R3 #0/#1/#2/#5) -----
-- The dashboard's dispatch wiring has no headless runtime here (same rationale
-- as the Panel-JS tripwires above), so pin the load-bearing call shapes at the
-- source level. Reformatting these lines can false-alarm; re-verify then.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("inject-pin: dashboard source readable", #src > 0)

  -- #2/#5: EVERY window-keystroke DISPATCH must reserve its slot through the ONE
  -- chokepoint (dispatchSerialized). Raw core.staggerSlot arithmetic at a call site
  -- is how drain/auto-feed/ctx-menu/Stream-Deck/hotkey paths drifted out of
  -- serialization in round 2. R3-07 adds exactly ONE more legitimate call site:
  -- spawnEditorWindow reserves the spawn ladder's worst-case on the SAME shared tail
  -- (the spawn paste/type beats run on after() timers too, so they must serialize
  -- against dispatched pastes). So the allowed count is now 2 (dispatchSerialized +
  -- the spawn-ladder reservation); any further raw call is still a drift smell.
  local slotCalls = select(2, src:gsub("core%.staggerSlot%(", ""))
  eq("inject-pin: staggerSlot called only by the 2 chokepoints (dispatch + R3-07 spawn ladder)", slotCalls, 2)
  -- Pin the R3-07 reservation specifically so the second call site can't be a stray.
  check("inject-pin: the 2nd staggerSlot site is the spawn-ladder reservation",
        src:find("spawnDelay, injectionTailAt = core.staggerSlot(", 1, true) ~= nil)
  local sites = select(2, src:gsub("dispatchSerialized%(", ""))
  check("inject-pin: chokepoint wired at all dispatch sites (16 calls + def, got=" .. sites .. ")",
        sites >= 17)
  -- the specific launchers round 3 caught bypassing the tail:
  check("inject-pin: refresh() drain close serialized",
        src:find('dispatchSerialized(it, "close", function() core.handleAction(FX, it, "close") end)', 1, true) ~= nil)
  -- REQUIREMENT CHANGE 2026-09-28 (unit 11, readiness before typing): the automated typists reach
  -- the chokepoint through FX.typeWhenReady, which asks core.readyToType first and then
  -- dispatches through dispatchSerialized itself -- still serialized, pinned via twrSerialized.
  local twrSerialized = (src:match("function FX%.typeWhenReady%(it, typist, fn, opts%)(.-)\nend\n") or "")
    :find("dispatchSerialized(it, typist, function()", 1, true) ~= nil
  -- 2026-11-19, REQUIREMENT CHANGE: the task queue was removed (see "The task queue, auto-feed and project
  -- routing are gone"); auto-feed's slot pin is now FX.typeWhenReady's own.
  check("inject-pin: FX.typeWhenReady dispatches through dispatchSerialized", twrSerialized)
  check("inject-pin: per-tile close no longer skips the tail",
        src:find('dispatchSerialized(item, a, function() core.handleAction(FX, item, "close") end)', 1, true) ~= nil)
  check("inject-pin: ctx-menu clear serialized",
        src:find('dispatchSerialized(item, "clear", function() FX.typeIntoWindow(winTarget(item), "/clear") end)', 1, true) ~= nil)
  check("inject-pin: ctx-menu compact serialized",
        src:find('dispatchSerialized(item, "compact", function() FX.typeIntoWindow(winTarget(item), "/compact") end)', 1, true) ~= nil)
  check("inject-pin: Stream Deck / hotkey presses serialized",
        select(2, src:gsub('dispatchSerialized%(it[em]*, action, function%(%) core%.handleAction%(FX, it[em]*, action%) end%)', "")) >= 2)
  check("inject-pin: generic per-tile tail uses the chokepoint",
        src:find("dispatchSerialized(item, a, dispatch)", 1, true) ~= nil)
  -- Auto-Continue fires the SAME serialized continue keystroke the manual button uses.
  -- 2026-09-28 requirement change: the send now carries Shepherd's mark (core.shepherdSays); still
  -- the same serialized, delivery-gated call.
  check("inject-pin: auto-continue serialized through the chokepoint",
        twrSerialized and src:find('FX.typeWhenReady(ct, "auto-continue", function()', 1, true) ~= nil
        and src:find('core.handleAction(FX, ct, "continue", core.shepherdSays("continue"))', 1, true) ~= nil)
  check("inject-pin: auto-continue ledgers the resume",
        src:find('type = "auto_continue",', 1, true) ~= nil
        -- R2-22: the budget is charged on confirmed delivery via chargeAutoContinue
        and src:find('core.chargeAutoContinue(autoContinueState, bk)', 1, true) ~= nil)
  -- Remote-control startup sweep types /rc through the SAME serialized chokepoint.
  check("inject-pin: RC startup sweep serialized through the chokepoint",
        twrSerialized and src:find('FX.typeWhenReady(it, "rc-sweep", function() FX.typeIntoWindow(winTarget(it), "/rc") end)', 1, true) ~= nil)
  check("inject-pin: RC sweep targets come from cc-core",
        src:find("core.remoteControlSweepTargets(list)", 1, true) ~= nil)

  -- #0: the audit-review alert is gated on pasteIntoWindow's delivery status
  -- (a skipped paste must never announce "sent a N-event review").
  check("audit-pin: review paste return gates the alert",
        src:find("if FX.pasteIntoWindow(winTarget(target), { text = prompt }) then", 1, true) ~= nil)
  check("audit-pin: skip announces review NOT sent",
        src:find("review NOT sent", 1, true) ~= nil)
  -- R3-12: dateToTs boundaries are LOCAL (matching the local-time display), NOT UTC --
  -- a UTC boundary would filter/PURGE a different set than shown at the day edge.
  check("r3-12-pin: dateToTs uses local midnight (not Date.UTC)",
        src:find("var t = new Date(+m[1], +m[2]-1, +m[3]).getTime() / 1000;", 1, true) ~= nil
        and src:find("Date.UTC(+m[1], +m[2]-1, +m[3]) / 1000", 1, true) == nil)

  -- #1: an image nudge ledgers nudge_skipped (and alerts) on a skipped paste;
  -- a text nudge ledgers AFTER dispatch, gated on handleAction's result.
  check("nudge-pin: image paste return gates the ledger",
        src:find('if FX.pasteIntoWindow(winTarget(item), { text = payload.text and tostring(payload.text) or nil, imagePath = path }) then', 1, true) ~= nil)
  check("nudge-pin: skipped image nudge ledgers nudge_skipped",
        src:find('ledgerFor(item, { type = "nudge_skipped", text = tostring(payload.text or ""):sub(1, 200), image = true })', 1, true) ~= nil)
  check("nudge-pin: skipped image nudge alerts the operator",
        src:find("nudge NOT sent", 1, true) ~= nil)
  check("nudge-pin: text nudge ledger gated on delivery",
        src:find('type = (acted == "nudge") and "nudge" or "nudge_skipped"', 1, true) ~= nil)
end

-- ---- source-pins for the pad-mirror batch (no JS runtime here) --------------
-- These four features are wired in the webview/handlers, which has no headless
-- runtime; pin the load-bearing wiring at the source level so it can't silently
-- regress (especially an UNSUBSTITUTED placeholder, which breaks the panel).
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("padmirror-pin: dashboard source readable", #src > 0)

  -- 1.1a: the ⌘⌥J jump hotkey targets nextAttention (approval>error>hung), not
  -- nextApproval, and reads the fully-annotated render list (it.hung/error).
  check("padmirror-pin: jump hotkey uses nextAttention",
        src:find("core.nextAttention(l) or core.frontSession(l)", 1, true) ~= nil)
  check("padmirror-pin: hotkey reads the annotated lastRenderList",
        src:find("selector(lastRenderList or refreshList())", 1, true) ~= nil)
  check("padmirror-pin: render tick captures lastRenderList after the re-sort",
        src:find("lastRenderList = list", 1, true) ~= nil)

  -- 1.1b: the ⌨ legend placeholder MUST have a matching gsub (an unsubstituted
  -- __HOTKEY_LEGEND__ is invalid JS and takes the whole panel script down).
  check("padmirror-pin: legend placeholder referenced once in the template",
        select(2, src:gsub("window%.HOTKEY_LEGEND = __HOTKEY_LEGEND__;", "")) == 1)
  check("padmirror-pin: legend placeholder is substituted (gsub present)",
        src:find('HTML:gsub("__HOTKEY_LEGEND__", legendJson)', 1, true) ~= nil)
  check("padmirror-pin: legend sourced from core.hotkeyLegend (no drift)",
        src:find("core.hotkeyLegend(legendGlobals, legendPanel)", 1, true) ~= nil)

  -- 1.3: the Shift report computes fleetStandup + standupMarkdown in Lua (one
  -- source for the <pre> body and the Copy button); copy-text writes the pasteboard.
  check("padmirror-pin: open-shift handler present", src:find('a == "open-shift"', 1, true) ~= nil)
  check("padmirror-pin: shift uses core.fleetStandup", src:find("core.fleetStandup(ledgerSnapshot()", 1, true) ~= nil)
  check("padmirror-pin: shift renders via core.standupMarkdown", src:find("core.standupMarkdown(report", 1, true) ~= nil)
  check("padmirror-pin: copy-text writes the pasteboard", src:find("hs.pasteboard.setContents(txt)", 1, true) ~= nil)

  -- 1.6: lineage annotated once per tick via lineageByProject (cached), assigned
  -- to it.lineage/it.churn, and the day-window anchored at local midnight.
  check("padmirror-pin: lineage map via core.lineageByProject",
        src:find("core.lineageByProject(ledgerEvents, midnight)", 1, true) ~= nil)
  check("padmirror-pin: lineage one-liner via core.lineageSummary",
        src:find("core.lineageSummary(lin)", 1, true) ~= nil)

  -- ledger-gating: the 📋 Shift tab + drawer row default HIDDEN and are revealed
  -- only by setLedgerOn, which the refresh tick pushes on change. (Lineage needs
  -- no such gate -- it simply isn't computed when the ledger is off.)
  check("padmirror-pin: shift tab defaults hidden",
        src:find('id="a-tab-shift" class="a-tab" style="display:none"', 1, true) ~= nil)
  check("padmirror-pin: shift drawer row defaults hidden",
        src:find('id="tm-shift" class="tm-item" style="display:none"', 1, true) ~= nil)
  check("padmirror-pin: setLedgerOn toggles the shift tab",
        src:find('document.getElementById("a-tab-shift"); if(tab) tab.style.display = LEDGER_ON', 1, true) ~= nil)
  check("padmirror-pin: refresh tick pushes ledger state on change",
        src:find('"setLedgerOn(" .. tostring(ledgerOn) .. ")"', 1, true) ~= nil)
  check("padmirror-pin: shift drawer entry guarded by LEDGER_ON",
        src:find('else if(which === "shift"){ if(LEDGER_ON) openShiftReport(); }', 1, true) ~= nil)
end

-- ---- L1 launch flags + skills enumerator: dashboard wiring pins ----------------
-- 2026-11-19, REQUIREMENT CHANGE: the saved agent profile pins (cc-agents.json / cc-mcp.json I/O, the
-- agent and MCP-registry actions, spawn from a saved agent, the modal's agent chips, Save as agent and
-- skills card) went with agent profiles; see "Agent profiles are gone". The skills enumerator (the 🔌
-- viewer) and the launch-flag plumbing the audit preset and restart use stay.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("l1-pin: dashboard source readable", #src > 0)
  check("l1-pin: FX.listSkills enumerator", src:find("function FX.listSkills()", 1, true) ~= nil)
  check("l1-pin: listSkills uses core parser", src:find("core.parseSkillFrontmatter", 1, true) ~= nil)

  -- spawnSession threads agentOpts -> spawnExtraFlags (via opts.*)
  check("l1-pin: spawnSession takes agentOpts",
        src:find("function FX.spawnSession(editor, project, task, permissionMode, providerId, agentOpts, isNew, modelOverride)", 1, true) ~= nil)
  check("l1-pin: opts.appendSystemPrompt threaded", src:find("opts.appendSystemPrompt = agentOpts.appendSystemPrompt", 1, true) ~= nil)
  check("l1-pin: opts.mcpConfigPath threaded", src:find("opts.mcpConfigPath = agentOpts.mcpConfigPath", 1, true) ~= nil)
  -- 2026-11-19: the provider argument is nil now (the dialog's provider choice was removed)
  check("l1-pin: spawn passes agentOpts", src:find("      nil, agentOpts, false)", 1, true) ~= nil)
  check("l1-pin: spawn_agent ledger event (the audit preset)", src:find('type = "spawn_agent"', 1, true) ~= nil)
end

-- ---- L2 named policy bundles: their pins went with them (2026-11-19, requirement change; see
-- "Policy bundles and autopilot are gone") ----

-- ---- L3 pins: template {{var}} render wiring (dashboard) -------------------
-- cc-core owns the render (no JS render twin); these guard the FX handler +
-- panel JS round-trip + the no-auto-send insert discipline against unwiring.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("l3-pin: dashboard source readable", #src > 0)
  -- 2026-11-19, REQUIREMENT CHANGE: the L3 template pins went with prompt templates (see "Prompt
  -- templates are gone"); this block's later pins stay.
  -- 2026-11-19, REQUIREMENT CHANGE: the task queue was removed (see "The task queue, auto-feed and project
  -- routing are gone"); the L4 pins (@role:/@all: routing, applyGroups before the
  -- router, sequential mode, per-task timing and its reaping) went with it.
  -- L5 Inc 1: error-reason taxonomy — tile carries the cause, badge + fresh-edge ledger
  check("l5-pin: tile carries error_reason", src:find("it.error_reason = err.reason", 1, true) ~= nil)
  check("l5-pin: cause badge on the error tile", src:find("it.error_reason.replace(/_/g", 1, true) ~= nil)
  check("l5-pin: error cause ledgered on the fresh edge",
        src:find('type = "error", reason = it.error_reason', 1, true) ~= nil)
  -- 2026-09-28: a transcript-derived error keeps Claude Code's own kind too (rate_limit, ...)
  check("a transcript-derived error keeps Claude Code's error kind", src:find("it.error_kind = err.kind", 1, true) ~= nil)
  -- L5 Inc 2: plan/TODO on the detail panel, loaded on selection via core.planFromTranscript
  check("l5-pin: plan handler", src:find('a == "plan"') ~= nil)
  check("l5-pin: plan via cc-core", src:find("core.planFromTranscript(tail)", 1, true) ~= nil)
  check("l5-pin: plan requested on selection", src:find('if(key) send("plan", key)', 1, true) ~= nil)
  check("l5-pin: ccPlan + renderPlan", src:find("window.ccPlan = function(key, data)", 1, true) ~= nil
        and src:find("function renderPlan()", 1, true) ~= nil)
  check("l5-pin: d-plan element", src:find('id="d-plan"', 1, true) ~= nil)
  check("l5-pin: plan text esc()'d (XSS sink)", src:find("esc(d.plan)", 1, true) ~= nil)
  -- L5 Inc 3: auto-title (off by default) — cached per projectKey, manual relabel wins
  check("l5-pin: autotitle persistence", src:find("function FX.loadAutoTitles()", 1, true) ~= nil
        and src:find("function FX.saveAutoTitles(map)", 1, true) ~= nil)
  check("l5-pin: autotitle loaded at startup", src:find("autoTitles = FX.loadAutoTitles()", 1, true) ~= nil)
  check("l5-pin: autotitle pass uses cc-core", src:find("core.deriveAutoTitle(it.last_prompt, 48)", 1, true) ~= nil)
  check("l5-pin: autotitle gated off by default", src:find('core.config(cfg, "autoTitle.enabled", false)', 1, true) ~= nil)
  check("l5-pin: name precedence label>autoTitle>name",
        src:find("esc(it.label || it.autoTitle || it.name)", 1, true) ~= nil)
  -- L5 Inc 4: loop-detection watchdog (off by default) — reuses the tail, ⟳ badge, once/episode
  check("l5-pin: loop detection via cc-core",
        src:find("core.isLooping(core.transcriptToolSigs(tail, loopRepeats + 2), loopRepeats)", 1, true) ~= nil)
  check("l5-pin: loop gated off by default", src:find('core.config(cfg, "escalation.loop.enabled", false)', 1, true) ~= nil)
  check("l5-pin: loop ledger once per episode", src:find("loopAlerted[it.key] = true", 1, true) ~= nil)
  check("l5-pin: loop alerted reaped", src:find("core.reapUnbacked(loopAlerted, newPrev)", 1, true) ~= nil)
  check("l5-pin: loop tile badge", src:find("⟳ looping", 1, true) ~= nil)
  -- L5 Inc 5: OS-native banners (off by default) via core.notifyDecision + FX.notify (hs.notify)
  check("l5-pin: FX.notify wraps hs.notify", src:find("function FX.notify(title, text, opts)", 1, true) ~= nil
        and src:find("hs.notify.new(function()", 1, true) ~= nil)
  -- REQUIREMENT CHANGE 2026-09-10: + the session's origin folder (see #28-pin below).
  check("l5-pin: notify click jumps to session", src:find("focusProject(it.name, it.cwd, it.editor, true, { origin = it.originDir })", 1, true) ~= nil)
  -- 2026-09-10: every window lookup tries the folder the session STARTED in first --
  -- after EnterWorktree a session's name is the worktree's, but it lives in its origin
  -- window (behaviour: core.test.lua "A session that entered a worktree ...").
  check("origin-pin: the tick stamps each session's origin folder", src:find("  FX.annotateOrigins(list)", 1, true) ~= nil)
  check("origin-pin: jump and every keystroke path pass the origin to focusProject",
        src:find("return focusProject(target.name, target.cwd, target.editor, true, { origin = target.origin })", 1, true) ~= nil
        and select(2, src:gsub("target.editor, nil, { origin = target.origin }", "")) == 3
        and src:find("origin = opts and opts.origin })", 1, true) ~= nil)
  check("l5-pin: banner decision via cc-core", src:find("core.notifyDecision(pv.status, it, cfg)", 1, true) ~= nil)
  check("l5-pin: banner gated off by default", src:find('core.config(cfg, "notifications.banner.onApproval", false)', 1, true) ~= nil)
  -- L6: the event-callback rule engine's pins went with automation rules (2026-11-19, requirement
  -- change; see "Automation rules are gone"). L6 Inc 3's automation result ledger below stays.
  -- L6 Inc 3: automation result ledger — outcome field + the previously-silent blocked branch
  -- R1-22: outcome reflects the REAL launch (ok on a real spawn, dryrun on the no-op),
  -- and the dead tile is dropped only when a launch actually happened.
  check("l6-pin: auto_respawn outcome gated on real launch",
        src:find('outcome = launched and "ok" or "dryrun"', 1, true) ~= nil)
  check("r1-22-pin: removeStatus gated on a real launch (no vanish on dry-run)",
        src:find("if launched then", 1, true) ~= nil)
  check("r1-22-pin: spawnSession returns false on a dry-run no-op",
        src:find("return false  -- R1-22:", 1, true) ~= nil)
  check("l6-pin: blocked respawn now ledgered", src:find('type = "auto_respawn_blocked", outcome = "skipped"', 1, true) ~= nil)
  check("l6-pin: auto_continue outcome from delivery",
        src:find('outcome = (acted == "continue") and "ok" or "skipped"', 1, true) ~= nil)
  -- L6 review fix: manual continue is ledgered POST-dispatch, gated on delivery (not eager)
  check("l6-pin: manual continue gated ledger",
        src:find('type = "continue", outcome = (acted == "continue") and "ok" or "skipped"', 1, true) ~= nil)
  check("l6-pin: no eager continue ledger", src:find('ledgerFor(item, { type = "continue" })', 1, true) == nil)
  -- 2026-09-28: Shepherd's own automated sends are marked [shepherd] (core.promptOrigin tells them
  -- from Adam's); his own Continue click still types a plain "continue".
  check("auto-continue types a [shepherd]-marked continue",
        src:find('core.handleAction(FX, ct, "continue", core.shepherdSays("continue"))', 1, true) ~= nil)
  -- (a rule's continue and nudge were marked too; they went with automation rules, 2026-11-19)
  check("the self-summary prompt is marked too",
        src:find("{ text = core.shepherdSays(core.summaryPrompt(su)) }", 1, true) ~= nil)
  -- 2026-09-28: a finished tile says how its last turn ended: read from the tail on the done edge,
  -- ledgered once, reaped with the tile, shown after the status word on the card and its row.
  check("each tick labels a finished tile's last turn", src:find("FX.stepTurnLabel(it, pv, ledgerOn)", 1, true) ~= nil)
  check("the label is read from the transcript tail",
        src:find("core.turnEvidence(FX.readTail(it.transcript_path, FX.TURN_TAIL_BYTES)", 1, true) ~= nil)
  check("a fresh label is ledgered as turn_outcome", src:find('type = "turn_outcome", label = label', 1, true) ~= nil)
  check("a vanished tile's label is reaped", src:find("core.reapUnbacked(FX._turnLabel, newPrev)", 1, true) ~= nil)
  check("the card says how the turn ended", src:find("return (LABELS[st] || st) + turnTail(it);", 1, true) ~= nil)
  check("...and so does its Instances row", src:find('(LABELS[im.status] || "Idle") + turnTail(im)', 1, true) ~= nil)
  -- L7 routines: the firing engine and the board's pins went with routines (2026-11-19, requirement
  -- change; see "Routines are gone").
  -- L3 templates editor: gone with prompt templates (2026-11-19, requirement change)
  -- L1 agents registry editor: gone with agent profiles (2026-11-19, requirement change)
  -- L2 policy bundle/attachment editor (deferred polish): edits cc-config.json policies
  -- (the L2 policy editor's pins went with policy bundles, 2026-11-19 -- requirement change)
  -- L6 rules editor, triggers and processors: gone with automation rules (2026-11-19, requirement change)
  -- L5 observability batch: Settings toggles (autoTitle/loop/banner) + hooks inspector
  check("l5b-pin: autoTitle toggle populated", src:find('cv(cfg,"autoTitle.enabled",false)', 1, true) ~= nil)
  check("l5b-pin: loop toggle populated", src:find('cv(cfg,"escalation.loop.enabled",false)', 1, true) ~= nil)
  check("l5b-pin: banner toggles populated", src:find('cv(cfg,"notifications.banner.onApproval",false)', 1, true) ~= nil)
  check("l5b-pin: toggles persisted (escalation.loop)", src:find('loop: { enabled: ck("s-loop-en")', 1, true) ~= nil)
  check("l5b-pin: toggles persisted (autoTitle/notifications)",
        src:find('autoTitle: { enabled: ck("s-autotitle") }', 1, true) ~= nil
        and src:find('notifications: { banner:', 1, true) ~= nil)
  check("l5b-pin: hooks inspector bridge", src:find('a == "inspect-hooks"', 1, true) ~= nil)
  check("l5b-pin: hooks via core.parseHookInventory", src:find("core.parseHookInventory(settings)", 1, true) ~= nil)
  check("l5b-pin: gate timeout check", src:find("core.gateHookTimeoutOk(inv, 130)", 1, true) ~= nil)
  check("l5b-pin: ccHooks render fn", src:find("function ccHooks(inv, gate, path)", 1, true) ~= nil)
  -- L5 detail-panel tab strip (keystone): tabs from core.DETAIL_TABS, localStorage
  -- bridge keyed by projectKey, lazy Timeline fetch, pin/unpin menu.
  check("l5tab-pin: DETAIL_TABS injected single-source",
        src:find("__DETAIL_TABS__", 1, true) ~= nil
        and src:find('HTML:gsub("__DETAIL_TABS__"', 1, true) ~= nil)
  -- R3-10: NARRATE (emoji+verb) is single-sourced via __NARRATE__; the JS evDesc twin
  -- derives emoji + label from it (evEmoji/evVerb), and the hand-maintained EV_VERB/EV_EMOJI
  -- partial maps are GONE so they can't drift from cc-core.lua NARRATE.
  check("r3-10-pin: NARRATE injected single-source",
        src:find("var NARRATE = __NARRATE__;", 1, true) ~= nil
        and src:find('HTML:gsub("__NARRATE__"', 1, true) ~= nil)
  check("r3-10-pin: evDesc derives emoji+label from NARRATE (no EV_VERB/EV_EMOJI maps)",
        src:find("function evVerb(t)", 1, true) ~= nil
        and src:find("var label = evVerb(e.type);", 1, true) ~= nil
        and src:find("var EV_VERB = {", 1, true) == nil
        and src:find("var EV_EMOJI = {", 1, true) == nil)
  check("l5tab-pin: tab bar + panels markup", src:find('<div id="d-tabs">', 1, true) ~= nil
        and src:find('class="d-panel" data-tab="activity"', 1, true) ~= nil
        and src:find('class="d-panel" data-tab="changes"', 1, true) ~= nil)   -- 2026-11-17: queue's panel was pruned
  check("l5tab-pin: JS mirrors core.normalizeTabState", src:find("function normalizeTabStateJS(raw)", 1, true) ~= nil)
  check("l5tab-pin: localStorage keyed by projectKey",
        src:find('return "cc-detailTabs-" + pk', 1, true) ~= nil
        and src:find("function projectKeyOf(it)", 1, true) ~= nil)
  check("l5tab-pin: tab state restored on selection", src:find("loadTabState(key)", 1, true) ~= nil)
  -- the inline timeline went with the Rewind tab it was folded into (pruned 2026-11-17)
  check("l5tab-pin: default tab can't be unpinned", src:find('if(id === "activity") return;', 1, true) ~= nil)
  -- adversarial-review fixes (round 1): dedup in-flight timeline fetch, DOM-safe
  -- tab menu (no inline-handler id interpolation), empty-state notes, JS/Lua parity.
  check("l5tab-fix: tab menu built DOM-safe (no inline onchange interpolation)",
        src:find("cb.onchange = function(){ toggleTabPinned(t.id); }", 1, true) ~= nil
        and src:find('onchange="toggleTabPinned(', 1, true) == nil)
  check("l5tab-fix: empty-state notes for active-but-empty tabs",
        src:find("No gate decisions recorded for this session yet", 1, true) ~= nil
        and src:find("No token usage recorded for this session yet", 1, true) ~= nil)
  check("l5tab-fix: normalizeTabStateJS canonical map form (matches Lua)",
        src:find("function normalizeTabStateJS(raw)", 1, true) ~= nil
        and src:find("if(ru[k]===true && valid[k] && k!==def) unp[k]=true;", 1, true) ~= nil)
  -- #2 git Changes tab: panel markup, lazy fetch via FX.gitStatus/Diff, per-file
  -- diff expand, run-from-root, capped diff, remote/no-repo guards.
  check("l5chg-pin: changes panel markup", src:find('class="d-panel" data-tab="changes"', 1, true) ~= nil
        and src:find('<div id="d-changes">', 1, true) ~= nil)
  check("l5chg-pin: status + diff bridge handlers",
        src:find('a == "detail-changes"', 1, true) ~= nil and src:find('a == "detail-diff"', 1, true) ~= nil)
  check("l5chg-pin: parses status via core.parseGitStatus",
        src:find("core.parseGitStatus(FX.gitStatus(root)", 1, true) ~= nil)
  check("l5chg-pin: runs git from the repo ROOT (path parity)",
        src:find("FX.gitRoot(it.cwd) or nil", 1, true) ~= nil)
  -- semantic anchors (not the exact byte count) so harmless refactors don't break the test
  check("l5chg-pin: diff output is capped", src:find("head -c", 1, true) ~= nil)
  check("l5chg-pin: remote + no-repo guarded",
        src:find("reply({ remote = true })", 1, true) ~= nil
        and src:find("reply({ noRepo = true })", 1, true) ~= nil)
  check("l5chg-pin: lazy fetch (not on tick) + stale guard",
        src:find('send("detail-changes", selectedKey)', 1, true) ~= nil
        and src:find("if(CHANGES.key !== selectedKey){ box.innerHTML", 1, true) ~= nil)
  check("l5chg-pin: per-file diff fetch on expand",
        src:find('send("detail-diff", selectedKey, f.path)', 1, true) ~= nil)
  -- #2 review fixes (semantic anchors, not verbatim shell strings): status is
  -- porcelain v1 in -z mode, verbatim paths, byte-capped; ccDetailChanges guarded.
  check("l5chg-fix: status is porcelain v1 -z, verbatim, capped",
        src:find("porcelain=v1", 1, true) ~= nil and src:find("quotepath=false", 1, true) ~= nil
        and src:find("status --porcelain=v1 -z", 1, true) ~= nil)
  check("l5chg-fix: ccDetailChanges entry stale guard",
        src:find("window.ccDetailChanges = function(key, data){", 1, true) ~= nil
        and src:find("if(key !== selectedKey) return;", 1, true) ~= nil)
  -- leaderboard review: rename-aware diff (orig forwarded from the cached file set)
  -- + detail-diff validates the bridge path against that set (no --no-index arbitrary read).
  check("l5chg-rev: rename-aware diff via orig",
        src:find("function FX.gitDiff(root, file, orig)", 1, true) ~= nil
        and src:find("diff HEAD -M --no-color", 1, true) ~= nil)
  check("l5chg-rev: detail-diff validates path via pure core.resolveDiffTarget",
        src:find("core.resolveDiffTarget(gitChangeFiles[key], file)", 1, true) ~= nil
        and src:find("not okPath then reply", 1, true) ~= nil)
  check("l5chg-rev: detail-changes caches the authoritative file set",
        src:find("gitChangeFiles[key] = allowed", 1, true) ~= nil)
  -- observed-from-console fix: the official-usage poll logs only on STATUS CHANGE
  -- (a persistent -1/401 was spamming every 180s); the pure decision lives in
  -- core.officialUsageStep (behavior-tested, incl. the decodable-body gating), the
  -- callback just decodes the body and wires it in one call.
  check("usagelog-fix: official fetch uses pure core.officialUsageStep(prev,status,bodyOk)",
        src:find("core.officialUsageStep(lastOfficialStatus, status, bodyOk)", 1, true) ~= nil
        and src:find("official usage recovered (HTTP 200)", 1, true) ~= nil)
  -- fable-usage: per-model weekly rows (Fable + any future scoped model) from the OAuth
  -- limits[] surface. The show-gate AND the legacy-Sonnet de-dup are decided in pure,
  -- unit-tested core (core.modelLimitRowsToShow, incl. the versioned-name prefix match),
  -- so the callback enriches the payload once and the footer is a thin renderer.
  check("fable-usage: payload enriched via pure core.modelLimitRowsToShow",
        src:find("j.modelRows = core.modelLimitRowsToShow(j)", 1, true) ~= nil)
  check("fable-usage: footer iterates the render-ready o.modelRows",
        src:find("o.modelRows && o.modelRows.length", 1, true) ~= nil)
  check("fable-usage: renders a Weekly · <model> bar (Fable when active)",
        src:find('pctBarRow("Weekly · " + ml.model', 1, true) ~= nil)
  -- the JS-side show/dedup logic is GONE (moved to core) -- guard against it creeping back
  check("fable-usage: no JS-side show/dedup remains (decided in core)",
        src:find("ml.model.toLowerCase()", 1, true) == nil
        and src:find("o.modelLimits", 1, true) == nil)
  -- pctBarRow HTML-escapes its label: the Weekly·<model> row interpolates an
  -- Anthropic-supplied display_name into innerHTML (defense in depth).
  check("fable-usage: pctBarRow escapes its label before innerHTML",
        src:find('String(lbl).replace(/[&<>"]/g', 1, true) ~= nil
        and src:find('<span class="lbl">\'+l+\'</span>', 1, true) ~= nil)
  -- limit-guard: the plan-limit warning wiring. Decision is pure+tested
  -- (core.usageLimitAlerts); the callback owns the effects (one OS notification +
  -- ledger event per window crossing) and the memo lives on FX (200-local ceiling).
  check("limit-guard: memo on FX, not a new top-level local",
        src:find("FX._usageAlertFired = {}", 1, true) ~= nil)
  check("limit-guard: decision via pure core.usageLimitAlerts with the FX memo",
        src:find("core.usageLimitAlerts(j, FX._usageAlertFired", 1, true) ~= nil)
  check("limit-guard: config-gated (default ON) with a tunable threshold",
        src:find('core.config(cfg, "usage.limitAlerts.enabled", true)', 1, true) ~= nil
        and src:find('core.config(cfg, "usage.limitAlerts.thresholdPct", 90)', 1, true) ~= nil)
  check("limit-guard: fires an OS notification and a usage_limit ledger event",
        src:find('FX.notify("Claude plan: " .. a.label', 1, true) ~= nil
        and src:find('type = "usage_limit", window = a.key', 1, true) ~= nil)
  -- #3 export session archive: bridge handler, transcript cp (verbatim, large-safe),
  -- meta via core, ledger event, two entry points (detail button + ctx-menu).
  check("l5exp-pin: export-session handler", src:find('a == "export-session"', 1, true) ~= nil)
  check("l5exp-pin: meta assembled via core", src:find("core.sessionExportMeta(it, res.events", 1, true) ~= nil
        and src:find("core.sessionExportBasename(it, now)", 1, true) ~= nil)
  check("l5exp-pin: transcript copied verbatim via cp (large-safe)",
        src:find('hs.execute("cp -- " .. s', 1, true) ~= nil)
  check("l5exp-pin: ledgers a session_export action",
        src:find('type = "session_export"', 1, true) ~= nil)
  check("l5exp-pin: detail-panel Export button + fn",
        src:find('id="b-export"', 1, true) ~= nil and src:find('send("export-session", selectedKey)', 1, true) ~= nil)
  check("l5exp-pin: ctx-menu Export entry", src:find('title = "Export session…"', 1, true) ~= nil)
  check("l5exp-pin: export dir constant", src:find("/.claude/cc-exports", 1, true) ~= nil)
  -- #3 review fixes: success verified by real meta.json existence (no phantom
  -- ledger on write failure) + re-exports uniquified (no silent overwrite).
  check("l5exp-fix: success verified via meta.json existence",
        src:find('local ok = hs.fs.attributes(dir .. "/meta.json") ~= nil', 1, true) ~= nil)
  check("l5exp-fix: export failure surfaced", src:find("export FAILED", 1, true) ~= nil)
  -- #3 review round 2: uniquify via pure core.uniquifyName; ledger the resolved
  -- name (not the bare basename); meta.transcript reflects the ACTUAL copy.
  check("l5exp-rev: uniquify via pure core.uniquifyName",
        src:find("core.uniquifyName(basename, function(c)", 1, true) ~= nil)
  check("l5exp-rev: ledgers the uniquified name (matches folder)",
        src:find('dir = out.name', 1, true) ~= nil)
  check("l5exp-rev: meta.transcript reflects actual copy",
        src:find('meta.transcript = (hs.fs.attributes(dir .. "/transcript.jsonl") ~= nil)', 1, true) ~= nil)
  check("l5exp-rev: exportSession takes the meta table (sets transcript itself)",
        src:find("FX.exportSession(it, basename, meta)", 1, true) ~= nil)
  -- #4 post-run self-summary + onAutoApproved banner
  check("l5sum-pin: Settings toggles populated + persisted",
        src:find('cv(cfg,"summary.enabled",false)', 1, true) ~= nil
        and src:find('summary: { enabled: ck("s-summary-en") }', 1, true) ~= nil
        and src:find('onAutoApproved: ck("s-banner-auto")', 1, true) ~= nil)
  check("l5sum-pin: self-summary fires on fresh done edge via core",
        src:find("core.stepSelfSummary(summaryState, it", 1, true) ~= nil
        and src:find('prevStatus = pv and pv.status or nil', 1, true) ~= nil)
  -- 2026-09-28 requirement change: the summary prompt now carries Shepherd's mark; same chokepoint.
  -- REQUIREMENT CHANGE 2026-09-28 (unit 11): reached through FX.typeWhenReady, which asks
  -- core.readyToType and then dispatches through dispatchSerialized itself.
  check("l5sum-pin: summary typed via serialized chokepoint",
        (src:match("function FX%.typeWhenReady%(it, typist, fn, opts%)(.-)\nend\n") or "")
          :find("dispatchSerialized(it, typist, function()", 1, true) ~= nil
        and src:find('FX.typeWhenReady(su, "summary", function()', 1, true) ~= nil
        and src:find("FX.pasteIntoWindow(winTarget(su), { text = core.shepherdSays(core.summaryPrompt(su)) })", 1, true) ~= nil)
  -- review fix: the summary ledger is delivery-gated (only when the paste landed).
  check("l5sum-fix: summary ledger gated on delivery",
        src:find("if landed and ledgerOn then ledgerFor(su", 1, true) ~= nil)
  -- review fix: delivery promotion goes through pure core.promoteSummary (land->fired,
  -- miss->clear-pending-retry); the summary-OFF branch clears the guard (no orphan).
  -- Loosened anchors (no embedded whitespace/comment) so a reflow doesn't break them.
  check("l5sum-fix: promotion via pure core.promoteSummary",
        src:find("core.promoteSummary(summaryState, su.key, landed and true or false)", 1, true) ~= nil)
  check("l5sum-fix: feature-off clears the guard (no orphaned pending)",
        src:find("summaryState.fired[it.key] = nil; summaryState.pending[it.key] = nil", 1, true) ~= nil)
  check("l5sum-pin: onAutoApproved edge observes first sighting (no false alarm)",
        src:find("core.newestAutoApprove(ledgerSnapshot(), it.session_id)", 1, true) ~= nil
        and src:find("autoApproveFired[it.key] = newest", 1, true) ~= nil)
  -- review fix: onAutoApproved excludes remote/stale (parity with shouldSummarize)
  check("l5sum-fix: onAutoApproved excludes remote/stale + needs ledger + prev",
        src:find("if autoApprovedBannerOn and ledgerOn and pv ~= nil and not it.remote and not it.stale", 1, true) ~= nil)
  -- review fix: the per-key reaps are single-sourced through pure core.reapUnbacked
  -- (behavior-tested), so the unbounded-growth guard can't drift per table.
  check("l5sum-pin: new per-key state is reaped via core.reapUnbacked (no leak)",
        src:find("core.reapUnbacked(autoApproveFired, newPrev)", 1, true) ~= nil
        and src:find("core.reapUnbacked(summaryState.fired, newPrev)", 1, true) ~= nil
        and src:find("core.reapUnbacked(summaryState.pending, newPrev)", 1, true) ~= nil
        and src:find("core.reapUnbacked(gitChangeFiles, newPrev)", 1, true) ~= nil)
  -- R1-23: the auto-continue / respawn state tables are reaped too (no slow leak for
  -- a tile pruned/abandoned while still in error/respawn state).
  check("r1-23-pin: autoContinueState.since reaped (tile-key)",
        src:find("core.reapUnbacked(autoContinueState.since, newPrev)", 1, true) ~= nil)
  check("r1-23-pin: respawnAttempts + autoContinueState.attempts reaped (budgetKey)",
        -- R2-21: reaped against the live budgetKey set (per-window), not bare projectKey
        src:find("core.reapUnbacked(respawnAttempts, liveBudgetKeys)", 1, true) ~= nil
        and src:find("core.reapUnbacked(autoContinueState.attempts, liveBudgetKeys)", 1, true) ~= nil)
  check("r2-23-pin: watchdog + draining reaped on tile vanish",
        src:find("core.reapUnbacked(watchdog, newPrev)", 1, true) ~= nil
        and src:find("core.reapUnbacked(draining, newPrev)", 1, true) ~= nil)
  -- (R3-20's routePending + starved* reaps went with the task queue, 2026-11-19 -- requirement change)
  -- R3-24: refresh() has a re-entrancy guard (a kitty feed's waitUntilExit pumps the loop)
  check("r3-24-pin: refresh re-entrancy guard",
        src:find("if FX._refreshBusy then return end", 1, true) ~= nil
        and src:find("local ok, err = pcall(FX._refreshBody)", 1, true) ~= nil)
  -- R3-07: spawn ladders reserve a slot on the SHARED injection tail (so a concurrent
  -- dispatched paste queues behind them) and re-assert focus right before each task
  -- paste/type beat (so a focus theft mid-ladder skips rather than typing into the
  -- wrong window). The worst-case reservation comes from the pure core.spawnLadderWorst.
  check("r3-07-pin: spawnEditorWindow reserves a shared-tail slot for the ladder",
        src:find("spawnDelay, injectionTailAt = core.staggerSlot(", 1, true) ~= nil
        and src:find("core.spawnLadderWorst(spec)", 1, true) ~= nil)
  check("r3-07-pin: ladder entry beats are offset by spawnDelay",
        src:find("delay = 3.0 + spawnDelay", 1, true) ~= nil
        and src:find("termDriveBeats(3.0 + spawnDelay)", 1, true) ~= nil
        and src:find("sched(2.0 + spawnDelay, poll)", 1, true) ~= nil)
  -- REQUIREMENT CHANGE 2026-09-10: the re-assert calls also carry spawnMatch (no
  -- ancestor folders); the pinned behaviour -- re-assert, then gate on the result -- is unchanged.
  check("r3-07-pin: warm + terminal task beats re-assert focus before paste/type",
        src:find("warmMatched = focusProject(name, proj, spec.editor, true, spawnMatch)\n        if warmMatched == false then", 1, true) ~= nil
        and src:find("termMatched = focusProject(name, proj, spec.editor, true, spawnMatch)\n          if termMatched == false then\n            print(\"[cc-orch] vscode terminal: no window match on re-assert", 1, true) ~= nil)
  -- Every window match in the spawn ladder skips ancestors: no unthreaded call survives.
  check("sibling-pin: no spawn-ladder focusProject call can accept a parent folder's window",
        src:find("focusProject(name, proj, spec.editor, true)", 1, true) == nil
        and src:find("focusProject(name, proj, spec.editor, false)", 1, true) == nil)
  -- One matcher: focusProject and hasEditorWindowFor both delegate to core.pickWindow.
  check("sibling-pin: focusProject and hasEditorWindowFor share core.pickWindow",
        src:find("local idx, how, needle = core.pickWindow(titles, name, cwd, os.getenv(\"USER\"),", 1, true) ~= nil
        and src:find("return core.pickWindow(titles, name, cwd, os.getenv(\"USER\"),\n    { editor = editor, ancestors = false }) ~= nil", 1, true) ~= nil
        and src:find("title:find(needle, 1, true) then", 1, true) == nil)
  -- #5 PR/MR status per tile (gh-backed, status-only)
  check("l5pr-pin: gh self-gates (resolveBin, absent -> false)",
        src:find("ghBinPath = (p and hs.fs.attributes(p)) and p or false", 1, true) ~= nil)
  check("l5pr-pin: async gh poll (hs.task) parses via core, planned by core.prPollPlan",
        src:find("function FX.ghPrStatus(root)", 1, true) ~= nil
        and src:find("core.parsePrStatus(stdout)", 1, true) ~= nil
        and src:find("core.prPollPlan(cached, inflight, now", 1, true) ~= nil)
  -- review fix (both leaderboard reviews): a HUNG gh (callback never fires) used to latch
  -- prStatusTasks[root] forever, making the short-retry window dead code. core.prPollPlan
  -- now flags a stale in-flight task and FX terminates it before re-polling. The retry
  -- behavior itself is behavior-tested in core.test (prpoll: hung gh ... kills + re-polls).
  -- R1-27: bridgeSync has a timeout backstop so a never-returning rsync task can't
  -- pin b.running forever and permanently starve that host's sync.
  check("bridge-pin: bridgeSync arms a per-host timeout backstop",
        src:find("b.timeoutTimer = hs.timer.doAfter(backstop", 1, true) ~= nil)
  check("bridge-pin: backstop terminates a wedged task + frees the slot",
        src:find("sync timed out -- task wedged, slot freed", 1, true) ~= nil)
  check("bridge-pin: backstop cancelled on normal exit",
        src:find("R1-27: cancel the timeout backstop on a real exit", 1, true) ~= nil)
  -- R1-38: a terminated/superseded folder scan's late exit callback must not clobber a
  -- good folderIndex with an empty one (ownership compare against the live slot).
  check("r1-38-pin: folder-scan exit callback guards against a terminated/superseded scan",
        src:find("if folderScanTask ~= myTask then pcall(os.remove, outFile); return end", 1, true) ~= nil)
  check("l5pr-fix: hung gh task is terminated before re-poll (slot reclaimed)",
        src:find("if plan.killStale and inflight and inflight.task then", 1, true) ~= nil
        and src:find("inflight.task:terminate()", 1, true) ~= nil
        and src:find("local PR_RETRY_TTL = 20", 1, true) ~= nil)
  -- review fix: a data-aware hung deadline is passed to the planner (the cold-vs-had-data
  -- mapping is the dashboard wiring; the deadline BEHAVIOR is covered by core.test prpoll).
  -- Loose pins (survive a reword): the value is wired as `deadline =` and is data-aware.
  check("l5pr-fix: data-aware hung deadline wired into the poll plan",
        src:find("deadline = hungTtl", 1, true) ~= nil
        and src:find("PR_HUNG_TTL", 1, true) ~= nil
        and src:find("cached.data ~= nil", 1, true) ~= nil)
  check("l5pr-pin: runs gh in the repo root, status-only fields",
        src:find("t:setWorkingDirectory(root)", 1, true) ~= nil
        and src:find('"number,state,url,title,isDraft"', 1, true) ~= nil)
  check("l5pr-pin: annotated only for local tiles when enabled",
        src:find("if prOn and not it.remote and it.cwd", 1, true) ~= nil
        and src:find("it.pr = FX.prDataForRoot(proot)", 1, true) ~= nil)
  -- review fix: badge click reads the tile's data-key (NOT an interpolated key) so a
  -- cwd/key with a quote can't break out of the inline handler.
  check("l5pr-fix: badge click reads data-key (no key interpolation)",
        src:find('onclick="openPr(event)"', 1, true) ~= nil
        and src:find('tile.getAttribute("data-key")', 1, true) ~= nil)
  -- review fix: openPr depends on the .tile carrying an esc'd data-key -- pin the WRITE
  -- site (the tile render) so a markup refactor that drops/renames it fails here instead
  -- of silently breaking every badge click.
  check("l5pr-fix: tile render emits an esc'd data-key for badge clicks",
        src:find("data-key=\"'+esc(it.key)", 1, true) ~= nil)
  -- 2026-09-10: a grid rebuild between a press's mousedown and mouseup detached the tile,
  -- dropping its inline click/dblclick (the jump and the select). Presses are decided at
  -- mousedown by one listener on the persistent #grid (behaviour: tests/tile-dblclick.test.js
  -- + tests/tile-press.browser.test.js); these pin the wiring those tests can't see.
  check("tile-press-pin: a tile carries no inline click or dblclick handler",
        src:find("ondblclick=\"send(\\'focus\\'", 1, true) == nil
        and src:find("onclick=\"selectTile(\\'", 1, true) == nil)
  check("tile-press-pin: one mousedown listener on the persistent #grid decides presses",
        src:find('document.getElementById("grid").addEventListener("mousedown", onGridMouseDown);', 1, true) ~= nil)
  check("tile-press-pin: the key is read from the live node's data-key at press time",
        src:find('var key = tile.getAttribute("data-key");\n      if(!key) return;', 1, true) ~= nil)
  check("tile-press-pin: the PR badge owns its own press (data-nodbl)",
        src:find('data-nodbl onclick="openPr(event)"', 1, true) ~= nil)

  -- ---- Project stacks: the wiring the behavioural tests can't see (2026-09-10) ----
  -- behaviour: core.test.lua (identity, lead, worktrees, payload), tests/stack-fold.test.js
  -- (fold + card extras), tests/tile-dblclick.test.js (stack pairing).
  check("stacks-pin: a card double-click jumps via focus-group with its visible members",
        src:find('send("focus-group", stack, JSON.stringify(cardKeysFor(stack)))', 1, true) ~= nil)
  check("stacks-pin: a card pairs its double-click on the stack (a lead change mid-pair still counts)",
        src:find("tileDblStep(tileDblState, stack || key, Date.now(), e.detail, nodbl)", 1, true) ~= nil)
  check("stacks-pin: focus-group picks from fresh state and goes through dispatchSerialized",
        src:find('local lead = core.rankInstances(members, FX.seenAt(), (FX._stackLeads or {})[sk])[1]', 1, true) ~= nil
        and src:find('dispatchSerialized(lead, "focus", function() core.handleAction(FX, lead, "focus") end)', 1, true) ~= nil)
  do
    local iGroup = src:find('if a == "focus-group" then', 1, true)
    local iOpen  = src:find('if a == "open-worktree" then', 1, true)
    -- the GENERIC session-key lookup (action branches above it carry their own copies)
    local iByKey = src:find("for unknown key \" .. tostring(payload.v))", 1, true)
    check("stacks-pin: stack-keyed actions are handled before the session-key lookup",
          iGroup and iOpen and iByKey and iGroup < iByKey and iOpen < iByKey or false)
  end
  check("stacks-pin: Open spawns only after the repo-listing verdict",
        src:find("local ok, why = core.openWorktreeVerdict(wts, target, live, {", 1, true) ~= nil
        and src:find("local launched = FX.spawnSession(editor, target, nil, nil, nil, nil, true)", 1, true) ~= nil)
  do
    local iLabels = src:find("core.applyLabelsByCwd(list, labels)", 1, true)
    local iAnn    = src:find("  FX.annotateStacks(list, labels, cfg)", 1, true)
    local iDup    = src:find("local dupKeys = core.dupStackKeys(list)", 1, true)
    local iPart   = src:find("shownList, hiddenList, stale = core.partitionHidden(list, hiddenMap)", 1, true)
    local iRank   = src:find("FX._stackLeads = core.stackInstances(shownList, FX.seenAt(), FX._stackLeads, hiddenList)", 1, true)
    check("stacks-pin: tick order -- relabels, stack identity, chat titles, hidden split, ranking",
          iLabels and iAnn and iDup and iPart and iRank
          and iLabels < iAnn and iAnn < iDup and iDup < iPart and iPart < iRank or false)
    -- 2026-09-10: a session inside a sibling worktree finds its launch folder via its origin
    local iOrig = src:find("  FX.annotateOrigins(list)", 1, true)
    check("stacks-pin: origins are stamped before stack identity reads them",
          iOrig and iAnn and iOrig < iAnn or false)
  end
  check("stacks-pin: a session's current worktree supplies its branch (tabs in .claude/worktrees/)",
        src:find("cur = FX.currentWorktree(launch, it.cwd, ident)", 1, true) ~= nil
        and src:find("core.applyStackIdentity(it, launch or nil, ident, head, labels, cur)", 1, true) ~= nil)
  check("stacks-pin: the Stream Deck still gets one key per session", src:find("sdRender(shownList)", 1, true) ~= nil)
  check("stacks-pin: new state hangs off FX (the main chunk is at the 200-local cap)",
        src:find("^local stackLeads", 1) == nil and src:find("FX._stackLeads", 1, true) ~= nil
        and src:find("FX._instancesView", 1, true) ~= nil)
  check("stacks-pin: relabel on a card names the repo (the main checkout's key)",
        src:find("local lkey = core.stackLabelKey(item) or item.projectKey or item.cwd", 1, true) ~= nil)
  check("stacks-pin: the right-click menu opens Instances (a reliable native path)",
        src:find('wv:evaluateJavaScript("openInstancesFor(" .. jsString(item.stackKey) .. ")")', 1, true) ~= nil)
  check("stacks-pin: seen state persists (a reload doesn't re-promote finished sessions)",
        src:find('hs.settings.set("ccSeenAt", s)', 1, true) ~= nil and src:find("function FX.seedSeen(list)", 1, true) ~= nil)
  check("stacks-pin: the Instances view drops a reply for a card it left, keeps scroll, reads keys from data attributes",
        src:find("if(!p || !INST.stackKey || p.stackKey !== INST.stackKey) return;", 1, true) ~= nil
        and src:find("body.scrollTop = y;", 1, true) ~= nil
        and src:find('closest("[data-inact]")', 1, true) ~= nil
        and src:find("data-inact=\"focus\" data-k=\"' + esc(im.key)", 1, true) ~= nil)
  check("stacks-pin: the Instances view never rebuilds a row mid-click (press guard)",
        src:find("if(INST.pressing){ INST.deferred = true; return; }", 1, true) ~= nil)
  check("stacks-pin: Esc and a backdrop click close the Instances view",
        src:find('if(ov && ov.classList.contains("show")) closeInstances();', 1, true) ~= nil
        and src:find('onclick="instBackdrop(event)"', 1, true) ~= nil)
  check("stacks-pin: closing the view stops Lua pushing it", src:find('send("close-instances");', 1, true) ~= nil)
  check("stacks-pin: the kill switch strips stack fields (one card per session)",
        src:find('if core.config(cfg, "stacks.enabled", true) == false then', 1, true) ~= nil)
  check("l5pr-pin: open-url validates scheme via pure core.isOpenableUrl",
        src:find("core.isOpenableUrl(url)", 1, true) ~= nil
        and src:find("hs.urlevent.openURL(url)", 1, true) ~= nil)
  check("l5pr-pin: Settings toggle populated + persisted",
        src:find('cv(cfg,"prStatus.enabled",false)', 1, true) ~= nil
        and src:find('prStatus: { enabled: ck("s-pr-en") }', 1, true) ~= nil)
  -- review fixes: gh re-detected if installed later; task retained (GC-safe); the
  -- per-root cache is reaped so it can't grow unbounded across many repos.
  check("l5pr-fix: ghBin re-checks the ABSENT case (TTL)",
        src:find("ghBinPath == false and (os.time() - ghBinAt) > 300", 1, true) ~= nil)
  check("l5pr-fix: gh task retained + timestamped until callback (GC-safe, hung-detectable)",
        src:find("prStatusTasks[root] = { task = t, ts = now }", 1, true) ~= nil
        and src:find("prStatusTasks[root] = nil", 1, true) ~= nil)
  -- review fix: the callback PAINTS only if this task still owns the slot, so a terminated
  -- (stale-killed/reaped) task's late SIGTERM callback can't clobber a fresh poll's data or
  -- re-populate a reaped root. Pin the specific guard (generic '= nil' matches 3 sites).
  check("l5pr-fix: callback drops its result if superseded (no clobber/re-populate)",
        src:find("if not core.prCallbackOwns(prStatusTasks[root], t) then return end", 1, true) ~= nil)
  -- the prune step is behavior-tested via core.reapUnbacked; keep a thin source pin on the
  -- LIVE-SET construction (which stays in the dashboard) + the reapUnbacked wiring, and on
  -- the vanished-root latch TERMINATE (else a hung task ref leaks for a root never re-examined).
  check("l5pr-fix: prStatusByRoot reaped (live-set built from local tiles' git roots)",
        src:find("core.reapUnbacked(prStatusByRoot, liveRoots)", 1, true) ~= nil
        and src:find("local r = FX.gitRoot(it.cwd)", 1, true) ~= nil
        and src:find("if r then liveRoots[r] = true end", 1, true) ~= nil)
  check("l5pr-fix: vanished-root in-flight poll latch is dropped + terminated",
        src:find("next(prStatusByRoot) or next(prStatusTasks)", 1, true) ~= nil
        and src:find("for r, inf in pairs(prStatusTasks) do", 1, true) ~= nil
        and src:find("inf.task:terminate()", 1, true) ~= nil)

  -- ===== #6 host stats + fleet idle-since (read-only, off by default) =====
  -- FX gather self-gates on the toggle + is throttled; ALL derivation is pure core.hostHealth.
  check("host-pin: FX.pollHostStats self-gates on insights.hostStats + throttles",
        src:find("function FX.pollHostStats(force, cfg)", 1, true) ~= nil
        and src:find('core.config(cfg, "insights.hostStats", false)', 1, true) ~= nil
        and src:find("(now - lastHostPoll) < HOST_TTL", 1, true) ~= nil)
  check("host-pin: gathers cpu/mem/disk/uptime/load from hs (each pcall-guarded, derived in core)",
        src:find("hs.host.cpuUsage()", 1, true) ~= nil
        and src:find("hs.host.vmStat()", 1, true) ~= nil
        and src:find("pagesUsedByVMCompressor", 1, true) ~= nil
        and src:find("df -kP / | tail -1", 1, true) ~= nil
        and src:find("kern.boottime", 1, true) ~= nil
        and src:find("lastHostHealth = core.hostHealth(raw,", 1, true) ~= nil)
  check("host-pin: polled once per refresh tick (reuses tick cfg, self-gating + throttled)",
        src:find("FX.pollHostStats(false, cfg)", 1, true) ~= nil)
  check("host-pin: insights handler routes the host attach through pure core.insightsHostAttach (off-omission behavior-tested)",
        src:find("core.insightsHostAttach(insCfg, lastHostHealth, core.fleetIdleSince(lastRenderList or {}, FX.now()))", 1, true) ~= nil
        and src:find("for k, v in pairs(core.insightsHostAttach(", 1, true) ~= nil)
  check("host-pin: insights panel renders the host strip + fleet idle line",
        src:find("var hh = st.host, fi = st.fleetIdle;", 1, true) ~= nil
        and src:find('hostHtml += \'<div class="i-sec">Host', 1, true) ~= nil
        and src:find("Fleet idle for ", 1, true) ~= nil)
  check("host-pin: Settings toggle loaded + persisted",
        src:find('ck("s-ins-host",   cv(cfg,"insights.hostStats",false))', 1, true) ~= nil
        and src:find('hostStats: ck("s-ins-host")', 1, true) ~= nil
        and src:find('id="s-ins-host"', 1, true) ~= nil)
  -- (2026-11-19, requirement change: the starvation alert that noted host pressure went with the task queue)

  -- ===== #7 session-history browser + bulk history management =====
  -- the uncapped read + aggregate + ccHistory push are single-sourced in FX.sendHistory so the
  -- tab and its post-delete refresh can't diverge (e.g. one site capping the read).
  -- 2026-10-04 (F2): FX.sendHistory(reuse) -- the past-session scan's own refresh merges onto the
  -- aggregation the last open read (FX._past.ledger) instead of re-reading a 15MB ledger per pass;
  -- every other caller still reads the whole ledger, in this one place.
  check("hist-pin: open-history-view + FX.sendHistory aggregate the FULL (uncapped) ledger",
        src:find('a == "open-history-view"', 1, true) ~= nil
        and src:find("FX.sendHistory()", 1, true) ~= nil
        and src:find("function FX.sendHistory(reuse)", 1, true) ~= nil
        and src:find("core.sessionHistory(FX.readLedger({ limit = 0 }).events)", 1, true) ~= nil
        and src:find("window.ccHistory(", 1, true) ~= nil)
  local sendH = src:match("\nfunction FX%.sendHistory%(reuse%)(.-)\nend\n") or ""
  local function cnt(needle)
    local n, i = 0, 1
    while true do
      local s, e = src:find(needle, i, true)
      if not s then break end
      n, i = n + 1, e + 1
    end
    return n
  end
  check("hist-pin: ...only the scan's refresh reuses the last read (FX.sendHistory(true)), never a stale one on open",
        sendH:find("local base = reuse and FX._past.ledger or nil", 1, true) ~= nil
        and cnt("FX.sendHistory(true)") == 0 and cnt("pcall(FX.sendHistory, true)") == 1)
  check("hist-pin: bulk delete purges selected sessions through the scoped-purge path (+ confirm)",
        src:find('a == "history-delete"', 1, true) ~= nil
        and src:find("FX.purgeLedger({ sessions = sessions })", 1, true) ~= nil
        and src:find('hs.dialog.blockAlert("Delete session history"', 1, true) ~= nil)
  check("hist-pin: bulk delete no-ops on an empty selection (never escalates to delete-all)",
        src:find("if #sessions == 0 then return end", 1, true) ~= nil)
  check("hist-pin: bulk delete refreshes BOTH the History view (sendHistory) and the audit-rows cache",
        src:find("FX.sendHistory()", 1, true) ~= nil
        and src:find('window.ccAudit(" .. hs.json.encode(FX.readLedger({})) .. ")', 1, true) ~= nil)
  -- STRUCTURAL dedup pin (not just present-in-file): slice each handler body and assert it
  -- DELEGATES to FX.sendHistory() and never re-inlines the uncapped read / ccHistory push --
  -- the exact regression (one site capping `limit`) that a file-wide substring pin would miss.
  local function handlerSlice(marker, nextMarker)
    local s = src:find(marker, 1, true)
    local e = s and src:find(nextMarker, s, true)
    return (s and e) and src:sub(s, e - 1) or ""
  end
  local openHist = handlerSlice('a == "open-history-view"', 'a == "history-delete"')
  local delHist  = handlerSlice('a == "history-delete"', 'a == "storage-report"')
  check("hist-pin: open-history-view delegates to FX.sendHistory (no inlined read/push)",
        openHist ~= "" and openHist:find("FX.sendHistory()", 1, true) ~= nil
        and openHist:find("core.sessionHistory(", 1, true) == nil
        and openHist:find("window.ccHistory(", 1, true) == nil)
  check("hist-pin: history-delete refresh delegates to FX.sendHistory (no inlined read/push)",
        delHist ~= "" and delHist:find("FX.sendHistory()", 1, true) ~= nil
        and delHist:find("core.sessionHistory(", 1, true) == nil
        and delHist:find("window.ccHistory(", 1, true) == nil)
  check("hist-pin: the uncapped read lives ONLY in FX.sendHistory (single source, no divergence)",
        select(2, src:gsub("core%.sessionHistory%(FX%.readLedger", "")) == 1)
  check("hist-pin: History tab hidden when the ledger is off (parity with Shift)",
        src:find('htab = document.getElementById("a-tab-history"); if(htab) htab.style.display = LEDGER_ON', 1, true) ~= nil
        and src:find('(auditView === "shift" || auditView === "history")) auditTab("rows")', 1, true) ~= nil)
  check("hist-pin: storage report = core.localStorageReport over FX.storageEntries",
        src:find('a == "storage-report"', 1, true) ~= nil
        and src:find("core.localStorageReport(FX.storageEntries())", 1, true) ~= nil
        and src:find("function FX.storageEntries()", 1, true) ~= nil)
  -- the count/skip + cc-*.json decisions now live in pure core (behavior-tested: sumdir:* /
  -- matchstate:*); FX.storageEntries is a thin readDir+attributes adapter (nil-guarded).
  check("hist-pin: storageEntries measures Shepherd state via pure core helpers, NOT Claude transcripts",
        src:find('name = "Audit ledger"', 1, true) ~= nil   -- 2026-11-19: "Task queues" went with the queue
        and src:find("core.sumDirBytes(", 1, true) ~= nil
        and src:find("core.matchStateFiles(FX.readDir(claudeDir) or {})", 1, true) ~= nil)
  check("hist-pin: History tab wired (button + filter row + auditTab branch)",
        src:find('onclick="auditTab(\'history\')"', 1, true) ~= nil
        and src:find('id="h-filters"', 1, true) ~= nil
        and src:find("isHist = (v === \"history\")", 1, true) ~= nil
        and src:find("openHistory(); return;", 1, true) ~= nil)
  check("hist-pin: a normal audit open resets a stale History/Shift view to Rows",
        src:find('auditView === "shift" || auditView === "history"', 1, true) ~= nil)
  check("hist-pin: history rows use ESC'd data-pk/data-sid read back raw (no JS interpolation)",
        src:find('data-pk="\' + esc(r.projectKey || "")', 1, true) ~= nil
        and src:find('data-sid="\' + esc(r.session_id || "")', 1, true) ~= nil
        and src:find('row.getAttribute("data-pk")', 1, true) ~= nil
        and src:find('row.getAttribute("data-sid")', 1, true) ~= nil)
  check("hist-pin: pins persist by projectKey in localStorage; pinned/workspace facets + sort chips",
        src:find('window.localStorage.getItem("cc-historyPins"', 1, true) ~= nil
        and src:find("function historySortCmp(s)", 1, true) ~= nil
        and src:find('document.getElementById("h-fac-pin").checked', 1, true) ~= nil)
  check("hist-pin: Settings storage readout (button + ccStorage render)",
        src:find('id="s-storage"', 1, true) ~= nil
        and src:find("function measureStorage()", 1, true) ~= nil
        and src:find("window.ccStorage = function(rep)", 1, true) ~= nil)

  -- ===== QoL batch: panel restore, live model, configurable hotkeys, decisions hint =====
  check("qol-pin: panel toggle decides on REAL visibility (native-minimize-safe) + showPanel un-minimizes",
        src:find("local function panelIsOnScreen()", 1, true) ~= nil
        and src:find("if panelIsOnScreen() then hidePanel() else showPanel() end", 1, true) ~= nil
        and src:find("if w and w:isMinimized() then w:unminimize() end", 1, true) ~= nil
        and src:find('panelIsOnScreen() and "Hide panel" or "Show panel"', 1, true) ~= nil)
  check("qol-pin: live model from the transcript tail synced onto the tile for the Model dropdown",
        src:find("then it.model = st.lastModel; it.live_model = st.lastModel end", 1, true) ~= nil)
  check("qol-pin: global hotkeys resolved from cc-config via pure core.resolveHotkeys (legend + binds share it)",
        src:find("core.resolveHotkeys(readConfigEarly())", 1, true) ~= nil
        and src:find("_hk.approveFront", 1, true) ~= nil
        and src:find("_hk.toggle", 1, true) ~= nil)
  check("qol-pin: Decisions empty-state points at ledger+gate only when the ledger is OFF",
        src:find("box.innerHTML = LEDGER_ON", 1, true) ~= nil
        and src:find("and arm the gate to record allow/deny decisions", 1, true) ~= nil)

  -- Stream Deck: keys show the panel's name (relabel > auto-title > folder), and the deck is
  -- painted AFTER the per-tick label/auto-title decoration (not before, the original bug).
  check("sd-pin: deck key name precedence matches the tile (label || autoTitle || name)",
        src:find("local name = item.label or item.autoTitle or item.name", 1, true) ~= nil)
  check("sd-pin: deck rendered AFTER label/auto-title decoration (same list as the panel)",
        (function()
           local u = src:find("window.ccUpdate(", 1, true)
           local s = src:find("Paint the Stream Deck from the SAME fully-decorated", 1, true)
           return (u ~= nil) and (s ~= nil) and (s > u)
         end)())

  -- Stream Deck global action row (bottom-left): Jump / Approve / Spawn / Voice
  -- The left-row order is fed to core.deckReservations (which calls deckActionKeys internally;
  -- both are value-tested in core.test). Pin the order literal + that it's the order argument.
  check("sd-pin: action row order jump,approve,spawn,voice fed to core.deckReservations",
        src:find('SD_ACTION_ORDER = { "jump", "approve", "spawn", "voice" }', 1, true) ~= nil
        and src:find("sd.count, SD_ACTION_ORDER", 1, true) ~= nil)
  check("sd-pin: action keys get a custom button image; deckLayout skips the reserved slots",
        src:find("local function sdActionImage(spec, active)", 1, true) ~= nil
        and src:find("core.deckLayout(sd.count, list, reserved)", 1, true) ~= nil)
  check("sd-pin: Jump taps cycle (neediest seed -> cycleNext through all)",
        src:find("core.cycleNext(list, sd.jumpKey)", 1, true) ~= nil
        and src:find("core.nextAttention(list) or core.frontSession(list)", 1, true) ~= nil)
  check("sd-pin: Spawn reveals the panel + opens the New-session flow",
        src:find("local function sdSpawn()", 1, true) ~= nil
        and src:find("spawnPrompt()", 1, true) ~= nil)
  check("sd-pin: Voice records via ffmpeg avfoundation, whisper-cli transcribes, routes by focused window",
        src:find('"avfoundation"', 1, true) ~= nil
        and src:find('resolveBin("whisper-cli"', 1, true) ~= nil
        and src:find("core.sessionForTitle(list, fw", 1, true) ~= nil
        and src:find("FX.typeIntoWindow(target, text)", 1, true) ~= nil)

  -- Efficiency + safety pass
  -- The cap VALUE/clamp is pinned in core.test (voiceMaxSeconds); here we only pin the wiring:
  -- the cap is sourced from the helper and reaches ffmpeg's -t arg.
  check("sd-pin: Voice recorder has a hard -t cap + auto-resets REC when ffmpeg self-exits (anti-runaway)",
        src:find('"-t", tostring(maxSec)', 1, true) ~= nil
        and src:find("core.voiceMaxSeconds(cfg)", 1, true) ~= nil)
  check("sd-pin: deck repaints only keys whose content signature changed (per-tick diff)",
        src:find("if sd.sig[i] ~= sig then", 1, true) ~= nil)
  check("sd-pin: panel ccUpdate push skipped when the panel is hidden (panelVisible gate)",
        src:find("running JS into a hidden webview is wasted work", 1, true) ~= nil)
  -- Forget still unlinks the status file with NO window keystroke; it is now
  -- labelled for the case it actually handles (a stale orphan), because on a LIVE
  -- session the hooks rewrite that file within seconds. Hide covers the live case.
  check("sd-pin: 'Forget tile' drops the tile via removeStatus with NO window close (orphan-safe)",
        src:find('title = "Forget tile (stale orphan only)"', 1, true) ~= nil
        and src:find("FX.removeStatus(item.key)", 1, true) ~= nil)
  -- Bar presence + perSession fallback is glue (grep); the bucket math/clamp is pinned by VALUE
  -- in core.test (contextBucket) and wired here via core.contextBucket in the repaint signature.
  check("sd-pin: session keys draw a context-fill bar (it.context_frac, perSession fallback)",
        src:find("local cf = item.context_frac", 1, true) ~= nil
        and src:find("ps and ps.context_frac", 1, true) ~= nil
        and src:find("core.contextBucket(cf)", 1, true) ~= nil)
  -- The reservation geometry/free-slot logic (left row + caffeine + apptab tail) is value-tested
  -- in core.test (deckReservations); here we pin the wiring: the dashboard feeds the tail
  -- {caffeine, apptab} through it, and each action's handler does the right thing.
  check("sd-pin: caffeine keep-awake key reserved via deckReservations tail + cached state on sd.caffeine",
        src:find('{ "caffeine", "apptab" }', 1, true) ~= nil
        and src:find("local function sdCaffeine()", 1, true) ~= nil
        and src:find("FX.setCaffeinate(not (sd.caffeine == true))", 1, true) ~= nil)
  check("sd-pin: deck action reservations come from pure core.deckReservations (left row + tail)",
        src:find("core.deckReservations(sd.cols, sd.rows, sd.count, SD_ACTION_ORDER", 1, true) ~= nil)
  check("sd-pin: App Tab fires a real ⌘-Tab keystroke via its sdRunAction arm",
        src:find('hs.eventtap.keyStroke({ "cmd" }, "tab")', 1, true) ~= nil
        and src:find('elseif name == "apptab" then sdAppTab()', 1, true) ~= nil)

  -- DR3 Rewind tab: removed 2026-11-17 (Adam pruned it); its absence is pinned under "Pruned detail tabs".

  -- ---- DR6: per-session model auto-routing -- removed 2026-11-19 -----------------------------
  -- 2026-11-19, REQUIREMENT CHANGE: the task queue went first, and with it the feed this switch rode
  -- on (FX.feedTask, FX.autoModelPreface); then model auto-routing itself -- the preface, the
  -- cc-automodel opt-in, set-automodel and its gates, the Auto-model checkbox and the tile's
  -- auto_model / anthropic fields. See "Model auto-routing is gone".
  -- (2026-11-19: the delivered-feed half went with the queue; the manual switch still persists)
  check("r3-03-pin: a manual model switch is persisted via patchStatus(model)",
        src:find("FX.patchStatus(item.key, { model = item.model })", 1, true) ~= nil)
  check("dr6-fix: kitty preface concatenated into ONE send-text (ordered, no socket race)",
        src:find("function dispatchSerialized(item, action, fn, extraStagger)", 1, true) ~= nil
        and src:find("BULK_STAGGER + (tonumber(extraStagger) or 0)", 1, true) ~= nil)

  -- ---- DR7: A/B fork-to-compare -- removed 2026-11-19 ----------------------------------------
  -- 2026-11-19, REQUIREMENT CHANGE: the modal, the tile-menu entry, launch / keep / judge and their
  -- worktree pins went with A/B compare; see "A/B compare is gone". The raw model override stays
  -- (respawn relaunches a session on the model it ran).
  check("dr7-pin: a raw model override rides ANTHROPIC_MODEL (no provider needed)",
        src:find('{ name = "ANTHROPIC_MODEL", value = modelOverride, secret = false }', 1, true) ~= nil)
end

-- ---- Appearance: token layer + injection + tabbed settings -----------------
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end

  check("appearance: :root declares the token defaults (tokenized stylesheet)",
        src:find("--bg:#15161b", 1, true) ~= nil and src:find("--surface:#21232c", 1, true) ~= nil
        and src:find("--accent:#6ea8fe", 1, true) ~= nil and src:find("--st-working:#f5b50a", 1, true) ~= nil)
  check("appearance: stylesheet references tokens, not raw palette literals (var(--border) used widely)",
        select(2, src:gsub("var%(%-%-border%)", "")) > 50)
  check("appearance: second <style> consumes the injected __APPEARANCE_CSS__",
        src:find('id="appearance-root">__APPEARANCE_CSS__', 1, true) ~= nil)
  check("appearance: Lua injects core.appearanceCss into __APPEARANCE_CSS__ (wrapped in do/end for the 200-local cap)",
        src:find("core.appearanceCss(ap)", 1, true) ~= nil
        and src:find('HTML = HTML:gsub("__APPEARANCE_CSS__"', 1, true) ~= nil)
  check("appearance: body carries look + density init from the resolved appearance",
        src:find('data%-look="__INIT_LOOK__"') ~= nil and src:find("__INIT_DENSITY__", 1, true) ~= nil
        and src:find('HTML = HTML:gsub("__INIT_LOOK__"', 1, true) ~= nil)
  check("appearance: status colors single-sourced (JS COLORS == --st-* tokens, no hex twin)",
        src:find('working:"var(--st-working)"', 1, true) ~= nil
        and src:find(".s%-working%s*{%s*%-%-c:var%(%-%-st%-working%)") ~= nil)
  check("appearance: themes/defaults/vars injected for the live-preview twin",
        src:find("var APPEARANCE = __APPEARANCE_THEMES__", 1, true) ~= nil
        and src:find('HTML = HTML:gsub("__APPEARANCE_THEMES__"', 1, true) ~= nil)
  -- Grouped theme picker: the ordered groups are injected (single-sourced from
  -- core.APPEARANCE_THEME_GROUPS) and the renderer walks them + sweeps un-grouped keys.
  check("appearance: theme groups injected alongside themes",
        src:find("groups = core.APPEARANCE_THEME_GROUPS", 1, true) ~= nil)
  check("appearance: renderThemeChips walks APPEARANCE.groups (ordered headers, not hash order)",
        src:find("groups=(APPEARANCE.groups||[])", 1, true) ~= nil
        and src:find("groups.forEach(function(g){ section(", 1, true) ~= nil)
  check("appearance: un-grouped theme keys swept into a trailing More section",
        src:find("var leftover=Object.keys(APPEARANCE.themes).filter", 1, true) ~= nil
        and src:find('section("More", leftover)', 1, true) ~= nil)
  check("appearance: applyAppearance twin merges defaults<-theme<-overrides like resolveAppearance",
        src:find("function applyAppearance(ap)", 1, true) ~= nil
        and src:find("function resolveAp(ap)", 1, true) ~= nil
        and src:find("root.style.setProperty(cssv, v)", 1, true) ~= nil)
  check("appearance: form round-trips through persistSettings (appearance: readApForm())",
        src:find("appearance: readApForm()", 1, true) ~= nil)
  check("appearance: Cancel reverts live preview to the saved appearance",
        src:find("function closeSettings(){ applyAppearance(apSaved)", 1, true) ~= nil
        and src:find("apSaved = readApForm()", 1, true) ~= nil)
  check("appearance: settings tabs built + section-tagged; openSettings lands on a tab",
        src:find("function tagSettingsTabs()", 1, true) ~= nil
        and src:find("function settingsTabFor(t)", 1, true) ~= nil
        and src:find('settingsTab("general")', 1, true) ~= nil)
  check("appearance: layout chip uses the existing onThemeChange (hs.settings) path",
        src:find("function pickLayout(l)", 1, true) ~= nil and src:find("onThemeChange();", 1, true) ~= nil)
  -- R1-28: onThemeChange swaps only the layout token (regex replace), never clobbers
  -- the whole class list (which would drop dense/calm/worklist-mode). R1-29: it keeps
  -- body data-theme in lockstep so the Appearance chip detection stays accurate.
  check("r1-28-pin: onThemeChange swaps only the theme-* token (no className clobber)",
        src:find('b.className.replace(/(^|\\s)theme-\\S+/g, "").trim()', 1, true) ~= nil
        and src:find('b.classList.add("theme-" + t)', 1, true) ~= nil)
  check("r1-28-pin: no whole-className clobber remains in onThemeChange",
        src:find('document.body.className = "theme-" + t;', 1, true) == nil)
  check("r1-29-pin: onThemeChange keeps body data-theme in sync",
        src:find('b.setAttribute("data-theme", t)', 1, true) ~= nil)
  -- R1-30 / R3-13: apClamp rejects non-pure-DECIMAL strings (matching the Lua
  -- appearanceClamp regex, which has NO exponential [eE] alternative), so the live preview
  -- agrees with the SSR CSS on a garbage-suffix OR exponential appearance value.
  check("r1-30-pin: apClamp uses a pure-decimal regex guard (tonumber parity)",
        src:find("/^\\s*[-+]?(\\d+\\.?\\d*|\\.\\d+)\\s*$/.test(v)", 1, true) ~= nil)
  check("r3-13-pin: apClamp regex has NO exponential [eE] group (Lua-twin parity)",
        src:find("([eE][-+]?\\d+)?", 1, true) == nil)
  check("appearance: look shape rules keyed off body[data-look]",
        src:find('body%[data%-look="flat"%] %.theme%-cards %.tile') ~= nil
        and src:find('body%[data%-look="slate"%] %.theme%-cards %.tile') ~= nil)
  check("appearance b2: font token applied + selector wired to APPEARANCE.fonts",
        src:find("font-family:var(--font)", 1, true) ~= nil
        and src:find('id="a-font"', 1, true) ~= nil and src:find("APPEARANCE.fonts", 1, true) ~= nil)
  check("appearance b2: reduce-motion body.calm rule + toggle",
        src:find("body.calm *", 1, true) ~= nil and src:find('id="a-motion"', 1, true) ~= nil
        and src:find('classList.toggle("calm"', 1, true) ~= nil)
  -- ---- model controls are opt-in (2026-09-18) ----
  -- The Effort/Mode/Model/Gate/Policy/Auto-model row is hidden unless the setting is on,
  -- so the default panel doesn't carry six controls Adam has never used.
  check("model controls: hidden by default, shown only under body.mctl",
        src:find("#d-controls { display:none", 1, true) ~= nil
        and src:find("body.mctl #d-controls { display:flex", 1, true) ~= nil)
  check("model controls: a settings checkbox drives a body class",
        src:find('id="a-mctl"', 1, true) ~= nil
        and src:find('classList.toggle("mctl"', 1, true) ~= nil)
  check("model controls: the boot class list is seeded so the row can't flash on open",
        src:find("__INIT_MCTL__", 1, true) ~= nil)
  -- ---- hiding the detail panel's bottom chrome (2026-09-22) ----
  -- Adam does not want the detail panel's buttons or nudge box on screen. CSS only: the body
  -- class hides, renderDetail stamps a state class on #d-actions, and a :not() selector
  -- reveals just the buttons a waiting gate (or an error) needs -- no markup change, because
  -- the Deny button + deny-note markup is pinned byte for byte further down this file.
  check("detail chrome: the body class hides the bottom rows",
        src:find("body.nochrome #d-controls", 1, true) ~= nil
        and src:find("body.nochrome #nudge-row", 1, true) ~= nil
        -- (2026-11-19: #tpl-menu went with prompt templates)
        and src:find("body.nochrome #nudge-chip", 1, true) ~= nil
        and src:find("body.nochrome #d-actions { display:none", 1, true) ~= nil)
  -- The trap: `body.mctl #d-controls { display:flex }` has EQUAL specificity, so only source
  -- order decides which wins. Hiding must come last, or turning model controls on would
  -- resurrect the row the toggle is meant to remove.
  do
    local mctl = src:find("body.mctl #d-controls", 1, true)
    local noch = src:find("body.nochrome #d-controls", 1, true)
    check("detail chrome: the hiding rule sits AFTER body.mctl #d-controls (equal specificity)",
          mctl ~= nil and noch ~= nil and mctl < noch)
  end
  -- The reveal set, pinned literally: widening it (a new button quietly escaping the hide)
  -- has to fail here rather than surface on Adam's panel.
  check("detail chrome: a waiting gate reveals Approve/Deny/reason/Stop and nothing else",
        src:find("body.nochrome #d-actions.dc-gate > :not(#b-approve):not(#b-deny):not(#deny-note):not(#b-stop) { display:none; }", 1, true) ~= nil)
  check("detail chrome: an errored session reveals the Approve (Continue) button alone",
        src:find("body.nochrome #d-actions.dc-err  > :not(#b-approve) { display:none; }", 1, true) ~= nil)
  check("detail chrome: the gate + error rows are shown again once stamped",
        src:find("body.nochrome #d-actions.dc-gate, body.nochrome #d-actions.dc-err { display:flex; }", 1, true) ~= nil)
  check("detail chrome: a settings checkbox drives the body class",
        src:find('id="a-nochrome"', 1, true) ~= nil
        and src:find('classList.toggle("nochrome"', 1, true) ~= nil)
  check("detail chrome: the boot class list is seeded so the chrome can't flash on open",
        src:find("__INIT_CHROME__", 1, true) ~= nil)
  check("detail chrome: the setting round-trips through the appearance form",
        src:find("hideDetailChrome: ap.hideDetailChrome===true", 1, true) ~= nil
        and src:find('hideDetailChrome: apG("a-nochrome").checked', 1, true) ~= nil
        and src:find('apG("a-nochrome").checked=(ap.hideDetailChrome===true)', 1, true) ~= nil
        and src:find('apG("a-nochrome").checked=false', 1, true) ~= nil)
  check("detail chrome: renderDetail re-stamps the state class every tick",
        src:find("function detailChromeMode(hidden, gate, status)", 1, true) ~= nil
        and src:find('dcls.toggle("dc-gate"', 1, true) ~= nil
        and src:find('dcls.toggle("dc-err"', 1, true) ~= nil)
  check("appearance b2: accent quick-swatches (dedicated, not gated by the custom palette)",
        src:find("function renderAccentSwatches(active)", 1, true) ~= nil
        and src:find("function pickAccent(hex)", 1, true) ~= nil and src:find('id="a-accent-sw"', 1, true) ~= nil)
  -- Review: the live-preview twin must iterate the INJECTED APPEARANCE.vars (== core.APPEARANCE_VARS),
  -- NOT a hand-written copy -- so the token list can't drift between the SSR appearanceCss and JS.
  check("appearance b2: live-preview iterates the injected APPEARANCE.vars (single-sourced, no twin list)",
        src:find("(APPEARANCE.vars||[]).forEach", 1, true) ~= nil
        and src:find("vars = core.APPEARANCE_VARS", 1, true) ~= nil)
end

-- ---- F7: cost analytics (durable snapshots + Cost overlay) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("f7-pin: snapshot writer gated + emits usage_snapshot",
        src:find("function FX.writeUsageSnapshots()", 1, true) ~= nil
        and src:find('type = "usage_snapshot"', 1, true) ~= nil)
  check("f7-pin: snapshots fire from the usage timer path",
        src:find("pcall(FX.writeUsageSnapshots)", 1, true) ~= nil)
  check("f7-pin: open-cost-view aggregates via costSummary + costSeries",
        src:find("core.costSummary(res.events)", 1, true) ~= nil and src:find("core.costSeries(res.events", 1, true) ~= nil)
  check("f7-pin: cost overlay + opener + menu entry + chart receiver",
        src:find('id="cost"', 1, true) ~= nil and src:find("function openCost()", 1, true) ~= nil
        and src:find("menuPick('cost')", 1, true) ~= nil and src:find("window.ccCost = function", 1, true) ~= nil)
  check("f7-pin: cost values esc()'d into the overlay", src:find("esc(fmtUsd(s.usd))", 1, true) ~= nil)
end

-- ---- F6 + F9: Diagnostics + Features overlays (☰ menu) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("f6-pin: FX.doctorStatus gathers facts -> core.doctorChecks",
        src:find("function FX.doctorStatus()", 1, true) ~= nil and src:find("core.doctorChecks({", 1, true) ~= nil)
  check("f6-pin: open-doctor-view handler pushes ccDoctor",
        src:find('a == "open-doctor-view"', 1, true) ~= nil and src:find("window.ccDoctor(", 1, true) ~= nil)
  check("f6-pin: doctor overlay + opener + menu entry",
        src:find('id="doctor"', 1, true) ~= nil and src:find("function openDoctor()", 1, true) ~= nil
        and src:find("menuPick('doctor')", 1, true) ~= nil)
  check("f9-pin: open-features-view handler pushes core.FEATURES",
        src:find('a == "open-features-view"', 1, true) ~= nil and src:find("hs.json.encode(core.FEATURES)", 1, true) ~= nil)
  check("f9-pin: features overlay + opener + menu entry",
        src:find('id="features"', 1, true) ~= nil and src:find("function openFeatures()", 1, true) ~= nil
        and src:find("menuPick('features')", 1, true) ~= nil)
  check("f9-pin: features rows render what + why, esc()'d",
        src:find("window.ccFeatures = function", 1, true) ~= nil and src:find("esc(f.why", 1, true) ~= nil)
  check("f9-pin: features grouped under category headers",
        src:find("feat-cat", 1, true) ~= nil and src:find("f.cat !== curCat", 1, true) ~= nil)
end

-- ---- Background-aware status + Agents-tab workflow grouping ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  -- A done/idle session with live background agents must NOT read as "Ready for you".
  check("bg-status: background-aware status helpers defined",
        src:find("function bgRunning(it)", 1, true) ~= nil
        and src:find("function effStatus(it)", 1, true) ~= nil
        and src:find("function statusWords(it)", 1, true) ~= nil)
  check("bg-status: override only fires for done/idle (real status untouched)",
        src:find('it.bg_active && (it.status === "done" || it.status === "idle")', 1, true) ~= nil)
  -- 2026-09-28 requirement change: the label is built from parts so it can name background shell
  -- jobs beside the agents (needs-you.test.js runs it); the agents are still counted.
  check("bg-status: running label counts the background agents",
        src:find('if(n || !j) parts.push(n + " agent"', 1, true) ~= nil
        and src:find('return "Running " + parts.join(" · ");', 1, true) ~= nil)
  check("bg-status: tile dot + words route through the helpers",
        src:find("var est = effStatus(it)", 1, true) ~= nil
        and src:find("var label = esc(statusWords(it))", 1, true) ~= nil)
  check("bg-status: detail header dot + words route through the helpers",
        src:find("COLORS[est]", 1, true) ~= nil
        and src:find("statusWords(it) + (it.since", 1, true) ~= nil)
  check("bg-status: stale suffix/dimming suppressed while background-running",
        src:find("it.stale && !bgRunning(it)", 1, true) ~= nil)
  -- (the Agents tab's workflow grouping went with the tab, pruned 2026-11-17)
end

-- ---- Worklist: click an item to open it in the add/edit modal ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("wl-edit: backend handles the worklist-edit action",
        src:find('a == "worklist-edit"', 1, true) ~= nil
        and src:find("core.worklistEdit(st, scope", 1, true) ~= nil)
  check("wl-edit: edit posts scope+id+subject+details+due",
        src:find('a:"worklist-edit", v:worklistScope, text:id, edit:subj, details:details, due:due', 1, true) ~= nil)
  check("wl-edit: clicking a row opens the item modal",
        src:find("function wlModalOpen(", 1, true) ~= nil
        and src:find('t.closest(".wl-item")', 1, true) ~= nil
        and src:find("if(rid) wlModalOpen(rid)", 1, true) ~= nil)
  check("wl-edit: row click ignores the checkbox + delete control",
        src:find('t.classList.contains("wl-cb") || t.classList.contains("wl-del")', 1, true) ~= nil)
  check("wl-edit: modal saves a non-empty subject, Esc/backdrop discard",
        src:find("function wlModalSave(", 1, true) ~= nil
        and src:find('if(e.key === "Escape" && wlModalOpenNow()) wlModalClose();', 1, true) ~= nil
        and src:find('e.target.id === "wl-modal"', 1, true) ~= nil)
  check("wl-edit: the inline dblclick editor is gone (modal is the only editor)",
        src:find("function startWorklistEdit(", 1, true) == nil
        and src:find("worklistEditSend(id, nt)", 1, true) == nil)
end

-- ---- Worklist: TODO.md import (file -> list; user-only verification) ----
-- 2026-08-31: a project's TODO.md checkboxes import as worklist items. The file's
-- [x] renders as a chip; the row checkbox stays the user's verification alone.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("wl-todo: backend handles both import actions and re-pushes list + toast",
        src:find('a == "todo-import" or a == "todo-import-all"', 1, true) ~= nil
        and src:find('"window.ccTodoImported(" .. hs.json.encode(r or {})', 1, true) ~= nil)
  check("wl-todo: badges render in scope rows AND the MASTER rollup",
        src:find("function wlFileBadges(it, isDone)", 1, true) ~= nil
        and src:find("+ wlFileBadges(it, isDone);", 1, true) ~= nil
        and src:find("+ wlFileBadges(r.it, false) +", 1, true) ~= nil)
  check("wl-todo: per-project button gated on hasTodo/todoOn with a sync label flip",
        src:find("curProj.hasTodo || curProj.todoOn", 1, true) ~= nil
        and src:find('"↻ Sync TODO.md" : "⇪ Import TODO.md"', 1, true) ~= nil)
  -- REQUIREMENT CHANGE 2026-09-10: this pin fixed auto-sync "right after lastRenderList
  -- is set" -- the position that WAS the bug (its push labelled tabs before relabels
  -- were applied; behaviour: tests/worklist-autosync.test.lua). It now runs after the
  -- relabels and before the hidden split, still on every tick (panel shown or hidden).
  do
    local iLabels = src:find("core.applyLabelsByCwd(list, labels)", 1, true)
    local iSync   = src:find("  FX.todoAutoSyncTick(list)\n", 1, true)
    local iHidden = src:find("local hiddenMap = FX.loadHidden()", 1, true)
    check("wl-todo: auto-sync runs after the tick's relabels and before the hidden split",
          iLabels and iSync and iHidden and iLabels < iSync and iSync < iHidden or false)
  end
  check("wl-todo: HARD RULE -- the checkbox is never driven by fileDone",
        src:find('fileDone ? " checked"', 1, true) == nil)
  -- 2026-09-02: the Done drawer sorted by due date, so items ticked on different
  -- days came back arbitrarily (every imported item has no due date -> all tied).
  check("wl-todo: Done drawer orders by the completion stamp, newest first",
        src:find("var at = +a.doneTs || 0, bt = +b.doneTs || 0;", 1, true) ~= nil
        and src:find("if(at !== bt) return bt - at;", 1, true) ~= nil
        and src:find("return wlDueSort(b.due) < wlDueSort(a.due) ? -1 : 1;", 1, true) == nil)
end

-- ---- Worklist: one filter box for whichever tab is selected (2026-09-22) ----
-- 442 archived rows and no filter anywhere in My List. ONE box, filtering the
-- CURRENT tab: a project tab that project, MASTER the rollup, Archive all of it.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("wl-search: the box re-renders the list as you type",
        src:find('<input type="text" id="wl-search"', 1, true) ~= nil
        and src:find('oninput="renderWorklist()"', 1, true) ~= nil
        and src:find('onkeydown="wlSearchKey(event)"', 1, true) ~= nil)
  check("wl-search: Escape clears the box and restores the list",
        src:find("function wlSearchKey(e){", 1, true) ~= nil
        and src:find('if(e.key === "Escape"){', 1, true) ~= nil)
  -- THE reason there is no worklistQuery variable: #wl-search sits OUTSIDE the four
  -- nodes renderWorklist rewrites (#wl-scopes, #wl-active, #wl-done, #wl-mdone), so
  -- the value, the focus and the caret survive every render and every Lua push.
  -- Inside a rebuilt container, typing would lose focus after one character.
  do
    local iScopes = src:find('<div id="wl-scopes"></div>', 1, true)
    local iSearch = src:find('<div id="wl-searchrow">', 1, true)
    local iTodo   = src:find('<div id="wl-todorow">', 1, true)
    check("wl-search: the box sits after the scope chips and before the TODO row",
          iScopes and iSearch and iTodo and iScopes < iSearch and iSearch < iTodo or false)
    -- The identifier appears in that comment, so pin the forms a REAL variable would
    -- take (a declaration, an assignment) rather than the bare word.
    check("wl-search: the input is the state -- no worklistQuery variable to drift",
          src:find("worklistQuery =", 1, true) == nil
          and src:find("worklistQuery,", 1, true) == nil
          and src:find("worklistQuery;", 1, true) == nil)
  end
  -- REQUIREMENT CHANGE 2026-10-13 (Adam: remove "Filter this list…" everywhere but the Archive):
  -- MASTER and the project/Generic tabs filtered by the box; they filter by lane now (the My List
  -- lanes section below). The Archive's search stays, and the box shows there alone.
  check("wl-search: the Archive is searched whole, its never-displayed details included",
        src:find("return wlMatches(toks, r.text, r.details, r.due, r.label || r.scope);", 1, true) ~= nil)
  check("wl-search: MASTER and the project/Generic tabs no longer match the box",
        src:find("return wlMatches(toks, r.it.text, r.it.details, r.it.due, r.label);", 1, true) == nil
        and src:find('return wlMatches(toks, it.text, it.details, it.due, "");', 1, true) == nil)
  check("wl-search: the box's row shows on the Archive only",
        src:find('if(sr) sr.style.display = (worklistScope === "archive") ? "" : "none";', 1, true) ~= nil)
  check("wl-search: the JS twin mirrors core.worklistMatches positionally",
        src:find("function wlMatches(toks, text, details, due, label){", 1, true) ~= nil
        and src:find("function wlSearchToks(){", 1, true) ~= nil)
  check("wl-search: the count reads N / M shown, like the tile bar's",
        src:find('id="wl-search-count"', 1, true) ~= nil
        and src:find('(shown + " / " + total + " shown")', 1, true) ~= nil)
  -- NEGATIVE PIN: the Done drawer is NOT filtered. It keeps its lazy build (it is
  -- display:none until expanded, and building it cost 614 hidden rows per click on
  -- Adam's Chargeback tab), and #wl-donecount keeps reading the UNFILTERED length.
  check("wl-search: the Done drawer is left unfiltered and still lazily built",
        src:find("done.map(function(it){ return wlItemRow(it, true); }).join(\"\")", 1, true) ~= nil
        and src:find('document.getElementById("wl-donecount").textContent = done.length', 1, true) ~= nil
        and src:find("done = done.filter", 1, true) == nil
        and src:find("done.filter(function", 1, true) == nil)
  -- THE FOOTGUN (2026-09-22): a Mark all that counted the UNFILTERED list beside three filtered
  -- rows would read "Mark all 442 done" -- and do exactly that. REQUIREMENT CHANGE 2026-10-13: the
  -- filter is the lane now, and Mark all counts and marks that lane, so the guard is that the count
  -- comes from the lane, never from an unfiltered total.
  check("wl-search: Mark all counts the lane the tab shows",
        src:find("var openN = wlLaneCounts(worklistScope)[worklistLane] | 0;", 1, true) ~= nil
        and src:find("function wlOpenCount(", 1, true) == nil)
  -- An archive filter that matches nothing must not read like an empty archive.
  check("wl-search: an empty archive result says so",
        src:find('"Nothing archived matches the filter."', 1, true) ~= nil)
end

-- ---- My List lanes: To do / To verify / All (2026-10-13) ----
-- Adam's My List reached 262 open items, 243 of them "✓ auto" claims, burying ~19 items of real work.
-- A lane row under the import row picks what a tab shows, and Mark all marks that lane. Behaviour:
-- tests/worklist-lanes.browser.test.js; the twin: tests/worklist-lanes.test.js. These pin the wiring.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local iTodo = src:find('<div id="wl-todorow">', 1, true)
  local iLane = src:find('<div id="wl-lanerow"></div>', 1, true)
  local iRun = src:find('<div id="wl-runbar"', 1, true)
  check("lanes: the lane row sits right under the import row",
        iTodo and iLane and iRun and iTodo < iLane and iLane < iRun or false)
  check("lanes: Mark all sends the lane the tab shows",
        src:find('send("worklist-mark-all", worklistScope, worklistLane);', 1, true) ~= nil)
  check("lanes: Lua reads the lane from the payload, and refuses one it doesn't know",
        src:find("local lane = core.worklistLaneArg(payload.text)", 1, true) ~= nil
        and src:find("core.worklistMarkAllEverywhere(st, FX.now(), lane)", 1, true) ~= nil
        and src:find("core.worklistMarkAllDone(st, scope, FX.now(), lane)", 1, true) ~= nil)
  check("lanes: the remembered lane is read inside a try (storage can be missing or throw)",
        src:find('var savedLane = window.localStorage && window.localStorage.getItem("cc-wlLane");', 1, true) ~= nil
        and src:find("try {\n      var savedLane", 1, true) ~= nil)
  check("lanes: a project tab and MASTER both filter their open rows by lane",
        src:find("active = active.filter(wlLaneOk);", 1, true) ~= nil
        and src:find("rows = rows.filter(function(r){ return wlLaneOk(r.it); });", 1, true) ~= nil)
  check("lanes: the chips are a class of their own, so the tab-click handler never takes one for a tab",
        src:find('<button class="wl-lane', 1, true) ~= nil and src:find('<button class="wl-scope wl-lane', 1, true) == nil)
end

-- ---- Per-session tile identity (two chats in ONE project) ----
-- 2026-09-02: two live sessions in one folder rendered as identical cards.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  -- REQUIREMENT CHANGE 2026-09-10 (project stacks): a repo's worktrees now share ONE
  -- card, so "doubled up" is per STACK, not per projectKey -- every instance on a
  -- multi-instance card names its chat (behaviour: core.dupStackKeys in core.test.lua).
  check("sessTitle: the tick asks core which project CARDS hold more than one session",
        src:find("local dupKeys = core.dupStackKeys(list)", 1, true) ~= nil)
  check("sessTitle: ONLY multi-instance cards get a per-session title",
        src:find("if (it.stackKey or it.projectKey) and dupKeys[it.stackKey or it.projectKey] then", 1, true) ~= nil
        and src:find("it.sessTitle = t", 1, true) ~= nil)
  check("sessTitle: falls back to a short session id when a chat has no title yet",
        src:find("core.shortSessionId(it.session_id or it.key)", 1, true) ~= nil)
  check("sessTitle: the reader is cached so the 1s tick never re-reads a tail",
        src:find("function FX.sessionAiTitle(item)", 1, true) ~= nil
        and src:find("if c and (now - c.ts) < 60 then return c.title end", 1, true) ~= nil
        and src:find("core.aiTitleFromTranscript(tail)", 1, true) ~= nil)
  check("sessTitle: dead sessions are reaped from the title cache",
        src:find("if not live[k] then FX._sessTitle[k] = nil end", 1, true) ~= nil)
  -- 2026-09-04 REQUIREMENT CHANGE: this pinned an arrow glyph. The arrow read as
  -- "this session is running something" (the green bg-run pill's job), so the
  -- chat-title line uses a speech glyph now.
  check("sessTitle: the tile leads its meta line with the chat title",
        src:find('var meta = it.sessTitle ? ("\\ud83d\\udcac " + it.sessTitle) : "";', 1, true) ~= nil)
  check("sessTitle: no arrow glyph on the chat-title line",
        src:find("\\u21b3", 1, true) == nil)
  check("sessTitle: the repeated project name is trimmed off the chat title",
        src:find("t = core.trimTitlePrefix(t, it.name)", 1, true) ~= nil)
  -- 2026-09-04: a titleless chat showed a bare hex id, which read as noise.
  check("sessTitle: a chat with no title yet says so in words",
        src:find('t = (sid ~= "") and ("new chat #" .. sid) or "new chat"', 1, true) ~= nil
        and src:find('("#" .. sid)', 1, true) == nil)
  -- /clear ghosts are reaped on sight, not after the 90s staleness window
  check("clearGhost: the tick asks core which sessions were retired by a /clear",
        src:find("for _, k in ipairs(core.supersededSessionKeys(raw)) do retired[k] = true end", 1, true) ~= nil
        and src:find("elseif ghost[it.key] or retired[it.key] then", 1, true) ~= nil)
end

-- ---- Lockscreen overlay (2026-09-04 visual pass) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("lock: the overlay asks core what to draw",
        src:find("core.lockBoard(lastRenderList, MAX_RINGS, FX.seenAt())", 1, true) ~= nil   -- 2026-11-19: + the seen record
        and src:find("core.lockSummary(board.counts, n)", 1, true) ~= nil)
  check("lock: ring slots are built once and mutated, never rebuilt per frame",
        src:find("local function lockBuild(f)", 1, true) ~= nil
        and src:find("local function lockPaint(canvases, board, spin)", 1, true) ~= nil)
  check("lock: an unused ring slot is skipped, not drawn empty",
        src:find('track.action, ring.action, lbl.text = "skip", "skip", ""', 1, true) ~= nil)
  -- 2026-09-24: a ready-to-merge ring wears the card's merge teal (.tile.merge, #14b8a6)
  check("lock: a ready-to-merge ring is teal, like the card's merge ring",
        src:find('elseif e.state == "merge" then col = { hue = 0.48', 1, true) ~= nil)
  check("lock: only a WORKING project spins; a blocked one holds a full ring",
        src:find("if e.state == \"working\" then", 1, true) ~= nil
        and src:find("ring.startAngle, ring.endAngle = 0, 359.9", 1, true) ~= nil)
  -- the animation clock is the one thing that can outlive the lock: it must be
  -- retained (a bare timer is GC bait) and stopped on release
  check("lock: the animation timer is retained on lockState",
        src:find("lockState = { canvases = canvases, tap = tap, rearm = rearm, anim = anim }", 1, true) ~= nil)
  check("lock: unlocking stops the animation timer",
        src:find("pcall(function() if lockState.anim then lockState.anim:stop() end end)", 1, true) ~= nil)
  check("lock: the face can be previewed WITHOUT engaging the input block",
        src:find("function FX.lockPreview(seconds)", 1, true) ~= nil
        and src:find("_G.__ccLockPreview = FX.lockPreview", 1, true) ~= nil)
  -- the preview must never install the swallow-everything eventtap
  check("lock: the preview installs no input tap",
        src:find("function FX.lockPreview(seconds)", 1, true) ~= nil
        and not src:sub(src:find("function FX.lockPreview(seconds)", 1, true)):find("hs.eventtap.new", 1, true))
end

-- ---- User Stories tab (spec/product/user-stories.md viewer/editor) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("stories: HTML panel exists",
        src:find('data-tab="stories"', 1, true) ~= nil and src:find('id="d-stories"', 1, true) ~= nil)
  check("stories: backend load + save handlers",
        src:find('a == "detail-stories"', 1, true) ~= nil and src:find('a == "stories-save"', 1, true) ~= nil)
  check("stories: load reads the FIXED project path + parses via core",
        core.PLAN_STORIES_REL == "/spec/product/user-stories.md"
        and src:find("core.parseUserStories(content)", 1, true) ~= nil)
  -- The save GUARDS (missing/changed/bad-payload/empty-refused + serialize) are pure in
  -- core.storiesSaveDecision and tested behaviorally in core.test.lua; here we only pin
  -- that the handler delegates to it and writes atomically (the IO it still owns).
  check("stories: handler delegates the guards to core.storiesSaveDecision",
        src:find("core.storiesSaveDecision(current,", 1, true) ~= nil)
  check("stories: handler writes the decided text atomically",
        src:find("FX.writeFileAtomic(path, dec.text)", 1, true) ~= nil)
  check("stories: tab gated on per-item has_user_stories (bar + selection fallback)",
        src:find('t.id === "stories" && !itemHasStories(selectedKey)', 1, true) ~= nil
        and src:find('detailTab === "stories" && !itemHasStories(key)', 1, true) ~= nil)
  -- 2026-12-05 (requirement change, Adam's project plan): the flag used to be a stat of
  -- <session cwd>/spec/product/user-stories.md, so a session in a subfolder or a worktree lost the
  -- tab. It is the project's plan root now, stamped after the stack identity is known
  -- (tests/plan-root.test.lua runs it for real).
  check("stories: per-item flag set from the project's plan root, never the session's cwd",
        src:find("it.has_user_stories = memo[k] or nil", 1, true) ~= nil
        and src:find("FX.annotatePlanFiles(list)", 1, true) ~= nil
        and src:find('it.cwd .. "/spec/product/user-stories.md"', 1, true) == nil)
  check("stories: both handlers read the file through FX.planStoriesFor",
        select(2, src:gsub("local path, branchOnly = FX.planStoriesFor%(it%)", "")) == 2)
  check("stories: a branch-only copy says so in the header, escaped",
        src:find("esc(d.branchOnly)", 1, true) ~= nil)
  -- 2026-12-05: the Plan view. Its behaviour is tests/plan-view.test.js (the shipped helpers),
  -- tests/plan-view.browser.test.js (the DOM) and tests/plan-panel.test.lua (the round trip);
  -- these pin the seams those can't see.
  local tabLabel
  for _, t in ipairs(core.DETAIL_TABS) do if t.id == "stories" then tabLabel = t.label end end
  check("plan: the tab is labelled Plan and keeps its id (so pinned tabs survive)", tabLabel == "Plan")
  check("plan: the panel asks with detail-plan and is answered through ccStoriesPlan",
        src:find('a == "detail-plan"', 1, true) ~= nil and src:find('send("detail-plan", selectedKey)', 1, true) ~= nil
        and src:find("window.ccStoriesPlan = function(key, plan){", 1, true) ~= nil)
  local runner = src:match("function FX%.planRefresh%(root, onDone%).-\nend\n") or ""
  check("plan: FX.planRefresh exists", runner ~= "")
  check("plan: it runs cc-pm.sh as a background task, never through hs.execute",
        runner:find("FX.taskToFiles(", 1, true) ~= nil and runner:find("hs.execute", 1, true) == nil)
  check("plan: one decision says whether to run (core.planFetchStep)",
        runner:find("core.planFetchStep(e, now, FX.PLAN_TTL, FX.PLAN_DEADLINE)", 1, true) ~= nil)
  check("plan: the answer is clamped before it reaches the webview (core.parsePlanStatus)",
        runner:find("core.parsePlanStatus(out)", 1, true) ~= nil)
  check("plan: an answer never repaints over a story being edited",
        src:find("PLAN.key = key; PLAN.data = plan || null;\n      if(STORIES.editing) return;", 1, true) ~= nil)
  check("plan: a stage's label and class come from the fixed table only",
        src:find('if(typeof st !== "string" || !PLAN_STAGE.hasOwnProperty(st)) return "";', 1, true) ~= nil)
  -- the chip on the card (tests/plan-panel.test.lua runs the tick for real)
  check("plan: the card's badges include the plan chip", src:find("b += planBadge(it);", 1, true) ~= nil)
  check("plan: the tick stamps it, guarded like its neighbours",
        src:find("pcall(FX.stepPlan, list, cfg)", 1, true) ~= nil)
  local stepSrc = src:match("function FX%.stepPlan%(list, cfg%).-\nend\n") or ""
  check("plan: FX.stepPlan exists", stepSrc ~= "")
  check("plan: the tick's step runs nothing synchronously", stepSrc:find("hs.execute", 1, true) == nil
        and stepSrc:find("FX.readFile", 1, true) == nil and stepSrc:find("io.open", 1, true) == nil)
  check("plan: it refreshes on My List's cache identity and on a plan file's mtime, on a timer",
        stepSrc:find("FX._wlCache ~= T.src", 1, true) ~= nil and stepSrc:find("FX.PLAN_MTIME_EVERY", 1, true) ~= nil)
  -- CLAUDE.md: never type a slash command into a tab. The hint to run /pm is words on the tab.
  check("plan: nothing in the panel sends or types /pm",
        src:find('send("pm', 1, true) == nil and src:find('"/pm ', 1, true) == nil)
  check("stories: lazy-loads on tab activation (not the 1Hz tick)",
        src:find('send("detail-stories", selectedKey)', 1, true) ~= nil)
  check("stories: staged add/edit/delete/save JS present",
        src:find("function renderStories(", 1, true) ~= nil
        and src:find("function storiesAdd(", 1, true) ~= nil
        and src:find("function storiesCommitEdit(", 1, true) ~= nil
        and src:find("function storiesDelete(", 1, true) ~= nil
        and src:find("function storiesSave(", 1, true) ~= nil)
  check("stories: double-click a row edits; +Add / ✕ delete wired",
        src:find('t.closest(".us-row")', 1, true) ~= nil
        and src:find('t.closest(".us-add")', 1, true) ~= nil
        and src:find('t.closest(".us-del")', 1, true) ~= nil)
  check("stories: Save disabled until dirty; soft so-that hint twin",
        src:find("STORIES.dirty ? '' : ' disabled'", 1, true) ~= nil
        and src:find("function storyWellFormed(", 1, true) ~= nil)
  check("stories: no doubled-bracket in the embedded JS (would close the Lua [[ string)",
        src:find("groups[byArea[a]].items", 1, true) == nil)
  check("stories: add placement matches the heading area EXACTLY (not substring)",
        src:find("b[i].headingArea === area", 1, true) ~= nil
        and src:find('String(b[i].raw).indexOf("## "', 1, true) == nil)
  check("stories: gated tab appears/disappears mid-session when the file flips",
        src:find("lastSelectedHasStories", 1, true) ~= nil
        and src:find('detailTab === "stories" && !hs', 1, true) ~= nil)
  check("stories: empty-refused save shows a human-readable reason (not a raw token)",
        src:find('er === "empty-refused"', 1, true) ~= nil)
end

-- ---- F4: transcript peek detail tab ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("f4-pin: transcript tab registered in DETAIL_TABS", core.detailTabIds().transcript == true)
  check("f4-pin: handler reads a bounded tail via core.transcriptPeek",
        src:find("core.transcriptPeek(FX.readTail", 1, true) ~= nil)
  check("f4-pin: ccTranscript receiver + renderTranscript",
        src:find("window.ccTranscript = function", 1, true) ~= nil
        and src:find("function renderTranscript()", 1, true) ~= nil)
  check("f4-pin: client-side search filters rows",
        src:find("d-tr-search", 1, true) ~= nil and src:find("txt.toLowerCase().indexOf(q)", 1, true) ~= nil)
  check("f4-pin: rows are esc()'d (XSS-safe sink)", src:find("esc(txt)", 1, true) ~= nil)
  check("f4-pin: lazy-load on tab activation only",
        src:find('send("detail-transcript", selectedKey)', 1, true) ~= nil)
end

-- ---- F3: visual theme editor (all-token pickers + export / import) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("f3-pin: advanced all-color editor generated from APPEARANCE.vars (single-sourced)",
        src:find("function renderAllColors()", 1, true) ~= nil)
  check("f3-pin: readApForm reads advanced colors into ap.colors",
        src:find('apG("a-all-on") && apG("a-all-on").checked', 1, true) ~= nil)
  check("f3-pin: export builds theme JSON from the resolved palette",
        src:find("function exportThemeUI()", 1, true) ~= nil)
  check("f3-pin: import validates each color via apIsHex before applying",
        src:find("function importThemeUI()", 1, true) ~= nil
        and src:find("apIsHex(colors[k])", 1, true) ~= nil)
  check("f3-pin: populate opens the advanced editor when extra tokens are overridden",
        src:find("basic5", 1, true) ~= nil)
  check("f3-pin: HTML carries the advanced toggle + theme-file IO",
        src:find('id="a-all-on"', 1, true) ~= nil and src:find('id="a-theme-io"', 1, true) ~= nil)
end

-- ---- F8: incremental render (skip the full grid rebuild when nothing changed) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("f8-pin: JS tileSignature twin defined", src:find("function tileSignature(v)", 1, true) ~= nil)
  check("f8-pin: JS gridSignature twin defined", src:find("function gridSignature(list)", 1, true) ~= nil)
  check("f8-pin: tileSignature sorts keys (canonical, encoder-order-independent)",
        src:find("Object.keys(v).sort()", 1, true) ~= nil)
  check("f8-pin: renderGrid computes the grid signature", src:find("var sig = gridSignature(vis)", 1, true) ~= nil)
  check("f8-pin: renderGrid rebuilds ONLY on signature change",
        src:find("if(sig !== lastGridSig){", 1, true) ~= nil)
  check("f8-pin: lastGridSig cache reset on empty/filtered-empty",
        select(2, src:gsub("lastGridSig = null", "")) >= 2)
  check("f8-pin: updateAges refreshes only the churning .age text",
        src:find("function updateAges(vis)", 1, true) ~= nil
        and src:find('querySelector(".age")', 1, true) ~= nil)
  check("f8-pin: updateAges uses fmtAge (same age fn as tileHtml)",
        src:find("fmtAge(vis[i].since)", 1, true) ~= nil)
  check("f8-pin: selection still handled separately (not in the signature)",
        src:find("function paintSelection()", 1, true) ~= nil)
end

-- =============================================================================
-- Regression pins for the 2026-07 fix batch (dashboard half). The fixed logic
-- lives in claude-dashboard.lua's refresh loop / FX layer, which has no headless
-- runtime in this suite (same rationale as the Panel-JS tripwires above), so the
-- load-bearing expressions are pinned at the source level; the pure halves are
-- unit-tested in core.test.lua. Reformatting these lines can false-alarm; if one
-- trips after a refactor, re-verify the BEHAVIOR it names before appeasing it.
-- =============================================================================
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("regr-pin: dashboard source readable", #src > 0)

  -- #2: the stale-'done' self-heal is LATCHED (FX._healedDone) so a tick with no
  -- observable tail (display-stale skip / transient readTail failure) carries the
  -- healed 'working' instead of snapping back to the raw-file 'done' -- the
  -- pure-artifact working->done edge fired drain-close/autofeed/banners/rules
  -- into a mid-turn session.
  check("#2-pin: heal latch lives on FX (200-local cap)",
        src:find("FX._healedDone = {}", 1, true) ~= nil)
  check("#2-pin: heal records the frozen updated it healed against",
        src:find("FX._healedDone[it.key] = it.updated", 1, true) ~= nil)
  check("#2-pin: no-tail tick carries the heal (latch consulted)",
        src:find("elseif tail == nil and FX._healedDone[it.key] ~= nil", 1, true) ~= nil
        and src:find("FX._healedDone[it.key] == it.updated", 1, true) ~= nil)
  check("#2-pin: a real hook write (new updated/status) drops the latch",
        src:find("FX._healedDone[it.key] = nil", 1, true) ~= nil)
  check("#2-pin: latch reaped with the other per-key state",
        src:find("core.reapUnbacked(FX._healedDone, newPrev)", 1, true) ~= nil)

  -- stale-approval heal: a TOOL-scoped approval whose transcript is not awaiting a tool
  -- is stale (the native-prompt guard never got its resolution event) -> heal to working.
  -- Gated on it.pending.tool (a bare-notification approval is never hidden), decided by
  -- the pure+tested core.transcriptAwaitingTool, and latched like the done heal.
  check("appheal-pin: latch on FX (200-local cap) + reaped",
        src:find("FX._healedApproval = {}", 1, true) ~= nil
        and src:find("core.reapUnbacked(FX._healedApproval, newPrev)", 1, true) ~= nil)
  check("appheal-pin: only a tool-scoped approval is eligible (bare notification kept)",
        src:find('it.status == "approval" and type(it.pending) == "table" and it.pending.tool', 1, true) ~= nil)
  check("appheal-pin: decision delegated to pure core.approvalHealable(it, awaiting, progressed)",
        src:find("core.approvalHealable(it, awaiting, progressed)", 1, true) ~= nil
        and src:find("awaiting = core.transcriptAwaitingTool(tail)", 1, true) ~= nil
        and src:find("FX._healedApproval[it.key] = it.updated", 1, true) ~= nil)
  -- The VS Code fix: heal also requires the transcript to have advanced past the arm time
  -- (it.since) -- a live VS Code prompt writes no dangling tool_use, so awaiting alone is blind.
  check("appheal-pin: progressed = transcriptResumed(tail, it.since) gates the heal",
        src:find("progressed = core.transcriptResumed(tail, it.since", 1, true) ~= nil)
  -- The latch carries a prior heal on a no-tail tick AND on a read tick where progressed
  -- transiently dips (awaiting ~= true, so a real dangling tool_use still forces re-eval).
  check("appheal-pin: latch carries the heal (no-tail OR transient progressed dip)",
        src:find("elseif awaiting ~= true and FX._healedApproval[it.key] ~= nil", 1, true) ~= nil
        and src:find("FX._healedApproval[it.key] == it.updated", 1, true) ~= nil)

  -- #4: per-task timing's abandon pins went with the task queue (2026-11-19, requirement change).

  -- #5: voice dictation adapts the raw status item via winTarget (the kitty path
  -- reads camelCase kittyWindowId/kittyListenOn; the raw snake_case item nil'd
  -- both and fell back to the socketless cwd: probe), and the success alert is
  -- delivery-gated instead of unconditional.
  do
    local p = src:find('dispatchSerialized(target, "voice", function()', 1, true)
    check("#5-pin: voice dispatch found", p ~= nil)
    local w = p and src:sub(p, p + 600) or ""
    check("#5-pin: voice types via winTarget(target)",
          w:find("FX.typeIntoWindow(winTarget(target), text)", 1, true) ~= nil)
    check("#5-pin: voice alert is delivery-gated (skip reports NOT sent)",
          w:find("text NOT sent", 1, true) ~= nil)
  end

  -- #6/#27: every nudge path re-checks the LIVE status at FIRE time
  -- (FX.nudgeSafeNow, the router's R2-20 idiom) -- a stagger-delayed nudge's
  -- Return must never answer an approval prompt that appeared meanwhile.
  check("#6-pin: FX.nudgeSafeNow defined",
        src:find("function FX.nudgeSafeNow(it)", 1, true) ~= nil)
  check("#6-pin: nudgeSafeNow re-reads the live status file",
        src:find("local fresh = it and FX.liveStatusFor(it.key) or nil", 1, true) ~= nil)
  check("#6-pin: bulk-nudge slot re-checks at fire time",
        src:find("if action == \"nudge\" and not FX.nudgeSafeNow(it) then", 1, true) ~= nil)
  check("#27-pin: per-tile dispatch re-checks at fire time",
        src:find("if a == \"nudge\" and not FX.nudgeSafeNow(item) then", 1, true) ~= nil)
  check("#27-pin: per-tile skip is ledgered",
        src:find('type = "nudge_skipped", reason = "approval"', 1, true) ~= nil)
  -- (#27's rule-nudge pins went with automation rules, 2026-11-19 -- requirement change)
  -- 2026-11-19 (mining round 4, omux): the image nudge and the voice auto-send skipped the fire-time
  -- check, so a paste-and-Return queued behind other chains could answer a prompt that appeared
  -- meanwhile. Each re-checks inside its serialized slot, before it types anything.
  do
    local ip = src:find('dispatchSerialized(item, a, function()\n          if not FX.nudgeSafeNow(item) then', 1, true)
    local paste = src:find("FX.pasteIntoWindow(winTarget(item), { text = payload.text and tostring(payload.text) or nil, imagePath = path })", 1, true)
    check("image nudge re-checks for an approval prompt at fire time, before it pastes",
          ip ~= nil and paste ~= nil and ip < paste and paste - ip < 800)
    local vp = src:find('dispatchSerialized(target, "voice", function()\n        if not FX.nudgeSafeNow(target) then', 1, true)
    local vtype = src:find("FX.typeIntoWindow(winTarget(target), text)", 1, true)
    check("voice auto-send re-checks for an approval prompt at fire time, before it types",
          vp ~= nil and vtype ~= nil and vp < vtype and vtype - vp < 600)
    check("...and each says the text was NOT sent", src:find("is waiting for approval — image nudge NOT sent", 1, true) ~= nil
          and src:find("is waiting for approval — voice text NOT sent", 1, true) ~= nil)
  end

  -- #9: ledgerSnapshot's one-shot `changed` edge is latched (ledgerCache.dirty)
  -- so non-refresh callers (decision log, shift report, digest, per-tile banner)
  -- can no longer eat it and starve the 🔔 badge / lineage recomputes; only
  -- refresh() consumes.
  check("#9-pin: ledgerSnapshot takes a consume flag",
        src:find("function ledgerSnapshot(consume)", 1, true) ~= nil)
  check("#9-pin: a non-consuming re-read latches dirty",
        src:find("ledgerCache.dirty = not consume", 1, true) ~= nil)
  check("#9-pin: consume drains the latch on a cache hit",
        src:find("if consume and ledgerCache.dirty then", 1, true) ~= nil)
  eq("#9-pin: exactly ONE consuming call site (refresh)",
     select(2, src:gsub("ledgerSnapshot%(true%)", "")), 1)

  -- #13: FX.removeStatus mirrors cc_remove -- ghost/orphan prune, Forget tile and
  -- the auto-respawn dead-tile drop must not strand the per-key sibling files
  -- (SessionEnd never fires for those sessions).
  do
    local p = src:find("function FX.removeStatus(key)", 1, true)
    check("#13-pin: FX.removeStatus found", p ~= nil)
    local body = p and src:sub(p, p + 1500) or ""
    check("#13-pin: removes the decision file",
          body:find('key .. ".decision")', 1, true) ~= nil)
    check("#13-pin: sweeps decision claim files (incl. .parked)",
          body:find('key .. ".decision.claim."', 1, true) ~= nil)
    check("#13-pin: removes the gate-tools override", body:find("GATE_TOOLS_DIR", 1, true) ~= nil)
    -- (2026-11-19, requirement change: the autopilot expiry and the two policy files went with
    -- autopilot and policy bundles)
    check("#13-pin: removes the approveRepeats memo", body:find("cc-approved", 1, true) ~= nil)
    -- (2026-11-19, requirement change: the automodel marker went with model auto-routing)

    -- #13-drift (review q87): the per-key file family is encoded TWICE -- here and
    -- in cc_remove (cc-lib.sh) -- bound only by a "KEEP IN SYNC" comment. The
    -- markers above pin that the Lua side has every KNOWN slot, but can't catch a
    -- NEW sidecar added to only one remover. Canary: both functions must reference
    -- the SAME number of per-key targets (os.remove( on the Lua side, $1 on the
    -- shell side). Add a file to cc_remove but not FX.removeStatus (or vice-versa)
    -- and the counts diverge -- failing here and forcing the next author to touch
    -- BOTH removers (and the per-slot markers above).
    -- NB: these are deliberately-brittle HEURISTIC token counts (`os.remove(` and
    -- `$1`), not semantic ones. A pure refactor can shift them -- a batch/loop
    -- remove, `os.remove (` with a space, or a `$1` in cc_remove used for anything
    -- but a sidecar target (today it has none). A mismatch here means "re-check both
    -- removers by hand", not necessarily a bug; realign the counts once verified.
    local rsBody = src:match("function FX%.removeStatus%(key%)(.-)\nend")
    local luaTargets = rsBody and select(2, rsBody:gsub("os%.remove%(", "")) or 0
    local shf = io.open(ROOT .. "cc-lib.sh", "r")
    local shSrc = shf and shf:read("*a") or ""
    if shf then shf:close() end
    local rmBody = shSrc:match("\ncc_remove%(%)%s*{(.-)\n}")
    local shellTargets = rmBody and select(2, rmBody:gsub("%$1", "")) or 0
    -- 2026-09-29: realigned per the NB above. cc_ticket_release "$1" (cross-repo tickets) puts the
    -- ended session's tickets back and removes no file -- its twin, FX.removeStatus's
    -- pcall(FX.ticketRelease, key), has no os.remove( either -- so it is no per-key target on either
    -- side. Both removers are pinned to release them here:
    local releases = rmBody and select(2, rmBody:gsub('cc_ticket_release "%$1"', "")) or 0
    check("#13-drift: cc_remove puts back the ended session's tickets (cc_ticket_release)", releases == 1)
    check("#13-drift: ...and so does FX.removeStatus (FX.ticketRelease)",
          rsBody ~= nil and rsBody:find("pcall(FX.ticketRelease, key)", 1, true) ~= nil)
    shellTargets = shellTargets - releases
    -- 2026-11-19: cc_hold_prune / FX.holdPrune went with the hands-off hold (REQUIREMENT CHANGE):
    -- neither remover reaps a hold any more
    check("#13-drift: neither remover reaps a hands-off hold", rmBody ~= nil and not rmBody:find("cc_hold_prune", 1, true)
          and rsBody ~= nil and not rsBody:find("FX.holdPrune", 1, true))
    check("#13-drift: FX.removeStatus target count parses (>=9)", luaTargets >= 9)
    check("#13-drift: cc_remove target count parses (>=9)", shellTargets >= 9)
    check("#13-drift: FX.removeStatus (" .. tostring(luaTargets) .. ") and cc_remove ("
          .. tostring(shellTargets) .. ") reference the same per-key file count",
          luaTargets == shellTargets)
  end

  -- #14: fleet search runs via /bin/sh with stdout redirected to a temp file
  -- (the folder-scan R1-38 fix): a direct-exec hs.task deadlocks once matches
  -- exceed the ~64KB pipe buffer, hanging the panel at "searching…".
  check("#14-pin: no direct-exec search task remains",
        src:find("searchTask = hs.task.new(", 1, true) == nil)
  check("#14-pin: search exit callback reads the redirect file",
        src:find('local out = FX.readFile(outFile) or ""', 1, true) ~= nil)
  -- 2026-09-28: tools/ledger-quarantine.sh parks the suites' synthetic events in
  -- cc-ledger/quarantine/, which the recursive fleet search would still return.
  -- 2026-09-30: and cc-ledger/exports/, whose audit exports are copies of ledger lines -- the call
  -- names core's list (quarantine and exports) instead of the one folder.
  check("fleet search skips the ledger's quarantine/ folder",
        src:find('core.searchArgv(kind, q, paths, { excludeDirs = core.SEARCH_EXCLUDE_DIRS })', 1, true) ~= nil
        and core.SEARCH_EXCLUDE_DIRS[1] == "quarantine")

  -- #15/#29: the search exit callback checks OWNERSHIP first -- a superseded
  -- query's terminate-triggered callback must not nil the NEWER task's latch
  -- (which broke terminate-on-new-query and let the new task be GC'd mid-run).
  do
    local b = src:find("if searchTask ~= myTask then pcall(os.remove, outFile); return end", 1, true)
    check("#15-pin: ownership check present in the search callback", b ~= nil)
    local c = b and src:find("searchTask = nil", b, true) or nil
    check("#15-pin: the latch release comes AFTER the ownership check",
          b ~= nil and c ~= nil and (c - b) < 200)
    check("#15-pin: generation check still guards stale results",
          src:find("if gen ~= searchGen then return end", 1, true) ~= nil)
  end

  -- scratch-pin (review q87): the search/scan subprocess stdout goes to an
  -- app-owned scratch file, NOT os.tmpname() in world-writable /tmp (a TOCTOU
  -- symlink-plant vector). Source-shape pin (FX isn't loadable here, like the
  -- #14/#15 pins): guards the two named regressions -- revert to os.tmpname, or a
  -- dropped counter increment (which is what makes concurrent scans collision-free).
  do
    -- the real regression is an ASSIGNMENT from os.tmpname() at a scan site (the
    -- word also appears in the explanatory comment, so match the usage, not a mention)
    check("scratch-pin: no scan path assigns from os.tmpname()",
          src:find("= os.tmpname()", 1, true) == nil)
    check("scratch-pin: both scan sites route through FX.scratchFile",
          src:find('FX.scratchFile("folderscan")', 1, true) ~= nil
          and src:find('FX.scratchFile("search")', 1, true) ~= nil)
    local sfBody = src:match("function FX%.scratchFile%(tag%)(.-)\nend")
    check("scratch-pin: FX.scratchFile found", sfBody ~= nil)
    sfBody = sfBody or ""
    check("scratch-pin: path is contained in the app-owned scratch dir",
          sfBody:find("FX._scratchDir ..", 1, true) ~= nil)
    check("scratch-pin: the app dir is ~/.claude/cc-scratch (or CC_SCRATCH_DIR), not /tmp",
          src:find('"/.claude/cc-scratch"', 1, true) ~= nil
          and src:find('os.getenv("CC_SCRATCH_DIR")', 1, true) ~= nil)
    check("scratch-pin: a per-call counter increment gives each scan a unique name",
          sfBody:find("FX._scratchSeq = FX._scratchSeq + 1", 1, true) ~= nil
          and sfBody:find(".. FX._scratchSeq", 1, true) ~= nil)
  end

  -- #22: gate-consumed files are written atomically (temp+rename) -- a torn
  -- truncate-then-write read of .panel-alive judged the live panel dead (native
  -- fallback), of the gate-tools override momentarily reverted the gated set,
  -- of the autopilot expiry read as 0 (autopilot off).
  check("#22-pin: heartbeat written atomically",
        src:find("FX.writeFileAtomic(HEARTBEAT, tostring(now))", 1, true) ~= nil
        and src:find("FX.writeFile(HEARTBEAT", 1, true) == nil)
  -- (2026-11-19, requirement change: the autopilot expiry went with autopilot)
  check("#22-pin: gate-tools override written atomically",
        src:find("FX.writeFileAtomic(GATE_TOOLS_DIR", 1, true) ~= nil
        and src:find("FX.writeFile(GATE_TOOLS_DIR", 1, true) == nil)
  -- the atomic temp is `path .. ".tmp." .. pid`, so the heartbeat's temp name
  -- still contains "/.panel-alive" and the pathwatcher self-ignore keeps
  -- matching -- pin both halves (the naming and the matcher behavior).
  check("#22-pin: writeFileAtomic temp keeps the path prefix",
        src:find('local tmp = path .. ".tmp."', 1, true) ~= nil)
  check("#22: watcher self-ignores the heartbeat's atomic temp file",
        core.watcherShouldRefresh({ "/s/.panel-alive.tmp.123" }) == false)
  check("#22: watcher still refreshes on real files next to the temp",
        core.watcherShouldRefresh({ "/s/.panel-alive.tmp.123", "/s/abc.json" }) == true)

  -- #26: the context-menu 'Jump to window' reserves a slot on the shared
  -- injection tail like every sibling jump path -- a direct focus mid-chain
  -- landed another dispatch's pending ⌘V/Return beats in the wrong session.
  do
    local p = src:find('{ title = "Jump to window", fn = function()', 1, true)
    check("#26-pin: context-menu Jump found", p ~= nil)
    local w = p and src:sub(p, p + 300) or ""
    check("#26-pin: Jump routes through dispatchSerialized",
          w:find('dispatchSerialized(item, "focus", function() core.handleAction(FX, item, "focus") end)', 1, true) ~= nil)
  end

  -- #28: FX.notify's click callback dispatches the focus through the serialized
  -- tail, and the forward declaration precedes FX.notify so the reference
  -- compiles as the upvalue (not a nil global).
  do
    local d = src:find("local dispatchSerialized", 1, true)
    local n = src:find("function FX.notify(", 1, true)
    check("#28-pin: dispatchSerialized declared before FX.notify",
          d ~= nil and n ~= nil and d < n)
    local body = n and src:sub(n, n + 1700) or ""
    check("#28-pin: notify click reserves a serialized slot",
          body:find('dispatchSerialized(it, "focus", function()', 1, true) ~= nil)
    -- REQUIREMENT CHANGE 2026-09-10: the call also carries the session's origin folder
    -- (the window it lives in, even after EnterWorktree) -- still one focusProject jump.
    check("#28-pin: the focus itself still goes through focusProject",
          body:find("focusProject(it.name, it.cwd, it.editor, true, { origin = it.originDir })", 1, true) ~= nil)
  end

  -- #30: each voice recording gets a unique wav (no fixed cc-voice.wav that a
  -- re-record's -y could rewrite mid-transcription) and transcription fires from
  -- ffmpeg's OWN exit callback (rec.transcribe), not a fixed 0.5s grace; the
  -- self-stop branch is ownership-guarded.
  check("#30-pin: per-recording unique wav path",
        src:find("sd.voiceSeq = (sd.voiceSeq or 0) + 1", 1, true) ~= nil
        and src:find('"cc-voice-" .. sd.voiceSeq', 1, true) ~= nil)
  check("#30-pin: the fixed wav path is gone",
        src:find("cc-voice.wav", 1, true) == nil)
  check("#30-pin: the fixed 0.5s transcription grace is gone",
        src:find("after(0.5, function() sdTranscribeAndSend", 1, true) == nil)
  check("#30-pin: transcription fires from ffmpeg's exit callback",
        src:find("if rec.transcribe then", 1, true) ~= nil)
  check("#30-pin: self-stop branch is ownership-guarded",
        src:find("elseif sd.recording and sd.voiceTask == t then", 1, true) ~= nil)
end

-- =============================================================================
-- Regression pins for the 2026-07-07/08 sweep (dashboard half). Same rationale
-- as the batch above: the fixed logic lives in claude-dashboard.lua's FX layer /
-- refresh loop / embedded JS, which has no headless runtime here, so the
-- load-bearing expressions are pinned at the source level; the pure halves are
-- behavior-tested in core.test.lua (and #10 above). Ids reference THIS sweep's
-- bug list; if a pin trips after a refactor, re-verify the BEHAVIOR it names
-- before appeasing it.
-- =============================================================================
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("sweep-pin: dashboard source readable", #src > 0)

  -- #2: the plan-limit alert memo survives hs.reload (every `make deploy`
  -- reloads) via hs.settings, like ccNotifySeen -- an in-memory-only memo
  -- re-warned every still-open window >= threshold after each deploy.
  check("#2-pin: usage-alert memo loaded from hs.settings",
        src:find('FX._usageAlertFired = hs.settings.get("ccUsageAlertFired")', 1, true) ~= nil
        and src:find('if type(FX._usageAlertFired) ~= "table" then FX._usageAlertFired = {} end', 1, true) ~= nil)
  check("#2-pin: memo persisted after a fired alert",
        src:find('if #alerts > 0 then hs.settings.set("ccUsageAlertFired", FX._usageAlertFired) end', 1, true) ~= nil)
  check("#2-pin: the bare reload-wiped reset is gone",
        src:find("\nFX._usageAlertFired = {}\n", 1, true) == nil)

  -- #3/#22: orphaned scan/search scratch files (Hammerspoon quit/crash mid-scan)
  -- are swept at startup -- unlike /tmp, nothing else ever cleans the app dir.
  check("#3-pin: FX.pruneScratch defined",
        src:find("function FX.pruneScratch()", 1, true) ~= nil)
  do
    local body = src:match("function FX%.pruneScratch%(%)(.-)\nend") or ""
    check("#3-pin: prune sweeps the app scratch dir (self-gating readDir)",
          body:find("FX.readDir(FX._scratchDir)", 1, true) ~= nil
          and body:find('pcall(os.remove, FX._scratchDir .. "/" .. name)', 1, true) ~= nil)
  end
  check("#3-pin: prune wired once at startup (retained after())",
        src:find("after(2.5, function() pcall(FX.pruneScratch) end)", 1, true) ~= nil)

  -- #4: a just-fired respawn's freshly-charged budget key backs NO tile until the
  -- relaunch lands, so the liveBudgetKeys reap wiped it and maxRetries never
  -- bound. The spawn site holds the key live for the relaunch gap.
  check("#4b-pin: respawn hold table on FX (200-local cap)",
        src:find("FX._respawnHold = {}", 1, true) ~= nil)
  check("#4b-pin: hold written when the auto-respawn launches",
        src:find("FX._respawnHold[core.budgetKey(it)] = now + autoRespawnStale", 1, true) ~= nil)
  -- #4b-fix (loop-2 validation caught the original patch as wrong): the reap now
  -- delegates to pure, unit-tested core.liveBudgetKeys, which expires holds by
  -- DEADLINE only. The old inline reap wiped the hold whenever a tile reported the
  -- key -- but the just-removed dead tile lingers one tick in `list`, so it wiped the
  -- hold on the same tick the spawn site set it and the budget was reaped during the
  -- relaunch gap (maxRetries never bound). Guard against that line creeping back:
  check("#4b-fix: reap delegates to pure core.liveBudgetKeys",
        src:find("core.liveBudgetKeys(list, FX._respawnHold, now)", 1, true) ~= nil)
  -- glyph-fix: the Alerts-tab evDesc twin renders a `fallback` decision with ⚠ (a
  -- gate hand-off to native), not the allow ✅ — matching core.narrateEvent + Rows.
  check("glyph-fix: evDesc distinguishes a fallback decision (⚠, not ✅)",
        src:find('e.outcome === "fallback" ? "⚠" : "✅"', 1, true) ~= nil)
  check("#4b-fix: the same-tick hold-wipe is gone (no tile loop nils the hold)",
        src:find("liveBudgetKeys[bk] = true; FX._respawnHold[bk] = nil", 1, true) == nil
        and src:find("if now < deadline then liveBudgetKeys[bk] = true else FX._respawnHold[bk] = nil end", 1, true) == nil)

  -- #5: bg_active/bg_count are computed for display-STALE tiles too -- background
  -- agents fire no hooks on the parent, so the tile goes stale ~90s into exactly
  -- the fleet run the badge exists for; the old `not it.stale` gate made the
  -- pinned JS `stale && !bgRunning` suppression unsatisfiable.
  check("#5b-pin: background scan no longer gated on display staleness",
        src:find("if it.transcript_path and not it.remote then", 1, true) ~= nil)
  check("#5b-pin: the stale-gated variant is gone",
        src:find("if it.transcript_path and not it.remote and not it.stale then", 1, true) == nil)
  -- 2026-09-28: a background shell job counts as background work too (core.backgroundJobs), read
  -- again only when the transcript changes -- its completion notice changes it -- so a job that
  -- outlives display staleness keeps the card Running.
  check("a background shell job keeps the session running",
        src:find("it.bg_jobs = FX.backgroundJobsFor(it, now, ", 1, true) ~= nil
        and src:find("it.bg_active = it.bg_active or it.bg_jobs > 0", 1, true) ~= nil)
  -- 2026-09-28 requirement change (Adam's call): servers are left out and a job stops counting
  -- subagents.jobMaxMinutes after it started, so the cache holds the job LIST (re-read only when
  -- the transcript changes) and ages it against the clock every tick.
  -- 2026-11-04: from a tail that reaches back over the job window (FX.jobsTail, bg-jobs-tail.test.lua),
  -- not a fixed 256KB: Custom-browser's sweep started 354KB back and its card read Heads-up
  check("...counted from the transcript, re-read only when it changes",
        src:find("function FX.backgroundJobsFor(it, now, maxAge)", 1, true) ~= nil
        and src:find("c = { mt = mt, since = since, list = core.backgroundJobList(FX.jobsTail(path, since)) }", 1, true) ~= nil)
  -- 2026-11-04 (Adam's call): while ps has answered, a job counts while its shell runs, at any age;
  -- the 30-minute cap only stands in without an answer (bg-jobs-tail.test.lua runs both)
  check("...counted while its shell runs, once ps has answered",
        src:find("if starts then return core.liveJobsWithShells(c.list, starts) end", 1, true) ~= nil
        and src:find('return FX.taskToFiles("/bin/ps", function(code, out)', 1, true) ~= nil)
  check("...and aged every tick, capped at subagents.jobMaxMinutes (30)",
        src:find("return core.liveBackgroundJobs(c.list, now, maxAge)", 1, true) ~= nil
        and src:find('it.bg_jobs = FX.backgroundJobsFor(it, now, 60 * (tonumber(core.config(cfg, "subagents.jobMaxMinutes", 30)) or 30))', 1, true) ~= nil)
  check("the running pill counts jobs as well as agents", src:find("var n = (it.bg_count || 0) + (it.bg_jobs || 0);", 1, true) ~= nil)

  -- #6: a heal-carried 'working' is the heal's own ALIVE verdict on a raw-'done'
  -- file -- it must never feed stepAutoRespawn as frozen-at-working death
  -- evidence (the respawn would kill a live mid-turn session's tile and spawn a
  -- duplicate in the same folder).
  check("#6b-pin: auto-respawn gate excludes heal-latched sessions",
        src:find("and FX._healedDone[it.key] == nil, maxRetries = autoRespawnMax,", 1, true) ~= nil)

  -- #11: audit-review ('Review activity') refuses remote tiles BEFORE building /
  -- dispatching the paste -- the branch bypasses handleAction's R2-07 chokepoint
  -- and would otherwise focus a LOCAL window matching the remote session's name
  -- and inject the review prompt there (the clear/compact R3-17 shape).
  do
    local p = src:find('if a == "audit-review" then', 1, true)
    check("#11-pin: audit-review branch found", p ~= nil)
    local w = p and src:sub(p, p + 2200) or ""
    local g = w:find("if target.remote then", 1, true)
    local paste = w:find("FX.pasteIntoWindow(winTarget(target)", 1, true)
    check("#11-pin: remote guard present in the branch", g ~= nil)
    check("#11-pin: refusal names the limitation",
          w:find("'Review activity' isn't available for remote session", 1, true) ~= nil)
    check("#11-pin: the guard precedes the paste dispatch",
          g ~= nil and paste ~= nil and g < paste)
  end

  -- #13: FX.sendKeys' kitty path probes window liveness (R1-15 idiom) instead of
  -- trusting bare runKitty, which returns true the instant `kitty @` LAUNCHES --
  -- set-mode re-based permission_mode (and ledgered mode_change) on sends into
  -- a dead/closed window.
  check("#13b-pin: sendKeys kitty path routes through runKittyChecked",
        src:find('return FX.runKittyChecked(kittyItem(target), core.kittyCmd("key", kittyItem(target), { tokens = tokens }))', 1, true) ~= nil)
  check("#13b-pin: the unprobed send-key ladder is gone",
        src:find('return runKitty(core.kittyCmd("key", kittyItem(target), { tokens = tokens }))', 1, true) == nil)

  -- #15: the notification-click jump short-circuits kitty to FX.focusWindow --
  -- focusProject only knows GUI editors (no 'kitty' bundle/app entry), so it
  -- raised an unrelated VS Code window instead of the kitty window the banner
  -- advertised. Non-kitty keeps the direct focusProject jump (#28-pinned above).
  do
    local n = src:find("function FX.notify(", 1, true)
    local body = n and src:sub(n, n + 2200) or ""
    check("#15b-pin: notify click branches on kitty",
          body:find('if it.editor == "kitty" then', 1, true) ~= nil)
    -- REQUIREMENT CHANGE 2026-09-19: the target was built inline here because winTarget is
    -- declared further down the file. FX.targetFor isn't, and only it carries `key` and
    -- `shared` -- the fields FX.refuseShared needs to refuse a shared window at all.
    check("#15b-pin: kitty jump goes through FX.focusWindow with an FX.targetFor target",
          body:find("FX.focusWindow(FX.targetFor(it))", 1, true) ~= nil)
  end

  -- #16: a successful live /effort dispatch persists the new value (item.effort +
  -- FX.patchStatus, the R3-03 model idiom) so the 1s refreshList rebuild doesn't
  -- snap the Effort dropdown back to the spawn-time $CLAUDE_EFFORT.
  check("#16-pin: effort change persisted like model",
        src:find('item.effort = tostring(text or ""); FX.patchStatus(item.key, { effort = item.effort })', 1, true) ~= nil)

  -- #18 (JS twin): isNotification includes usage_limit (Lua half pinned in
  -- core.test.lua), and the Alerts empty-state names the new type.
  check("#18-pin: JS isNotification counts usage_limit",
        src:find('|| e.type === "usage_limit") return true;', 1, true) ~= nil)

  -- spawnframe-pin: match the editor window you already have, so a spawn isn't born
  -- full-width underneath the panel.
  -- Both decisions must precede `open`: afterwards the project HAS a window either
  -- way (so willCreate is unanswerable) and the new one is frontmost (so we would
  -- copy its full-width frame onto itself).
  check("spawnframe-pin: willCreate + the frame are both decided BEFORE `open`",
        src:find("local willCreate = not FX.hasEditorWindowFor(name, proj, spec.editor)", 1, true) ~= nil
        and src:find("if willCreate then wantFrame, frameWhy = FX.spawnTargetFrame(spec.editor, loadConfig()) end", 1, true) ~= nil
        and src:find("Both of these MUST be decided before `open` runs", 1, true) ~= nil)
  -- The bug this replaced: sizing was gated on spec.coldStart, which is ONLY set for
  -- a brand-new project. Closing a window and reopening the SAME project runs the
  -- warm ladder and still creates a window, so it was never sized.
  check("spawnframe-pin: a REOPEN is sized too (warm ladder creates a window)",
        src:find("if warmMatched then FX.applySpawnFrame(wantFrame, frameWhy) end", 1, true) ~= nil
        and src:find("A REOPEN lands here, not on the cold path", 1, true) ~= nil)
  check("spawnframe-pin: a warm REUSE is never resized (willCreate stays false -> nil frame)",
        src:find("function FX.hasEditorWindowFor(name, cwd, editor)", 1, true) ~= nil
        and src:find("it must not\n-- steal focus, because it runs before `open`", 1, true) ~= nil)
  check("spawnframe-pin: an existing window's frame wins, panel-band is the fallback",
        src:find("function FX.spawnTargetFrame(editor, cfg)", 1, true) ~= nil
        and src:find('return { x = f.x, y = f.y, w = f.w, h = f.h }, "match"', 1, true) ~= nil
        and src:find("core.frameBesidePanel(scr:frame(), pf, { gap = 8 })", 1, true) ~= nil)
  check("spawnframe-pin: config-gated, default ON",
        src:find('core.config(cfg, "spawn.matchWindowSize", true) ~= true', 1, true) ~= nil)
  -- Only the COLD path: a warm spawn reuses a window the operator already placed.
  check("spawnframe-pin: applied on the cold-start window match, and re-asserted",
        src:find("FX.applySpawnFrame(wantFrame, frameWhy)", 1, true) ~= nil
        and src:find("if matched then FX.applySpawnFrame(wantFrame, frameWhy) end", 1, true) ~= nil)
  check("spawnframe-pin: sizing is best-effort and can't break the spawn ladder",
        src:find("function FX.applySpawnFrame(frame, why)", 1, true) ~= nil
        and src:find("if not frame then return end", 1, true) ~= nil)
  -- The main chunk sits at Lua's 200-local ceiling, so these hang off FX; and
  -- panelVisible is assigned ~10k lines BELOW its use here, so it must be
  -- forward-declared or it compiles to a nil global and the fallback silently dies.
  check("spawnframe-pin: panelVisible is forward-declared beside wv",
        src:find("local panelVisible       -- forward-declared", 1, true) ~= nil
        and src:find("panelVisible = true   -- forward-declared beside `wv`", 1, true) ~= nil)

  -- hidden-pin (UI): "Forget tile" deleted a file that the hooks immediately
  -- rewrote, so a live session's tile popped back. Hide is a display mark, applied
  -- at the RENDER payload so every automation pass still sees the session.
  check("hidden-pin: Hide is offered on the tile menu and marks, never deletes",
        src:find('title = "Hide tile (keep session running)"', 1, true) ~= nil
        and src:find("FX.setHidden(item.key, true)", 1, true) ~= nil)
  check("hidden-pin: Forget is relabelled for the case it actually handles",
        src:find('title = "Forget tile (stale orphan only)"', 1, true) ~= nil)
  -- The load-bearing one: filtering must happen on the payload, NOT in refreshList,
  -- or a hidden session silently drops out of the gate/autofeed/escalation passes.
  check("hidden-pin: only the render payload is filtered",
        src:find("core.partitionHidden(list, hiddenMap)", 1, true) ~= nil
        and src:find("local payload = (#shownList == 0)", 1, true) ~= nil)
  check("hidden-pin: the Stream Deck hides them too (no key held by a hidden tile)",
        src:find("sdRender(shownList)", 1, true) ~= nil)
  check("hidden-pin: marks for ended sessions are swept (no unbounded growth)",
        src:find("FX.saveHidden(hiddenMap)", 1, true) ~= nil
        and src:find("dropped \" .. #stale .. \" hidden mark(s)", 1, true) ~= nil)
  check("hidden-pin: there is a way back, under the hamburger",
        src:find("function openHidden()", 1, true) ~= nil
        and src:find('menuPick(\'hidden\')', 1, true) ~= nil
        and src:find('if a == "unhide-tile"', 1, true) ~= nil
        and src:find('if a == "unhide-all"', 1, true) ~= nil)
  -- Hiding one that later blocks on approval must not make it unfindable: the
  -- drawer row carries a count, and each row shows its live status.
  check("hidden-pin: the count is badged so hidden sessions stay discoverable",
        src:find("function setHiddenCount(n)", 1, true) ~= nil
        and src:find("setHiddenCount(\" .. tostring(#hiddenList) .. \")", 1, true) ~= nil)
  check("hidden-pin: each restore row shows the session's live status",
        src:find('var st = h.stale ? "stale" : (h.status || "");', 1, true) ~= nil)

  -- limit-display (JS twins): the Alerts panel drew "• usage_limit" with no detail
  -- because usage_limit had no NARRATE entry and no evDesc branch, the session
  -- column rendered "?" for an account-wide event, and NO audit row of any type
  -- was clickable. All four halves pinned here against the Lua originals.
  check("limit-display: evDesc has a usage_limit branch",
        src:find('else if(e.type === "usage_limit") detail = usageLimitDetail(e);', 1, true) ~= nil)
  check("limit-display: JS twin of core.usageWindowLabel",
        src:find('function usageWindowLabel(key)', 1, true) ~= nil
        and src:find('if(k === "session") return "Session (5h)";', 1, true) ~= nil)
  check("limit-display: JS twin of core.usageLimitDetail shows percent + threshold",
        src:find('function usageLimitDetail(e)', 1, true) ~= nil
        and src:find('" at " + Math.floor(+e.percent) + "%"', 1, true) ~= nil
        and src:find('" (warns at " + Math.round(+e.threshold) + "%)"', 1, true) ~= nil)
  check("limit-display: an account-wide event shows an em dash, not '?'",
        src:find('var ACCOUNT_SCOPED = { usage_limit: 1 };', 1, true) ~= nil
        and src:find('ACCOUNT_SCOPED[e.type] ? "—" : "?"', 1, true) ~= nil)
  check("limit-display: rows carrying detail are clickable and expand",
        src:find('function auditToggle(el)', 1, true) ~= nil
        and src:find('onclick="auditToggle(this)"', 1, true) ~= nil
        and src:find(".a-item.open .a-detail{ display:grid; }", 1, true) ~= nil)
  -- the redact button lives INSIDE the clickable row: without stopPropagation a
  -- redact click would also toggle the detail open.
  -- 2026-09-19: the call moved from the attribute (which used to read
  -- onclick="event.stopPropagation();auditRedact('<id>',<ts>)") into the handler, because
  -- interpolating the ledger's id there put it inside a JS string inside an HTML attribute.
  -- Same requirement, one level in: the handler takes the event and stops it itself.
  check("limit-display: redact click does not also toggle the row",
        src:find('onclick="auditRedact(event)"', 1, true) ~= nil
        and (src:match("function auditRedact%(ev%)(.-)\n    }") or ""):find("ev.stopPropagation()", 1, true) ~= nil)
  check("#18-pin: Alerts empty-state mentions usage-limit warnings",
        src:find("usage-limit warnings, and non-human gate decisions land here", 1, true) ~= nil)

  -- #19: both respawn call sites thread the dead tile's budget key as lineage,
  -- and FX.spawnSession injects it as spawn env for KITTY only (an env entry
  -- would force the VS Code spawn onto the typed-terminal flavor; cc-status.sh
  -- publishes it as budget_lineage, core.budgetKey prefers it -- core-pinned).
  -- 2026-09-28 requirement change: the same table now also carries the dead tile's own key as
  -- `except`, so the one-worktree check leaves out the session a respawn replaces; the lineage
  -- still rides in it, which is what these two pin.
  check("#19-pin: auto-respawn passes the lineage",
        src:find('rs.providerId or "", { lineage = core.budgetKey(it), except = it.key }, false, rs.model)', 1, true) ~= nil)
  check("#19-pin: manual respawn passes the lineage",
        src:find("{ lineage = core.budgetKey(item), except = item.key }, false, rs.model)", 1, true) ~= nil)
  -- 2026-09-28: one worktree, one agent. Every spawn refuses a linked worktree a live session is
  -- already working in, and both respawns ask the same question up front: a refusal is a respawn
  -- verdict (ledgered once by the would-fire branch), never a spawn retried every tick.
  check("a spawn refuses a worktree another live session is working in",
        src:find("local occupant = FX.worktreeOccupantOf(project, type(agentOpts) == \"table\" and agentOpts.except or nil)", 1, true) ~= nil)
  check("auto-respawn asks up front whether its worktree was taken over",
        src:find("core.respawnSpec(it, cfg, { occupant = it.stale and FX.worktreeOccupantOf(it.cwd, it.key) or nil })", 1, true) ~= nil)
  check("manual respawn asks the same",
        src:find("core.respawnSpec(item, loadConfig(), { occupant = FX.worktreeOccupantOf(item.cwd, item.key) })", 1, true) ~= nil)
  check("#19-pin: spawn env carries CC_SHEPHERD_LINEAGE",
        src:find('env[#env + 1] = { name = "CC_SHEPHERD_LINEAGE", value = lineage, secret = false }', 1, true) ~= nil)
  check("#19-pin: lineage env injection is kitty-gated",
        src:find('and tostring(editor):lower() == "kitty" then', 1, true) ~= nil)

  -- #21: the folder-scan exit callback checks OWNERSHIP before stopping the
  -- SHARED folderScanTimer slot -- stopped first, a stale scan's late exit
  -- disarmed the CURRENT scan's 15s backstop (the fleet-search callback order).
  do
    local own = src:find("if folderScanTask ~= myTask then pcall(os.remove, outFile); return end", 1, true)
    local stop = src:find("if folderScanTimer then pcall(function() folderScanTimer:stop() end); folderScanTimer = nil end", 1, true)
    check("#21-pin: ownership check and timer stop both present", own ~= nil and stop ~= nil)
    check("#21-pin: ownership check comes BEFORE the shared timer stop",
          own ~= nil and stop ~= nil and own < stop and (stop - own) < 500)
  end

  -- #23: the fleet search has a wedge backstop (the folder scan's idiom): a
  -- stuck mount / hung engine must never pin "searching…" forever. Retained on
  -- FX (200-local cap), ownership-checked, cancelled on a real exit, and the
  -- webview learns it timed out instead of waiting forever.
  check("#23-pin: search backstop armed (30s, retained on FX)",
        src:find("FX._searchTimer = hs.timer.doAfter(30, function()", 1, true) ~= nil)
  check("#23-pin: stale backstop is a no-op (ownership check)",
        src:find("if searchTask ~= myTask then return end", 1, true) ~= nil)
  check("#23-pin: real exit cancels the backstop",
        src:find("if FX._searchTimer then pcall(function() FX._searchTimer:stop() end); FX._searchTimer = nil end", 1, true) ~= nil)
  check("#23-pin: timeout pushes an explicit timedOut result",
        src:find("hs.json.encode({ q = q, hits = {}, timedOut = true })", 1, true) ~= nil)
  check("#23-pin: JS renders the timeout instead of pinning 'searching…'",
        src:find('res.timedOut ? "search timed out (30s)', 1, true) ~= nil)

  -- #29: FX.abKeep closed each loser through the serialized injection tail, not a direct
  -- synchronous loop whose overdue ⌘⇧W beats fired back-to-back into whatever was frontmost.
  -- 2026-11-19, REQUIREMENT CHANGE: abKeep went with A/B compare; the direct close stays gone.
  check("#29-pin: the direct un-serialized close is gone",
        src:find("FX.closeWindow({ name = tile.name", 1, true) == nil)

  -- #30 (Stream Deck gestures): key -> session binds at PRESS time (sdRender
  -- reassigns sd.buttons every 1Hz tick, so a long press straddling a tick
  -- resolved against a DIFFERENT session -- or this session's NEW gate state,
  -- silently converting a focus tap into an approve).
  check("#30b-pin: press snapshots the item under the finger",
        src:find("sd.pressItem[button] = sd.buttons[button] and byKey[sd.buttons[button]] or nil", 1, true) ~= nil)
  check("#30b-pin: release resolves against the press-time snapshot",
        src:find("local item = sd.pressItem and sd.pressItem[button] or nil", 1, true) ~= nil)
  check("#30b-pin: snapshot is one-shot (cleared on release)",
        src:find("if sd.pressItem then sd.pressItem[button] = nil end", 1, true) ~= nil)
  check("#30b-pin: release-time re-resolve is gone",
        src:find("local key = sd.buttons[button]", 1, true) == nil)

  -- #31: hs.timer callbacks fire in NSModalPanelRunLoopMode, so pending
  -- injection beats pressed a modal dialog's destructive DEFAULT button
  -- (Purge/Delete/Yes/Keep winner). after() defers beats while a modal is up;
  -- FX.runModal brackets every dialog site; a zero-delay chain start also holds.
  check("#31-pin: after() defers beats while a modal is active (re-armed, retained)",
        src:find("if FX._modalActive then", 1, true) ~= nil
        and src:find("hs.timer.doAfter(0.25, fire)", 1, true) ~= nil)
  check("#31-pin: FX.runModal sets/clears the modal latch",
        src:find("function FX.runModal(fn)", 1, true) ~= nil
        and src:find("FX._modalActive = true", 1, true) ~= nil)
  do
    local wrapped = select(2, src:gsub("FX%.runModal%(function%(%) return hs%.dialog", ""))
    local alerts  = select(2, src:gsub("hs%.dialog%.blockAlert%(", ""))
    local prompts = select(2, src:gsub("hs%.dialog%.textPrompt%(", ""))
    check("#31-pin: EVERY dialog site is runModal-wrapped (" .. wrapped .. " of "
          .. (alerts + prompts) .. ")", wrapped > 0 and wrapped == alerts + prompts)
  end
  check("#31-pin: zero-delay chain starts also hold during a modal",
        src:find("if delay > 0 or FX._modalActive then after(math.max(delay, 0), fn) else fn() end", 1, true) ~= nil)

  -- #32: the bridgeSync rsync exit callback + timeout backstop are ownership-
  -- checked (R1-38 idiom) -- a terminated wedged rsync's LATE exit stopped the
  -- next sync's backstop, broke its skip-if-running guard, and dropped its
  -- retained task handle.
  check("#32-pin: bridge exit callback proves ownership first",
        src:find("if b.task ~= myTask then return end", 1, true) ~= nil)
  check("#32-pin: bridge backstop is ownership-checked too",
        src:find("if b.running and b.task == myTask then", 1, true) ~= nil)

  -- #33: the per-host bridge doEvery timers live in the module-local `bridge`
  -- table; exporting it on _G.__ccDashboard lets the re-dofile guard stop the
  -- PRIOR instance's timers (else every console re-dofile stacked another set
  -- of always-firing rsync --delete pipelines into the same mirror dirs).
  check("#33-pin: bridge table exported for the re-dofile guard",
        src:find("toggle = togglePanel, bridge = bridge }", 1, true) ~= nil)
  do
    local g = src:find('if prev and type(prev.bridge) == "table" then', 1, true)
    check("#33-pin: guard walks the prior instance's bridge entries", g ~= nil)
    local w = g and src:sub(g, g + 500) or ""
    check("#33-pin: guard stops timer + backstop and terminates in-flight rsync",
          w:find("b.timer:stop()", 1, true) ~= nil
          and w:find("b.timeoutTimer:stop()", 1, true) ~= nil
          and w:find("b.task:terminate()", 1, true) ~= nil)
  end

  -- #34: the queue's single-flight feed guard (FX.feedGuard) went with the task queue
  -- (2026-11-19, requirement change).

  -- #35 (writer half): set-group accepts scope=='session' and keys the entry by
  -- the TILE key (which core.applyGroups resolves first -- core-pinned), so ONE
  -- session in a folder can carry its own group.
  check("#35-pin: set-group keys by tile on scope=='session'",
        src:find('local gkey = (tostring(payload.scope or "") == "session" and item.key)', 1, true) ~= nil)
  check("#35-pin: group bar has the 'this session only' checkbox (reset on open)",
        src:find('id="setgroupbar-tile"', 1, true) ~= nil
        and src:find('document.getElementById("setgroupbar-tile").checked = false;', 1, true) ~= nil)
  check("#35-pin: commitGroup sends the scope through send()'s 5th field",
        src:find('var scope = document.getElementById("setgroupbar-tile").checked ? "session" : "";', 1, true) ~= nil
        and src:find('scope:scope||""', 1, true) ~= nil)

  -- #38: legacy queue adoption went with the task queue (2026-11-19, requirement change).
end

-- ---- Shared windows: the keystroke guard is wired everywhere (2026-09-10) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local function body(sig, len) local i = src:find(sig, 1, true); return i and src:sub(i, i + (len or 1600)) or "" end

  check("sharedwin-pin: the tick stamps the shared count from the whole local list, behind its switch",
        src:find('(core.config(cfg, "keystrokes.refuseSharedWindow", true) ~= false)', 1, true) ~= nil
        and src:find("and core.sharedWindowCounts(list) or {}", 1, true) ~= nil
        and src:find("it.sharedWindow = sw[it.key]", 1, true) ~= nil)
  check("sharedwin-pin: every target comes from FX.targetFor (the shared count rides along)",
        src:find("local function winTarget(it) return FX.targetFor(it) end", 1, true) ~= nil
        and body("function FX.targetFor(it)", 400):find("shared = it.sharedWindow", 1, true) ~= nil
        and body("function FX.runImprove(item)", 3000):find("local target = FX.targetFor(item)", 1, true) ~= nil)
  -- (2026-11-19, requirement change: FX.abKeep's clause went with A/B compare)
  do
    local s = body("local function sendToWindow(target, sendFn)", 600)
    check("sharedwin-pin: sendToWindow (Stop, key approvals, Close) refuses before focusing",
          s:find('if FX.refuseShared(target, "keys") then return false end', 1, true) ~= nil
          and s:find('if FX.refuseShared', 1, true) < (s:find("focusProject(", 1, true) or 0))
    local p = body("function FX.pasteIntoWindow(target, payload)", 3200)
    local iKitty, iRefuse, iClip = p:find("if isKitty(target) then", 1, true),
      p:find('if FX.refuseShared(target, "paste") then return false end', 1, true), p:find("local prevClip", 1, true)
    check("sharedwin-pin: pasteIntoWindow refuses after its kitty branch, before any focus or clipboard change",
          iKitty and iRefuse and iClip and iKitty < iRefuse and iRefuse < iClip or false)
    local k = body("function FX.sendKeys(target, keys)", 2400)
    local jKitty, jRefuse, jFocus = k:find("if isKitty(target) then", 1, true),
      k:find('if FX.refuseShared(target, "keys") then return false end', 1, true), k:find("focusProject(", 1, true)
    check("sharedwin-pin: sendKeys refuses after its kitty branch, before focusing",
          jKitty and jRefuse and jFocus and jKitty < jRefuse and jRefuse < jFocus or false)
  end
  -- 2026-11-19, REQUIREMENT CHANGE: auto-feed went with the task queue; the other two stay pinned
  check("sharedwin-pin: auto-continue and self-summary skip a shared window up front",
        src:find("enabled = autoContinueOn and not it.remote and not core.keystrokeBlocked(it)", 1, true) ~= nil
        and src:find("{ enabled = not core.keystrokeBlocked(it), prevStatus = pv and pv.status or nil }", 1, true) ~= nil)
  local d = body("function renderDetail(){", 6000)
  check("sharedwin-pin: the detail panel greys the keystroke controls and says why",
        d:find('var SHARED_IDS = ["b-stop","b-clear","b-compact","b-improve","b-nudge","effort","mode","d-model"];', 1, true) ~= nil
        and d:find('document.getElementById("d-shared")', 1, true) ~= nil
        and src:find('<div id="d-shared"></div>', 1, true) ~= nil)
  -- 2026-09-22: the banner sat directly under #d-head, ~20 lines above the ready-to-merge
  -- review and ~100 above #d-actions -- so it read as a warning about the Merge buttons, which
  -- are decision FILES (FX.writeMergeDecision), never keystrokes, and are in no SHARED_IDS.
  do
    local iMerge = src:find('<div id="d-merge">', 1, true)
    local iShared = src:find('<div id="d-shared"></div>', 1, true)
    local iActions = src:find('<div id="d-actions">', 1, true)
    check("sharedwin-pin: the banner heads the keystroke controls, not the merge review  (merge="
          .. tostring(iMerge) .. " shared=" .. tostring(iShared) .. " actions=" .. tostring(iActions) .. ")",
          iMerge and iShared and iActions and iMerge < iShared and iShared < iActions or false)
  end
end

-- ---- New worktree tab: a Claude tab through the extension's URI (2026-09-10) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local function body(sig, len) local i = src:find(sig, 1, true); return i and src:sub(i, i + (len or 3000)) or "" end
  local open = body("function FX.openClaudeTab(opts)", 3200)
  check("newtab-pin: the URI is built only by core.claudeTabUri (fixed scheme + host)",
        src:find("anthropic.claude-code", 1, true) == nil
        and open:find("local uri = core.claudeTabUri(", 1, true) ~= nil and open:find("hs.urlevent.openURL(uri)", 1, true) ~= nil)
  local iCheck, iOpen = open:find("core.pickWindow({ title }", 1, true), open:find("hs.urlevent.openURL(uri)", 1, true)
  check("newtab-pin: the front window is re-checked right before the URI goes out",
        iCheck and iOpen and iCheck < iOpen or false)
  check("newtab-pin: opening a tab is serialized on the injection tail and never presses a key",
        open:find('dispatchSerialized({ editor = editor }, "new-tab", function()', 1, true) ~= nil
        and open:find("hs.eventtap", 1, true) == nil)
  local req = body("function FX.newWorktreeTab(stackKey, specJson)", 2600)
  local iReq, iTab = req:find("core.newWorktreeTabRequest(spec, {", 1, true), req:find("FX.openClaudeTab({", 1, true)
  check("newtab-pin: the request is checked against git before anything opens",
        iReq and iTab and iReq < iTab or false)
  local ow = body("function FX.openWorktree(stackKey, path)", 3000)
  local iVerdict, iResume = ow:find("core.openWorktreeVerdict(wts, target, live, {", 1, true), ow:find("FX.openClaudeTab({", 1, true)
  check("newtab-pin: Open resumes a .claude/worktrees/ worktree as a tab only after the verdict",
        iVerdict and iResume and iVerdict < iResume and ow:find("core.isClaudeWorktree(any.mainRoot, target)", 1, true) ~= nil or false)
  check("newtab-pin: the bridge hands the JSON to Lua, which decodes and checks it",
        src:find('if a == "new-worktree-tab" then', 1, true) ~= nil
        and src:find('send("new-worktree-tab", INST.stackKey, m.text);', 1, true) ~= nil)
  check("newtab-pin: the card menu opens Instances with the form open",
        src:find('wv:evaluateJavaScript("openInstancesFor(" .. jsString(item.stackKey) .. ", true)")', 1, true) ~= nil)
  -- 2026-12-08 (Adam): a batch unit's tab pulled its window to the front mid-typing. Bridge 0.7.0
  -- opens it from inside the window; an older bridge's window waits for a pause and hands the front back.
  local fot = body("function FX.fleetOpenTab(b, slug, req)", 6000)
  local iRoute, iOpenCmd, iUri = fot:find("core.fleetTabRoute(", 1, true), fot:find('"open", unitTag)', 1, true), fot:find("FX.openClaudeTab({", 1, true)
  check("quiet-tab-pin: a unit's tab is routed by core.fleetTabRoute, the bridge's open first, the window only otherwise",
        iRoute and iOpenCmd and iUri and iRoute < iOpenCmd and iOpenCmd < iUri or false)
  check("quiet-tab-pin: ...and the window route waits for Adam to pause (waitIdle)",
        iUri and fot:find("waitIdle = true", iUri, true) ~= nil or false)
  local openAll = body("function FX.openClaudeTab(opts)", 5000)
  check("quiet-tab-pin: FX.openClaudeTab only waits when told to, through FX.whenIdle",
        openAll:find("if opts.waitIdle then FX.whenIdle(begin) else begin() end", 1, true) ~= nil)
  local wi = body("function FX.whenIdle(fn)", 700)
  check("quiet-tab-pin: FX.whenIdle reads hs.host.idleTime through core.tabIdleStep, on a retained after() timer",
        wi:find("hs.host.idleTime()", 1, true) ~= nil and wi:find("core.tabIdleStep(idle, waited)", 1, true) ~= nil
        and wi:find("after(1.0, check)", 1, true) ~= nil and wi:find("hs.timer.doAfter", 1, true) == nil)
  local iPrev, iFocusProj = openAll:find("prev = hs.window.focusedWindow()", 1, true), openAll:find("if focusProject(name, root, editor, false, match) then", 1, true)
  check("quiet-tab-pin: the window Adam was in is noted before his project's window comes forward",
        iPrev and iFocusProj and iPrev < iFocusProj or false)
  local iSend = openAll:find("hs.urlevent.openURL(uri)", 1, true)
  check("quiet-tab-pin: ...and given the front back after the tab's URI goes out",
        iSend and openAll:find("if prev then FX.tabHandBackLater(prev, w) end", iSend, true) ~= nil or false)
  local hb = body("function FX.tabHandBackLater(prev, opened)", 900)
  check("quiet-tab-pin: the hand-back decides through core.tabHandBack and focuses through dispatchSerialized",
        hb:find("core.tabHandBack(prevId, openedId, front)", 1, true) ~= nil
        and hb:find('dispatchSerialized({ editor = "vscode" }, "hand-back", function()', 1, true) ~= nil)
  -- 2026-12-09 (Adam: "i couldn't see anything to approve it there"): the stamp that puts a waiting
  -- prompt ahead of the merge review and the checker's verdict (tests/prompt-first.browser.test.js)
  local any = body("function FX.annotateNeedsYou(list)", 3200)
  check("prompt-first-pin: every card is stamped from core.detailPromptFirst, after the ask and native stamps it reads",
        any:find("it.promptFirst = core.detailPromptFirst(it) or nil", 1, true) ~= nil
        and src:find("FX.annotateNeedsYou(list)\n", 1, true) ~= nil)
  local rd = body("function renderDetail(){", 9000)
  local iCk, iPf = rd:find("renderChecker(it);", 1, true), rd:find("placePromptFirst(!!it.promptFirst);", 1, true)
  check("prompt-first-pin: the detail places them right after the review and verdict render",
        iCk and iPf and iCk < iPf or false)
  -- 2026-09-10: a warm spawn's ⌘Esc focused the Claude tab already in the window
  local iCheck = src:find("if FX.windowHasLiveSession(proj) then", 1, true)
  local iWarm = src:find("-- WARM extension (existing window, already activated): one ⌘Esc, then the task.", 1, true)
  check("newtab-pin: a warm spawn into a window with a live Claude session opens a new tab before any ⌘Esc",
        iCheck and iWarm and iCheck < iWarm
        and src:find('FX.openClaudeTab({ root = proj, editor = spec.editor, prompt = spec.task or "" })', 1, true) ~= nil or false)
  -- 2026-09-10 spike: the extension's ?session= reveal resumes a session held by the sidebar (or
  -- another window) in a NEW tab with a second claude process -- Jump stays window-level (spec D-14)
  local cf = io.open(ROOT .. "cc-core.lua", "r")
  local csrc = cf and cf:read("*a") or ""
  if cf then cf:close() end
  -- 2026-09-30 (build program unit 41): D-14 narrowly revised. Restart in place may reopen a
  -- VERIFIED-DEAD session's tab by id -- with no live process there is nothing to fork. The
  -- literal is written once, in core.restartTabUri; that has one caller, FX.openClaudeTab, which
  -- verifies the session dead right before the URI goes out; and only the restart path
  -- (FX.restartOne) hands it a session -- plus, from 2026-10-04, History's Resume
  -- (FX.pastResumeLaunch), by the same rule. Every other use -- Jump above all -- stays banned.
  -- 2026-11-19: restart in place was removed (Adam: "prune features I have no use for"), so History's
  -- Resume is the ONE caller now, and every session is verified dead by the past-session rule.
  local function count(hay, needle)
    local n, i = 0, 1
    while true do
      local s, e = hay:find(needle, i, true)
      if not s then break end
      n, i = n + 1, e + 1
    end
    return n
  end
  check("d14-pin: the dashboard never writes the ?session= URI itself", #src > 0 and src:find("?session=", 1, true) == nil)
  local rt = csrc:match("\nfunction M%.restartTabUri%(bundleId, sessionId, editor%)(.-)\nend\n") or ""
  check("d14-pin: core writes it in ONE place, core.restartTabUri",
        #csrc > 0 and count(csrc, "?session=") == 1 and rt:find("?session=", 1, true) ~= nil)
  check("d14-pin: ...and only for a real session id", rt:find("if not M.restartIdOk(sessionId) then return nil end", 1, true) ~= nil)
  check("d14-pin: the New-tab URI builder never takes a session",
        (csrc:match("\nfunction M%.claudeTabUri%(bundleId, prompt, editor%)(.-)\nend\n") or "session"):find("session", 1, true) == nil)
  check("d14-pin: core.restartTabUri has one caller, FX.openClaudeTab",
        count(src, "core.restartTabUri(") == 1 and open:find("core.restartTabUri(", 1, true) ~= nil)
  local iDead = open:find("local dead, whyNot = FX.pastVerifyDead(opts.restartSession)", 1, true)
  local iUri, iOut = open:find("uri = dead and core.restartTabUri(", 1, true), open:find("hs.urlevent.openURL(uri)", 1, true)
  check("d14-pin: ...which verifies the session dead right before the URI goes out",
        iDead and iUri and iOut and iDead < iUri and iUri < iOut or false)
  local iNone = open:find("if not uri then", 1, true)
  check("d14-pin: ...and opens nothing for a session it can't verify dead",
        iNone and iUri and iOut and iUri < iNone and iNone < iOut
        and open:find("return done(false, whyNot or \"not a session id\")", 1, true) ~= nil or false)
  -- 2026-10-04 (mining round 2 unit F2, Adam's decision 2026-10-02): History's Resume reopens a past
  -- VS Code session by the same rule -- verified dead, the URI from core.restartTabUri, sent by
  -- FX.openClaudeTab. It is the ONE other caller allowed to hand FX.openClaudeTab a session.
  local past = src:match("\nfunction FX%.pastResumeLaunch%(plan, name%)(.-)\nend\n") or ""
  -- 2026-11-19: REQUIREMENT CHANGE -- was "only the restart path and History's Resume" (2 callers)
  check("d14-pin: only History's Resume hands FX.openClaudeTab a session (FX.pastResumeLaunch)",
        count(src, "restartSession = ") == 1 and past:find("restartSession = plan.id", 1, true) ~= nil)
  local iPastDead, iPastTab = past:find("FX.pastVerifyDead(plan.id)", 1, true), past:find("FX.openClaudeTab({", 1, true)
  check("d14-pin: ...and Resume verifies the session dead before it asks for the tab",
        iPastDead and iPastTab and iPastDead < iPastTab or false)
  -- 2026-11-19: REQUIREMENT CHANGE -- with no restart snapshot, FX.restartVerifyDead is gone and every
  -- session goes through the past-session rule (card, session file, ps)
  check("d14-pin: every session is verified dead by the past-session rule (no restart snapshot)",
        src:find("FX.restartVerifyDead", 1, true) == nil and src:find("FX.restartSnapshot", 1, true) == nil)
  local pvd = src:match("\nfunction FX%.pastVerifyDead%(id%)(.-)\nend\n") or ""
  check("d14-pin: ...one ps with Shepherd's own pid as its control, decided by core.pastLiveness",
        pvd:find("core.pastPsCmd()", 1, true) ~= nil and pvd:find("core.pastLiveness(id, {", 1, true) ~= nil
        and pvd:find('if live == "dead" then return true end', 1, true) ~= nil)
  local focus = src:match("\nfunction FX%.focusWindow%(target%)(.-)\nend\n") or ""
  check("d14-pin: Jump never reaches the session link (it selects the tab through the tab bridge)",
        #focus > 0 and not focus:find("restart", 1, true) and not focus:find("openClaudeTab", 1, true))
end

-- ---- The tab bridge's switch is its own key (2026-09-11) ----------------------------
-- `bridge.*` belongs to the SSH remote bridge (FX.bridgeSync, bridge.intervalSeconds). The
-- tab bridge first read `bridge.enabled` too, so a config with the remote bridge off (its
-- default) switched Close-by-tab off, and the example config grew a second "bridge" key.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local e = io.open(ROOT .. "cc-config.example.json", "r")
  local ex = e and e:read("*a") or ""
  if e then e:close() end
  local n = 0
  for _ in ex:gmatch('\n  "bridge": {') do n = n + 1 end
  check("tabbridge-pin: the example config has ONE top-level \"bridge\" (the SSH remote bridge)  (got=" .. n .. ")", n == 1)
  check("tabbridge-pin: the tab bridge's switch is tabBridge.enabled in the example config",
        ex:find('\n  "tabBridge": {', 1, true) ~= nil)
  local closeTab = src:match("function FX%.closeTab%(it[^)]*%).-\nend\n") or ""
  local doctor = src:match("function FX%.doctorStatus%(%).-\nend\n") or ""
  check("tabbridge-pin: Close-by-tab and Doctor read tabBridge.enabled, never the remote bridge's key",
        #closeTab > 0 and #doctor > 0
        and closeTab:find('"tabBridge.enabled"', 1, true) ~= nil and closeTab:find('"bridge.enabled"', 1, true) == nil
        and doctor:find('"tabBridge.enabled"', 1, true) ~= nil and doctor:find('"bridge.enabled"', 1, true) == nil)
end

-- ---- On-screen messages stay inside Shepherd's panel (2026-09-11) ------------------------
-- 2026-09-11: Adam found hs.alert's centre-screen overlays covering every window. Every message
-- goes through FX.alert (a toast in the panel); only FX.alert may reach hs.alert.show.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local n = 0
  for _ in src:gmatch("hs%.alert%.show%(") do n = n + 1 end
  check("hs.alert.show is called in exactly one place (FX.alert)  (found " .. n .. ")", n == 1)
  local body = src:match("\nfunction FX%.alert%(.-\nend\n") or ""
  check("...and that place is FX.alert, behind alerts.onScreen",
        body:find("hs.alert.show(", 1, true) ~= nil and body:find("alerts.onScreen", 1, true) ~= nil)
  check("the panel has the toast that FX.alert fills", src:find("function ccToast(", 1, true) ~= nil)
end

-- ---- The test gate's own line in the merge review (2026-09-17) --------------------------
-- Shepherd runs the project's suite itself now, so the review has a line of its own for that
-- verdict -- and the session's --tests string, which used to be the whole story, is relabelled
-- advisory. Source pins: the panel JS has no headless runtime in this suite.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("the review has a line for the gate Shepherd ran", src:find('id="dm-gate"', 1, true) ~= nil)
  local review = src:match("\n    function renderMerge%(it%)%{.-\n    %}\n") or ""
  check("renderMerge fills it", #review > 0 and review:find('getElementById("dm-gate")', 1, true) ~= nil)
  check("...with textContent, never innerHTML (the gate's tail is a suite's own output)",
        review:find("innerHTML", 1, true) == nil and review:find("gEl.textContent", 1, true) ~= nil)
  check("...and the session's own test claim now reads as advisory",
        review:find("(advisory)", 1, true) ~= nil)
  check("the gate line sits inside the review's scrolling body, so the buttons stay in view",
        (src:match('<div class="dm%-body">.-</div>%s*<div class="dm%-acts"') or ""):find('id="dm%-gate"') ~= nil)
  -- 2026-09-17: a make test log is far past the OS pipe buffer -- a direct-exec hs.task would
  -- deadlock, so the gate must go through the login shell with its output redirected to a file.
  -- (2026-09-17: the launch moved out of mergeGateStart into mergeGateLaunch, so a gate can be
  -- QUEUED behind another run in the same repo instead of starting on top of it. Same body.)
  local start = src:match("\nfunction FX%.mergeGateLaunch%(.-\n  return g\nend\n") or ""
  check("the gate runs through the login shell, with its output redirected to a scratch file",
        #start > 0 and start:find('"-l", "-c", cmd', 1, true) ~= nil
        and start:find("FX.scratchFile(", 1, true) ~= nil)
  check("...and its timeout backstop timer is retained on the record, never bare",
        start:find("g.timer = hs.timer.doAfter(", 1, true) ~= nil)
  -- 2026-09-17: one gate run per repo at a time, pre- and post-merge sharing the lane, and a
  -- post-merge gate only for a request whose own pre-merge gate ran in this Shepherd lifecycle.
  check("only a queued gate is ever launched", start:find('if g.state ~= "queued" then return g end', 1, true) ~= nil)
  check("the pump asks cc-core which gates may start", src:find("core.mergeGateReleases(runs)", 1, true) ~= nil)
  check("...and the post-merge gate asks whether it is due at all",
        src:find("core.postMergeGateDue(r, FX._mergeGates)", 1, true) ~= nil)
end

-- ---- the merge review shows the claim check, and nothing else reads it (2026-09-18) ----
-- core.mergeClaimCheck is a heuristic over the session's English: it WARNS in the review and
-- gates nothing. Source pins: the block exists inside the scrolling body, renderMerge fills it
-- with textContent, a flag is warn-coloured (never the danger red of a failed gate), and the
-- Lua side -- readiness, the queue, the delegated batch merge -- never looks at it.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("the review has a block for the claim check, inside its scrolling body, under the gate",
        (src:match('<div class="dm%-body">.-</div>%s*<div class="dm%-acts"') or ""):find('id="dm%-gate"></div>%s*<div class="dm%-claims" id="dm%-claims">') ~= nil)
  local review = src:match("\n    function renderMerge%(it%)%{.-\n    %}\n") or ""
  check("renderMerge fills it, with textContent (the evidence quotes the session's own words)",
        review:find('getElementById("dm-claims")', 1, true) ~= nil and review:find("cEl.textContent", 1, true) ~= nil
        and review:find("innerHTML", 1, true) == nil)
  check("...and says it is a hint, so a flag is never read as a gate", review:find("a hint, not a gate", 1, true) ~= nil)
  local css = src:match("#d%-merge %.dm%-claims%.c%-flagged %{(.-)%}") or ""
  check("a flagged claim is warn-coloured, never the danger red of a failed gate",
        css:find("var(--warn)", 1, true) ~= nil and css:find("--danger", 1, true) == nil)
  local htmlFrom = src:find("local HTML = [[", 1, true) or 1
  local _, htmlTo = src:find("\n]]\n", htmlFrom, true)
  local luaSide = src:sub(1, htmlFrom - 1) .. src:sub(htmlTo or #src)
  check("(control) the Lua on both sides of the panel HTML was found, and it does check readiness",
        #luaSide > 1000 and luaSide:find("core.mergeReadiness(", 1, true) ~= nil)
  check("WARN ONLY: no Lua wiring reads the claim check -- it can't hold a merge or a batch's delegated one",
        luaSide:find("mergeClaimCheck", 1, true) == nil and luaSide:find("%.claims") == nil)
end

-- ---- every window effect gets its target from FX.targetFor (2026-09-19) ----
-- CLAUDE.md's rule: build every target with FX.targetFor(it), because that is what carries
-- `key` (the per-session dedupe for the refusal alert) and `shared` (the shared-window count
-- FX.refuseShared reads). A hand-built table literal silently drops both -- refuseShared then
-- reads 0 and never refuses, which is the keystroke going to whichever tab is in front.
-- The notification-click handler was building one inline, with a comment saying why: winTarget
-- is declared further down the file. FX.targetFor is not -- it is defined near the top, and
-- that is what the call site should have used. Harmless as it stood (kitty-only branch, and
-- refuseShared short-circuits on kitty) but one editor-branch edit from the real thing.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local literals = {}
  for _, fn in ipairs({ "focusWindow", "pasteIntoWindow", "typeIntoWindow", "closeWindow", "feedTask" }) do
    -- a call whose first argument opens a table literal: FX.focusWindow({ ... })
    for pos in src:gmatch("()FX%." .. fn .. "%(%s*{") do
      local line = select(2, src:sub(1, pos):gsub("\n", "")) + 1
      literals[#literals + 1] = fn .. " at line " .. line
    end
  end
  check("targets: no window effect is called with a hand-built table  (" ..
        (#literals > 0 and table.concat(literals, ", ") or "none") .. ")", #literals == 0)
  check("targets: FX.targetFor is defined above the notification handler that needs it",
        (src:find("function FX.targetFor(it)", 1, true) or math.huge)
        < (src:find("dispatchSerialized(it, \"focus\"", 1, true) or 0))
end

-- ---- answering questions in Shepherd: opt-in, and woken through the ask dir (2026-09-18) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local h = io.open(ROOT .. "cc-ask.sh", "r")
  local hook = h and h:read("*a") or ""
  if h then h:close() end
  -- 2026-09-18: the DEFAULT flipped back to on (the freeze it was turned off for was a
  -- quadratic transcript parse elsewhere, f1252be). What still matters, and is what these
  -- two pin together, is that the hook and the Settings form name the SAME default -- if they
  -- disagree, opening Settings and pressing Save silently flips the feature.
  check("ask default: the hook holds a question unless it is switched off",
        hook:find([[[ "$(cc_config '.ask.enabled' 'true')" = "true" ] || exit 0]], 1, true) ~= nil)
  check("ask default: ...and the Settings form shows the same default, so a Save can't flip it",
        src:find('ck("s-ask-en",     cv(cfg,"ask.enabled",true))', 1, true) ~= nil
        and src:find('ask: { enabled: ck("s-ask-en") }', 1, true) ~= nil)
  -- 2026-09-19: the help text under that checkbox still opened with "Off by default." from the
  -- one day the feature was opt-in, so the pane told you the opposite of what the tick beside it
  -- was doing -- and a coworker upgrading would read it as a feature they had to go turn on.
  do
    local help = src:match('id="s%-ask%-en"[^\n]-\n%s*<div class="s%-help">(.-)</div>') or ""
    check("ask default: ...and the help under it doesn't say the opposite  (len=" .. #help .. ")",
          #help > 100 and help:find("Off by default", 1, true) == nil
          and help:find("On by default", 1, true) ~= nil)
  end
  check("ask poke: the ask dir's watcher is retained on the module and only .poke refreshes",
        src:find("M.askWatcher = hs.pathwatcher.new(FX.ASK_DIR", 1, true) ~= nil
        and src:find("if core.askPokeShouldRefresh(paths) then pcall(refresh) end", 1, true) ~= nil)
  local _, stops = src:gsub('"watcher", "askWatcher"', "")
  check("ask poke: ...and it is stopped with the others on a re-dofile and on shutdown  (lists=" .. stops .. ")", stops == 2)
  check("ask poke: the hook touches the file Shepherd watches for",
        hook:find('"$CC_ASK_DIR/.poke"', 1, true) ~= nil and core.ASK_POKE == ".poke")
  check("ask options: a description is never left to the button's title alone",
        src:find("b.title = (o && o.description)", 1, true) == nil)
end

-- ---- a denial carries Adam's reason back to the session (2026-09-18) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local _, inputs = src:gsub('id="deny%-note"', "")
  eq("deny note: the input is declared once, in the skeleton (never rebuilt by a render)", inputs, 1)
  check("deny note: it sits right after the Deny button, capped at core.DENY_NOTE_MAX",
        src:find('<button id="b-deny"    onclick="act(\'deny\')">Deny</button>\n      <input id="deny-note" maxlength="500"', 1, true) ~= nil
        and core.DENY_NOTE_MAX == 500)
  local actBody = src:match("\n    function act%(a%)%{(.-)\n    %}") or ""
  check("deny note: act('deny') sends the input's text with the deny",
        actBody:find('if(a === "deny" && dn){ send(a, selectedKey, dn.value || ""); dn.value = ""; return; }', 1, true) ~= nil)
  check("deny note: every other action still goes out bare", actBody:find("send(a, selectedKey);", 1, true) ~= nil)
  check("deny note: Enter in the input denies with that reason",
        src:find("function onDenyNoteKey(e){", 1, true) ~= nil
        and src:find('onkeydown="onDenyNoteKey(event)"', 1, true) ~= nil)
  -- 2026-11-19 REQUIREMENT CHANGE: a second local path carries the note -- Claude Code's own prompt held
  -- for the card by cc-native.sh (its answer file has a note field) -- so the input shows for that too.
  -- Still never for a keystroke deny or a remote one, which have nowhere to put it.
  check("deny note: the input shows only while a LOCAL headless deny can carry it (an armed gate, or a held native prompt)",
        src:find("var noteOn = (gateWait || natHeld) && !remote;", 1, true) ~= nil
        and src:find('dnote.style.display = noteOn ? "" : "none";', 1, true) ~= nil
        and src:find("var natHeld = !remote && !!(it.nativeHeld && it.nativeView);", 1, true) ~= nil)
  check("deny note: a note typed for one session never follows the selection to another",
        src:find('var dnSel = document.getElementById("deny-note"); if(dnSel) dnSel.value = "";', 1, true) ~= nil)

  -- FX: the sidecar lands BEFORE the decision, atomically, and only for a deny
  local wp = src:find("function FX.writeDecision(key, value, note)", 1, true)
  check("deny note: FX.writeDecision takes the note", wp ~= nil)
  local wbody = wp and src:sub(wp, (src:find("\nend\n", wp, true) or wp)) or ""
  local sidecarAt = wbody:find("core.decisionNoteContent(note, statusText)", 1, true)
  local decisionAt = wbody:find("os.rename(tmp, path)", 1, true)
  check("deny note: the sidecar is written before the decision file it belongs to",
        sidecarAt ~= nil and decisionAt ~= nil and sidecarAt < decisionAt)
  check("deny note: the sidecar is temp+rename like the decision",
        wbody:find('os.rename(noteTmp, path .. ".note")', 1, true) ~= nil)
  check("deny note: only a deny writes one", wbody:find('value == "deny"', 1, true) ~= nil)
  check("deny note: a remote deny drops the note and says so",
        wbody:find("[cc-bridge] deny note dropped", 1, true) ~= nil)
  local rp = src:find("function FX.removeStatus(key)", 1, true)
  local rbody = rp and src:sub(rp, rp + 1800) or ""
  check("deny note: FX.removeStatus drops the sidecar (cc_remove's twin)",
        rbody:find('key .. ".decision.note")', 1, true) ~= nil
        and rbody:find('key .. ".decision.note.tmp."', 1, true) ~= nil)
end

-- ---- batch review: the units grouped by outcome (2026-09-18) ----
-- core.batchView hands the review its summary lines (one per non-empty outcome bucket); the
-- panel only places them. Written by sessions' slugs, so textContent only.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("batch outcomes: the review has a summary block above its unit list",
        src:find('<div class="dm-sub" id="db-summary"></div>\n      <ul id="db-units"></ul>', 1, true) ~= nil)
  check("batch outcomes: it is filled from the view's summary lines through textContent",
        src:find('var sum = Array.isArray(b.summary) ? b.summary : [];', 1, true) ~= nil
        and src:find('sumEl.textContent = sum.join("\\n");', 1, true) ~= nil)
  check("batch outcomes: ...and hidden when there is nothing to group (a proposal)",
        src:find('sumEl.style.display = sum.length ? "" : "none";', 1, true) ~= nil)
  check("batch outcomes: a unit's row leads with its exact result once it has one",
        src:find('(u.result ? "[" + u.result + "] " : "")', 1, true) ~= nil)
end

-- ---- the Instances row reads the verdict (2026-09-18) ----
-- It re-derived "needs you" from the raw status -- the old five-source test, inlined, outliving
-- the rule that replaced it -- so a card demoted to a heads-up still came out red in that list.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("instances row: reads needsYou instead of re-deriving it",
        src:find("var nk = im.needsYou;", 1, true) ~= nil
        and src:find('var needs = nk ? (nk === "needs")', 1, true) ~= nil)
  check("instances row: a heads-up loses the red dot too",
        src:find('if(nk === "fyi") st = "idle";', 1, true) ~= nil)
end

-- ---- a long tool call is work, not a stalled card (2026-09-18) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("statusWords: a working session names the tool it is waiting inside",
        src:find('st === "working" && it && typeof it.tool_started_at === "number"', 1, true) ~= nil
        and src:find('return "Working - " + esc(it.tool_name', 1, true) ~= nil)
  check("statusWords: under a minute stays plain Working",
        src:find("if(secs >= 60)", 1, true) ~= nil)
  check("watchdog: the tool cap is passed to core.isHung",
        src:find("core.isHung(it, w and w.ts, now, hungMin * 60, hungToolMin * 60)", 1, true) ~= nil
        and src:find('escalation.hung.toolMinutes', 1, true) ~= nil)
end

-- ---- Close selected: the panel asks, Lua decides (2026-09-25) ----
-- 34 merged wgsUltra unit tabs piled up with no way to clear them. The checkboxes only name keys;
-- whether a session may close is Lua's call, re-made from fresh state, never the panel's word.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local body = src:match("function FX%.closeSessions%(text%)(.-)\nend\n") or ""
  check("close selected: Lua re-vets every key with core.cleanupVerdict",
        body:find("core.cleanupVerdict(byK[k], now, idle)", 1, true) ~= nil)
  -- 2026-10-13: the call also passes each session's possible tab names (a leftover-named tab, Adam's call)
  check("close selected: ...plans the closes in core (tag, name, or a window's unnamed tabs by count)",
        body:find("core.cleanupPlan(all, regs, tags, labels, selected, now, names)", 1, true) ~= nil)
  check("close selected: ...and never presses a key or focuses a window",
        body ~= "" and not body:find("keyStroke", 1, true) and not body:find("dispatchSerialized", 1, true)
        and not body:find("closeWindow", 1, true))
  check("close selected: the message routes to FX.closeSessions",
        src:find('if a == "close-sessions" then FX.closeSessions(tostring(payload.text or "")); return end', 1, true) ~= nil)
  check("close selected: each row's checkbox key goes through esc()",
        src:find([[class="in-ck" data-ck="' + esc(im.key) + '"']], 1, true) ~= nil)
  check("close selected: a disabled checkbox's reason goes through esc()",
        src:find([[' disabled title="' + esc(im.cleanWhy]], 1, true) ~= nil)
  check("close selected: the tick stamps the verdict before the stacks count it",
        (src:find("FX.annotateCleanup(list, cfg)", 1, true) or math.huge)
          < (src:find("FX._stackLeads = core.stackInstances(", 1, true) or 0))
  check("close selected: Settings -> Tile cleanup saves cleanup.idleHours",
        src:find('cleanup: { idleHours: num("s-clean-hours", 12) },', 1, true) ~= nil
        and src:find('val("s-clean-hours", cv(cfg,"cleanup.idleHours",12));', 1, true) ~= nil)
end

-- ---- Commit stats under the fleet block (2026-09-25) ----
do
  local function slurp(p) local f = io.open(ROOT .. p, "r"); local s = f and f:read("*a") or ""; if f then f:close() end; return s end
  local src = slurp("claude-dashboard.lua")
  local usage, commits, detail = src:find('<div id="usage-foot">', 1, true), src:find('<div id="commit-foot"', 1, true),
                                 src:find('<div id="detail">', 1, true)
  check("commits: the block sits right under the fleet usage block",
        usage ~= nil and commits ~= nil and usage < commits)
  -- REQUIREMENT CHANGE 2026-10-22: the detail panel moved up from below the commits to right under the
  -- cards (Adam: "tired of having to scroll down to approve"); tests/commits-layout.browser.test.js measures it
  check("detail: the selected card's panel comes before the fleet usage and the commit lines",
        detail ~= nil and usage ~= nil and detail < usage)
  local ur = src:find('if a == "usage-refresh" then', 1, true)
  local urEnd = ur and src:find("\n  end\n", ur, true)
  check("commits: Update now also refreshes the commit stats",
        ur ~= nil and urEnd ~= nil and src:sub(ur, urEnd):find("FX.refreshCommits(true)", 1, true) ~= nil)
  check("commits: opening the drawer asks for a fresh count", src:find('if a == "commits-open" then', 1, true) ~= nil)
  check("commits: the 60s push timer is retained", src:find("M.commitsTimer = hs.timer.doEvery(", 1, true) ~= nil)
  local stops = 0
  for _ in src:gmatch('"usageTimer", "officialUsageTimer", "commitsTimer" }') do stops = stops + 1 end
  eq("commits: both the re-load and the quit teardown stop the timer", stops, 2)
  check("commits: the first count is retained through after()", src:find("after(3.0, function() pcall(FX.refreshCommits) end)", 1, true) ~= nil)
  check("commits: a late callback checks it still owns the slot",
        src:find("core.prCallbackOwns(FX._commits.inflight", 1, true) ~= nil)
  -- 2026-09-25: the %z parse moved into core.localTzOffset (tests/tz-offset.test.lua proves it); the requirement is unchanged.
  check("commits: the local offset comes from %z", src:find("core.localTzOffset(", 1, true) ~= nil)
  local rc = src:find("function FX.refreshCommits(", 1, true)
  local rcEnd = rc and src:find("\nend\n", rc, true)
  local body = (rc and rcEnd) and src:sub(rc, rcEnd) or ""
  check("commits: git runs in an hs.task, never on the tick",
        body:find('hs.task.new("/bin/sh"', 1, true) ~= nil and body:find("hs.execute", 1, true) == nil)
  check("commits: the panel receiver exists", src:find("window.ccCommits = function", 1, true) ~= nil)
  -- 2026-09-28 requirement change: the three no longer spell out their own file lists; each reads
  -- SHIPPED, so cc-commits.sh ships when SHIPPED sends it to ~/.claude and each of them reads SHIPPED
  -- (install.test.sh checks the copies themselves match SHIPPED).
  check("commits: SHIPPED sends cc-commits.sh to ~/.claude",
        slurp("SHIPPED"):find("\ncc%-commits%.sh%s+[^\n]*claude") ~= nil)
  for _, p in ipairs({ "Makefile", "install.sh", "uninstall.sh" }) do
    check("commits: " .. p .. " ships cc-commits.sh (reads SHIPPED)", slurp(p):find("SHIPPED", 1, true) ~= nil)
  end
  local listed = false
  for _, f in ipairs(core.FEATURES) do if f.key == "commits" then listed = true end end
  check("commits: the Features list explains it", listed)

  -- 2026-09-28: each commit links to the session that made them, found in the transcripts
  local pc = src:find("function FX.pushCommits(", 1, true)
  local pcEnd = pc and src:find("\nend\n", pc, true)
  check("commit sessions: each push marks which linked sessions are live",
        pc ~= nil and pcEnd ~= nil and src:sub(pc, pcEnd):find("core.annotateCommitSessions(", 1, true) ~= nil)
  local ot = src:find("function commitOpenTranscript(el){", 1, true)
  local otEnd = ot and src:find("\n    }\n", ot, true)
  local otBody = (ot and otEnd) and src:sub(ot, otEnd) or ""
  check("commit sessions: Transcript selects that session's tile and opens its Transcript tab",
        otBody:find("selectTile(k)", 1, true) ~= nil and otBody:find('setDetailTab("transcript"', 1, true) ~= nil)
  check("commit sessions: cc-commits.sh lists the commits each transcript printed",
        slurp("cc-commits.sh"):find("@@commitsess", 1, true) ~= nil)
end

-- ---- Local UTC offset follows daylight saving (2026-09-25) ----
do
  -- 2026-09-25: open-cost-view used os.difftime(now, os.time(os.date("!*t", now))); os.time reads that UTC table as standard time, so EDT came out -5h and the cost chart's days sat an hour late.
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("tz: the dashboard never derives the offset from a UTC table", src:find('os.date("!*t"', 1, true) == nil)
  local cv = src:find('if a == "open-cost-view" then', 1, true)
  local cvEnd = cv and src:find("\n  end\n", cv, true)
  check("tz: open-cost-view takes its offset from core.localTzOffset",
        cv ~= nil and cvEnd ~= nil and src:sub(cv, cvEnd):find("core.localTzOffset(nowt)", 1, true) ~= nil)
end

-- ---- Sessions set to [1m] read a 1M context window (2026-09-28) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("1m: the per-tick context bar passes the session's [1m] opt-in",
        src:find("core.contextFractionFor(cfg, u.model or it.model, it.context_tokens, { oneM = FX.sessionOneM(it) })", 1, true) ~= nil)
  local usagePass = src:find("cfrac = core.contextFractionFor(cfg, st.lastModel or it.model, ctoks, { oneM = oneM })", 1, true)
  check("1m: the 60s usage pass passes it too", usagePass ~= nil)
  local readOneM = src:find("local oneM = FX.sessionOneM(it)", 1, true)
  local overwrite = src:find("if st.lastModel and st.lastModel ~= \"\" then it.model = st.lastModel", 1, true)
  check("1m: ...reading it before the live model overwrites it.model",
        readOneM ~= nil and overwrite ~= nil and readOneM < overwrite)
  check("1m: the opt-in comes from the status file's own model and Claude Code's settings files",
        src:find("function FX.sessionOneM(it)", 1, true) ~= nil
        and src:find("core.configuredModelOneM(it.statusModel", 1, true) ~= nil
        and src:find("/.claude/settings.local.json", 1, true) ~= nil)
end

-- ---- The gate's fallback is described accurately (2026-09-28) ----
-- 2026-09-28: Settings said an unanswered gate "safely falls back to Claude's own prompt — it never
-- auto-approves". cc-approve.sh falls back SILENTLY, so Claude Code's permission mode decides: a
-- prompt in Manual mode, but auto/bypass mode can run the tool with nobody asked.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("gate help: no longer promises it never auto-approves", src:find("it never auto-approves.</div>", 1, true) == nil)
  check("gate help: says Claude Code's own permission mode decides",
        src:find("Claude Code's own permission mode decides", 1, true) ~= nil)
end

-- ---- always-ask commands in Settings (2026-09-28) ----
-- Build program unit 5: Settings > Approvals lists the built-in always-ask rules read-only and
-- takes extra ones in a textarea saved as policies.alwaysAsk.patterns.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local sec = src:match('<div class="s%-sec">Always ask(.-)<div class="s%-sec">')
             or src:match('<div class="s%-sec">Always ask(.-)<div id="s%-foot">') or ""
  check("always-ask settings: an Always ask section exists  (len=" .. #sec .. ")", #sec > 0)
  local builtins = sec:match('id="s%-aa%-builtins"[^>]*>(.-)</div>') or ""
  local missing = {}
  for _, b in ipairs(core.ALWAYS_ASK_BUILTINS) do
    if not builtins:find("<code>" .. b.rule .. "</code>", 1, true) then missing[#missing + 1] = b.rule end
  end
  check("always-ask settings: every built-in rule is listed  (missing: " .. table.concat(missing, ", ") .. ")",
        #builtins > 0 and #missing == 0)
  check("always-ask settings: the built-ins are read-only (no input among them)",
        #builtins > 0 and not builtins:find("<input", 1, true) and not builtins:find("<textarea", 1, true))
  check("always-ask settings: extras go in a textarea",
        sec:find('<textarea id="s-aa-extra" class="s-area"></textarea>', 1, true) ~= nil)
  check("always-ask settings: the form shows the saved extras",
        src:find('val("s-aa-extra", (cv(cfg,"policies.alwaysAsk.patterns",[])||[]).join("\\n"));', 1, true) ~= nil)
  check("always-ask settings: ...and Save writes them to policies.alwaysAsk.patterns",
        src:find('alwaysAsk: { patterns: lines("s-aa-extra") }', 1, true) ~= nil)
  check("always-ask settings: the section sits in the Approvals tab",
        src:find('s("Always ask")', 1, true) ~= nil
        and src:find('if(s("Headless approvals")||s("Questions")||s("Approval gate")||s("Policies")||s("Always ask")) return "approvals";', 1, true) ~= nil)
end

-- ---- Talk mode is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-09-28 pins here
-- asserted talk mode existed. Gone with it: the tile menu's toggle and the detail panel's button, the
-- TALK badge, ~/.claude/cc-talk/ and cc-approve.sh's discussion-only denials (with the read-only
-- command judge only they used). Kept: the worktree fence, which judges read-only git with
-- _cc_ro_git, and the always-ask layer and the gate after it.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, lib, app = slurp("claude-dashboard.lua"), slurp("cc-lib.sh"), slurp("cc-approve.sh")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no talk: no cc-talk/ folder in the panel", not src:find("FX.TALK_DIR", 1, true) and not src:find("cc-talk", 1, true))
  check("no talk: no toggle", not src:find("FX.toggleTalk", 1, true) and not src:find("FX.talkOn", 1, true) and not src:find("FX.setTalk", 1, true))
  check("no talk: the tile menu offers no Talk mode", not src:find("Talk mode (discussion only)", 1, true))
  check("no talk: the detail panel has no Talk mode button", not src:find('id="b-talk"', 1, true) and not src:find("act('talk')", 1, true)
        and not src:find('if a == "talk" then', 1, true))
  check("no talk: no TALK badge and no it.talk", not src:find("talkBadge", 1, true) and not src:find("it.talk", 1, true))
  check("no talk: the hooks keep no cc-talk folder", not lib:find("CC_TALK_DIR", 1, true) and not lib:find("cc_talk_", 1, true))
  check("no talk: cc-approve.sh denies nothing as talk mode", not app:find("cc_talk_candidate", 1, true) and not app:find("Talk mode: discussion only", 1, true))
  check("no talk: the read-only command judge only talk mode used is gone", not lib:find("cc_cmd_readonly", 1, true) and not lib:find("_cc_ro_text", 1, true))
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no talk: no Talk mode in the feature list", okCore and not keys.talk)
  -- what stays
  check("kept: the worktree fence still judges read-only git", lib:find("\n_cc_fence_ro() {", 1, true) ~= nil and lib:find("\n_cc_ro_git() {", 1, true) ~= nil)
  check("kept: cc-approve.sh still runs the fence and always-ask", app:find("cc_fence_", 1, true) ~= nil and app:find("cc_always_ask_match", 1, true) ~= nil)
end

-- ---- readiness before typing: every automated typist asks first (2026-09-28) ----
-- Build program unit 11: auto-feed, the router, a rule's nudge/continue, auto-continue, the
-- self-summary and the /rc sweep all type through FX.typeWhenReady, which asks core.readyToType
-- (kitty: with the screen from FX.kittyScreen) in the serialized slot, right before typing.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local twr = src:match("function FX%.typeWhenReady%(it, typist, fn, opts%)(.-)\nend\n") or ""
  check("readiness: FX.typeWhenReady exists  (len=" .. #twr .. ")", #twr > 0)
  check("readiness: it asks core.readyToType", twr:find("core.readyToType(", 1, true) ~= nil)
  check("readiness: ...with kitty's screen read right before typing", twr:find("FX.kittyScreen(", 1, true) ~= nil)
  check("readiness: ...in the serialized slot", twr:find("dispatchSerialized(", 1, true) ~= nil)
  local refusedFn = src:match("function FX%.typingRefused%(it, typist, why, view%)(.-)\nend\n") or ""
  check("readiness: a refusal is ledgered as typing_refused (once: it sets the hold)",
        twr:find("FX.typingRefused(", 1, true) ~= nil
        and refusedFn:find('ledgerFor(it, { type = "typing_refused", by = typist, reason = why })', 1, true) ~= nil
        and refusedFn:find("FX._typing.held[key] = { episode = core.typingEpisode(view or it)", 1, true) ~= nil)
  check("readiness: a send-time refusal holds on the live view's episode, ledgered as the tile",
        twr:find("FX.typingRefused(it, typist, why2, live)", 1, true) ~= nil)
  check("readiness: a held session is skipped until its status changes", twr:find("core.typingHeld(", 1, true) ~= nil)
  check("readiness: the fire-time view is the live status file", twr:find("core.typingView(", 1, true) ~= nil
        and twr:find("FX.liveStatusFor(", 1, true) ~= nil)
  check("readiness: FX.kittyScreen reads get-text", src:find('core.kittyCmd("get-text", kittyItem(target))', 1, true) ~= nil)

  -- (a rule's nudge and continue asked first too; they went with automation rules, 2026-11-19)
  local body = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  -- (2026-11-19, requirement change: auto-feed and the router went with the task queue)
  check("readiness: auto-continue asks first", body:find('FX.typeWhenReady(ct, "auto-continue", function(', 1, true) ~= nil)
  check("readiness: the self-summary asks first", body:find('FX.typeWhenReady(su, "summary", function(', 1, true) ~= nil)
  check("readiness: no automated feed/continue/summary dispatches around it",
        not body:find('dispatchSerialized(it, "queue-feed"', 1, true) and not body:find('dispatchSerialized(item, "queue-feed"', 1, true)
        and not body:find('dispatchSerialized(ct, "continue"', 1, true) and not body:find('dispatchSerialized(su, "summary"', 1, true))
  check("readiness: a vanished session's hold and count are reaped",
        body:find("core.reapUnbacked(FX._typing.held, newPrev)", 1, true) ~= nil
        and body:find("core.reapUnbacked(FX._typing.queued, newPrev)", 1, true) ~= nil)
  check("readiness: the /rc sweep asks first", src:find('FX.typeWhenReady(it, "rc-sweep", function(', 1, true) ~= nil
        and not src:find('dispatchSerialized(it, "rc"', 1, true))

  -- kitty: the text and the Return are two writes (one "text\r" write reads as a paste)
  check("readiness: kitty never sends text and Return in one write",
        not src:find('{ text = text .. "\\r" }', 1, true) and not src:find('(payload.text .. "\\r")', 1, true))
  local kt = src:match("function FX%.kittyType%(target, lines%)(.-)\nend\n") or ""
  check("readiness: FX.kittyType writes the text, then the Return on its own",
        kt:find('core.kittyCmd("text", item, { text = line })', 1, true) ~= nil
        and kt:find('core.kittyCmd("key", item, { token = "enter" })', 1, true) ~= nil)
end

-- ---- auto-continue backs off when turns change nothing (2026-09-28) ----
-- 2026-09-28: a stuck session was nudged every minute: every done reset the budget, and a continue
-- rule typed on every done edge. core.stepAutoContinue now keeps a no-progress streak and waits.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("backoff: the turn label step records whose prompt started the turn",
        src:find("it.turnOrigin = st.origin", 1, true) ~= nil)
  check("backoff: ...and says while a label is still coming",
        src:find("it.turnLabelPending = (st.label == nil and st.tries < 5) or nil", 1, true) ~= nil)
  check("backoff: auto-continue reads autoContinue.backoff.startSeconds (default 120)",
        src:find('backoffStart = tonumber(core.config(cfg, "autoContinue.backoff.startSeconds", 120))', 1, true) ~= nil)
  check("backoff: ...and autoContinue.backoff.maxSeconds (default 1800)",
        src:find('backoffMax = tonumber(core.config(cfg, "autoContinue.backoff.maxSeconds", 1800))', 1, true) ~= nil)
  check("backoff: the tile carries how long it still waits", src:find("it.backoffSeconds = cstep.backoff", 1, true) ~= nil)
  -- 2026-11-19, REQUIREMENT CHANGE: a rule's held continue went with automation rules -- its three
  -- pins, and the autoContinueState.rule reap, are gone; the per-tile turn state is still reaped.
  check("backoff: per-tile state is reaped with the tile",
        src:find("core.reapUnbacked(autoContinueState.turnSeen, newPrev)", 1, true) ~= nil)
  check("backoff: the streak is reaped against the live budget keys",
        src:find("core.reapUnbacked(autoContinueState.streak, liveBudgetKeys)", 1, true) ~= nil
        and src:find("or next(autoContinueState.streak) then", 1, true) ~= nil)
  check("backoff: the card shows 'backing off' through esc()",
        src:find("var label = esc(statusWords(it));\n      label += esc(backoffTail(it));", 1, true) ~= nil)
  check("backoff: ...and so does the detail panel",
        src:find('(it.stale && !bgRunning(it) ? " - stale" : "") + backoffTail(it);', 1, true) ~= nil)
  local df = io.open(ROOT .. "defaults/cc-config.json", "r")
  local dsrc = df and df:read("*a") or ""
  if df then df:close() end
  local okd, dcfg = pcall(core.json.decode, dsrc)
  local ac = okd and type(dcfg) == "table" and dcfg.autoContinue or {}
  eq("backoff: a fresh install has auto-continue on", ac.enabled, true)
  eq("backoff: ...backing off from 2 minutes", (ac.backoff or {}).startSeconds, 120)
  eq("backoff: ...up to 30", (ac.backoff or {}).maxSeconds, 1800)
end

-- ---- auto-continue leaves Claude Code's own retries and idle wakes alone (2026-11-16) ----
-- 2026-11-16: auto-continue typed "[shepherd] continue" into Chargeback Sentinel three times during
-- an outage, interrupting Claude Code's own retries of a turn an expired Monitor's notice had opened.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("retry: the tick judges a retry against its own clock",
        src:find("local err = core.transcriptError(tail, now)", 1, true) ~= nil)
  check("retry: ...and the card carries whether Claude Code is still retrying",
        src:find("it.error_retrying = err.retrying", 1, true) ~= nil)
  check("idle wake: the card says whether an expired Monitor opened its errored turn, before auto-continue steps",
        src:find("it.idleWake = autoContinueOn and FX.idleWakeFor(it, tail) or nil\n    local cstep = core.stepAutoContinue(", 1, true) ~= nil)
  check("idle wake: a StopFailure error with no tail reads its own, once per status write",
        src:find("if memo and memo.updated == it.updated then return memo.v end", 1, true) ~= nil)
end

-- ---- the session mailbox is stepped every tick (2026-09-29) ----
-- Build program unit 11a. tests/mailbox.test.lua drives FX.stepMailbox itself; this pins that the
-- tick runs it (after the annotations it reads, isolated so a failure can't stop the tick) and
-- that its typed nudge goes through the readiness door, never straight to the window.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  check("mailbox: the tick steps the mailbox, isolated in a pcall", tick:find("pcall(FX.stepMailbox, list)", 1, true) ~= nil)
  local nudge = src:match("function FX%.mailboxNudge%(it%)(.-)\nend\n") or ""
  check("mailbox: an idle session's nudge waits for readiness",
        nudge:find('FX.typeWhenReady(it, "mailbox", function()', 1, true) ~= nil)
  check("mailbox: ...and is typed as one line, claimed first",
        nudge:find("FX.mailboxClaim(key)", 1, true) ~= nil and nudge:find("core.mailboxNudge(c.text)", 1, true) ~= nil)
  check("mailbox: FX.INBOX_DIR reads CC_INBOX_DIR, as cc-lib.sh does",
        src:find('FX.INBOX_DIR = os.getenv("CC_INBOX_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-inbox")', 1, true) ~= nil)
end

-- ---- cc-send is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-09-29 pins here
-- asserted the tick stepped cc-send requests. Gone with it: cc-send.sh (out of SHIPPED), ~/.claude/cc-send/
-- (FX.SEND_DIR, FX.stepSend and its handlers, cc_send_prune), core's request and target parts
-- (SEND, sendTarget, sendText, sendMarker...), and the crossings only cc-send made ("send" and
-- "send-reply": FX.sendHold, crossPublishSend / Reply, crossFollow, sendFollowStep). Kept: the
-- "deliver to a live session" helper (FX.deliverTo) and the live-session picker (FX.sendViews,
-- core.sendCandidates / sendBlocked / sendRank), which tickets use, and the crossings of tickets.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, lib, shipped = slurp("claude-dashboard.lua"), slurp("cc-lib.sh"), slurp("SHIPPED")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no send: cc-send.sh isn't shipped, or in the checkout", not shipped:find("cc-send.sh", 1, true) and io.open(ROOT .. "cc-send.sh", "r") == nil)
  check("no send: the tick steps no request", not src:find("FX.stepSend", 1, true) and not src:find("FX.SEND_DIR", 1, true)
        and not src:find("FX.sendHandle", 1, true))
  check("no send: the hooks keep no cc-send folder", not lib:find("CC_SEND_DIR", 1, true) and not lib:find("cc_send_prune", 1, true))
  check("no send: no crossing of a send or its reply", not src:find("FX.sendHold", 1, true) and not src:find("FX.crossPublishSend", 1, true)
        and not src:find("FX.crossFollow", 1, true) and not src:find('rec.kind == "send', 1, true))
  check("no send: core keeps none of the request side", okCore and core2.SEND == nil and core2.sendTarget == nil and core2.sendText == nil
        and core2.sendMarker == nil and core2.parseSendRequest == nil and core2.sendFollowStep == nil and core2.crossSendRecord == nil)
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no send: no cc-send in the feature list", okCore and not keys.send)
  -- what stays (tickets use it)
  local deliver = src:match("function FX%.deliverTo%(it, text, meta%)(.-)\nend\n") or ""
  check("kept: a delivery goes through the mailbox (marked, ledgered, through the automation door)",
        deliver:find("FX.mailboxSend(it.key, text, meta)", 1, true) ~= nil and not deliver:find("pasteIntoWindow", 1, true))
  check("kept: the live-session picker tickets use", src:find("\nfunction FX.sendViews(list)", 1, true) ~= nil
        and okCore and type(core2.sendCandidates) == "function" and type(core2.sendBlocked) == "function")
end

-- ---- Cross-repo tickets are stepped every tick (2026-09-29) ----
-- Build program unit 29. tests/ticket.test.lua drives FX.stepTickets itself; this pins that the tick
-- runs it, isolated in a pcall, AFTER the needs-you stamp it reads (a session waiting on Adam is never
-- offered a ticket), that every handover goes through unit 30's FX.deliverTo -- never a second
-- delivery path, never straight to a window -- that the board is pushed each tick, and that the
-- ended session's tickets go back in FX.removeStatus.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  local stamp, step = tick:find("FX.annotateNeedsYou(list)", 1, true), tick:find("pcall(FX.stepTickets, list)", 1, true)
  check("tickets: the tick steps them, isolated in a pcall", step ~= nil)
  check("tickets: ...after the needs-you stamp", stamp ~= nil and step ~= nil and step > stamp)
  check("tickets: the tick pushes the board's rows", tick:find("pcall(FX.pushTickets)", 1, true) ~= nil)
  local offer = src:match("function FX%.ticketOffer%(t, views, held, now%)(.-)\nend\n") or ""
  local tell = src:match("function FX%.ticketTell%(t, role, tileOf, now%)(.-)\nend\n") or ""
  check("tickets: an offer goes through FX.deliverTo, claimed first (FX.ticketUpdate)",
        offer:find("FX.deliverTo(it, core.ticketOfferText(", 1, true) ~= nil
        and offer:find("FX.ticketUpdate(t.id", 1, true) ~= nil
        and offer:find("FX.ticketUpdate(t.id", 1, true) < offer:find("FX.deliverTo(", 1, true))
  check("tickets: news goes through FX.deliverTo too", tell:find("FX.deliverTo(it, core.ticketNewsText(", 1, true) ~= nil)
  check("tickets: nothing is typed or pasted straight into a window",
        not offer:find("pasteIntoWindow", 1, true) and not tell:find("pasteIntoWindow", 1, true)
        and not offer:find("mailboxSend", 1, true) and not tell:find("mailboxSend", 1, true))
  local rs = src:match("function FX%.removeStatus%(key%)(.-)\nend\n") or ""
  check("tickets: FX.removeStatus puts back the tickets the ended session held", rs:find("pcall(FX.ticketRelease, key)", 1, true) ~= nil)
  check("tickets: FX.TICKETS_DIR reads CC_TICKETS_DIR, as cc-lib.sh does",
        src:find('FX.TICKETS_DIR = os.getenv("CC_TICKETS_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-tickets")', 1, true) ~= nil)
  check("tickets: the bridge takes Open a tab for it from the board (an id) and a card (a key)",
        src:find('if a == "ticket-tab" then FX.openTicketTab(tostring(payload.v or "")); return end', 1, true) ~= nil
        and src:find('if a == "ticket-tab-card" then FX.openTicketTabFor(tostring(payload.v or "")); return end', 1, true) ~= nil)
  local lib = io.open(ROOT .. "cc-lib.sh", "r")
  local ls = lib and lib:read("*a") or ""
  if lib then lib:close() end
  check("tickets: cc-lib.sh defaults CC_TICKETS_DIR to the same folder",
        ls:find('CC_TICKETS_DIR="${CC_TICKETS_DIR:-${HOME}/.claude/cc-tickets}"', 1, true) ~= nil)
  -- 2026-10-03: the list gained "finish" (A2's compaction part) after the lease
  -- 2026-10-14: ...and "crossings" (Shepherd's notes on held crossings) after the tickets
  check("tickets: SessionStart has a tickets part",
        ls:find('CC_CONTEXT_PARTS="notes lease finish tickets crossings onpurpose plan handoff mailbox"', 1, true) ~= nil)   -- 2026-11-19: decisions part gone with the Inbox
end

-- ---- Crossings are stepped every tick, and only Adam's click publishes (2026-10-14) ----
-- Adam: "projects should not be able to utilize having shepherd to talk to each other, that needs to be
-- an approved translation between the two rather than something automatic". tests/cross.test.lua drives
-- FX.stepCrossings and FX.crossDecide itself; these pin the wiring: the step runs BEFORE the needs-you
-- stamp (it.crossing makes the author's card red), the bridge's one way in, the folder both halves
-- share, a decision read back from disk, and that nothing but a decision publishes into a ticket.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  local stamp, step = tick:find("FX.annotateNeedsYou(list)", 1, true), tick:find("pcall(FX.stepCrossings, list)", 1, true)
  check("crossings: the tick steps them, isolated in a pcall", step ~= nil)
  check("crossings: ...BEFORE the needs-you stamp reads it.crossing", stamp ~= nil and step ~= nil and step < stamp)
  check("crossings: ...and before the tickets step (a waiting close keeps its ticket from being offered)",
        step ~= nil and tick:find("pcall(FX.stepTickets, list)", 1, true) ~= nil and step < tick:find("pcall(FX.stepTickets, list)", 1, true))
  check("crossings: the bridge's one way in is Adam's decision",
        src:find('if a == "cross-decide" then FX.crossDecide(tostring(payload.v or ""), tostring(payload.text or "")); return end', 1, true) ~= nil)
  check("crossings: FX.CROSS_DIR reads CC_CROSS_DIR, as cc-lib.sh does",
        src:find('FX.CROSS_DIR = os.getenv("CC_CROSS_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-cross")', 1, true) ~= nil)
  local dec = src:match("function FX%.crossDecide%(cid, payloadJson%)(.-)\nend\n") or ""
  check("crossings: a decision re-reads the record from disk and needs it pending",
        dec:find("local rec = FX.crossLoad(cid)", 1, true) ~= nil and dec:find('rec.state ~= "pending"', 1, true) ~= nil)
  check("crossings: ...decides once (a double click)", dec:find("FX._cross.sent[cid]", 1, true) ~= nil)
  -- the only callers of the publisher are Adam's decision and the retry of an approved record
  local n = 0
  for _ in src:gmatch("FX%.crossPublish%(") do n = n + 1 end
  check("crossings: only a decision (and its retry) publishes", n == 3)   -- the definition, crossDecide, stepCrossings' retry
  local step2 = src:match("function FX%.stepCrossings%(list%)(.-)\nend\n") or ""
  check("crossings: the retry publishes only an APPROVED record",
        step2:find('rec.state == "approved" and not rec.published', 1, true) ~= nil)
  check("crossings: the tickets step offers only published tickets",
        (src:match("function FX%.stepTickets%(list%)(.-)\nend\n") or ""):find("core.ticketPublished(t)", 1, true) ~= nil)
  local lib = io.open(ROOT .. "cc-lib.sh", "r")
  local ls = lib and lib:read("*a") or ""
  if lib then lib:close() end
  check("crossings: cc-lib.sh defaults CC_CROSS_DIR to the same folder",
        ls:find('CC_CROSS_DIR="${CC_CROSS_DIR:-${HOME}/.claude/cc-cross}"', 1, true) ~= nil)
  -- 2026-11-19: "a held session's start takes no crossing notes either" went with the hands-off hold (REQUIREMENT CHANGE)
  check("crossings: cc_remove prunes them, never by key", (ls:match("\ncc_remove%(%) {(.-)\n}\n") or ""):find("cc_cross_prune\n", 1, true) ~= nil)
  local tkf = io.open(ROOT .. "cc-ticket.sh", "r")
  local ts = tkf and tkf:read("*a") or ""
  if tkf then tkf:close() end
  check("crossings: cc-ticket.sh never writes a ticket file itself (Shepherd publishes)",
        not ts:find('> "$CC_TICKETS_DIR', 1, true) and not ts:find('mv "$TMP" "$CC_TICKETS_DIR', 1, true))
  check("crossings: ...it leaves requests for Adam (cc_cross_request)", ts:find("cc_cross_request", 1, true) ~= nil)
  -- 2026-11-19: REQUIREMENT CHANGE -- unit 2's cc-send crossings (a send held before delivery, its
  -- reply followed and held) went with cc-send; the tickets' crossings above are unchanged
  check("crossings: the tick follows no send's reply any more", not step2:find("FX.crossFollow", 1, true)
        and not step2:find("rec._deliverable", 1, true))
  check("crossings: the generic Approve/Deny lock on a card red only for its crossing",
        src:find('var crossOnly = !remote && it.needsYouSource === "cross"', 1, true) ~= nil
        and src:find("lockCtl(bap, crossOnly ? CROSS_LOCK_T", 1, true) ~= nil
        and src:find("lockCtl(bdeny, crossOnly ? CROSS_LOCK_T", 1, true) ~= nil)
end

-- ---- Capture as scenario (2026-09-29) ----
-- A card's transcript window, scrubbed by the installed cc-scrub.js, saved to ~/.claude/cc-scenarios/
-- with a label to fill in -- a case for tests/scenario-replay.test.lua. tests/scenario-capture.test.lua
-- drives FX.captureScenario itself; these pin the two ways in and where it writes.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("scenario: the detail panel has a Capture as scenario button",
        src:find('id="b-scenario" onclick="captureScenario()"', 1, true) ~= nil)
  check("scenario: ...which sends the selected card",
        src:find('function captureScenario(){ if(selectedKey) send("capture-scenario", selectedKey); }', 1, true) ~= nil)
  check("scenario: the panel's handler captures that card",
        src:find('if a == "capture-scenario" then', 1, true) ~= nil and src:find("FX.captureScenario(it)", 1, true) ~= nil)
  check("scenario: the card's menu has it too",
        src:find('title = "Capture as scenario…"', 1, true) ~= nil
        and src:find([[send('capture-scenario', ]], 1, true) ~= nil)
  check("scenario: captures go to ~/.claude/cc-scenarios, never into a repo",
        src:find('FX.SCENARIO_DIR = os.getenv("CC_SCENARIO_DIR") or (CLAUDE_DIR .. "/cc-scenarios")', 1, true) ~= nil)
  check("scenario: the plan is core's, the verdicts core's",
        src:find("core.scenarioCapturePlan(it, os.time()", 1, true) ~= nil
        and src:find("core.scenarioVerdicts(", 1, true) ~= nil)
  check("scenario: the scrubber runs as a retained task, never on the panel's thread",
        src:find("FX._scenarioTasks[plan.name] = t", 1, true) ~= nil)
end

-- ---- the merge checker: its review line, the Verify button, the headless run (2026-09-29) ----
-- Build program unit 17. The behaviour is in tests/checker.test.lua (stubbed hs); these pin the
-- wiring that test can't see: the panel markup, textContent only, the button's handler, and
-- that FX.runHeadless keeps FX.mergeGateLaunch's safety shape.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("checker: the review has a line for it, inside the scrolling body, under the gate and the claim check",
        (src:match('<div class="dm%-body">.-</div>%s*<div class="dm%-acts"') or ""):find('id="dm%-claims"></div>%s*<div class="dm%-checker" id="dm%-checker">') ~= nil)
  local review = src:match("\n    function renderMerge%(it%)%{.-\n    %}\n") or ""
  check("checker: renderMerge fills it from m.checker, with textContent (the summary is a model's words)",
        review:find('getElementById("dm-checker")', 1, true) ~= nil and review:find("checkerText(m.checker)", 1, true) ~= nil
        and review:find("innerHTML", 1, true) == nil)
  check("checker: a session with no merge request shows its Verify verdict in #d-checker",
        src:find('<div id="d-checker"></div>', 1, true) ~= nil and src:find("function renderChecker(it){", 1, true) ~= nil)
  check("checker: a Verify button on every session", src:find('<button id="b-verify" onclick="act(\'verify\')"', 1, true) ~= nil)
  check("checker: ...handled by FX.verifySession", src:find('if a == "verify" then FX.verifySession(tostring(payload.v or "")); return end', 1, true) ~= nil)
  local shared = src:match('var SHARED_IDS = %[(.-)%];') or ""
  check("checker: ...which types nothing, so a shared window never locks it", shared ~= "" and not shared:find("b-verify", 1, true))
  local run = src:match("\nfunction FX%.runHeadless%(.-\nend\n") or ""
  local launch = src:match("\nfunction FX%.headlessLaunch%(.-\nend\n") or ""
  check("checker: FX.runHeadless queues one run per repo (core.mergeGateReleases decides)",
        #run > 0 and src:find("core.mergeGateReleases(runs)", 1, true) ~= nil and src:find("function FX.headlessPump()", 1, true) ~= nil)
  check("checker: the launch goes through the login shell, output to scratch files",
        #launch > 0 and launch:find('"-l", "-c", cmd', 1, true) ~= nil and launch:find("FX.scratchFile(", 1, true) ~= nil)
  check("checker: ...an owner check first in the exit callback",
        launch:find("if FX._headless[h.id] ~= h or h.task ~= myTask then", 1, true) ~= nil)
  check("checker: ...and a retained timeout timer, never bare", launch:find("h.timer = hs.timer.doAfter(", 1, true) ~= nil)
  check("checker: the binary is claudeBinPath's", src:find("FX.claudeBinPath = claudeBinPath", 1, true) ~= nil
        and launch:find("FX.claudeBinPath()", 1, true) ~= nil)
  check("checker: the delegated merge asks core.checkerDelegatedVerdict",
        src:find("core.checkerDelegatedVerdict(", 1, true) ~= nil)
  check("checker: its verdict file is in cc_remove", (io.open(ROOT .. "cc-lib.sh"):read("*a")):find('"$CC_MERGE_DIR/$1.checker.json"', 1, true) ~= nil)
  -- 2026-10-03 (A2): cc-merge.sh's Not yet record, <key>.notyet, goes with the session in both removers
  check("unfinished reminder: the Not yet record is in cc_remove",
        (io.open(ROOT .. "cc-lib.sh"):read("*a")):find('"$CC_MERGE_DIR/$1.notyet"', 1, true) ~= nil)
  check("unfinished reminder: ...and in FX.removeStatus, with its temps",
        (src:match("function FX%.removeStatus%(key%)(.-)\nend") or ""):find('key .. ".notyet"', 1, true) ~= nil
        and (src:match("function FX%.removeStatus%(key%)(.-)\nend") or ""):find('key .. ".notyet.tmp."', 1, true) ~= nil)
  local df = io.open(ROOT .. "defaults/cc-config.json", "r")
  local dsrc = df and df:read("*a") or ""
  if df then df:close() end
  local okd, dcfg = pcall(core.json.decode, dsrc)
  eq("checker: a fresh install checks every merge request", okd and type(dcfg) == "table" and (dcfg.verify or {}).onMerge, true)
end

-- ---- repo-declared merge gate (2026-09-29, build program unit 19) ----
-- merge.repoGate: a request no merge.gates entry matches runs the BASE branch's .worktree-check,
-- read with Shepherd's git (never the worktree), through the same gate runs. Source pins: both
-- gates resolve it, the launch runs the built line, a pruned record takes its scratch copy, a
-- post-merge gate still reading the base holds the tab, and the review labels it and flags an
-- edit to the file -- through textContent.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local resolve = src:match("\nfunction FX%.repoGateFor%(.-\nend\n") or ""
  check("repo gate: FX.repoGateFor reads the base's copy by the repo's git dir, never the worktree",
        #resolve > 0 and resolve:find("core.repoGateReadCmd(r.commonDir, r.base)", 1, true) ~= nil
        and resolve:find("r.worktree", 1, true) == nil)
  local pre = src:match("\nfunction FX%.mergeGate%(.-\nend\n") or ""
  local post = src:match("\nfunction FX%.mergeGatePost%(.-\nend\n") or ""
  check("repo gate: the pre-merge gate resolves it", pre:find("FX.repoGateFor(FX._mergeGates, gkey, gate, r, r.worktree)", 1, true) ~= nil)
  check("repo gate: ...and so does the post-merge gate, in the main checkout",
        post:find("FX.repoGateFor(FX._mergeGatesPost, gkey, gate, r, root)", 1, true) ~= nil)
  local launch = src:match("\nfunction FX%.mergeGateLaunch%(.-\n  return g\nend\n") or ""
  -- 2026-12-11 (US-230): a pass from the unit's own captured run never reads "Shepherd ran it"
  check("capture gate: the review says a captured pass is the unit's own run",
        src:find('(gt.captured ? "the unit\'s own run, captured by Shepherd\'s hook" : "Shepherd ran it")', 1, true) ~= nil)
  -- 2026-12-11 requirement change (US-228): the launch also says whether the run must be fresh
  check("repo gate: the launch runs the built line while the review keeps the gate's name",
        launch:find("core.mergeGateCmd({ command = g.command, run = g.run, fresh = (g.where == \"worktree\") }, g.dir, outFile)", 1, true) ~= nil)
  local prune = src:match("\nfunction FX%.mergeGatePrune%(.-\nend\n") or ""
  check("repo gate: a pruned gate record takes its scratch copy with it", prune:find("pcall(os.remove, g.script)", 1, true) ~= nil)
  check("repo gate: a post-merge gate still reading the base holds the tab",
        src:find('elseif gate and gate.state == "reading" then', 1, true) ~= nil)
  local review = src:match("\n    function renderMerge%(it%)%{.-\n    %}\n") or ""
  check("repo gate: the review names the gate by its label", review:find("gt.label", 1, true) ~= nil)
  check("repo gate: ...and says so while it reads the base's copy", review:find('gt.state === "reading"', 1, true) ~= nil)
  check("repo gate: a warn line for a diff that edits .worktree-check sits in the review's scrolling body",
        (src:match('<div class="dm%-body">.-</div>%s*<div class="dm%-acts"') or ""):find('id="dm%-gatefile"') ~= nil)
  check("repo gate: ...filled through textContent, never innerHTML",
        review:find('getElementById("dm-gatefile")', 1, true) ~= nil and review:find("gfEl.textContent", 1, true) ~= nil
        and review:find("innerHTML", 1, true) == nil)
  check("repo gate: ...warn-coloured", src:find("#d-merge .dm-gatefile { ", 1, true) ~= nil
        and (src:match("#d%-merge %.dm%-gatefile { ([^}]*)}") or ""):find("var(--warn)", 1, true) ~= nil)
end

-- ---- what each session is working on (2026-09-29) ----
-- Build program unit 10. tests/core.test.lua drives core.workingOnLabel / workingOnView and
-- tests/working-on.test.js renders the card; this pins the tick's wiring: the label comes from the
-- tail the tick already read, and the transcript is read again only when its mtime moves.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("workingOn: the tick stamps it.workingOn from the tail it already read",
        src:find("it.workingOn = FX.workingOnFor(it, tail, now)", 1, true) ~= nil)
  local fn = src:match("\nfunction FX%.workingOnFor%(it, tail, now%)(.-)\nend\n") or ""
  check("workingOn: FX.workingOnFor exists", fn ~= "")
  check("workingOn: cached by the transcript's mtime", fn:find('hs.fs.attributes(path, "modification")', 1, true) ~= nil
        and fn:find("c.mt == mt", 1, true) ~= nil)
  check("workingOn: the tick's own tail first -- a read of its own only when the tick had none",
        fn:find("tail or FX.readTail(path, ACTIVITY_BYTES)", 1, true) ~= nil)
  check("workingOn: the first prompt is read once per transcript (a batch unit's only prompt)",
        fn:find("FX.sessionFirstPrompt(it)", 1, true) ~= nil and fn:find("c.first == nil", 1, true) ~= nil)
  check("workingOn: remote tiles never read a local file", fn:find("it.remote", 1, true) ~= nil)
  check("workingOn: the view is core's", fn:find("core.workingOnView(it, now,", 1, true) ~= nil)
  check("workingOn: ended sessions are reaped from the cache", src:find("FX.reapWorkingOn(list)", 1, true) ~= nil)
  local sinks = io.open(ROOT .. "tests/escaping.test.sh"):read("*a")
  check("workingOn: the escaping sweep knows it.workingOn", sinks:find("workingOn", 1, true) ~= nil)
end

-- ---- Resume at the usage limit's reset is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-09-29 pins here
-- asserted the tick stepped the resumes and the card's Resume now / Cancel reached it. Gone with it:
-- the cc-resume.sh hook (out of SHIPPED, settings-hooks.json and core.OUR_HOOK_SCRIPTS; install.sh
-- strips an old install's wiring), ~/.claude/cc-resume/ (FX.RESUME_DIR, CC_RESUME_DIR), FX.stepResume
-- and the card's resume line, core's resume block and the "resumes at the reset" heads-up. Kept: a
-- usage-limit error still reads as an error on its card (Needs you).
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, lib, shipped, hooks, st = slurp("claude-dashboard.lua"), slurp("cc-lib.sh"), slurp("SHIPPED"),
    slurp("settings-hooks.json"), slurp("cc-status.sh")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no resume: cc-resume.sh isn't shipped, wired, or in the checkout", not shipped:find("cc-resume.sh", 1, true)
        and not hooks:find("cc-resume.sh", 1, true) and io.open(ROOT .. "cc-resume.sh", "r") == nil)
  local ours = {}
  for _, n in ipairs(okCore and core2.OUR_HOOK_SCRIPTS or {}) do ours[n] = true end
  check("no resume: core doesn't count it among our hooks", okCore and not ours["cc-resume.sh"])
  check("no resume: the tick steps no resume", not src:find("FX.stepResume", 1, true) and not src:find("FX.RESUME_DIR", 1, true))
  check("no resume: the card has no Resume now / Cancel", not src:find('a == "resume-now"', 1, true) and not src:find("resumeTail", 1, true))
  check("no resume: the hooks keep no cc-resume folder", not lib:find("CC_RESUME_DIR", 1, true) and not st:find("CC_RESUME_DIR", 1, true))
  check("no resume: core keeps none of it", okCore and core2.RESUME == nil and core2.resumePlan == nil and core2.resumeCard == nil
        and core2.resumeRoute == nil and core2.parseResumeArm == nil)
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no resume: no Resume at the limit reset in the feature list", okCore and not keys.resume)
  -- what stays
  local inst = slurp("install.sh")
  check("no resume: install.sh strips an old install's cc-resume.sh wiring and deletes the script",
        inst:find('RETIRED_HOOKS="cc-resume.sh"', 1, true) ~= nil and inst:find('rm -f "$CLAUDE_DIR/$f"', 1, true) ~= nil)
  -- 2026-11-19 REQUIREMENT CHANGE: this pinned "still needs Adam"; asked, Adam chose "Heads-up, not red"
  check("a usage-limit error is a heads-up on its card (Adam's call, 2026-11-19)",
        okCore and core2.needsYouKind({ key = "k", status = "error", error_reason = "budget_exceeded" }, 100) == "fyi")
end

-- ---- automation dry run and trace (2026-09-29) ----
-- Build program unit 14. tests/automation-trace.test.lua drives FX.automationAct and the Trace;
-- this pins that EVERY automatic effect goes through it: the typed ones inside FX.typeWhenReady's
-- slot, the rest at their call sites -- and that each of those effects has no second, unwrapped
-- copy elsewhere in the file.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local act = src:match("\nfunction FX%.automationAct%(kind, it, detail, fn%)(.-)\nend\n") or ""
  check("trace: FX.automationAct exists", act ~= "")
  local dryAt = act:find("core.automationDryRun(loadConfig(), kind)", 1, true)
  local fnAt = act:find("pcall(fn)", 1, true)
  check("trace: it asks the dry-run switches before it runs the effect",
        dryAt ~= nil and fnAt ~= nil and dryAt < fnAt)
  check("trace: a dry run returns without the effect", act:find("return false, core.AUTOMATION_DRY", 1, true) ~= nil
        and act:find("return false, core.AUTOMATION_DRY", 1, true) < fnAt)
  local twr = src:match("\nfunction FX%.typeWhenReady%(it, typist, fn, opts%)(.-)\nend\n") or ""
  check("trace: FX.typeWhenReady types only through FX.automationAct",
        twr:find("FX.automationAct(kind, it, detail, fn)", 1, true) ~= nil
        and twr:find("core.AUTOMATION_TYPISTS[typist]", 1, true) ~= nil
        and not twr:find("\n      fn()", 1, true))
  -- every automated typist has a kind, so its dry-run switch and its Trace rows are the right ones
  local typists, unknown = 0, {}
  for typist in src:gmatch('FX%.typeWhenReady%([%w_%.]+,%s*"([^"]+)"') do
    typists = typists + 1
    if not core.AUTOMATION_TYPISTS[typist] then unknown[#unknown + 1] = typist end
  end
  check("trace: every FX.typeWhenReady sender has a kind  (" .. typists .. " senders; unknown: "
        .. table.concat(unknown, ",") .. ")", typists >= 5 and #unknown == 0)   -- 2026-11-19: 9 -> 5, the queue's and rules' senders went
  -- the direct effects: each sits inside FX.automationAct(<kind>, ...) and appears once
  local function wrapped(kind, needle)
    local count, pos = 0, 0
    while true do
      local s = src:find(needle, pos + 1, true)
      if not s then break end
      count, pos = count + 1, s
    end
    local ok, from = false, 0
    while true do
      local a = src:find('FX.automationAct("' .. kind .. '"', from + 1, true)
      if not a then break end
      local b = src:find(needle, a, true)
      if b and b - a < 3000 then
        local between = src:sub(a, b)
        if not between:find("\nfunction ", 1, true) and not between:find("\nlocal function ", 1, true) then ok = true end
      end
      from = a
    end
    check("trace: " .. kind .. " -- `" .. needle .. "` runs inside FX.automationAct and nowhere else  (copies=" .. count .. ")",
          ok and count == 1)
  end
  wrapped("tabless_end", "FX.endSession(it.key, { auto = true")
  wrapped("respawn", "local launched = FX.spawnSession(rs.editor, rs.project, nil, rs.permissionMode,")
  -- (a rule's log and relabel went with automation rules, 2026-11-19)
  -- (2026-11-19: the rule's feed processor went with the task queue -- requirement change)
  wrapped("mailbox", "FX.writeFileAtomic(path, m.body)")
  -- 2026-11-19: the two "resume" effects went with resume at the limit reset (REQUIREMENT CHANGE)
  check("trace: queue.dryRun has no side door of its own (it goes through the one door now)",
        src:find("queueDry", 1, true) == nil)
  -- a refusal the readiness door makes lands in the Trace too, now and at send time
  check("trace: a readiness refusal is a refused row, now and at send time",
        twr:find('FX.automationNote(kind, it, "refused", why, detail)', 1, true) ~= nil
        and twr:find('FX.automationNote(kind, it, "refused", why2, detail)', 1, true) ~= nil)
  -- 2026-11-19: its "no window match" callers were the queue's feeds; the mailbox's refusals remain
  check("trace: an effect can say it didn't happen (FX.automationRefuse)",
        src:find("\nfunction FX.automationRefuse(why)", 1, true) ~= nil
        and src:find('FX.automationRefuse("write failed")', 1, true) ~= nil)
  -- Settings: one switch for all, one per feature, saved into their own blocks
  check("trace: Settings has the all-automation switch", src:find('id="s-dry-all"', 1, true) ~= nil)
  check("trace: ...and one per feature, from core.DRY_RUN_FEATURES", src:find("var DRY_FEATURES = __DRY_FEATURES__;", 1, true) ~= nil
        and src:find('HTML:gsub("__DRY_FEATURES__"', 1, true) ~= nil)
  check("trace: the queue's old dry-run box moved into that section", src:find('id="s-q-dry"', 1, true) == nil)
  check("trace: Save sends the switches", src:find("dryRun: readDryRunForm()", 1, true) ~= nil)
  check("trace: ...and the handler writes them after the overlay", src:find("core.applyDryRunFlags(cfg, parsed.dryRun)", 1, true) ~= nil)
  check("trace: the section sits on the Automation tab", src:find('s("Dry run")', 1, true) ~= nil)
  -- the Trace: fleet-wide from the menu, per session from the detail panel
  check("trace: the menu opens it", src:find("menuPick('trace')", 1, true) ~= nil and src:find('which === "trace"', 1, true) ~= nil)
  check("trace: the detail panel opens it for the selected session", src:find('onclick="openTrace(selectedKey)"', 1, true) ~= nil)
  check("trace: its overlay exists", src:find('<div id="trace">', 1, true) ~= nil)
  check("trace: the handler serves the collapsed trace", src:find('if a == "open-trace" then', 1, true) ~= nil
        and src:find("core.collapseTrace(FX._automation.trace", 1, true) ~= nil)
  local sinks = io.open(ROOT .. "tests/escaping.test.sh"):read("*a")
  check("trace: the escaping sweep knows the trace rows (tr.)", sinks:find("|tr)", 1, true) ~= nil)
  local df = io.open(ROOT .. "defaults/cc-config.json", "r")
  local dsrc = df and df:read("*a") or ""
  if df then df:close() end
  local okd, dcfg = pcall(core.json.decode, dsrc)
  eq("trace: a fresh install acts for real (automation.dryRun off)",
     okd and type(dcfg) == "table" and (dcfg.automation or {}).dryRun, false)
end

-- ---- the red-first proof (2026-09-29, build program unit 20) ----
-- After the pre-merge gate passes, the unit's changed tests run on a scratch worktree at the
-- merge-base, in the gate lane. Source pins: it shares the lane, starts from the tick, a finished
-- run's leftover worktree is removed, the startup sweep takes a crash's leftover, and the review
-- shows it through textContent -- beside the gate, never read by readiness or the Merge button.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local pump = src:match("\nfunction FX%.mergeGatePump%(.-\nend\n") or ""
  check("red-first: its runs share the repo's one gate lane",
        pump:find("FX._redFirstRuns, FX._redFirstBase", 1, true) ~= nil)
  local launch = src:match("\nfunction FX%.mergeGateLaunch%(.-\n  return g\nend\n") or ""
  check("red-first: a finished run's leftover scratch worktree is removed", launch:find("if g.scratch then FX.redFirstCleanup(g) end", 1, true) ~= nil)
  local ann = src:match("\nfunction FX%.annotateMerges%(.-\nend\n") or ""
  check("red-first: the tick computes it for a waiting request, after the gate",
        ann:find("redFirst = FX.redFirst(r, facts, gate, cfg)", 1, true) ~= nil and ann:find("FX.redFirstPrune(reqs)", 1, true) ~= nil)
  check("red-first: ...and hands it to the review", ann:find("core.checkerView(crec, cid), redFirst)", 1, true) ~= nil)
  local sweep = src:match("\nfunction FX%.pruneScratch%(%)(.-)\nend\n") or ""
  check("red-first: the startup sweep hands a leftover scratch worktree to git, not os.remove",
        sweep:find("core.isRedFirstScratch(", 1, true) ~= nil and sweep:find("FX.redFirstCleanup(", 1, true) ~= nil)
  local cleanup = src:match("\nfunction FX%.redFirstCleanup%(.-\nend\n") or ""
  check("red-first: the cleanup runs in the background on a retained task",
        cleanup:find("hs.task.new(", 1, true) ~= nil and cleanup:find("FX._redFirstCleanups[path] = t", 1, true) ~= nil
        and cleanup:find("hs.execute", 1, true) == nil)
  local readiness = ""
  do
    local cf = io.open(ROOT .. "cc-core.lua", "r")
    local csrc = cf and cf:read("*a") or ""
    if cf then cf:close() end
    readiness = (csrc:match("\nfunction M%.mergeReadiness%(.-\nend\n") or "") .. (csrc:match("\nfunction M%.mergeNeedsYou%(.-\nend\n") or "")
      .. (csrc:match("\nfunction M%.mergeLine%(.-\nend\n") or "")
  end
  check("red-first: readiness, needs-you and the card line never read it (warn only)",
        #readiness > 0 and readiness:find("redFirst", 1, true) == nil)
  check("red-first: the review has its line in the scrolling body, under the gate, claims and checker lines",
        (src:match('<div class="dm%-body">.-</div>%s*<div class="dm%-acts"') or ""):find('id="dm%-checker"></div>%s*<div class="dm%-redfirst" id="dm%-redfirst">') ~= nil)
  local review = src:match("\n    function renderMerge%(it%)%{.-\n    %}\n") or ""
  check("red-first: ...filled from m.redFirst through textContent, never innerHTML",
        review:find("redFirstText(m.redFirst, m.base)", 1, true) ~= nil and review:find("rfEl.textContent = rfv.text", 1, true) ~= nil
        and review:find("innerHTML", 1, true) == nil)
  check("red-first: ...and the Merge button's state never looks at it",
        (review:match("var bm = document.getElementById%(\"dm%-merge\"%);(.-)var pre =") or "x"):find("redFirst", 1, true) == nil)
  check("red-first: not red warns, never the danger colour",
        (src:match("#d%-merge %.dm%-redfirst%.r%-notRed[^{]*{ ([^}]*)}") or ""):find("var(--warn)", 1, true) ~= nil
        and src:find(".dm-redfirst.r-notRed { color:var(--danger)", 1, true) == nil)
end

-- ---- auto-compact with notes (2026-09-29, build program unit 16) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  check("compact: the tick syncs settings.json's override, isolated in a pcall", tick:find("pcall(FX.syncCompactEnv, cfg)", 1, true) ~= nil)
  check("compact: ...and steps each session's due-at and notes, isolated too", tick:find("pcall(FX.stepCompact, list, cfg)", 1, true) ~= nil)
  local save = src:match('if a == "save%-config" then(.-)\n  end\n') or ""
  check("compact: a Settings Save syncs the override right away (forced)", save:find("pcall(FX.syncCompactEnv, cfg, true)", 1, true) ~= nil)
  check("compact: the Settings form sends the whole compact block",
        src:find('compact: { enabled: ck("s-cmp-en"), atPct: num("s-cmp-at",85), notesLeadPct: num("s-cmp-lead",5) },', 1, true) ~= nil)
  check("compact: ...and shows what's saved", src:find('ck("s-cmp-en",     cv(cfg,"compact.enabled",false));', 1, true) ~= nil)
  check("compact: the card's badges include the 📝 chip", src:find("+ bgBadge(it) + notesBadge(it);", 1, true) ~= nil)
  check("compact: the detail panel renders the Notes line", src:find("renderNotes(it);", 1, true) ~= nil
        and src:find('<div id="d-notes"></div>', 1, true) ~= nil)
  check("compact: Diagnostics gets the facts", src:find("pcall(FX.compactFacts, cfg)", 1, true) ~= nil)
  check("compact: FX.NOTES_DIR reads CC_NOTES_DIR, as cc-lib.sh does",
        src:find('FX.NOTES_DIR = os.getenv("CC_NOTES_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-notes")', 1, true) ~= nil)
  local df = io.open(ROOT .. "defaults/cc-config.json", "r")
  local dsrc = df and df:read("*a") or ""
  if df then df:close() end
  local okd, dcfg = pcall(core.json.decode, dsrc)
  local dc = okd and type(dcfg) == "table" and dcfg.compact or {}
  eq("compact: a fresh install compacts early with notes", dc.enabled, true)
  eq("compact: ...at 85%", dc.atPct, 85)
  eq("compact: ...notes 5 points before", dc.notesLeadPct, 5)
  local hf = io.open(ROOT .. "settings-hooks.json", "r")
  local hsrc = hf and hf:read("*a") or ""
  if hf then hf:close() end
  local okh, hooks = pcall(core.json.decode, hsrc)
  local pre = okh and type(hooks) == "table" and type(hooks.hooks) == "table" and hooks.hooks.PreCompact or {}
  eq("compact: PreCompact runs cc-status.sh precompact", type(pre[1]) == "table" and pre[1].hooks[1].command,
     'bash "$HOME/.claude/cc-status.sh" precompact')
end

-- ---- Pinned links are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-09-29 pins here
-- asserted cc-pin.sh, ~/.claude/cc-pins/ and the card's and detail panel's chips. Gone with them:
-- FX.stepPins / openPin / clearPins / prunePins, the open-pin message, pinChipsHtml / renderPins,
-- cc_pins_prune, core's pin rules and tests/fixtures/pin-links.tsv. Kept: the worktree leases' file
-- naming (core.leaseFileName, which pins' encoder used to serve) and cc-pins/ on --purge's list.
do
  local function read(p) local h = io.open(ROOT .. p, "r"); local s = h and h:read("*a") or ""; if h then h:close() end; return s end
  local src, lib, shipped = read("claude-dashboard.lua"), read("cc-lib.sh"), read("SHIPPED")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no pins: cc-pin.sh isn't shipped, or in the checkout", not shipped:find("cc-pin.sh", 1, true) and io.open(ROOT .. "cc-pin.sh", "r") == nil)
  check("no pins: the panel keeps no cc-pins folder", not src:find("FX.PINS_DIR", 1, true) and not src:find("cc-pins", 1, true))
  check("no pins: the tick stamps none and a click opens none", not src:find("FX.stepPins", 1, true) and not src:find("FX.openPin", 1, true)
        and not src:find('a == "open-pin"', 1, true))
  check("no pins: no removers or merge clear them", not src:find("FX.prunePins", 1, true) and not src:find("FX.clearPins", 1, true)
        and not lib:find("cc_pins_prune", 1, true) and not lib:find("CC_PINS_DIR", 1, true))
  check("no pins: no chips on the card or in the detail panel", not src:find("pinChipsHtml", 1, true) and not src:find("renderPins", 1, true)
        and not src:find('id="d-pins"', 1, true) and not src:find("it.pins", 1, true))
  check("no pins: core keeps none of the rules", okCore and core2.pinCheck == nil and core2.pinOpenPlan == nil and core2.parsePins == nil
        and core2.PINS_MAX == nil and core2.pinFileName == nil)
  check("no pins: the shared fixture table is gone too", io.open(ROOT .. "tests/fixtures/pin-links.tsv", "r") == nil)
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no pins: no Pinned links in the feature list", okCore and not keys.pins)
  -- what stays
  check("kept: worktree leases still name their registry file", okCore and core2.leaseFileName("/r/main") == "-r-main.json")
  check("kept: --purge still takes a leftover cc-pins/", read("uninstall.sh"):find(" cc-pins ", 1, true) ~= nil)
end

-- ---- overlap radar and blockedBy on the panel (2026-09-29) ----
-- Build program unit 24: the radar's lines reach the tile, the Instances rows and the merge
-- review; a batch unit's "waits for X" / "blocked by a blocked unit" note reaches the batch
-- review. Branch and file names are anyone's text: esc() into innerHTML, else textContent. The
-- scan runs on its own timer -- the tick only stamps the cached result.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("radar: the tile's meta line carries the overlap (and meta reaches HTML through esc)",
        src:find('if(it.overlap && it.overlap.line){ meta = (meta ? meta + " · " : "") + it.overlap.line; }', 1, true) ~= nil
        and src:find("(wo ? metaHtml(meta, wo) : esc(meta))", 1, true) ~= nil)
  check("radar: an Instances member row shows its overlap, escaped",
        src:find("(im.overlap ? '<div class=\"in-ovl\">' + esc(im.overlap) + '</div>' : '')", 1, true) ~= nil)
  check("radar: ...so does a worktree with no session",
        src:find("(iw.overlap ? '<div class=\"in-ovl\">' + esc(iw.overlap) + '</div>' : '')", 1, true) ~= nil)
  check("radar: Instances shows the project's merge order, escaped",
        src:find("html += '<div class=\"in-order\">' + esc(p.mergeOrder) + '</div>';", 1, true) ~= nil)
  check("radar: the merge review has an overlap block, filled through textContent",
        src:find('<div class="dm-overlap" id="dm-overlap"></div>', 1, true) ~= nil
        and src:find('ovEl.textContent = ovText;', 1, true) ~= nil)
  local tickBody = src:match("\nfunction FX%._refreshBody%(%)(.-)\nend\n") or src:match("FX%._refreshBody = function%(%)(.-)\nend\n") or ""
  check("radar: the tick stamps the cached radar and never scans",
        #tickBody > 1000 and tickBody:find("FX.annotateRadar", 1, true) ~= nil and tickBody:find("refreshRadar", 1, true) == nil)
  check("radar: its own retained timer runs the scans", src:find("FX.radarTimer = hs.timer.doEvery(", 1, true) ~= nil)
  check("radar: the merge review is handed the request's overlap",
        src:find("overlap = (r.phase == \"requested\") and FX.radarReviewFor(r) or nil },", 1, true) ~= nil)
  check("blockedBy: a batch unit's row carries its note",
        src:find('(u.note ? "  (" + u.note + ")" : "")', 1, true) ~= nil)
  check("blockedBy: every merge readiness check hears the batch's order",
        select(2, src:gsub("core%.mergeReadiness%(", "")) == 4
        and select(2, src:gsub("FX%.fleetMergeWaits%(r%)%)", "")) == 4)
  -- 2026-09-29 (build program unit 25): the coverage index
  check("coverage: the batch review has a coverage line and an uncovered list",
        src:find('<div class="dm-sub" id="db-cover"></div>\n      <ul id="db-uncovered"></ul>', 1, true) ~= nil)
  check("coverage: Approve is disabled while a proposal leaves an issue uncovered",
        src:find('approveBtn.disabled = proposed && b.approvable === false;', 1, true) ~= nil)
  check("coverage: the click re-checks coverage from the file on disk (FX.writeBatchDecision), not the view",
        src:find('local why = (verdict == "approve") and core.batchApproveProblem(b) or nil', 1, true) ~= nil)
end

-- ---- worktree leases (2026-09-29, build program unit 27) ----
-- tests/leases.test.lua drives the FX block itself; this pins where it is wired: minted at the
-- three places Shepherd starts a worktree's session and stated in each prompt, stamped by the tick,
-- swept on the commits timer (never the tick), pruned by both removers, shown on the card.
do
  local function read(p) local h = io.open(ROOT .. p, "r"); local s = h and h:read("*a") or ""; if h then h:close() end; return s end
  local src, lib = read("claude-dashboard.lua"), read("cc-lib.sh")
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  check("leases: the tick stamps each session's lease, isolated in a pcall", tick:find("pcall(FX.stepLeases, list, cfg)", 1, true) ~= nil)
  check("leases: ...and never sweeps", tick:find("sweepLeases", 1, true) == nil)
  check("leases: the commits timer sweeps them", src:find("pcall(FX.refreshCommits); pcall(FX.pushCommits); pcall(FX.sweepLeases) end)", 1, true) ~= nil)
  local nw = src:match("function FX%.newWorktreeTab%(stackKey, specJson%)(.-)\nend\n") or ""
  check("leases: New worktree tab mints one for the worktree it asks for",
        nw:find("FX.mintLease(any.mainRoot, req.path, cfg)", 1, true) ~= nil)
  check("leases: ...and its prompt states it", nw:find("core.worktreeTabPrompt(req, spec.task, lease)", 1, true) ~= nil)
  local ow = src:match("function FX%.openWorktree%(stackKey, path%)(.-)\nend\n") or ""
  check("leases: Instances Open mints one for the worktree it opens", ow:find("FX.mintLease(any.mainRoot, target, cfg)", 1, true) ~= nil)
  check("leases: ...and a new tab's prompt states it", ow:find("core.enterWorktreePrompt(target, branch, lease)", 1, true) ~= nil)
  local fp = src:match("function FX%.fleetTabPoll%(id, slug%)(.-)\nend\n") or ""
  check("leases: a batch unit's worktree gets one when its tab is found",
        fp:find('FX.mintLease(b.repo, core.normDir(b.repo) .. "/.claude/worktrees/" .. slug)', 1, true) ~= nil)
  -- 2026-09-29 (unit 26): the message also took the unit's task packet, after the lease (gone 2026-11-19)
  check("leases: ...and the unit's message states it", fp:find("core.fleetUnitMessage(b, unit, lease)", 1, true) ~= nil)
  local rs = src:match("function FX%.removeStatus%(key%)(.-)\nend") or ""
  check("leases: FX.removeStatus prunes the lease files nothing can use", rs:find("FX.pruneLeaseFiles", 1, true) ~= nil)
  local rm = lib:match("\ncc_remove%(%)%s*{(.-)\n}") or ""
  check("leases: ...and so does cc_remove", rm:find("cc_lease_prune", 1, true) ~= nil)
  check("leases: SessionStart tells a session its lease", lib:find('CC_CONTEXT_PARTS="notes lease ', 1, true) ~= nil)
  check("leases: FX.LEASE_DIR reads CC_LEASE_DIR, as cc-lib.sh does",
        src:find('FX.LEASE_DIR = os.getenv("CC_LEASE_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-lease")', 1, true) ~= nil
        and lib:find('CC_LEASE_DIR="${CC_LEASE_DIR:-${HOME}/.claude/cc-lease}"', 1, true) ~= nil)
  check("leases: the card's badges row shows the port", src:find("b += leaseBadge(it);", 1, true) ~= nil)
  check("leases: --purge takes cc-lease/ with Shepherd's other state", read("uninstall.sh"):find(" cc-lease ", 1, true) ~= nil)
  local defaults = core.json.decode(read("defaults/cc-config.json"))
  check("leases: defaults/ turns them on with a port range and a database folder",
        type(defaults.lease) == "table" and defaults.lease.enabled == true and tonumber(defaults.lease.portFrom)
        and tonumber(defaults.lease.portTo) and type(defaults.lease.dbDir) == "string")
  local keep = {}
  for _, k in ipairs(core.SETTINGS_KEEP_SUBKEYS.lease or {}) do keep[k] = true end
  check("leases: SETTINGS_KEEP_SUBKEYS keeps the hand-set range and folder", keep.portFrom and keep.portTo and keep.dbDir)
end

-- ---- where the time went: the Time view (2026-09-29) ----
-- Build program unit 34: ⏱ Time in the detail panel (one session) and in a card's Instances (the
-- project), a view above Instances, the index on its own timer (never the tick), the tick's episode
-- step after the needs-you stamp, and every session word through esc().
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("time: the detail panel opens the session's Time view",
        src:find([[<button id="b-time" onclick="openTimeLost('session', selectedKey)"]], 1, true) ~= nil)
  check("time: a card's Instances opens the project's",
        src:find([[<button id="inst-time" class="in-btn" onclick="openTimeLost('project', INST.stackKey)"]], 1, true) ~= nil)
  check("time: the view sits above Instances (z-index 13 > 12)",
        src:find("#timelost{ position:fixed; inset:0; background:var(--bg-overlay); z-index:13;", 1, true) ~= nil
        and src:find("#instances{ position:fixed; inset:0; background:rgba(0,0,0,.5); z-index:12;", 1, true) ~= nil)
  check("time: Escape closes it before Instances", src:find("if(closeTimeLost()) return;", 1, true) ~= nil)
  check("time: every callout goes through esc()",
        src:find("cs.map(function(c){ return '<li>' + esc(c) + '</li>'; })", 1, true) ~= nil)
  check("time: the title (a session's name) is set as text, never HTML",
        src:find('document.getElementById("tlv-title").textContent = ', 1, true) ~= nil)
  check("time: the handler only takes session:<key> or project:<stackKey>",
        src:find('if (kind == "session" or kind == "project") and id then', 1, true) ~= nil)
  local tickBody = src:match("\nfunction FX%._refreshBody%(%)(.-)\nend\n") or ""
  check("time: the tick steps the episodes after the needs-you stamp and never reads a transcript for the index",
        #tickBody > 1000 and tickBody:find("FX.stepTimeLost", 1, true) ~= nil
        and tickBody:find("FX.annotateNeedsYou(list)", 1, true) < tickBody:find("FX.stepTimeLost", 1, true)
        and tickBody:find("refreshTimeIndex", 1, true) == nil)
  check("time: its own retained timer runs the index", src:find("FX.timeIndexTimer = hs.timer.doEvery(", 1, true) ~= nil)
  check("time: a chained pass is retained too", src:find("FX._timeIndexChain = hs.timer.doAfter(", 1, true) ~= nil)
end

-- ---- The decisions Inbox is gone (2026-11-19) ----
-- Adam, 2026-11-19: "inbox feature can get clipped no need for the notification at the top or that tab".
-- REQUIREMENT CHANGE: the 2026-09-29 pins here asserted the Inbox existed. Gone with it: ☰ → Inbox and
-- the count on ☰, cc-decide.sh and ~/.claude/cc-decide, the answers it handed over at a session's start,
-- and the card heads-up for an open question. Kept: the session mailbox (cc-inbox/, a different thing),
-- held AskUserQuestions on their cards, and the .ib-* row styles Tickets, Queues and Coach share.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, lib, shipped = slurp("claude-dashboard.lua"), slurp("cc-lib.sh"), slurp("SHIPPED")
  local okCore, core = pcall(dofile, ROOT .. "cc-core.lua")
  check("no inbox: ☰ has no Inbox item", not src:find("menuPick('inbox')", 1, true) and not src:find('which === "inbox"', 1, true))
  check("no inbox: no count badge on ☰ or in the menu", not src:find("inbox-badge", 1, true))
  check("no inbox: no Inbox overlay", not src:find('<div id="inbox">', 1, true) and not src:find("#inbox{", 1, true))
  check("no inbox: the bridge answers no decision and opens no Inbox",
        not src:find('a == "decide-answer"', 1, true) and not src:find('a == "inbox-open"', 1, true))
  check("no inbox: the tick reads no cc-decide folder and pushes no rows",
        not src:find("FX.stepDecisions", 1, true) and not src:find("FX.pushInbox", 1, true) and not src:find("FX.DECIDE_DIR", 1, true))
  check("no inbox: no card is probed for a blocking question", not src:find("it.decisions.blocking", 1, true))
  check("no inbox: the panel JS has no Inbox renderer", not src:find("function ccInbox(", 1, true) and not src:find("inboxRowsHtml", 1, true))
  check("no inbox: core keeps none of it",
        okCore and core.inboxRows == nil and core.parseDecision == nil and core.decisionTiles == nil and core.DECIDE == nil)
  local keys = {}
  for _, f in ipairs(okCore and core.FEATURES or {}) do keys[f.key] = true end
  check("no inbox: no Decisions inbox in the feature list", okCore and not keys.decisions)
  check("no inbox: cc-decide.sh isn't shipped, or in the checkout",
        not shipped:find("cc-decide.sh", 1, true) and io.open(ROOT .. "cc-decide.sh", "r") == nil)
  check("no inbox: the hooks keep no cc-decide folder",
        not lib:find("CC_DECIDE_DIR", 1, true) and not lib:find("cc_decide_", 1, true) and not lib:find("_cc_ctx_decisions", 1, true))
  check("no inbox: a session's start hands over no decisions part",
        lib:find('CC_CONTEXT_PARTS="notes lease finish tickets crossings onpurpose plan handoff mailbox"', 1, true) ~= nil)   -- 2026-11-19: CC_HOLD_MAIL_PARTS went with the hold
  check("no inbox: the methodology no longer sends sessions to cc-decide.sh", not slurp("methodology/CLAUDE.md"):find("cc-decide", 1, true))
  -- what stays
  check("kept: the session mailbox", src:find("function FX.mailboxSend(", 1, true) ~= nil and lib:find('CC_INBOX_DIR="${CC_INBOX_DIR:-${HOME}/.claude/cc-inbox}"', 1, true) ~= nil)
  -- 2026-11-19: FX.allItems lived in the Inbox's block and went with it in the first cut; crossings,
  -- tickets, the coach and the Queues view call it, and their suites went red
  check("kept: FX.allItems, which crossings, tickets, the coach and Queues use", src:find("\nfunction FX.allItems()", 1, true) ~= nil)
  check("kept: the row styles Tickets, Queues and Coach share", src:find(".ib-row{", 1, true) ~= nil and src:find(".ib-btn{", 1, true) ~= nil
        or src:find(".ib-opt, .ib-btn{", 1, true) ~= nil)
  check("kept: a held AskUserQuestion still needs Adam on its card",
        okCore and core.needsYouKind({ key = "k", askHeld = true }, 100) == "needs")
end

-- ---- requirement ids and the merge receipt (2026-09-29, build program unit 22) ----
-- A Requirements detail tab (id reqs), gated like User Stories -- here on the session being in a
-- local git repo -- lists the repo's REQ-NNN ids and adds one. Shepherd is the only writer of
-- ~/.claude/cc-reqs.json (core.reqsMint: temp + mv, re-read before the move). The merge review's
-- receipt (v.receipt) is display only. tests/reqs.test.lua drives the core, receipt-view.test.js
-- the shipped renderer, merge-request.test.lua the live card.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local okCore, core = pcall(dofile, ROOT .. "cc-core.lua")
  -- 2026-10-27 REQUIREMENT CHANGE (Adam: "i want to get rid of the requirements tab and instead have a
  -- compare tab"): the tab, its gate, its bridge handlers and FX.mintReq are gone; the receipt stays.
  local hasTab = false
  for _, t in ipairs(okCore and core.DETAIL_TABS or {}) do if t.id == "reqs" then hasTab = true end end
  check("reqs: no Requirements tab in core.DETAIL_TABS", not hasTab)
  check("reqs: its panel, gate and tile flag are gone", src:find('data-tab="reqs"', 1, true) == nil
        and src:find('id="d-reqs"', 1, true) == nil and src:find("itemHasReqs", 1, true) == nil
        and src:find("it.has_reqs", 1, true) == nil)
  check("reqs: nothing mints from the panel any more", src:find('if a == "detail-reqs" then', 1, true) == nil
        and src:find('if a == "reqs-add" then', 1, true) == nil and src:find("function FX.mintReq", 1, true) == nil)
  check("receipt: the review has its line", src:find('<div class="dm-receipt" id="dm-receipt"></div>', 1, true) ~= nil)
  check("receipt: set with textContent, only while the review is asking",
        src:find('document.getElementById("dm-receipt").textContent = asking ? receiptText(m.receipt) : "";', 1, true) ~= nil)
  check("receipt: the tick hands mergeView the receipt's context",
        src:find("receipt = (r.phase == \"requested\") and FX.receiptCtx(r, it) or nil", 1, true) ~= nil)
  local ann = src:match("\nfunction FX%.annotateMerges%(list, cfg, bannerOn%)(.-)\nend\n") or ""
  local rdAt = ann:find("rd = core.mergeReadiness(r, facts, it, gate, FX.fleetMergeWaits(r))", 1, true)
  check("receipt: readiness is computed without it (display only)", rdAt ~= nil
        and not (ann:sub(rdAt, (ann:find("\n", rdAt, true) or #ann))):find("receipt", 1, true))
end

-- ---- On purpose tab (2026-09-29): pruned 2026-11-17; its absence is pinned under "Pruned detail tabs" ----

-- ---- find-only audit preset (2026-09-29) ----
-- Build program unit 38: the 🔍 Audit (find-only) chip spawns core.auditSpawnPlan's session, and an
-- audit's findings import into My List with TODO.md. tests/audit-preset.test.lua drives both for
-- real under a stubbed hs; here, only that the panel is wired the one way.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("audit: the New session dialog offers the built-in chip",
        src:find('<button class="n-chip" onclick="auditSpawn()"', 1, true) ~= nil)
  check("audit: the spawn handler builds the plan in core, fencing the repo root too",
        src:find('if tostring(payload.preset or "") == "audit" then', 1, true) ~= nil
        and src:find('core.auditSpawnPlan(dir, os.getenv("HOME") or "", { roots = { FX.gitRoot(dir) } })', 1, true) ~= nil)
  check("audit: ...writes the settings and MCP config it launches with",
        src:find("FX.writeFileAtomic(plan.paths.settings, core.json.encode(plan.settings))", 1, true) ~= nil
        and src:find("FX.writeFileAtomic(plan.paths.mcp, core.json.encode(plan.mcpConfig))", 1, true) ~= nil)
  check("audit: ...forces the plan's mode over the dialog's", src:find("payload.permMode = plan.permMode", 1, true) ~= nil)
  check("audit: spawnSession threads allowedTools and settings to spawnExtraFlags",
        src:find("opts.allowedTools = agentOpts.allowedTools", 1, true) ~= nil
        and src:find("opts.settings = agentOpts.settings", 1, true) ~= nil)
  local _, reads = src:gsub("FX%.todoParsedAt%(", "")
  check("audit: both import paths read TODO.md with the findings (" .. reads .. ")", reads >= 3)
  check("audit: the old TODO.md-only read is gone from the import",
        src:find("core.worklistImportTodos(st, key, core.parseTodoFile(content)", 1, true) == nil)
  local _, gates = src:gsub("FX%.todoFileAt%(", "")
  check("audit: the Import button shows for a findings file too (" .. gates .. ")", gates >= 4)
  check("audit: the auto-sync watch covers the findings file",
        src:find("for _, wp in ipairs(FX.todoWatchPaths(rt.root)) do paths[#paths + 1] = wp end", 1, true) ~= nil
        and src:find("for _, wp in ipairs(FX.todoWatchPaths(meta.cwd)) do paths[#paths + 1] = wp end", 1, true) ~= nil)
  check("audit: a My List row shows the finding chip", src:find("var h = wlAuditChip(it) + wlBranchChip(it);", 1, true) ~= nil)
end

-- ---- how often each skill works (2026-09-29) ----
-- Build program unit 35: the 🔌 viewer's skill runs come from the time index's background pass
-- (never the tick), are re-pushed only while the viewer is open, and Adam's labels go through one
-- handler that writes them atomically. Every run field through esc().
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("skills: the viewer's payload carries the runs", src:find("runs = FX.skillRunsPayload(),", 1, true) ~= nil)
  check("skills: opening the viewer marks it open and asks the index for a pass",
        src:find("FX._skillsView = true\n    pcall(FX.refreshTimeIndex, true)", 1, true) ~= nil)
  check("skills: closing it tells Lua", src:find('send("close-mcpskills-view"); }', 1, true) ~= nil
        and src:find('if a == "close-mcpskills-view" then FX._skillsView = nil; return end', 1, true) ~= nil)
  check("skills: an index pass re-pushes the runs only while the viewer is open",
        src:find("if FX._skillsView then pcall(FX.pushSkillRuns) end", 1, true) ~= nil)
  check("skills: a label click goes through FX.labelSkillRun, then re-pushes",
        src:find('if FX.labelSkillRun(tostring(payload.v or ""), tostring(payload.text or "")) then pcall(FX.pushSkillRuns) end', 1, true) ~= nil)
  check("skills: the labels file is written atomically",
        src:find("FX.writeFileAtomic(FX.SKILL_LABELS_PATH, hs.json.encode(st))", 1, true) ~= nil)
  check("skills: a run's goal and meta go through esc()",
        src:find([[esc(x.goal || "(no prompt)")]], 1, true) ~= nil and src:find([[esc(meta.join(" · "))]], 1, true) ~= nil)
  check("skills: a label button carries the run's id escaped", src:find([['" data-id="' + esc(x.id) + '"]], 1, true) ~= nil)
  local tickBody = src:match("\nfunction FX%._refreshBody%(%)(.-)\nend\n") or ""
  check("skills: the tick never reads skill runs", #tickBody > 1000 and tickBody:find("skillRuns", 1, true) == nil
        and tickBody:find("skillOutcomes", 1, true) == nil)
end

-- ---- the coach (2026-09-29) ----
-- Build program unit 32: weekly and from a card, a headless Sonnet reads a repo's last sessions and
-- suggests CLAUDE.md edits; Adam applies (write + commit CLAUDE.md alone) or skips each in the Coach
-- overlay. tests/coach.test.lua drives the core and the FX run on a real repo, coach-view.test.js
-- the shipped overlay; here, only that the panel is wired to them.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("coach: a 🧭 Coach button on every session", src:find('<button id="b-coach" onclick="act(\'coach\')"', 1, true) ~= nil)
  check("coach: ...handled by FX.coachRun", src:find('if a == "coach" then FX.coachRun(tostring(payload.v or "")); return end', 1, true) ~= nil)
  local shared = src:match('var SHARED_IDS = %[(.-)%];') or ""
  check("coach: ...which types nothing, so a shared window never locks it", shared ~= "" and not shared:find("b-coach", 1, true))
  check("coach: ...and a remote session (no checkout here) does", src:find('"nudge","b-verify","b-coach"].forEach', 1, true) ~= nil)
  check("coach: the overlay exists", src:find('<div id="coach">', 1, true) ~= nil and src:find('<div class="ov-body" id="co-body"></div>', 1, true) ~= nil)
  check("coach: the overlay's buttons go through FX",
        src:find('if a == "coach-apply" then FX.coachApply(', 1, true) ~= nil and src:find('if a == "coach-skip" then FX.coachSkip(', 1, true) ~= nil
        and src:find('if a == "coach-dec-add" then FX.coachDecision(', 1, true) ~= nil and src:find('if a == "coach-open" then FX.coachOpen(', 1, true) ~= nil)
  check("coach: the tick runs FX.stepCoach", src:find("pcall(FX.stepCoach, list, cfg)", 1, true) ~= nil)
  check("coach: Bring back goes through FX.coachUnskip, for an edit or a DECISIONS.md entry",
        src:find('if a == "coach-unskip" then FX.coachUnskip(tostring(payload.v or ""), tostring(payload.text or ""), "edits"); return end', 1, true) ~= nil
        and src:find('if a == "coach-dec-unskip" then FX.coachUnskip(tostring(payload.v or ""), tostring(payload.text or ""), "decisions"); return end', 1, true) ~= nil)
  check("coach: Add to the section anyway is Apply with anyway set, by the edit's number",
        src:find('if a == "coach-add" then FX.coachApply(tostring(payload.v or ""), tostring(payload.text or ""), true); return end', 1, true) ~= nil)
  -- 2026-09-30: Apply takes `anyway` (Add to the section anyway) and hands it to the decision
  local apply = src:match("\nfunction FX%.coachApply%(root, i, anyway%)(.-)\nend\n") or ""
  check("coach: Apply decides through core.coachApplyDecision, then commits through core.coachCommitCmd",
        apply:find("core.coachApplyDecision(current, rec.claudeHash, e, core.coachDirty(dirtyOut), anyway)", 1, true) ~= nil
        and apply:find("core.coachCommitCmd(rec.root, subject, body, current == nil)", 1, true) ~= nil)
  check("coach: ...its commit is a task with a retained timeout", apply:find("hs.task.new(", 1, true) ~= nil
        and apply:find("job.timer = hs.timer.doAfter(", 1, true) ~= nil)
  -- 2026-10-03: coachStart gained `sharpen` (a Sharpen run's commit); the pin slices by the new signature
  -- 2026-10-03: ...and `evidence` (an evidence run's count, mining round 2 unit B4)
  local start = src:match("\nfunction FX%.coachStart%(repo, trigger, cfg, retry, sharpen, evidence%)(.-)\nend\n") or ""
  check("coach: a run waits while the repo's merge checker is queued or running",
        start:find("if FX.coachCheckerBusy(repo.commonDir) then", 1, true) ~= nil)
  local scanned = src:match("\nfunction FX%.coachScanned%(repo, rec, scan, cfg%)(.-)\nend\n") or ""
  check("coach: the model runs through FX.runHeadless, in the repo's lane, at coach.maxBudgetUsd",
        scanned:find('FX.runHeadless({ id = "coach|" .. root, lane = repo.commonDir, dir = root,', 1, true) ~= nil
        and scanned:find('core.config(cfg, "coach.maxBudgetUsd", core.COACH.budgetUsd)', 1, true) ~= nil)
  check("coach: Adam's Not yet note, a blocked merge's note and the checker's verdict reach its log",
        src:find('pcall(FX.coachNote, r.commonDir, { kind = "notyet"', 1, true) ~= nil
        and src:find('pcall(FX.coachNote, r.commonDir, { kind = "blocked"', 1, true) ~= nil
        and src:find('pcall(FX.coachNote, commonDir, { kind = "checker"', 1, true) ~= nil)
  check("coach: the card's chip opens the overlay by the card's key", src:find('if(key) openCoachFor(key);', 1, true) ~= nil
        and src:find('send("coach-open", key);', 1, true) ~= nil)
end

-- ---- needs live run: My List's chip and filter (2026-09-29) ----
-- Build program unit 37. core.parseTodoFile flags `- [~]` / `(needs live run)` / `(live check)`
-- lines (liveRun); My List shows a ▶ live run chip on them and a toggle that keeps only them.
-- Behaviour: tests/live-run-view.test.js (the chip) and tests/worklist-liverun.browser.test.js
-- (the filter, in a real browser). These pin the wiring those can't see.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("live run: the chip rides with the row's other file badges",
        src:find("function wlLiveRunChip(it){", 1, true) ~= nil and src:find("h += wlLiveRunChip(it);", 1, true) ~= nil)
  -- REQUIREMENT CHANGE 2026-10-13 (Adam: remove the "▶ live run" toggle): the toggle and its filter
  -- are gone -- the [~] lines are To verify in My List's lanes. Negative pins, so it stays gone.
  check("live run: the toggle is gone, button and state alike",
        src:find('id="wl-liveonly"', 1, true) == nil and src:find("function wlLiveToggle(", 1, true) == nil
        and src:find("var worklistLiveOnly", 1, true) == nil and src:find("function wlLiveApplies(", 1, true) == nil)
  check("live run: the Done drawer is still never filtered",
        src:find("done = done.filter", 1, true) == nil and src:find("done.filter(function", 1, true) == nil)
end

-- ---- a bad scheduled-tasks lock on the card (2026-09-29) ----
-- Build program unit 39: the card flags a dead, committed or foreign
-- <launch dir>/.claude/scheduled_tasks.lock with the fix in its tooltip. The probe (ps + git)
-- runs on its own timer as an hs.task -- the tick only stamps the cached answer -- and Shepherd
-- never runs the fix itself.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("schedlock: the card's badges row shows it", src:find("b += schedLockBadge(it);", 1, true) ~= nil)
  check("schedlock: the label and the tooltip reach HTML through esc()",
        src:find("'<span class=\"slock-b\" title=\"'+esc(sl.tip || \"\")+'\">'+esc(sl.label)+'</span>'", 1, true) ~= nil)
  local tickBody = src:match("\nfunction FX%._refreshBody%(%)(.-)\nend\n") or src:match("FX%._refreshBody = function%(%)(.-)\nend\n") or ""
  check("schedlock: the tick stamps the cached answer and never probes",
        #tickBody > 1000 and tickBody:find("pcall(FX.annotateSchedLocks, list, cfg)", 1, true) ~= nil
        and tickBody:find("refreshSchedLocks", 1, true) == nil)
  check("schedlock: its own retained timer runs the probe", src:find("FX.schedLockTimer = hs.timer.doEvery(", 1, true) ~= nil)
  local refresh = src:match("\nfunction FX%.refreshSchedLocks%(list, force%)(.-)\nend\n") or ""
  local probe = src:match("\nfunction FX%.schedLockProbe%(st, entries, gitDirs, heads, me, now%)(.-)\nend\n") or ""
  check("schedlock: the probe is an hs.task with stdout in a scratch file, never hs.execute",
        #refresh > 0 and #probe > 0 and probe:find("hs.task.new(\"/bin/sh\"", 1, true) ~= nil
        and probe:find("FX.scratchFile(\"schedlock\")", 1, true) ~= nil
        and (refresh .. probe):find("hs.execute", 1, true) == nil)
  check("schedlock: Shepherd never runs the fix (no git rm, no remove of the lock)",
        src:find("rm --cached", 1, true) == nil and src:find("os.remove(dir .. \"/\" .. core.SCHED_LOCK_REL", 1, true) == nil)
end

-- ---- Claude Code compatibility in Diagnostics (2026-09-29, build program unit 40) ----
-- Each new Claude Code version is checked once, in the background, against what Shepherd relies on;
-- tests/compat.test.lua drives the core and the FX check, diagnostics-sections.test.js the shipped
-- overlay; here, only that the panel is wired to them.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("compat: Diagnostics gathers the check (FX.compatDoctorFacts -> doctorChecks' ccCompat)",
        src:find("ccCompat = (function() local okc, f = pcall(FX.compatDoctorFacts); return okc and f or nil end)(),", 1, true) ~= nil)
  check("compat: the overlay renders each row's section as a header, escaped",
        src:find("if(sec) html += '<div class=\"doc-sec\">'+esc(sec)+'</div>';", 1, true) ~= nil
        and src:find("body.innerHTML = doctorRowsHtml(rows) ||", 1, true) ~= nil)
  check("compat: the section header is styled", src:find(".doc-sec{", 1, true) ~= nil)
  check("compat: the tick runs FX.stepCompat", src:find("pcall(FX.stepCompat, cfg)", 1, true) ~= nil)
  local start = src:match("\nfunction FX%.compatStart%(due, reg, cfg%)(.-)\nend\n") or ""
  check("compat: the check runs as a /bin/sh task, never in the tick", start:find('hs.task.new("/bin/sh"', 1, true) ~= nil)
  -- 2026-09-29: the first live check hung -- its transcript tails rode the task's pipe past ~64KB
  check("compat: ...its output goes to a scratch file, read and removed in the callback",
        start:find('local outFile = FX.scratchFile("compat")', 1, true) ~= nil and start:find("outFile = outFile })", 1, true) ~= nil
        and start:find("local out = FX.readFile(outFile)", 1, true) ~= nil and start:find('hs.task.new("/bin/sh", function()', 1, true) ~= nil)
  check("compat: ...with a retained backstop timer", start:find("job.timer = hs.timer.doAfter(core.CC_COMPAT.taskSeconds", 1, true) ~= nil)
  local step = src:match("\nfunction FX%.stepCompat%(cfg%)(.-)\nend\n") or ""
  check("compat: the trigger reads the session files, no process (no hs.execute / hs.task in it)",
        step:find("FX.readSessions()", 1, true) ~= nil and not step:find("hs.execute", 1, true) and not step:find("hs.task", 1, true))
  local scanned = src:match("\nfunction FX%.compatScanned%(job, out%)(.-)\nend\n") or ""
  check("compat: a failure goes through FX.alert and FX.push, once (core.compatAlertText)",
        scanned:find("local msg = core.compatAlertText(st)", 1, true) ~= nil and scanned:find("FX.alert(msg, 8)", 1, true) ~= nil
        and scanned:find("FX.push(topic,", 1, true) ~= nil and not scanned:find("hs.alert", 1, true))
end

-- ---- fleet, merge and spawn sweep: the panel is wired to each fix (2026-09-30, build program unit 46) ----
-- The logic is pinned in core.test.lua and the stubbed-panel suites; these hold the call sites.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  -- 2026-09-30: no tile carried providerId, so a rule's provider match never matched
  -- (2026-11-19, requirement change: the stamp went with automation rules, its only reader)
  -- 2026-09-30: both callers scored with no opts, so score.weights was read by nothing
  check("score weights: the Score button scores and trends with score.weights",
        src:find("local r = core.runScore(res.events, target.session_id, scoreOpts)", 1, true) ~= nil
        and src:find("local trend = core.scoreTrend(res.events, scoreOpts)", 1, true) ~= nil)
  -- (2026-11-19, requirement change: the A/B compare's scoring went with A/B compare)
  check("score weights: no caller is left scoring without them",
        not src:find("core.runScore(led.events, sid)", 1, true) and not src:find("core.runScore(res.events, target.session_id)", 1, true))
  -- 2026-09-30: Shepherd's two tab limits are core's, which cc-fleet.sh's default is held above
  check("tab wait: Shepherd opens a tab within core's limits",
        src:find("FX.FLEET_TAB_WAIT = core.FLEET_TAB_WAIT", 1, true) ~= nil
        and src:find("FX.now() - t.at >= FX.FLEET_TAB_WAIT + core.FLEET_TAB_OPEN_GRACE", 1, true) ~= nil)
  -- 2026-09-30: the usage pass reads the session's /model switches; the window follows the newest
  check("model switch: the usage pass keeps the main transcript's newest /model switch",
        src:find("if main and not e then st.modelSwitch = core.modelSwitchOf(line) or st.modelSwitch end", 1, true) ~= nil)
  check("model switch: the [1m] window asks the switch first, and a new one isn't held back by the 30s cache",
        src:find("if core.sessionModelChoice(switched, nil) then\n    v = core.configuredModelOneM(switched)", 1, true) ~= nil
        and src:find("if c and now - c.at < 30 and c.switched == switched then return c.v end", 1, true) ~= nil)
  -- 2026-09-30: a checker run with no verdict said nothing of its exit code and kept no output
  check("checker: the run's exit code reaches the parse",
        src:find("core.parseCheckerOutput(res and res.output, res and res.err, res and res.code)", 1, true) ~= nil)
  check("checker: a re-run takes core's attempt number (a reload-cut run isn't counted)",
        src:find('rec = FX.checkerStart(key, target, id, rec.trigger or "merge", core.checkerNextAttempt(rec), cfg)', 1, true) ~= nil)
  -- 2026-09-30: both handoff writers listed the root TODO.md's first open lines
  check("handoff: both note writers take their Next lines from FX.handoffTodos",
        src:find("todos = FX.handoffTodos(it.cwd, ev),", 1, true) ~= nil
        and src:find("todos = FX.handoffTodos(item.cwd or project, ev),", 1, true) ~= nil
        and not src:find("todos = FX.openTodos(", 1, true))
end

-- ---- Restart the fleet in place is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-09-30 pins here
-- asserted ☰ → Restart fleet, its preview, its run and the snapshot every tick kept. Gone with it:
-- ~/.claude/cc-restart.json (FX.RESTART_FILE, FX._restart), FX.stepRestartSnapshot / Continue /
-- Outcome, the overlay and its renderer, and core's restart block. Kept: core.restartTabUri and
-- FX.openClaudeTab's session link (History's Resume, FX.pastResumeLaunch), core.pastLiveness, and the
-- session-id check core.restartIdOk and core.RESTART_EDITORS, which History shares (as did the keeper
-- and Seance, both removed 2026-11-19).
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no restart: ☰ has no Restart fleet", not src:find("menuPick('restart')", 1, true) and not src:find('which === "restart"', 1, true)
        and not src:find('<div id="restart">', 1, true) and not src:find("function openRestart(", 1, true))
  check("no restart: the bridge opens no preview and starts no run", not src:find('a == "open-restart"', 1, true)
        and not src:find('a == "restart-fleet"', 1, true))
  check("no restart: no snapshot, no run", not src:find("FX.RESTART_FILE", 1, true) and not src:find("FX._restart", 1, true)
        and not src:find("cc-restart.json", 1, true))
  check("no restart: the tick keeps nothing for it", not src:find("FX.stepRestartSnapshot", 1, true)
        and not src:find("FX.stepRestartContinue", 1, true) and not src:find("FX.stepRestartOutcome", 1, true))
  check("no restart: the panel JS has no renderer", not src:find("restartRowsHtml", 1, true) and not src:find("window.ccRestart", 1, true))
  check("no restart: core keeps none of the plan", okCore and core2.restartPlan == nil and core2.restartSnapshotStep == nil
        and core2.restartLiveness == nil and core2.restartOutcome == nil and core2.RESTART == nil)
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no restart: no Restart the fleet in place in the feature list", okCore and not keys.restart)
  -- what stays
  check("kept: core.restartTabUri, the session-id check and the editors History's Resume uses",
        okCore and type(core2.restartTabUri) == "function" and type(core2.restartIdOk) == "function"
        and type(core2.RESTART_EDITORS) == "table" and type(core2.pastLiveness) == "function")
  check("kept: FX.openClaudeTab and History's Resume", src:find("\nfunction FX.openClaudeTab(opts)", 1, true) ~= nil
        and src:find("\nfunction FX.pastResumeLaunch(plan, name)", 1, true) ~= nil and src:find("\nfunction FX.pastVerifyDead(id)", 1, true) ~= nil)
end

-- ---- panel text sweep: what the panel says is what it does (2026-09-30, build program unit 45) ----
-- The card detectors' logic is pinned in core.test.lua and needs-you.test.js; these hold the texts.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  -- 2026-09-30: the Routines banner's pins went with routines (2026-11-19, requirement change)
  -- 2026-09-30: the help under the auto-approve banner switch still said it can lag ~30s, from
  -- when the ledger cache had a 30s backstop. The snapshot is checked against the files' size and
  -- mtime on every call, so the banner follows the decision by a tick.
  local help = src:match('id="s%-banner%-auto">.-<div class="s%-help">(.-)</div>') or ""
  check("observability help: the auto-approve banner's help is there", help:find("Auto-approve banners", 1, true) ~= nil)
  check("observability help: it still says they need the audit ledger", help:find("audit ledger on", 1, true) ~= nil)
  check("observability help: it no longer claims a ~30s lag  (" .. help .. ")",
        help ~= "" and not help:find("30s", 1, true) and not help:lower():find("lag", 1, true))
  check("...nor do the comments on the banner and the ledger snapshot",
        not src:find("so up to ~30s", 1, true) and not src:find("or the 30s TTL backstop expires", 1, true))
  -- 2026-09-30: statusWords read every error heads-up as a retry
  check("status words: Retrying is said only for the tile Lua stamped as a retry",
        src:find("if(headsUp(it)) return it.retrying ? LABELS.retrying : LABELS.fyi;", 1, true) ~= nil
        and not src:find('it.needsYouSource === "error" ? LABELS.retrying', 1, true))
end

-- ---- the Stop guards' once-markers go with the session (2026-10-02) ----
-- Mining round 2, A1. tests/reap-session-files.test.lua drives FX.removeStatus over a temp tree;
-- this pins that the panel reads the same folder the hook writes.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("stop guards: FX.GUARD_DIR reads CC_GUARD_DIR, as cc-lib.sh does",
        src:find('FX.GUARD_DIR = os.getenv("CC_GUARD_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-guard")', 1, true) ~= nil)
end

-- ---- Seance is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-10-02 pins here
-- asserted the "Ask this session…" box (detail panel, fleet-search hit, History row) and its headless
-- fork. Gone with it: FX.seanceAsk and its records, the seance-ask / seance-state messages, the box's
-- renderer, core's Seance block and the headless run's resume / transcript / model / turns options
-- only Seance passed. Kept: the headless runner the checker and the coach use (core.headlessCmd,
-- FX.runHeadless), History, fleet search and their kept-copy reads.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no seance: no Ask box in the detail panel", not src:find('id="d-seance"', 1, true) and not src:find("renderSeanceDetail", 1, true))
  check("no seance: no Ask on a fleet-search hit or a History row", not src:find("seanceToggle", 1, true)
        and not src:find('class="fs-ask"', 1, true) and not src:find('class="h-ask"', 1, true))
  check("no seance: the bridge takes no question", not src:find('a == "seance-ask"', 1, true) and not src:find('a == "seance-state"', 1, true))
  check("no seance: no headless fork, no records", not src:find("FX.seanceAsk", 1, true) and not src:find("FX._seance", 1, true)
        and not src:find("window.ccSeance", 1, true))
  check("no seance: core keeps none of it", okCore and core2.SEANCE == nil and core2.seancePlan == nil and core2.seanceView == nil
        and core2.parseSeanceOutput == nil and core2.seanceTranscriptOk == nil)
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no seance: no Seance in the feature list", okCore and not keys.seance)
  -- what stays
  local cmd = okCore and core2.headlessCmd("c", { dir = "/d", promptFile = "/p", outFile = "/o", errFile = "/e" }) or ""
  check("kept: the checker's and the coach's headless run, in sonnet, never resuming a session",
        cmd:find(" -p --model sonnet --output-format json --no-session-persistence --settings ", 1, true) ~= nil
        and not cmd:find("--resume", 1, true) and not cmd:find("--fork-session", 1, true))
  check("kept: FX.runHeadless", src:find("\nfunction FX.runHeadless(spec)", 1, true) ~= nil)
end

-- ---- Lessons filed with cc-lesson.sh reach the coach every tick (2026-10-03) ----
-- Mining round 2 unit B4. tests/coach.test.lua drives FX.stepLessons and the evidence runs on a real
-- repo; this pins that the tick runs it, isolated, BEFORE the coach step (a lesson counts as evidence
-- in the same tick), and that the folder is cc-lib.sh's, polled -- never watched.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  local lessons, coach = tick:find("pcall(FX.stepLessons)", 1, true), tick:find("pcall(FX.stepCoach, list, cfg)", 1, true)
  check("lessons: the tick takes filed lessons, isolated in a pcall", lessons ~= nil)
  check("lessons: ...before the coach step", lessons ~= nil and coach ~= nil and lessons < coach)
  check("lessons: FX.LESSON_DIR reads CC_LESSON_DIR, as cc-lib.sh does",
        src:find('FX.LESSON_DIR = os.getenv("CC_LESSON_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-lesson")', 1, true) ~= nil)
  check("lessons: no FSEvents watcher on the folder", not src:find("pathwatcher.new(FX.LESSON_DIR", 1, true))
end

-- ---- The fleet-idle alert speaks through hs.speech, never a shell `say` (2026-10-03) ----
-- Mining round 2 unit D4a. tests/fleet-idle.test.lua drives the alert on a real tick; this pins the
-- wiring: the tick runs it isolated, AFTER the needs-you stamp (it speaks needs-you edges), and no
-- line in the panel or core runs `say` through hs.execute / hs.task / os.execute -- Hammerspoon is
-- single-threaded, so a synchronous `say` would freeze the whole panel for as long as it talks.
do
  local function slurp(name) local f = io.open(ROOT .. name, "r"); local s = f and f:read("*a") or ""; if f then f:close() end; return s end
  local src = slurp("claude-dashboard.lua")
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  local needs, idle = tick:find("FX.annotateNeedsYou(list)", 1, true), tick:find("pcall(FX.stepFleetIdle, list, cfg)", 1, true)
  check("fleet idle: the tick steps the alert, isolated in a pcall", idle ~= nil)
  check("fleet idle: ...after the needs-you stamp", needs ~= nil and idle ~= nil and needs < idle)
  local speak = src:match("function FX%.speak%(text%)(.-)\nend\n") or ""
  check("fleet idle: FX.speak talks through hs.speech", speak:find("hs.speech.new(", 1, true) ~= nil)
  check("fleet idle: ...and keeps its synthesizer (an unretained one can be collected mid-sentence)",
        speak:find("FX._speaker = FX._speaker or hs.speech.new(", 1, true) ~= nil)
  local shelled = {}
  for _, name in ipairs({ "claude-dashboard.lua", "cc-core.lua" }) do
    local n, pos, s = 0, 1, slurp(name)
    while pos <= #s do
      local nl = s:find("\n", pos, true) or (#s + 1)
      local line = s:sub(pos, nl - 1)
      n, pos = n + 1, nl + 1
      if (line:find("execute(", 1, true) or line:find("task.new(", 1, true)) and line:find("%f[%w]say%f[%W]") then
        shelled[#shelled + 1] = name .. ":" .. n
      end
    end
  end
  check("fleet idle: nothing runs `say` through a shell (" .. table.concat(shelled, " ") .. ")", #shelled == 0)
  check("fleet idle: Settings has the idle-minutes row", src:find('id="s-al-idle"', 1, true) ~= nil)
  check("fleet idle: ...and the spoken-alerts row", src:find('id="s-al-voice"', 1, true) ~= nil)
  -- a section lands in a Settings tab by its header's first words; unmatched ones fall to General
  local autoTab = src:match('\n([^\n]*)return "automation";') or ""
  check("fleet idle: its section sits in the Automation tab, next to Escalation",
        src:find('<div class="s-sec">Fleet idle alert</div>', 1, true) ~= nil and autoTab:find('s("Fleet idle")', 1, true) ~= nil)
  check("fleet idle: the form fills both from alerts.*",
        src:find('val("s-al-idle", cv(cfg,"alerts.idleMinutes",15));', 1, true) ~= nil
        and src:find('ck("s-al-voice", cv(cfg,"alerts.voice",false));', 1, true) ~= nil)
  check("fleet idle: ...and a Save sends them",
        src:find('alerts: { idleMinutes: num("s-al-idle",15), voice: ck("s-al-voice") },', 1, true) ~= nil)
  check("fleet idle: the Lua default matches the form's (15)",
        src:find('core.config(cfg, "alerts.idleMinutes", 15)', 1, true) ~= nil)
end

-- ---- The hands-off hold and ❄ Freeze are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-10-03 pins here
-- asserted every automatic sender asked the hold first. Gone with it: the tile menu's and the detail
-- panel's Hold, the toolbar's ❄ Freeze, the HOLD / FROZEN badge and the skipped-sends list,
-- ~/.claude/cc-hold/ (FX.HOLD_DIR, cc_held, cc_hold_prune), CC_HOLD_MAIL_PARTS, and every hold check
-- inside the senders. Kept, delivering exactly as before minus that check: auto-continue and the other
-- typed senders (FX.typeWhenReady), the door (FX.automationAct, dry run first now), the session
-- mailbox (typed, waiting, or handed over at a turn end or start), the Stop guards and the notes request.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, lib, st = slurp("claude-dashboard.lua"), slurp("cc-lib.sh"), slurp("cc-status.sh")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no hold: no cc-hold/ folder in the panel", not src:find("FX.HOLD_DIR", 1, true) and not src:find("cc-hold", 1, true)
        and not src:find("FX._hold", 1, true))
  check("no hold: no sender asks a hold", not src:find("FX.holdStops", 1, true) and not src:find("FX.holdOf", 1, true)
        and not src:find("AUTOMATION_HELD", 1, true))
  check("no hold: no Hold in the tile menu or the detail panel", not src:find("Hold (no automatic sends)", 1, true)
        and not src:find('id="b-hold"', 1, true) and not src:find('if a == "hold" then', 1, true) and not src:find('if a == "hold-clear" then', 1, true))
  check("no hold: no ❄ Freeze in the toolbar", not src:find('id="freeze"', 1, true) and not src:find('if a == "freeze" then', 1, true)
        and not src:find("function setFreeze(", 1, true) and not src:find("FX.toggleFreeze", 1, true))
  check("no hold: no badge, no skipped list", not src:find("holdBadge", 1, true) and not src:find("holdPanelHtml", 1, true)
        and not src:find('id="d-hold"', 1, true) and not src:find("mailboxHeld", 1, true))
  check("no hold: the hooks keep no cc-hold folder", not lib:find("CC_HOLD_DIR", 1, true) and not lib:find("cc_held", 1, true)
        and not lib:find("cc_hold_prune", 1, true) and not lib:find("CC_HOLD_MAIL_PARTS", 1, true))
  check("no hold: cc-status.sh's Stop asks no hold", not st:find('[ -z "$HELD" ] &&', 1, true) and not st:find("cc_held", 1, true))
  check("no hold: core keeps none of it", okCore and core2.holdOf == nil and core2.holdId == nil and core2.automationHeld == nil
        and core2.holdSkipAdd == nil and core2.HOLD_KINDS == nil and core2.AUTOMATION_HELD == nil and core2.mainGreenHeld == nil)
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no hold: no Hands-off hold in the feature list", okCore and not keys.hold)
  -- what stays
  local act = src:match("\nfunction FX%.automationAct%(kind, it, detail, fn%)(.-)\nend\n") or ""
  local dryAt, fnAt = act:find("core.automationDryRun(loadConfig(), kind)", 1, true), act:find("pcall(fn)", 1, true)
  check("kept: FX.automationAct asks the dry run before the effect", dryAt ~= nil and fnAt ~= nil and dryAt < fnAt)
  local sm = src:match("\nfunction FX%.stepMailbox%(list%)(.-)\nend\n") or ""
  -- 2026-12-11 requirement change: the route also hears whether the session's mailbox waiter is live
  check("kept: FX.stepMailbox routes each waiting message", sm:find("core.mailboxRoute(it, n, typeable[it.key] or 0, rewake)", 1, true) ~= nil
        and sm:find("FX.mailboxNudge(it)", 1, true) ~= nil)
  local nudge = src:match("\nfunction FX%.mailboxNudge%(it%)(.-)\nend\n") or ""
  check("kept: a mailbox nudge claims its message and types it", nudge:find("FX.mailboxClaim(key)", 1, true) ~= nil
        and nudge:find('core.handleAction(FX, it, "nudge", core.mailboxNudge(c.text))', 1, true) ~= nil)
  check("kept: an idle session's message is typed, a busy one's waits for its turn end",
        okCore and core2.mailboxRoute({ key = "k", status = "idle" }, 1) == "type"
        and core2.mailboxRoute({ key = "k", status = "working" }, 1) == "turn-end")
  check("kept: a session's start still hands over its mail and ticket news",
        lib:find('CC_CONTEXT_PARTS="notes lease finish tickets crossings onpurpose plan handoff mailbox"', 1, true) ~= nil)
  check("kept: Stop still hands over the mail, asks for notes and runs the guards",
        st:find('if [ -d "$CC_INBOX_DIR/$KEY" ]', 1, true) ~= nil and st:find('if [ -f "$CC_NOTES_DIR/$KEY.due-at" ]', 1, true) ~= nil
        and st:find('if [ -z "${STOP_MAIL:-}" ] && [ -z "${CC_SHEPHERD_INTERNAL:-}" ]; then', 1, true) ~= nil)
  check("kept: auto-continue still types through the readiness door", src:find("\nfunction FX.typeWhenReady(it, typist, fn, opts)", 1, true) ~= nil)
end

-- ---- Gate blame: a red gate's failures split into main's and the branch's (2026-10-03, mining round 2 E1a) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("gate blame: the review has its block inside the scrolling body",
        (src:match('<div class="dm%-body">.-</div>%s*<div class="dm%-acts"') or ""):find('id="dm%-blame"') ~= nil)
  local review = src:match("\n    function renderMerge%(it%)%{.-\n    %}\n") or ""
  check("gate blame: renderMerge fills it with textContent (the lines are the runner's), only while the request waits",
        review:find('getElementById("dm-blame")', 1, true) ~= nil and review:find("gbEl.textContent", 1, true) ~= nil
        and review:find("asking ? gateBlameText(m.gateBlame, m.base)", 1, true) ~= nil)
  local css = ""
  for rule in src:gmatch("#d%-merge %.dm%-blame[^{]*{[^}]*}") do css = css .. rule end
  check("gate blame: information, never the gate's danger colour", css ~= "" and not css:find("--danger", 1, true))
  check("gate blame: the tick hands the review its verdict and prunes its runs",
        src:find("gateBlame = FX.gateBlame(r, facts, gate)", 1, true) ~= nil and src:find("FX.gateBlamePrune(reqs)", 1, true) ~= nil)
  check("gate blame: its runs go in the gate lane as `low`",
        -- 2026-12-14 (US-233): a merge train's run (FX._trainRuns) shares the lane after it
        src:find("FX._redFirstBase, FX._gateBlameRuns, FX._trainRuns }) do", 1, true) ~= nil
        and src:find("low = (slot == FX._gateBlameRuns) or nil", 1, true) ~= nil)
end

-- ---- Main is still green: a scheduled gate on main flags the repo's card (2026-10-03, mining round 2 E1b) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("main green: the card's badges row shows the main-is-red flag", src:find("b += mainRedBadge(it);", 1, true) ~= nil)
  local badge = src:match("\n    function mainRedBadge%(it%)%{.-\n    %}\n") or ""
  check("main green: the flag's label and tooltip (the runner's failing lines) go through esc()",
        badge:find("esc(mr.tip", 1, true) ~= nil and badge:find("esc(mr.label)", 1, true) ~= nil)
  local css = ""
  for rule in src:gmatch("%.mainred%-b[^{]*{[^}]*}") do css = css .. rule end
  check("main green: the flag is a heads-up colour, never the danger red", css ~= "" and not css:find("--danger", 1, true))
  -- 2026-11-19: "after the holds" went with the hands-off hold (REQUIREMENT CHANGE); the stacks stay
  check("main green: the tick stamps the flag after the stacks (repoKey)",
        (src:find("FX.annotateStacks(list, labels, cfg)", 1, true) or 1e9) < (src:find("pcall(FX.stepMainGreen, list, cfg)", 1, true) or 0))
  check("main green: its runs go in the gate lane as `low`",
        src:find("slot = FX._mainGreenRuns, gkey = gkey, g = g, low = true", 1, true) ~= nil)
  -- 2026-11-19, REQUIREMENT CHANGE: the routine form's gate action and Run on a gate routine went with
  -- routines; a check is now asked for on FX._mainGreen.due (see "Routines are gone")
end

-- ---- Run selected: the checklist runner in My List (2026-10-03, mining round 2 D3b) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local block = src:match("\n%-%- %-%-%-%- Run selected: the checklist runner in My List.-\nfunction FX%.runTick%(list%).-\nend\n") or ""
  check("runner: the FX block is found", block ~= "")
  -- 2026-11-19, REQUIREMENT CHANGE: the playbook sync this ran after went with playbooks; the
  -- TODO.md sync it also follows is the one left
  check("runner: the tick moves the runs, after the TODO.md sync",
        (src:find("FX.todoAutoSyncTick(list)", 1, true) or math.huge) < (src:find("pcall(FX.runTick, list)", 1, true) or 0))
  check("runner: an item's tab opens through FX.openClaudeTab, quiet, its brief typed in",
        block:find("FX.openClaudeTab({ root = run.root, editor = editor, prompt = core.runBrief(run, item)", 1, true) ~= nil
        and block:find("quiet = true", 1, true) ~= nil)
  check("runner: ...tagged by its own expect, never a batch unit's", block:find('"expect", tag)', 1, true) ~= nil
        and block:find("core.fleetUnitTag", 1, true) == nil)
  for _, typist in ipairs({ "typeWhenReady", "handleAction", "keyStroke", "pasteIntoWindow", "dispatchSerialized" }) do
    check("runner: nothing typed into a window (" .. typist .. ")", block:find(typist, 1, true) == nil)
  end
  check("runner: its tab closes by the run's tag", block:find("FX.closeTab(tile, { quiet = true, unit = core.runUnitTag(run.id, item.n) })", 1, true) ~= nil)
  check("runner: FX.closeTab takes that tag only from its caller", src:find("(opts and type(opts.unit) == \"string\" and opts.unit ~= \"\") and opts.unit or FX.fleetUnitTagOf(it)", 1, true) ~= nil)
  check("runner: core.mergeClosesTab still asks only for a batch unit's tag",
        src:find("if not core.mergeClosesTab(FX.fleetUnitTagOf(it) ~= nil, FX.sessionFirstPrompt(it)) then", 1, true) ~= nil)
  local _, checks = src:gsub("core%.worklistRunCheck%(", "")
  check("runner: Adam's checkmark is set in one place, a finished item's step", checks == 1
        and block:find("core.worklistRunCheck(st, run.key, item.id, run, now)", 1, true) ~= nil)
  -- 2026-11-19: "a hold or a freeze holds the run" went with the hands-off hold (REQUIREMENT CHANGE)
  check("runner: no hold is asked of a run", not block:find("FX.holdOf", 1, true) and not block:find("FX._run.held", 1, true))
  -- 2026-11-19: the helper is FX.tabTodoRoots now (it was FX.playbookTodoRoots; playbooks went)
  check("runner: the start message carries no path: the folder is the tab's own",
        block:find("FX.tabTodoRoots(key, st)[1]", 1, true) ~= nil)
end

-- ---- Grey cards: a live session with no status file is shown, never acted on (2026-10-03, mining round 2 F1) ----
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local rl = src:match("\nfunction refreshList%(%).-\nend\n") or ""
  check("grey cards: refreshList is found", rl ~= "")
  local parsed = rl:find("core.parseStatusList(entries, FX.now(), STALE_SECONDS)", 1, true) or math.huge
  local step = rl:find("pcall(FX.stepHookless, raw)", 1, true) or 0
  check("grey cards: built in refreshList right after the status files are parsed", parsed < step
        and not rl:sub(parsed, step):find("\n  [^\n]*\n  [^\n]*\n", 1))
  local block = src:match("\n%-%- %-%-%-%- Grey cards.-\nfunction FX%.stepHookless%(raw%).-\nend\n") or ""
  check("grey cards: the FX step is found", block ~= "")
  check("grey cards: the pure parts are core's", block:find("core.hooklessPids(reg, raw)", 1, true) ~= nil
        and block:find("core.hooklessSessions(reg, raw, alive, FX.now(), FX._hooklessSeen)", 1, true) ~= nil)
  check("grey cards: alive per FX.probeAlive, asked only about the unmatched pids",
        block:find("FX.probeAlive(pids)", 1, true) ~= nil)
  -- Kept out of every list a session is acted on from: the cards live on FX.hookless alone and are
  -- read only by the panel push. needsYou (FX.annotateNeedsYou), the keystroke senders (FX.targetFor),
  -- the empty-chats / unnamed-tabs verdicts, the Instances view and every
  -- project card count read `list` / lastRenderList / FX._shownItems, which never get one.
  local rest = src
  do
    local i, j = rest:find(block, 1, true)
    if block ~= "" and i then rest = rest:sub(1, i - 1) .. rest:sub(j + 1) end
  end
  local readers, pushes = {}, {}
  for line in rest:gmatch("[^\n]+") do
    if not line:match("^%s*%-%-") and not line:match("^%s*//") then
      if line:find("FX%.hookless%f[^%w_]") or line:find("FX._hooklessSeen", 1, true) then readers[#readers + 1] = line end
      if line:find("FX.hooklessJson(", 1, true) then pushes[#pushes + 1] = line end
    end
  end
  check("grey cards: FX.hookless is written and read only in its own block (" .. #readers .. " lines outside)",
        block ~= "" and #readers == 0 and block:find("FX.hookless = cards", 1, true) ~= nil)
  check("grey cards: ...and leaves it only through the panel push (" .. #pushes .. ")", #pushes == 1
        and pushes[1]:find('wv:evaluateJavaScript("window.ccHookless(" .. FX.hooklessJson() .. ")")', 1, true) ~= nil)
  check("grey cards: never appended to the tick's list or byKey",
        not rl:find("hookless[^\n]*list%[") and not rl:find("byKey%[[^\n]*hookless"))
  for _, fn in ipairs({ "FX.annotateNeedsYou", "FX.targetFor", "FX.annotateEmptyChats", "FX.closeEmptyChats",
                        "FX.closeSessions", "FX.pushInstances", "FX.annotateStacks",
                        "FX.annotateCleanup" }) do
    local body = src:match("\nfunction " .. fn:gsub("%.", "%%.") .. "%(.-\nend\n") or ""
    check("grey cards: " .. fn .. " never sees one", body ~= "" and not body:find("hookless", 1, true))
  end
  check("grey cards: the verdicts' core functions never see one",
        not (src:match("\nfunction M%.emptyChatsVerdict.-\nend\n") or ""):find("hookless", 1, true))
  -- the panel: their own row under the grid, never in lastItems (foldCards, filters, counts, bulk bar)
  check("grey cards: their own row right under the grid", src:find('<div id="grid"></div>\n  <div id="hookless"></div>', 1, true) ~= nil)
  local js = src:match("\n    window%.ccHookless = function%(list%)%{.-\n    %};\n") or ""
  check("grey cards: window.ccHookless is found", js ~= "")
  check("grey cards: ...never touches lastItems or the card keys",
        js ~= "" and not js:find("lastItems%s*=") and not js:find("lastItems.push", 1, true) and not js:find("CARD_KEYS", 1, true))
  local card = src:match("\n    function hooklessCardHtml%(h%)%{.-\n    %}\n") or ""
  check("grey cards: every field goes through esc()", card:find("esc(h.project", 1, true) ~= nil
        and card:find("esc(h.hint", 1, true) ~= nil and card:find("esc(tip)", 1, true) ~= nil)
  check("grey cards: no data-key, so no tile handler can act on one", card ~= "" and not card:find("data-key", 1, true))
  check("grey cards: the empty-grid message steps aside for them", src:find('empty.style.display = HOOKLESS_N > 0 ? "none" : "block";', 1, true) ~= nil)
end

-- ---- Kept transcripts are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-10-03 pins here
-- asserted the transcript keeper's own timer, the ★ set sent to Lua, fleet search reading the keep
-- folder and the one confirmed delete. Gone with it: ~/.claude/cc-keep (FX.KEEP_DIR, pins.json),
-- FX.stepKeeper and its timer, History's kept marks and "Remove kept copies", fleet search's kept
-- hits, Resume's putting a kept copy back, Diagnostics' cleanupPeriodDays row and its offer (the only
-- offer, so the offer button went too) and its settings.json number writer, and core's keeper block.
-- Kept: History's ★ pin (a filter again), History listing every transcript Claude Code still has with
-- ↻ Resume, fleet search over ~/.claude/projects and the ledger, and core.keeperProjectKeyOk (History's
-- project-key check). uninstall.sh --purge still leaves an old cc-keep folder: those are transcripts.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, uninst = slurp("claude-dashboard.lua"), slurp("uninstall.sh")
  local okCore, core2 = pcall(dofile, ROOT .. "cc-core.lua")
  check("no keeper: no keep folder, no keeper pass or timer",
        not src:find("FX.KEEP_DIR", 1, true) and not src:find("FX.stepKeeper", 1, true) and not src:find("FX.keepTimer", 1, true)
        and not src:find("FX.keepCopyNext", 1, true) and not src:find("FX._keep ", 1, true))
  check("no keeper: the panel sends no ★ set and offers no Remove kept copies",
        not src:find("syncKeepPins", 1, true) and not src:find('"keep-pins"', 1, true) and not src:find('"keep-remove"', 1, true)
        and not src:find("historyKeepOffersHtml", 1, true) and not src:find("HISTORY_KEPT", 1, true))
  check("no keeper: History and fleet search mark no kept copy",
        not src:find("h-kept", 1, true) and not src:find("fsKeptTag", 1, true) and not src:find("keptOnly", 1, true))
  check("no keeper: Resume puts no kept copy back", not src:find("pastRestoreArgv", 1, true) and not src:find("keptPath", 1, true))
  check("no keeper: Diagnostics has no cleanupPeriodDays row or offer",
        not src:find("FX.keeperFacts", 1, true) and not src:find("FX.raiseCleanupDays", 1, true)
        and not src:find("FX.setClaudeSettingsNumber", 1, true) and not src:find("doctorOffer", 1, true)
        and not src:find('"doctor-offer"', 1, true))
  check("no keeper: core keeps none of it", okCore and core2.KEEPER == nil and core2.keeperWants == nil
        and core2.keeperCopyArgv == nil and core2.keeperSearchHits == nil and core2.keeperAnnotateHistory == nil
        and core2.keptCopyOf == nil and core2.cleanupDaysFact == nil and core2.keeperDoctorRows == nil
        and core2.settingsNumberCmd == nil and core2.pastRestoreArgv == nil and core2.keeperPins == nil)
  local keys = {}
  for _, f in ipairs(okCore and core2.FEATURES or {}) do keys[f.key] = true end
  check("no keeper: no Kept transcripts in the feature list", okCore and not keys.keeper)
  -- what stays
  check("kept: History's ★ pin filters as before", src:find('id="h-fac-pin"', 1, true) ~= nil
        and src:find("function setHistoryPin(pk, on)", 1, true) ~= nil)
  check("kept: History lists Claude Code's own transcripts and offers Resume",
        src:find("function FX.pastFiles()", 1, true) ~= nil and src:find("function FX.pastResume(text)", 1, true) ~= nil
        and src:find('send("past-resume"', 1, true) ~= nil)
  check("kept: fleet search still searches ~/.claude/projects", src:find('local paths = { (os.getenv("HOME") or "") .. "/.claude/projects" }', 1, true) ~= nil)
  check("kept: a session whose transcript is gone can't be resumed", okCore
        and core2.pastResumePlan({ sid = "abc-1", pk = "-r-A", original = "/p/-r-A/abc-1.jsonl", originalExists = false, cwd = "/r/A" },
                                 function() return true end) == nil)
  check("kept: uninstall --purge still leaves an old cc-keep folder (those are transcripts)",
        uninst:find('[ -d "$CLAUDE_DIR/cc-keep" ]', 1, true) ~= nil)
end

-- ---- My List review heads-up: the wiring (2026-10-13) ----
-- My List grew to 262 open items before Adam looked. A project past the review line stamps its cards,
-- badges 📋 My List and fires one banner. Behaviour: tests/worklist-review.test.lua (the step on a real
-- dashboard) and tests/review-open.test.js (double-click, badge). These pin what those can't see.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local tick = src:match("function FX%._refreshBody%(%)(.-)\nend\n") or ""
  local step, needs = tick:find("pcall(FX.stepWorklistReview, list, cfg)", 1, true), tick:find("FX.annotateNeedsYou(list)", 1, true)
  check("review: the tick runs the step, isolated in a pcall", step ~= nil)
  check("review: ...BEFORE the needs-you stamp, which reads it.wlReview", step ~= nil and needs ~= nil and step < needs)
  local visible = tick:match("if panelVisible then(.-)\n  end\n") or ""
  check("review: the 📋 badge is pushed only while the panel is visible",
        visible:find('wv:evaluateJavaScript("setReviewBadge("', 1, true) ~= nil)
  local body = src:match("function FX%.stepWorklistReview%(list, cfg%)(.-)\nend\n") or ""
  check("review: the banner names no session to jump to (a click can't land in the wrong window)",
        body:find('FX.notify("My List: " .. label(a.key), text)', 1, true) ~= nil and body:find("FX%.notify%([^\n]-{ *key") == nil)
  check("review: the step reads the cached store, never a copy per tick",
        body:find("local st = FX.worklistCached()", 1, true) ~= nil)
  -- the cached store is the panel's own: a core.worklist* mutator on it would corrupt the cache
  local mutators = { "worklistMarkAllDone", "worklistMarkAllEverywhere", "worklistToggle", "worklistAdd",
                     "worklistBackfillClaims", "worklistImportTodoRoots", "worklistRemove" }
  local leaks = {}
  for _, m in ipairs(mutators) do
    if body:find("core." .. m .. "(st", 1, true) then leaks[#leaks + 1] = m end
  end
  check("review: no mutator is ever handed the cached store  (" .. table.concat(leaks, ",") .. ")", #leaks == 0)
  check("review: the backfill mutates a fresh copy, on a write of its own",
        body:find("local s2 = FX.readWorklist()", 1, true) ~= nil and body:find("core.worklistBackfillClaims(s2, now)", 1, true) ~= nil)
  check("review: the fired map persists, so a reload doesn't fire again",
        body:find('hs.settings.set("ccWorklistReviewFired", fired)', 1, true) ~= nil
        and body:find('hs.settings.get("ccWorklistReviewFired")', 1, true) ~= nil)
  check("review: the 📋 button carries the badge", src:find('📋 My List<span id="mylist-badge"></span>', 1, true) ~= nil)
  check("review: a double-click asks tileReviewKey before it jumps",
        src:find("var rk = tileReviewKey(findItem(key));\n      if(rk){ wlOpenReview(rk); return; }", 1, true) ~= nil)
end

-- ---- Close selected: an unnamed session's tab under a leftover name (2026-10-13) ----
-- core.cleanupPlan's byLabel (core.unclaimedTabs) is pinned in core.test.lua; these pin the wiring.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local body = src:match("function FX%.closeSessions%(text%)(.-)\nend\n") or ""
  check("close selected: every session's possible tab names reach the plan",
        body:find("names[it.key] = FX.cachedTabCandidates(it)", 1, true) ~= nil
        and body:find("core.cleanupPlan(all, regs, tags, labels, selected, now, names)", 1, true) ~= nil)
  check("close selected: a leftover-named tab closes by that name, through the bridge's close op",
        body:find('core.tabBridgeCommand(c.keys[1] or "unnamed", c.label, FX.now(), "close")', 1, true) ~= nil
        and body:find('op = "close-unclaimed"', 1, true) ~= nil)
  check("close selected: the count close clears the cards only when it closes them all",
        body:find("keys = (c.clearCards ~= false) and c.keys or nil", 1, true) ~= nil)
  local poll = src:match("function FX%.tabBridgePollResults%(%)(.-)\nend\n") or ""
  check("close selected: the bridge's answer to a leftover-named close is logged, never a card removal",
        poll:find('p.op == "close-unclaimed" and ok', 1, true) ~= nil)
end

-- ---- The panel's own git takes no optional locks in a checkout (2026-10-15) ----
-- 2026-10-15: the Changes tab's status/diff, the merge diff and the worktree list ran plain git in
-- units' checkouts, and a read-only `git status` can take .git/index.lock to refresh the index --
-- a unit's own rebase then failed with "index.lock exists". core's builders are pinned in
-- core.test.lua; this holds every git the dashboard's Lua writes itself to core.GIT.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  -- the Lua outside the webview's HTML long string (its help text quotes git commands as prose)
  local hs1 = src:find("\nlocal HTML = [[\n", 1, true)
  local he = hs1 and src:find("\n]]\n", hs1, true)
  local lua = hs1 and he and (src:sub(1, hs1) .. src:sub(he + 4)) or src
  check("git-locks pin: found the HTML long string to skip", hs1 ~= nil and he ~= nil)
  local SUB = {}
  for w in ([[rev-parse status diff log show worktree for-each-ref ls-files ls-tree merge-base symbolic-ref
    cat-file branch remote config reflog rev-list merge-tree commit add rm checkout fetch stash push pull
    reset clean rebase merge tag grep blame describe switch restore prune update-ref notes shortlog]]):gmatch("%S+") do
    SUB[w] = true
  end
  local bare, runs = {}, 0
  for line in (lua .. "\n"):gmatch("([^\n]*)\n") do
    if not line:match("^%s*%-%-") then
      local s = " " .. line
      -- a git at command position: right after a quote, a shell separator or a space, then an
      -- option or a subcommand ("git exited 1" is a message)
      for at, word in s:gmatch("[%s;|&({\"']()git%s+([%-%w]+)") do
        local before = s:sub(1, at - 1)
        -- prose ("isn't in a git checkout") has a word before it; a command starts a string or follows a separator
        if before:match("[\"';|&({]%s*$") and (word:sub(1, 1) == "-" or SUB[word]) then
          runs = runs + 1
          if s:sub(at - 21, at - 1) ~= "GIT_OPTIONAL_LOCKS=0 " then bare[#bare + 1] = line:match("^%s*(.-)%s*$") end
        end
      end
    end
  end
  check("git-locks pin: the dashboard writes no bare git for a checkout  (" .. runs .. " runs, " .. #bare .. " bare: "
        .. table.concat(bare, " | "):sub(1, 600) .. ")", #bare == 0)
  local uses = select(2, lua:gsub("core%.GIT %.%. ", ""))
  -- 2026-12-07 REQUIREMENT CHANGE (review delta): the merge diff's git moved from FX.mergeDiff into
  -- core.mergeDiffCmd / core.reviewDeltaCmd (still M.GIT; tests/review-delta.test.lua checks every git
  -- they write carries GIT_OPTIONAL_LOCKS=0), so the dashboard's own count is one lower: 9 -> 8.
  check("git-locks pin: the Changes tab, worktree list, branch list and remote go through core.GIT  ("
        .. uses .. " uses)", uses >= 8)
  for _, fn in ipairs({ "FX.gitRoot", "FX.gitStatus", "FX.gitDiff", "FX.repoWorktrees" }) do
    local body = src:match("function " .. fn:gsub("%.", "%%.") .. "%(.-\nend\n") or ""
    check("git-locks pin: " .. fn .. " runs git through core.GIT",
          body:find("core.GIT .. ", 1, true) ~= nil and not body:find('hs.execute("git', 1, true))
  end
  do
    local body = src:match("function FX%.mergeDiff%(.-\nend\n") or ""
    check("git-locks pin: FX.mergeDiff builds its git with core.mergeDiffCmd / core.reviewDeltaCmd, never hs.execute",
          body:find("core.mergeDiffCmd(", 1, true) ~= nil and body:find("core.reviewDeltaCmd(", 1, true) ~= nil
          and not body:find("hs.execute", 1, true))
  end
  -- cc-commits.sh (the commit stats) runs git log over every repo a session worked in
  local g = io.open(ROOT .. "cc-commits.sh", "r")
  local sh = g and g:read("*a") or ""
  if g then g:close() end
  local at = sh:find("\nexport GIT_OPTIONAL_LOCKS=0\n", 1, true)
  local first = sh:find('\n[^#\n]*git %-C "%$')
  check("git-locks pin: cc-commits.sh exports GIT_OPTIONAL_LOCKS=0 before its first git",
        at ~= nil and first ~= nil and at < first)
end

-- ---- No whole-transcript grep on the tick (2026-10-22) ----
-- 2026-10-22: a live profile put 69% of Shepherd's tick in `hs.execute("grep -F '"type":"custom-title"' <transcript>")`
-- -- 100-264 MB files, up to 1.75s a call, every 30s per session. FX.customTitleLines replaced it
-- (tests/tab-title-scan.test.lua); no synchronous custom-title grep may come back.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("tab names: no synchronous grep of a whole transcript for its rename",
        src:find([[hs.execute("grep -F '\"type\":\"custom-title\"']], 1, true) == nil)
  check("tab names: both tab-name paths read renames through FX.customTitleLines",
        select(2, src:gsub("FX%.customTitleLines%(path%)", "")) >= 2)
end

-- ---- Remote Control on the card (2026-10-22) ----
-- 2026-10-22: three VS Code tabs sat out of Remote Control for six days with nothing on their cards;
-- FX.stepRemoteControl stamps it.rcOff (core.rcChip) and the card shows a fixed-text chip for it.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local badges = src:match("function badgesHtml%(it%)(.-)\n    }") or ""
  check("rc chip: the card's badge row carries it", badges:find("rcOffBadge(it)", 1, true) ~= nil)
  local fn = src:match("function rcOffBadge%(it%)(.-)\n    }") or ""
  check("rc chip: drawn only for a card stamped rcOff", fn:find("it.rcOff", 1, true) ~= nil)
  check("rc chip: fixed text only -- no session field reaches innerHTML", fn ~= "" and not fn:find("it%.[%w_]+%s*%+") and not fn:find("esc%("))
  check("rc chip: the tick stamps it after the shared-window stamp",
        src:find("pcall(FX.stepRemoteControl, list, cfg)", 1, true) ~= nil)
end

-- ---- The panel page never bounces past its edges (2026-10-19) ----
-- 2026-10-19: Adam saw an empty band between the title bar and the toolbar ("what's with this weird
-- gap at the top?"). The DOM had nothing there and the live window measured right minutes later: the
-- whole page scrolls (1018px in an 861px window) and nothing turned off WebKit's elastic overscroll, so
-- a trackpad scroll past the top left the page pulled down while it re-rendered mid-bounce.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local rule = src:match("\n  html,body {(.-)}")
  check("the page's html,body rule turns overscroll off (no rubber-band band above the toolbar)",
        rule ~= nil and rule:find("overscroll-behavior:none;", 1, true) ~= nil)
end

-- ---- The Compare tab (2026-10-27) ----
-- Adam, 2026-10-27: a Compare tab in the Requirements tab's place -- his commits and lines per day
-- against up to 5 GitHub users, checked once a day. tests/compare.test.lua drives the check,
-- compare-view.test.js the shipped renderer; these pin the wiring.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local okCore, core = pcall(dofile, ROOT .. "cc-core.lua")
  local ids = {}
  for _, t in ipairs(okCore and core.DETAIL_TABS or {}) do ids[#ids + 1] = t.id end
  check("compare: a Compare tab where Requirements was  (" .. table.concat(ids, ",") .. ")",
        table.concat(ids, ","):find("stories,compare", 1, true) ~= nil)   -- 2026-11-17: On purpose and Agents around it were pruned
  check("compare: it loads when the tab opens, never on the 1s tick", src:find('send("compare-load", "");', 1, true) ~= nil)
  check("compare: the bridge handles load, Refresh and the user list", src:find('if a == "compare-load" then', 1, true) ~= nil
        and src:find('if a == "compare-refresh" then', 1, true) ~= nil and src:find('if a == "compare-users" then', 1, true) ~= nil)
  check("compare: the tick runs FX.stepCompare in a pcall", src:find("local okc, errc = pcall(FX.stepCompare)", 1, true) ~= nil)
  local block = src:match("\n(%-%- %-%-%-%- Compare tab: a weekly GitHub leaderboard.-)\nfunction FX%.stepCompare%(%)") or ""
  local step = src:match("\nfunction FX%.stepCompare%(%)(.-)\nend\n") or ""
  check("compare: the FX section is found", #block > 0 and #step > 0)
  -- 2026-11-03: the background task is a helper's hs.task now (its own pins, below): since 2026-11-04
  -- FX.taskToFiles, so the call reads FX.taskToFiles(R.gh, ...) where it read hs.task.new(R.gh, ...)
  check("compare: no synchronous shell anywhere in it -- every gh call is a background task",
        not (block .. step):find("hs.execute", 1, true) and (block):find("FX.taskToFiles(R.gh,", 1, true) ~= nil)
  check("compare: its file is ~/.claude/cc-compare.json", src:find('"/.claude/cc-compare.json"', 1, true) ~= nil)
  local un = io.open(ROOT .. "uninstall.sh", "r")
  local unsrc = un and un:read("*a") or ""
  if un then un:close() end
  check("compare: uninstall --purge removes its file", unsrc:find("cc-compare.json", 1, true) ~= nil)
end

-- ---- A repo name on the Compare board opens it on GitHub (2026-11-18) ----
-- Adam, 2026-11-18: repo names in a person's drill-in open the repo. The JS sends the name; the
-- handler opens only what core.compareRepoUrl builds from Shepherd's own state, through the http(s) guard.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local h = src:match('\n  if a == "compare%-open%-repo" then(.-)\n  end\n') or ""
  check("compare repo link: the bridge handles compare-open-repo", #h > 0)
  check("compare repo link: ...the URL comes from core.compareRepoUrl over Shepherd's own state",
        h:find("core.compareRepoUrl(FX.compareState(),", 1, true) ~= nil)
  check("compare repo link: ...and passes the http(s) guard before it opens",
        h:find("core.isOpenableUrl(url)", 1, true) ~= nil and h:find("hs.urlevent.openURL(url)", 1, true) ~= nil)
  check("compare repo link: ...never a URL the panel sent", not h:find("payload.url", 1, true))
end

-- ---- The usage footer says why it has no official numbers (2026-11-02) ----
-- 2026-11-02: it blamed a missing login token for a 200 whose five_hour was null. core.officialUsageWhy
-- decides the reason and usage-foot.test.js runs the footer; these pin the Lua that feeds it.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("usage why: the fetch records whether a token was found, never the token",
        src:find("FX._officialToken = token ~= nil", 1, true) ~= nil)
  check("usage why: the usage payload carries the reason",
        src:find("officialWhy = core.officialUsageWhy({ token = FX._officialToken, status = lastOfficialStatus,", 1, true) ~= nil)
end

-- ---- Output that can pass 64KB is streamed off hs.task's pipes (2026-11-03) ----
-- 2026-11-03: hs.task never drains a pipe without a stream callback, so a child writing past 64KB
-- blocks and its callback never fires (measured live: 30KB back in 0.01s, 70KB/100KB never). Compare's
-- fork list timed out every check; kitty's screen read (on the main thread) could freeze the panel.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local helper = src:match("\nfunction FX%.taskStreamed%(bin, cb, args%)(.-)\nend\n") or ""
  check("taskStreamed: the stream callback goes in at creation (setting it after doesn't drain)",
        helper:find("return hs.task.new(bin, function(code, out, err)", 1, true) ~= nil
        and helper:find("end, function(_, so, se)", 1, true) ~= nil and helper:find("end, args)", 1, true) ~= nil)
  -- 2026-11-04 REQUIREMENT CHANGE: a stream's last chunk can land after the exit callback (1 in 40
  -- commit-stats calls lost its answer live, 33 in 40 once), so a task whose answer is READ sends it
  -- to files (FX.taskToFiles); only a drained-never-read child (a kitty window) is streamed.
  local files = src:match("\nfunction FX%.taskToFiles%(bin, cb, args%)(.-)\nend\n") or ""
  check("taskToFiles: the program runs through /bin/sh with stdout and stderr sent to its files",
        files:find('return hs.task.new("/bin/sh", function(code)', 1, true) ~= nil
        and files:find('{ "-c", core.redirectedCommand(argv, outFile, errFile) })', 1, true) ~= nil
        and files:find("os.remove(outFile); os.remove(errFile)", 1, true) ~= nil)
  check("taskToFiles: Compare's gh calls write their answers to files",
        src:find("return FX.taskToFiles(R.gh, function(code, out, errText) entry.settle(code, out, errText) end, args)", 1, true) ~= nil)
  -- 2026-11-19, REQUIREMENT CHANGE: "a packet's cited-code read does" went with task packets
  check("taskToFiles: kitty's screen read does",
        src:find("local t = FX.taskToFiles(bin, function(code, so) if code == 0 then out = so end end, argv)", 1, true) ~= nil)
  check("taskToFiles: the background ps does", src:find('return FX.taskToFiles("/bin/ps", function(code, out)', 1, true) ~= nil)
  check("taskStreamed: a spawned kitty window's pipes are drained for its life",
        src:find("local t = FX.taskStreamed(spec.argv[1], nil, args)", 1, true) ~= nil)
  local streamedUses = 0
  for _ in src:gmatch("FX%.taskStreamed%(") do streamedUses = streamedUses + 1 end
  if src:find("\nfunction FX.taskStreamed(", 1, true) then streamedUses = streamedUses - 1 end   -- its definition
  check("taskStreamed: nothing else uses it (a reader would lose a late chunk)  (" .. streamedUses .. " uses)", streamedUses == 1)
end

-- ---- Pruned detail tabs (2026-11-17) ----
-- 2026-11-17: Adam pruned detail tabs he has no use for. Each is gone from core.DETAIL_TABS, the
-- panel and the bridge; what still reaches the same data elsewhere is pinned to stay.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local ids = {}
  for _, t in ipairs(core.DETAIL_TABS) do ids[t.id] = true end
  -- Rewind, with the activity timeline that was folded into it
  check("pruned: no Rewind tab in core.DETAIL_TABS", not ids.rewind)
  check("pruned: no Rewind panel, /rewind button or checkpoint list",
        src:find('data-tab="rewind"', 1, true) == nil and src:find('id="b-rewind"', 1, true) == nil
        and src:find('id="d-checkpoints"', 1, true) == nil and src:find('id="d-timeline"', 1, true) == nil)
  check("pruned: no Rewind bridge actions",
        src:find('a == "detail-rewind"', 1, true) == nil and src:find('a == "rewind-open"', 1, true) == nil
        and src:find('a == "detail-timeline"', 1, true) == nil and src:find("function FX.snapshotLines", 1, true) == nil)
  check("pruned: the 📜 Timeline button still opens the session's timeline in the audit view",
        src:find('onclick="openSessionTimeline()"', 1, true) ~= nil and src:find('if a == "open-session-timeline" then', 1, true) ~= nil)
  -- Agents (the subagents tab)
  check("pruned: no Agents tab in core.DETAIL_TABS", not ids.subagents)
  check("pruned: no Agents panel or renderer",
        src:find('data-tab="subagents"', 1, true) == nil and src:find('id="d-subagents"', 1, true) == nil
        and src:find("function renderDetailSubagents", 1, true) == nil)
  check("pruned: no Agents bridge actions",
        src:find('a == "detail-subagents"', 1, true) == nil and src:find('a == "detail-subagent"', 1, true) == nil)
  check("pruned: the card's ⚙ running badge still counts subagents and shell jobs",
        src:find("var n = (it.bg_count || 0) + (it.bg_jobs || 0);", 1, true) ~= nil)
  -- On purpose (the DECISIONS.md tab)
  check("pruned: no On purpose tab in core.DETAIL_TABS", not ids.onpurpose)
  check("pruned: no On purpose panel, renderer or tick gate",
        src:find('data-tab="onpurpose"', 1, true) == nil and src:find('id="d-onpurpose"', 1, true) == nil
        and src:find("function renderOnPurpose", 1, true) == nil and src:find("it.onpurpose =", 1, true) == nil)
  check("pruned: no On purpose bridge actions or FX",
        src:find('a == "detail-onpurpose"', 1, true) == nil and src:find('a == "onpurpose-save"', 1, true) == nil
        and src:find("function FX.onPurposeSave", 1, true) == nil and src:find("function FX.onPurposeLoad", 1, true) == nil)
  check("pruned: the handoff note and the coach still reach DECISIONS.md",
        src:find("function FX.decisionsFile(cwd)", 1, true) ~= nil and src:find("function FX.coachDecision(root, i, act)", 1, true) ~= nil)
  -- Queue (the tab only; Adam's Inbox answer may widen it to the engine)
  check("pruned: no Queue tab in core.DETAIL_TABS", not ids.queue)
  check("pruned: no Queue panel -- count, route toggles, Feed next, + Packet form or editor",
        src:find('data-tab="queue"', 1, true) == nil and src:find('id="q-count"', 1, true) == nil
        and src:find('id="q-route"', 1, true) == nil and src:find('id="b-feed"', 1, true) == nil
        and src:find('id="packet-form"', 1, true) == nil and src:find('id="queue-list"', 1, true) == nil)
  check("pruned: no Queue tab bridge actions",
        src:find('a == "queue-feed"', 1, true) == nil and src:find('a == "queue-packet-add"', 1, true) == nil
        and src:find('a == "queue-list"', 1, true) == nil and src:find('a == "queue-route"', 1, true) == nil
        and src:find('a == "queue-route-mode"', 1, true) == nil and src:find("function FX.queueListJs", 1, true) == nil)
  -- 2026-11-19, REQUIREMENT CHANGE: ☰ → Queues went with queue hold, and the Queue button by the message
  -- box with the task queue (see "The task queue, auto-feed and project routing are gone")
end

-- ---- The lock screen keeps a finished session as Ready for you (2026-11-19) ----
-- core.lockBoard decides (tests/core.test.lua); these pin that the overlay passes the seen record and
-- draws a ready ring as a steady green ring with a check mark.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("lock ready: the overlay's board gets the seen record",
        src:find("local function lockBoardNow() return core.lockBoard(lastRenderList, MAX_RINGS, FX.seenAt()) end", 1, true) ~= nil)
  local paint = src:match("\nlocal function lockPaint%(canvases, board, spin%)(.-)\nend\n") or ""
  check("lock ready: lockPaint is found", #paint > 0)
  check("lock ready: a ready ring wears the cards' Ready for you green",
        paint:find('elseif e.state == "ready" then col = { hue = 0.394, saturation = 0.83, brightness = 0.77 }', 1, true) ~= nil)
  check("lock ready: ...and its label carries a check mark", paint:find('lbl.text = (e.state == "ready") and ("✓ " .. e.label) or e.label', 1, true) ~= nil)
  check("lock ready: ...and it holds still (only working spins)", paint:find('if e.state == "working" then', 1, true) ~= nil)
end

-- ---- Queue hold and the Queues view are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-10-03 (D4b) pins
-- asserted a queued line could be held and ☰ → Queues listed every queue. Gone: Hold / Release, the
-- held count on a card, ☰ → Queues with its overlay, rows and edits. An old queue file's held line now
-- reads as a plain line. Kept: the row styles Tickets and Coach share.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no queue hold: ☰ has no Queues item", not src:find("menuPick('queues')", 1, true) and not src:find('which === "queues"', 1, true))
  check("no queue hold: no Queues overlay or its styles", not src:find('<div id="queues">', 1, true) and not src:find("#queues{", 1, true)
        and not src:find(".qv-line", 1, true))
  check("no queue hold: the bridge opens no view and edits no line",
        not src:find('a == "queues-open"', 1, true) and not src:find('a == "queues-close"', 1, true)
        and not src:find('a == "queue-view-edit"', 1, true))
  check("no queue hold: no view FX and nothing pushed by the tick",
        not src:find("FX._queueView", 1, true) and not src:find("FX.queueViewRows", 1, true)
        and not src:find("FX.queueViewEdit", 1, true) and not src:find("FX.pushQueueView", 1, true))
  check("no queue hold: the panel JS has no Queues renderer", not src:find("function ccQueues(", 1, true) and not src:find("function queueViewHtml(", 1, true))
  check("no queue hold: a card counts no held lines", not src:find("queueHeld", 1, true))
  check("no queue hold: core keeps none of it", okCore and c.queueSetHeld == nil and c.queueLineHeld == nil
        and c.queueHeldCount == nil and c.queueLines == nil and c.queueViewRows == nil and c.queueViewPacket == nil
        and c.queueFileKey == nil and c.queueKeyOk == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no queue hold: not in the feature list", okCore and not keys.queuehold)
  check("no queue hold: the suites that drove it are gone",
        io.open(ROOT .. "tests/queue-hold.test.lua", "r") == nil and io.open(ROOT .. "tests/queue-view.test.js", "r") == nil)
  -- what stays
  check("kept: the row styles Tickets and Coach share", src:find(".ib-row{", 1, true) ~= nil)
  check("kept: FX.allItems", src:find("\nfunction FX.allItems()", 1, true) ~= nil)
end

-- ---- Task packets are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the 2026-09-29 (unit 26)
-- pins asserted a queued @packet line was checked against the target's HEAD before it was fed, and a
-- batch unit's packet before its tab opened. Gone: the packet store, its checks, the card's 📦 line,
-- and a batch unit's "packet" field. A batch unit's message is still built, from its task alone.
-- Kept: FX.gitHead (the scheduled-tasks lock check reads HEAD from files with it), FX.taskToFiles.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, fleet = slurp("claude-dashboard.lua"), slurp("cc-fleet.sh")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no packets: no packet FX", not src:find("FX.packetCapture", 1, true) and not src:find("FX.packetGate", 1, true)
        and not src:find("FX.fleetPacketFor", 1, true) and not src:find("FX.fleetPacketGate", 1, true)
        and not src:find("FX.readPackets", 1, true) and not src:find("FX._packetVerdicts", 1, true))
  check("no packets: the tick and the feed check none", not src:find("FX.packetFeedText", 1, true) and not src:find("_packetRetry", 1, true)
        and not src:find("packetAutofeed", 1, true) and not src:find('type = "packet_moved"', 1, true))
  check("no packets: no 📦 line on a card", not src:find("packetMoved", 1, true))
  check("no packets: core keeps none of it", okCore and c.packetNew == nil and c.packetRef == nil and c.renderPacket == nil
        and c.packetGateFor == nil and c.PACKET_READ_SH == nil and c.parsePackets == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no packets: not in the feature list", okCore and not keys.packets)
  check("no packets: cc-fleet.sh neither checks nor projects a unit's packet",
        not fleet:find("packetok", 1, true) and not fleet:find('has("packet")', 1, true))
  check("no packets: packets.test.lua is gone", io.open(ROOT .. "tests/packets.test.lua", "r") == nil)
  -- what stays
  check("kept: a batch unit's message, built without a packet",
        src:find("message = core.fleetUnitMessage(b, unit, lease) })", 1, true) ~= nil)
  local okMsg, msg = pcall(c.fleetUnitMessage, { title = "B", driver = { name = "drv" } },
    { branch = "feat/x", slug = "x", task = "do x", packet = "p1" }, nil)
  check("kept: ...and it carries the task and no packet line", okMsg and type(msg) == "string"
        and msg:find("Task: do x", 1, true) ~= nil and not msg:find("packet", 1, true))
  check("kept: FX.gitHead, which the scheduled-tasks lock check uses", src:find("\nfunction FX.gitHead(root)", 1, true) ~= nil
        and okCore and type(c.headRef) == "function" and type(c.packedRefSha) == "function")
end

-- ---- The task queue, auto-feed and project routing are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the Phase 4b / 4c-E / L4
-- pins asserted sessions had queues that auto-feed and a router fed. Gone: the Queue button by the
-- message box and its bulk paste, ~/.claude/cc-queue, auto-feed on a done edge, project routing
-- (sequential mode, @role:/@all: lines, starvation), per-task timing, the card's "+N queued" line,
-- Settings' Queue rows, and the feed step (renderFeed, FX.feedTask, FX.feedGuard) other automation
-- used. Kept: Send by the message box, graceful drain, FX.typeWhenReady and the Automation trace.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no queue: no Queue button or its bulk paste", not src:find('id="b-queue"', 1, true) and not src:find("function queueAdd(", 1, true)
        and not src:find('a == "queue-add"', 1, true) and not src:find('a == "queue-add-bulk"', 1, true))
  check("no queue: no cc-queue I/O", not src:find("QUEUE_DIR", 1, true) and not src:find("FX.readQueue", 1, true)
        and not src:find("FX.writeQueue", 1, true) and not src:find("FX.queueKeyFor", 1, true))
  check("no queue: no feed step", not src:find("renderFeed", 1, true) and not src:find("FX.feedTask", 1, true)
        and not src:find("FX.feedGuard", 1, true) and not src:find("stampTaskStart", 1, true))
  check("no queue: no auto-feed or router in the tick", not src:find('"autofeed"', 1, true) and not src:find('"router"', 1, true)
        and not src:find("routePending", 1, true) and not src:find("starvedSince", 1, true) and not src:find("routeGroups", 1, true))
  check("no queue: no queued / routed / starved line on a card", not src:find("it.queue", 1, true) and not src:find("it.routed", 1, true)
        and not src:find("it.starved", 1, true))
  check("no queue: Settings has no Queue rows", not src:find('id="s-q-auto"', 1, true) and not src:find('id="s-q-route"', 1, true)
        and not src:find('"queue.autofeed"', 1, true))
  check("no queue: core keeps none of it", okCore and c.queuePush == nil and c.queuePop == nil and c.shouldFeed == nil
        and c.routeTask == nil and c.queueStarved == nil and c.queueKey == nil and c.taskRoute == nil and c.stepTaskDone == nil)
  local dry = {}
  for _, f in ipairs(okCore and c.DRY_RUN_FEATURES or {}) do dry[f.feature] = true end
  check("no queue: no dry-run switch for it", okCore and not dry.queue and c.AUTOMATION_TYPISTS.autofeed == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no queue: not in the feature list", okCore and not keys.queue)
  check("no queue: no queue block in the shipped config", not slurp("cc-config.example.json"):find('"queue"', 1, true)
        and not slurp("defaults/cc-config.json"):find('"queue"', 1, true))
  -- what stays
  check("kept: Send by the message box", src:find('<button id="b-nudge" onclick="sendNudge()">Send</button>', 1, true) ~= nil)
  check("kept: graceful drain", src:find("core.shouldDrainClose(draining[it.key], pv and pv.status, it.status)", 1, true) ~= nil)
  check("kept: FX.typeWhenReady", src:find("\nfunction FX.typeWhenReady(", 1, true) ~= nil)
  check("kept: uninstall --purge still clears an old cc-queue", slurp("uninstall.sh"):find(" cc-queue ", 1, true) ~= nil)
end

-- ---- Automation rules are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the L6 pins asserted
-- ~/.claude/cc-rules.json rules fired on session edges, and ☰ → Automation rules edited them. Gone:
-- the engine, its triggers in the tick, a rule's held continue in auto-continue, the editor, the
-- rules.* config keys and dry-run switch, and it.providerId (only a rule's match read it). Kept:
-- auto-continue itself (Adam uses it), the loop and hung watchdogs, and the Automation trace.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no rules: no engine in the tick", not src:find("runRules", 1, true) and not src:find("ruleSet", 1, true)
        and not src:find("ruleFired", 1, true) and not src:find('"rules.enabled"', 1, true))
  check("no rules: no cc-rules.json I/O", not src:find("RULES_FILE", 1, true) and not src:find("FX.readRules", 1, true)
        and not src:find("FX.writeRules", 1, true))
  check("no rules: no ☰ → Automation rules or its editor", not src:find("menuPick('rules')", 1, true)
        and not src:find('<div id="ruleed">', 1, true) and not src:find("#ruleed{", 1, true)
        and not src:find("function ccRuleEd(", 1, true) and not src:find('a == "open-rules-editor"', 1, true))
  check("no rules: auto-continue holds no rule continue", not src:find("cstep.rule", 1, true)
        and not src:find('"rule-continue"', 1, true) and not src:find('"rule-nudge"', 1, true))
  check("no rules: core keeps none of it", okCore and c.ruleList == nil and c.rulesForEdge == nil and c.rulePush == nil
        and c.RULE_TRIGGERS == nil and c.queueRuleContinue == nil and c.stampProviders == nil)
  local dry = {}
  for _, f in ipairs(okCore and c.DRY_RUN_FEATURES or {}) do dry[f.feature] = true end
  check("no rules: no dry-run switch or Trace kind for it", okCore and not dry.rules and c.AUTOMATION_TYPISTS["rule-nudge"] == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no rules: not in the feature list", okCore and not keys.rules)
  -- what stays
  local okStep, step = pcall(c.stepAutoContinue, {}, { key = "k", projectKey = "p", status = "error" },
    { enabled = true, now = 100, minSeconds = 0, maxAttempts = 3, statusKnown = true })
  check("kept: auto-continue still fires on an error", okStep and type(step) == "table" and step.fire == true)
  check("kept: auto-continue in the tick", src:find('FX.typeWhenReady(ct, "auto-continue", function()', 1, true) ~= nil)
  check("kept: the loop and hung watchdogs still ledger", src:find('ledgerFor(it, { type = "loop", repeats = loopRepeats })', 1, true) ~= nil
        and src:find('ledgerFor(it, { type = "hung", minutes = hungMin })', 1, true) ~= nil)
  check("kept: uninstall --purge still clears an old cc-rules.json", slurp("uninstall.sh"):find(" cc-rules.json ", 1, true) ~= nil)
end

-- ---- Routines are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the L7 pins asserted
-- ~/.claude/cc-schedules.json routines fired on a cron (a spawn, a shift-report digest, a main-green
-- check) and ☰ → Routines edited and ran them. Gone: the routine tick, the board and its bridge
-- actions, schedules.* and core's cron/schedule layer. Kept: the main-green engine (Adam kept it) --
-- a check is still started by putting a { name, folder } record on FX._mainGreen.due, which
-- FX.stepMainGreen takes each tick -- and the scheduled-tasks lock check, a different thing.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no routines: no cc-schedules.json I/O", not src:find("SCHEDULES_FILE", 1, true) and not src:find("FX.readSchedules", 1, true)
        and not src:find("FX.writeSchedules", 1, true))
  check("no routines: nothing fires on a schedule", not src:find("schedulesOn", 1, true) and not src:find("core.dueSchedules", 1, true)
        and not src:find('"schedules.enabled"', 1, true) and not src:find("schedule_fire", 1, true))
  check("no routines: no ☰ → Routines or its board", not src:find("menuPick('routines')", 1, true)
        and not src:find('<div id="routines">', 1, true) and not src:find("#routines{", 1, true)
        and not src:find("function ccSchedules(", 1, true) and not src:find('a == "open-routines"', 1, true)
        and not src:find('a == "schedule-run-now"', 1, true))
  check("no routines: core keeps none of it", okCore and c.dueSchedules == nil and c.scheduleList == nil
        and c.schedulePush == nil and c.cronMatches == nil and c.cronBuild == nil and c.scheduleBoard == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no routines: not in the feature list", okCore and not keys.routines)
  -- what stays
  check("kept: the main-green engine and its intake", src:find("\nfunction FX.mainGreenFire(r, cfg, ident)", 1, true) ~= nil
        and src:find("\nfunction FX.stepMainGreen(list, cfg)", 1, true) ~= nil and src:find("local due = FX._mainGreen.due", 1, true) ~= nil
        and src:find("pcall(FX.stepMainGreen, list, cfg)", 1, true) ~= nil)
  check("kept: main-green in the feature list", keys.maingreen == true)
  check("kept: the scheduled-tasks lock check", okCore and type(c.SCHED_LOCK_SH) == "string" and keys.schedlock == true)
  -- 2026-11-19: the shared editor helpers (mkRBtn, gv, .r-btn) went later with the ✦ Agents editor, their
  -- last user; the Agent profiles block below pins that they're gone.
  check("kept: uninstall --purge still clears an old cc-schedules.json", slurp("uninstall.sh"):find(" cc-schedules.json ", 1, true) ~= nil)
end

-- ---- Prompt templates are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the L3 pins asserted saved
-- task templates (~/.claude/cc-templates.json, imported from ~/.claude/cc-prompts/) with {{vars}},
-- versions and an editor. Gone: Tpl ▾ by the message box, the New session dialog's Templates picker,
-- ☰ → Templates with its editor, every template-* bridge action and core's template layer. Kept: the
-- New session dialog's initial task, and Send by the message box.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no templates: no cc-templates.json or cc-prompts I/O", not src:find("TEMPLATE_FILE", 1, true)
        and not src:find("PROMPTS_DIR", 1, true) and not src:find("FX.readTemplates", 1, true) and not src:find("FX.listPromptFiles", 1, true))
  check("no templates: no Tpl ▾ menu by the message box", not src:find('id="b-tpl"', 1, true) and not src:find('id="tpl-menu"', 1, true)
        and not src:find("function toggleTemplates(", 1, true))
  check("no templates: no Templates picker in the New session dialog", not src:find('id="n-templates"', 1, true)
        and not src:find("function ccModalTemplates(", 1, true) and not src:find("enrichedTemplates", 1, true))
  check("no templates: no ☰ → Templates or its editor", not src:find("menuPick('templates')", 1, true)
        and not src:find('<div id="tpleditor">', 1, true) and not src:find("#tpleditor{", 1, true))
  check("no templates: the bridge has no template actions", not src:find('a == "template-', 1, true))
  check("no templates: core keeps none of it", okCore and c.renderTemplate == nil and c.templateList == nil
        and c.promptImport == nil and c.templatePushVersioned == nil and c.effectiveVars == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no templates: not in the feature list", okCore and not keys.templates)
  -- what stays
  check("kept: the New session dialog's initial task", src:find('<textarea id="n-task" class="s-area"></textarea>', 1, true) ~= nil)
  check("kept: Send by the message box", src:find('<button id="b-nudge" onclick="sendNudge()">Send</button>', 1, true) ~= nil)
  check("kept: uninstall --purge still clears old templates", slurp("uninstall.sh"):find(" cc-templates.json ", 1, true) ~= nil
        and slurp("uninstall.sh"):find(" cc-prompts ", 1, true) ~= nil)
end

-- ---- Policy bundles and autopilot are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the L2 and Phase 4c-C pins
-- asserted named policy bundles (policies.bundles / attachments, core.resolvePolicy, the per-session
-- ~/.claude/cc-policy/<key> file the gate read, the card's Policy dropdown, ☰ → Policy bundles) and
-- autopilot (cc-autopilot/<key>, the Autopilot button, a bundle's autopilot). Gone, and the gate never
-- reads a leftover file. Kept, and Adam answers them daily: always-ask commands (the built-ins plus
-- policies.alwaysAsk.patterns), the approval gate, its fleet autoAllow / autoDeny patterns and
-- approveRepeats.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, gate, lib = slurp("claude-dashboard.lua"), slurp("cc-approve.sh"), slurp("cc-lib.sh")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no policies: the gate reads no policy or autopilot file", not gate:find("POLICY_DIR", 1, true)
        and not gate:find("POLICY_FILE", 1, true) and not gate:find("AUTOPILOT_DIR", 1, true) and not gate:find("autopilot.enabled", 1, true))
  check("no policies: the hooks keep no policy or autopilot folder", not lib:find("CC_POLICY_DIR", 1, true)
        and not lib:find("CC_AUTOPILOT_DIR", 1, true) and not lib:find("cc_take_pending_policy", 1, true)
        and not slurp("cc-status.sh"):find("cc_take_pending_policy", 1, true))
  check("no policies: the panel resolves and writes no bundle", not src:find("POLICY_DIR", 1, true)
        and not src:find("core.resolvePolicy", 1, true) and not src:find("FX.writePendingPolicy", 1, true)
        and not src:find('a == "set-policy"', 1, true))
  check("no policies: no Policy dropdown, Autopilot button or ☰ → Policy bundles", not src:find('id="d-policy"', 1, true)
        and not src:find('id="b-auto"', 1, true) and not src:find("menuPick('policies')", 1, true)
        and not src:find('<div id="policyed">', 1, true) and not src:find('a == "open-policy-editor"', 1, true))
  check("no policies: no autopilot anywhere in the panel", not src:find('a == "autopilot"', 1, true)
        and not src:find("FX.autopilotActive", 1, true) and not src:find('id="s-ap-en"', 1, true))
  check("no policies: core keeps none of it", okCore and c.resolvePolicy == nil and c.policyBundles == nil
        and c.pendingPolicy == nil and c.DEFAULT_POLICY_BUNDLES == nil and c.policySetBundle == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no policies: not in the feature list", okCore and not keys.policies)
  -- what stays
  check("kept: always-ask in the gate, before the gate-flag exit", gate:find("cc_always_ask_match \"$SUMMARY\" \"$AA_EXTRAS\"", 1, true) ~= nil
        and gate:find("AA_EXTRAS=\"$(cc_config_array '.policies.alwaysAsk.patterns')\"", 1, true) ~= nil)
  check("kept: the fleet autoDeny / autoAllow patterns and approveRepeats", gate:find("match_patterns autoDeny deny autoDeny", 1, true) ~= nil
        and gate:find("match_patterns autoAllow allow autoAllow", 1, true) ~= nil and gate:find(".policies.approveRepeats", 1, true) ~= nil)
  check("kept: the built-in always-ask list Settings shows", okCore and type(c.ALWAYS_ASK_BUILTINS) == "table" and #c.ALWAYS_ASK_BUILTINS >= 12)
  check("kept: the merge gates' glob match", okCore and type(c.globEq) == "function" and c.globEq("*api*", "/x/api/y"))
  check("kept: Settings' always-ask extras", src:find('id="s-aa-extra"', 1, true) ~= nil)
  check("kept: uninstall --purge still clears old policy and autopilot files", slurp("uninstall.sh"):find(" cc-autopilot ", 1, true) ~= nil
        and slurp("uninstall.sh"):find(" cc-policy cc-policy-override ", 1, true) ~= nil)
end

-- ---- Agent profiles are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the L1 pins asserted saved
-- agent profiles (~/.claude/cc-agents.json) with an MCP server registry (~/.claude/cc-mcp.json), spawn
-- from a saved agent, Save as agent, the ✦ Agents editor and the New session dialog's agent chips and
-- skills card. Gone. Kept: the New session dialog spawns a session in the folder you pick, the 🔍 Audit
-- chip (its own launch files), and ☰ → MCPs & Skills -- its "N runs · x% ok" is How often each skill
-- works, which isn't being removed, so the viewer stays until Adam decides.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no agents: no cc-agents.json or cc-mcp.json I/O", not src:find("AGENT_FILE", 1, true) and not src:find("MCP_FILE", 1, true)
        and not src:find("FX.readAgents", 1, true) and not src:find("FX.readMcp", 1, true) and not src:find("FX.writeMcpConfig", 1, true))
  check("no agents: the bridge has no agent or MCP-registry actions", not src:find('a == "agent-save"', 1, true)
        and not src:find('a == "open-agents-editor"', 1, true) and not src:find('a == "mcp-save"', 1, true)
        and not src:find('a == "mcp-ed-save"', 1, true))
  check("no agents: a spawn resolves no saved agent", not src:find("core.resolveAgent", 1, true) and not src:find("payload.agent", 1, true))
  check("no agents: no ☰ → Agents or its editor", not src:find("menuPick('agents')", 1, true)
        and not src:find('<div id="agented">', 1, true) and not src:find("#agented{", 1, true))
  check("no agents: the New session dialog has no agent chips, Save as agent or skills card",
        not src:find('id="n-agents"', 1, true) and not src:find("function saveAgent()", 1, true)
        and not src:find('id="n-skills"', 1, true) and not src:find("function agentSpawn(", 1, true))
  check("no agents: core keeps none of it", okCore and c.agentList == nil and c.resolveAgent == nil and c.mcpList == nil
        and c.validateAgent == nil and c.profilesForFolder == nil and c.mcpConfig == nil)
  check("no agents: the editor helpers went with their last user", not src:find("function mkRBtn(", 1, true)
        and not src:find("function gv(id){", 1, true) and not src:find(".r-btn{", 1, true) and not src:find("#r-foot{", 1, true))
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no agents: not in the feature list", okCore and not keys.agents)
  -- what stays
  check("kept: the New session dialog spawns in the picked folder", src:find("function submitNew()", 1, true) ~= nil
        and src:find("FX.spawnSession(editor, dir, task,", 1, true) ~= nil)
  check("kept: the 🔍 Audit chip", src:find("function auditSpawn(){", 1, true) ~= nil and src:find("core.auditLaunchOpts(plan", 1, true) ~= nil)
  check("kept: ☰ → MCPs & Skills and its skill runs", src:find("menuPick('mcpskills')", 1, true) ~= nil
        and src:find("runs = FX.skillRunsPayload()", 1, true) ~= nil and keys.mcp == true and keys.skillruns == true)
  check("kept: the launch flags the audit and restart use", okCore and type(c.spawnExtraFlags) == "function"
        and type(c.personaPrompt) == "function")
  check("kept: uninstall --purge still clears old agent files", slurp("uninstall.sh"):find(" cc-agents.json ", 1, true) ~= nil
        and slurp("uninstall.sh"):find(" cc-mcp.json ", 1, true) ~= nil and slurp("uninstall.sh"):find(" cc-mcp-configs ", 1, true) ~= nil)
end

-- ---- Provider choice is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: ⚙ Settings → Spawn's
-- Providers editor and Default provider, and the New session dialog's Provider choice (with a preset's
-- and a folder's remembered provider), are gone, and so is the "providers" entry in the features list.
-- Kept: a `providers` list kept by hand in cc-config.json still feeds what reads it -- the SSH status
-- bridge's hosts, respawn and restart rebuilding a gateway session, the Model dropdown, a provider's
-- contextLimit and the spawn.provider default -- and a Settings Save no longer drops either of them.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no providers: no Providers editor or Default provider in Settings", not src:find('id="s-providers"', 1, true)
        and not src:find('id="s-spawn-provider"', 1, true) and not src:find("function renderProviders(", 1, true)
        and not src:find("function addProvider(", 1, true) and not src:find(".prov-head", 1, true))
  check("no providers: a Settings Save writes neither providers nor spawn.provider",
        not src:find("providers: nonBlankProviders()", 1, true) and not src:find('provider: txt("s-spawn-provider")', 1, true))
  check("no providers: the New session dialog has no Provider choice", not src:find('id="n-provider"', 1, true)
        and not src:find("function fillProviderSelect(", 1, true))
  check("no providers: the dialog's spawn carries no provider", not src:find("payload.provider", 1, true))
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no providers: not in the feature list", okCore and not keys.providers)
  -- what stays
  check("kept: the spawn.provider default and a provider's launch env", okCore and type(c.spawnProviderKey) == "function"
        and type(c.providerEnv) == "function" and type(c.providerById) == "function"
        and src:find("core.providerById(cfg, core.spawnProviderKey(cfg, providerId))", 1, true) ~= nil)
  -- 2026-11-19, REQUIREMENT CHANGE: restart in place was removed in the same prune (its half of this
  -- pin read rs.providerId), so only respawn's rebuild of a gateway session is pinned now.
  local gw = { providers = { { id = "gw", kind = "gateway", model = "m1", baseUrl = "https://gw.example" } } }
  local rsg = okCore and c.respawnSpec({ cwd = "/r", editor = "kitty", model = "m1", base_url = "https://gw.example" }, gw) or {}
  check("kept: respawn rebuilds a gateway session from the hand-kept providers list",
        rsg.canRespawn == true and rsg.providerId == "gw"
        and src:find("local profile = core.providerById(cfg, core.spawnProviderKey(cfg, providerId))", 1, true) ~= nil)
  check("kept: the SSH status bridge reads its hosts from providers", okCore and type(c.sshHosts) == "function"
        and #c.sshHosts({ bridge = { enabled = true }, providers = { { id = "r", ssh = { host = "h", user = "u" } } } }) == 1
        and src:find('id="s-br-en"', 1, true) ~= nil)
  check("kept: the Model dropdown lists the hand-kept providers' models", src:find('local provs = core.config(cfg, "providers", nil)', 1, true) ~= nil
        and src:find("(PANEL_PROVIDERS||[]).forEach", 1, true) ~= nil)
  local merged = okCore and c.overlayConfig({ spawn = { provider = "gw" }, providers = { { id = "gw" } } },
                                            { spawn = { editor = "kitty" } }) or {}
  check("kept: a Settings Save keeps a hand-kept spawn.provider and providers list",
        merged.spawn ~= nil and merged.spawn.provider == "gw" and merged.spawn.editor == "kitty"
        and type(merged.providers) == "table" and merged.providers[1] ~= nil and merged.providers[1].id == "gw")
end

-- ---- A/B compare is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the DR7 pins asserted
-- ⚖ A/B fork-to-compare -- the tile menu's entry, the modal, a cohort of variants each in its own
-- worktree under .cc-ab/ (cc-ab.json), the side-by-side compare, Keep this and the LLM judge. Gone,
-- with its stacking exception for .cc-ab/ folders. Kept: the run score it read, the per-spawn model
-- override respawn relaunches with, and the per-window cold-start ladder.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no ab: no cohort registry or effects", not src:find("cc-ab.json", 1, true) and not src:find("function FX.abLaunch(", 1, true)
        and not src:find("function FX.abKeep(", 1, true) and not src:find("function FX.abJudge(", 1, true)
        and not src:find("function FX.abData(", 1, true))
  check("no ab: the bridge has no A/B actions", not src:find('a == "open-ab"', 1, true) and not src:find('a == "ab-launch"', 1, true)
        and not src:find('a == "ab-keep"', 1, true) and not src:find('a == "ab-judge"', 1, true))
  check("no ab: no tile-menu entry, modal or panel code", not src:find("A/B fork-to-compare", 1, true)
        and not src:find('id="abmodal"', 1, true) and not src:find("#abmodal", 1, true) and not src:find("function openAb(", 1, true)
        and not src:find("window.ccAb", 1, true))
  check("no ab: core keeps none of it", okCore and c.abCohortPlan == nil and c.abCompare == nil and c.abJudgePrompt == nil
        and c.abSlug == nil and c.gitWorktreeAddCmd == nil and c.gitBranchDeleteCmd == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no ab: not in the feature list", okCore and not keys.ab)
  -- what stays
  check("kept: the run score", okCore and type(c.runScore) == "function" and type(c.scoreOpts) == "function")
  check("kept: respawn's model override", src:find("function FX.spawnSession(editor, project, task, permissionMode, providerId, agentOpts, isNew, modelOverride)", 1, true) ~= nil
        and src:find("if (not env) and type(modelOverride) == \"string\" and modelOverride ~= \"\" then", 1, true) ~= nil)
  check("kept: the per-window cold-start ladder", okCore and type(c.spawnLadderKey) == "function")
  check("kept: uninstall --purge still clears an old cc-ab.json", slurp("uninstall.sh"):find('STATE="cc-ab.json ', 1, true) ~= nil)
end

-- ---- Model auto-routing is gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: the DR6 pins asserted
-- per-session model auto-routing -- the detail panel's Auto-model checkbox (set-automodel, the
-- cc-automodel/<key> opt-in), core.suggestModel's difficulty tiers and the /model preface
-- FX.pasteIntoWindow typed before a fed task. Its only feeder, the task queue, went earlier today.
-- Kept: the Model dropdown's live /model switch, core.isAnthropicSession (Remote Control's
-- eligibility reads it) and dispatchSerialized's extra-stagger slot.
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local lib = slurp("cc-lib.sh")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no automodel: no opt-in files or bridge action", not src:find("cc-automodel", 1, true)
        and not src:find("function FX.setAutoModel(", 1, true) and not src:find('a == "set-automodel"', 1, true)
        and not lib:find("CC_AUTOMODEL_DIR", 1, true))
  check("no automodel: no Auto-model checkbox or its tile fields", not src:find('id="d-automodel"', 1, true)
        and not src:find("function syncAutoModel(", 1, true) and not src:find("it.auto_model", 1, true))
  check("no automodel: pasteIntoWindow types no /model preface", not src:find("payload.preface", 1, true))
  check("no automodel: core keeps no difficulty tiers", okCore and c.suggestModel == nil and c.AUTOMODEL_DEFAULTS == nil)
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no automodel: not in the feature list", okCore and not keys.automodel)
  -- what stays
  check("kept: the Model dropdown's live /model switch", okCore and type(c.modelCommand) == "function"
        and src:find('id="d-model"', 1, true) ~= nil)
  check("kept: Remote Control's native-Anthropic check", okCore and type(c.isAnthropicSession) == "function")
  check("kept: dispatchSerialized's extra-stagger slot", src:find("function dispatchSerialized(item, action, fn, extraStagger)", 1, true) ~= nil)
  check("kept: uninstall --purge still clears an old cc-automodel", slurp("uninstall.sh"):find(" cc-automodel ", 1, true) ~= nil)
end

-- ---- Playbooks in My List are gone (2026-11-19) ----
-- Adam, 2026-11-19: "prune features I have no use for". REQUIREMENT CHANGE: 📘 Add a playbook…
-- picked a markdown checklist through a native chooser and imported its lines into a project's My List
-- tab like TODO.md's (state.playbooks in cc-worklist.json, a per-tick watch, Remove playbook). Gone.
-- Kept, and Adam's global CLAUDE.md relies on them: the TODO.md import and auto-sync, and ▶ Run
-- selected with cc-run.sh. A Run selected item from a playbook line can't arise any more; a leftover
-- one runs like Adam's own item (its session reports done).
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src = slurp("claude-dashboard.lua")
  local okCore, c = pcall(dofile, ROOT .. "cc-core.lua")
  check("no playbooks: no Add a playbook button or its panel code", not src:find('id="wl-pbadd"', 1, true)
        and not src:find("function playbookAdd(", 1, true) and not src:find("window.ccPlaybookResult", 1, true)
        and not src:find('id="wl-pbrow"', 1, true))
  check("no playbooks: no bridge actions, chooser, import or watch", not src:find('a == "worklist-playbook-add"', 1, true)
        and not src:find("function FX.choosePlaybookFile(", 1, true) and not src:find("function FX.playbookImport(", 1, true)
        and not src:find("FX.playbookSyncTick", 1, true) and not src:find("FX.playbookList(", 1, true))
  check("no playbooks: core keeps no playbook sources", okCore and c.worklistPlaybookAdd == nil and c.worklistPlaybooks == nil
        and c.worklistImportPlaybook == nil and c.worklistPlaybookRefusal == nil)
  check("no playbooks: a store's leftover playbooks list is dropped on read",
        okCore and c.worklistNormalize({ playbooks = { shop = { { id = "a", path = "/x/a.md" } } } }).playbooks == nil)
  check("no playbooks: a leftover playbook item runs like Adam's own", okCore
        and c.runItemKind({ id = "p1", text = "x", src = "playbook", srcFile = "/n/r.md" }) == "report")
  local keys = {}
  for _, f in ipairs(okCore and c.FEATURES or {}) do keys[f.key] = true end
  check("no playbooks: not in the feature list", okCore and not keys.playbooks)
  -- what stays
  check("kept: the TODO.md import and its auto-sync", src:find("FX.todoAutoSyncTick(list)", 1, true) ~= nil
        and okCore and type(c.worklistImportTodoRoots) == "function" and type(c.parseTodoFile) == "function")
  check("kept: Run selected, its tick after the TODO.md sync", src:find('a == "worklist-run"', 1, true) ~= nil
        and (src:find("FX.todoAutoSyncTick(list)", 1, true) or math.huge) < (src:find("pcall(FX.runTick, list)", 1, true) or 0)
        and keys.runner == true)
  check("kept: Run selected finds the tab's folder from Shepherd's records", src:find("function FX.tabTodoRoots(scope, st)", 1, true) ~= nil
        and src:find("root = FX.tabTodoRoots(key, st)[1]", 1, true) ~= nil)
  check("kept: cc-run.sh ships", slurp("SHIPPED"):find("cc-run.sh", 1, true) ~= nil)
end

-- ---- The main-green check runs after each merge (2026-11-19) ----
-- Adam: "Run it after each merge" (routines, its only trigger, were removed the same day). The merge
-- loop hands every merged request and its post-merge gate to FX.mainGreenAfterMerge, guarded.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local post = src:find("gate = FX.mergeGatePost(r, cfg)", 1, true)
  local call = src:find("pcall(FX.mainGreenAfterMerge, r, gate, cfg)", 1, true)
  check("main green after merge: the merge loop hands a merged request and its post-merge gate over",
        post ~= nil and call ~= nil and call > post and call - post < 400)
  check("main green after merge: FX.mainGreenAfterMerge asks core and honours merge.mainGreenAfterMerge",
        src:find("core.mainGreenAfterMerge(r, post,", 1, true) ~= nil
        and src:find('"merge.mainGreenAfterMerge", true', 1, true) ~= nil)
end

-- ---- native prompts from the card (2026-11-19) ----
-- Adam's call (2026-11-19): Claude Code's own permission prompt -- and a plan's ExitPlanMode -- answered
-- on the card through cc-native.sh, switched off by default. The answer is a file bound to the nonce
-- READ FROM DISK, written only after core.nativeAnswerAllowed (the one place Adam's hard rules go).
do
  local function slurp(name)
    local f = io.open(ROOT .. name, "r")
    local s = f and f:read("*a") or ""
    if f then f:close() end
    return s
  end
  local src, hook = slurp("claude-dashboard.lua"), slurp("cc-native.sh")
  local fn = src:match("function FX%.answerNative%(it, verdict, opts%)(.-)\nend\n") or ""
  local disk, allowed, write = fn:find("FX.nativeNonceOnDisk(key)", 1, true), fn:find("core.nativeAnswerAllowed(", 1, true),
    fn:find("FX.writeFileAtomic(FX.NATIVE_DIR", 1, true)
  check("native: FX.answerNative reads the nonce from disk, asks core.nativeAnswerAllowed, THEN writes",
        disk ~= nil and allowed ~= nil and write ~= nil and disk < allowed and allowed < write)
  check("native: ...asking with the nonce it read from disk", fn:find("nonce = nonce", 1, true) ~= nil)
  check("native: ...the answer file is per nonce (<key>.<nonce>.answer)",
        fn:find('FX.NATIVE_DIR .. "/" .. key .. "." .. nonce .. ".answer"', 1, true) ~= nil)
  check("native: ...it toasts through FX.alert that the tab's dialog stays up", fn:find("FX.alert(", 1, true) ~= nil
        and fn:find("the tab's own dialog stays on screen: ignore it", 1, true) ~= nil and fn:find("hs.alert", 1, true) == nil)
  check("native: ...and ledgers native_answer", fn:find('type = "native_answer"', 1, true) ~= nil)
  local asks, nat, needs = src:find("FX.annotateAsks(list, bannerOn)", 1, true), src:find("FX.annotateNative(list)", 1, true),
    src:find("  FX.annotateNeedsYou(list)", 1, true)
  check("native: the tick stamps held prompts after the asks and before the needs-you verdict",
        asks ~= nil and nat ~= nil and needs ~= nil and asks < nat and nat < needs)
  check("native: the hook's dir and the panel's agree", src:find('FX.NATIVE_DIR = os.getenv("CC_NATIVE_DIR") or ((os.getenv("HOME") or "") .. "/.claude/cc-native")', 1, true) ~= nil
        and slurp("cc-lib.sh"):find('CC_NATIVE_DIR="${CC_NATIVE_DIR:-${HOME}/.claude/cc-native}"', 1, true) ~= nil)
  -- the panel
  check("native: the detail panel has its box, after the question's", src:find('<div id="d-ask"></div>\n      <div id="d-native"></div>', 1, true) ~= nil)
  check("native: renderDetail draws it", src:find("      renderNative(it);", 1, true) ~= nil)
  check("native: a held prompt's Approve is greyed with core's why (a plan needs its mode)",
        src:find("natHeld && st !== \"error\" && !it.nativeView.allow.ok", 1, true) ~= nil)
  check("native: ...and the shared-window lock lets a held prompt's Approve / Deny through",
        src:find("(shared && !gateWait && !natHeld)", 1, true) ~= nil)
  check("native: the reason beside Deny goes with a held prompt's Deny too",
        src:find("var noteOn = (gateWait || natHeld) && !remote;", 1, true) ~= nil)
  check("native: the card's line says it is answered here", src:find("meta = it.nativeView.line;", 1, true) ~= nil)
  -- Settings > Approvals: off by default, and the hook and the form agree on it
  check("native default: the hook stays out of the way unless switched on",
        hook:find([[[ "$(cc_config '.native.enabled' 'false')" = "true" ] || exit 0]], 1, true) ~= nil)
  check("native default: ...the Settings checkbox sits next to Answer questions in Shepherd",
        (src:find('id="s-ask-en"', 1, true) or math.huge) < (src:find('id="s-native-en"', 1, true) or 0))
  check("native default: ...shows the same default, so a Save can't flip it",
        src:find('ck("s-native-en",  cv(cfg,"native.enabled",false))', 1, true) ~= nil
        and src:find('native: { enabled: ck("s-native-en") }', 1, true) ~= nil)
  local okd, defaults = pcall(core.json.decode, slurp("defaults/cc-config.json"))
  check("native default: a fresh install ships it switched off", okd and type(defaults) == "table"
        and type(defaults.native) == "table" and defaults.native.enabled == false)
  check("native: uninstall --purge knows cc-native", slurp("uninstall.sh"):find(" cc-native ", 1, true) ~= nil)
end

-- ---- An error card says whose side failed (2026-11-30) ----
-- 2026-11-30: a DNS outage read "[runtime error] Can't reach the ..." on the card and Adam couldn't
-- tell his network from a Claude outage. core.errorSource decides the side; these pin the wiring.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("error source: the frozen-on-error override carries the transcript's source",
    src:find("it.error_source = err.source", 1, true) ~= nil)
  check("error source: every tile's view is stamped where needs-you is decided",
    src:find("it.errorView = core.errorView(it)", 1, true) ~= nil)
  check("error source: the card's meta leads with the side's line when there is one",
    src:find("var ev = it.errorView;", 1, true) ~= nil
    and src:find('meta = (ev && ev.line ? ev.line + " · "', 1, true) ~= nil)
  check("error source: the detail pane has a hint row under the Error line",
    src:find('<div id="d-activity"></div>\n      <div id="d-error-hint"></div>', 1, true) ~= nil)
  check("error source: the hint is set as text (never innerHTML) from the view",
    src:find('eh.textContent = it.errorView.hint', 1, true) ~= nil)
  check("error source: the hint row is hidden by default", src:find("#d-error-hint { display:none;", 1, true) ~= nil)
end

-- ---- ⌘C copies the panel's selected text (2026-11-30) ----
-- 2026-11-30, Adam couldn't select and copy a command out of a Wants box: html,body were
-- -webkit-user-select:none, and with no Edit menu WKWebView never gets a native copy -- the reason ⌘V
-- already goes through M.pasteTap. ⌘C takes the same road; the selection itself is
-- tests/detail-copy.browser.test.js.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  check("copy: the detail pane's text is selectable", src:find("#detail { -webkit-user-select:text;", 1, true) ~= nil)
  check("copy: its buttons and tab strip stay unselectable",
    src:find("#detail button, #detail #d-tabs, #detail #d-tab-menu { -webkit-user-select:none;", 1, true) ~= nil)
  check("copy: the paste tap also catches ⌘C while the panel is focused",
    src:find('e:getKeyCode() == hs.keycodes.map["c"]', 1, true) ~= nil
    and src:find("pcall(FX.copyPanelSelection)", 1, true) ~= nil)
  local fn = src:match("function FX%.copyPanelSelection%(%).-\nend")
  check("copy: FX.copyPanelSelection exists", fn ~= nil)
  fn = fn or ""
  check("copy: it asks the page for its selection, asynchronously",
    fn:find('wv:evaluateJavaScript("ccSelectedText()", function(', 1, true) ~= nil)
  check("copy: a non-empty selection goes to the pasteboard", fn:find("hs.pasteboard.setContents(txt)", 1, true) ~= nil
    and fn:find('txt == ""', 1, true) ~= nil)
  check("copy: the confirmation is a panel toast, never hs.alert", fn:find("FX.alert(", 1, true) ~= nil
    and fn:find("hs.alert", 1, true) == nil)
end

-- ---- The Speed tab's wiring (2026-12-14, US-232) ----
-- Adam: "a feature for tracking efficiencies in a new tab next to compare". The numbers come from
-- cc-speed.sh in a background task (it reads weeks of ledger: never synchronous on the tick); the
-- renderer is tests/speed-tab.test.js, the rules core.speed* in tests/core.test.lua.
do
  local f = io.open(ROOT .. "claude-dashboard.lua", "r")
  local src = f and f:read("*a") or ""
  if f then f:close() end
  local run_ = src:match("function FX%.speedRun%(kind, date%).-\nend")
  check("speed: cc-speed.sh runs as a background task, never hs.execute",
    run_ ~= nil and run_:find("FX.taskToFiles(", 1, true) ~= nil and run_:find("hs.execute", 1, true) == nil)
  check("speed: ...the task is retained on FX._speed until it settles", run_ ~= nil and run_:find("S.runs[kind] = run", 1, true) ~= nil)
  local step = src:match("function FX%.stepSpeed%(%).-\nend")
  check("speed: the tick only checks the clock (core.speedDue) and ends a run that hangs",
    step ~= nil and step:find("core.speedDue(S.at, now)", 1, true) ~= nil and step:find(":terminate()", 1, true) ~= nil)
  check("speed: the tick runs that step under pcall", src:find("pcall(FX.stepSpeed)", 1, true) ~= nil)
  -- 2026-12-14: the first deploy started cc-speed.sh on Shepherd's very first tick -- work for anyone
  -- who never opens the tab, and an extra task three stubbed suites counted. Like Compare: not until
  -- the tab is first opened.
  check("speed: nothing runs on the tick until the tab has been opened once",
    step ~= nil and step:find("if S.at and not S.runs.weeks and core.speedDue(S.at, now)", 1, true) ~= nil)
  check("speed: opening the tab reads again when the numbers are 15 minutes old",
    src:find('if a == "speed-load" then', 1, true) ~= nil and src:find("core.speedDue(FX._speed.at, FX.now(), true)", 1, true) ~= nil)
  check("speed: a marker's date is checked before it reaches the script",
    src:find('if a == "speed-split" then', 1, true) ~= nil and src:find('date:match("^%d%d%d%d%-%d%d%-%d%d$")', 1, true) ~= nil)
  check("speed: the tab's panel and its activation are there",
    src:find('<div class="d-panel" data-tab="speed">', 1, true) ~= nil and src:find('send("speed-load", "");', 1, true) ~= nil)
  check("speed: the markers come from the changelog shipped to the Hammerspoon folder",
    src:find('hs.configdir .. "/CHANGELOG.md"', 1, true) ~= nil)
  local shipped = io.open(ROOT .. "SHIPPED", "r")
  local list = shipped and shipped:read("*a") or ""
  if shipped then shipped:close() end
  check("speed: ...and SHIPPED ships it there", list:find("\nCHANGELOG.md%s+hs\n") ~= nil)
end

print(string.format("-- ui.test.lua: %d run, %d failed --", run, failed))
os.exit(failed == 0 and 0 or 1)
