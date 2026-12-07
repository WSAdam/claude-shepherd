# Providers and integrations

[← README](../README.md) · [Configuration](configuration.md) · [Controls](controls.md)

Other models and backends, the find-only audit, the MCP and skills inventory, Claude Code's Remote
Control, and sessions on other machines.

## Providers and models

Shepherd supervises **Claude Code** sessions, and Claude Code can talk to other backends, so a
"provider profile" is a **named bundle of environment variables plus a model id** injected into the
`claude` launch. The Settings editor for profiles and the New session dialog's **Provider** choice
were removed on 2026-11-19; a `providers` list you keep by hand in `cc-config.json` still works:

- `spawn.provider` names the profile every new session launches with (the dialog, ⌘⌥S and a preset
  alike). Leave it unset for bare `claude`.
- The detail panel's **Model** dropdown (`/model`) lists the profiles' models and switches a running
  session's model live. The tile and detail panel show a **model** badge for what's actually running.
- Respawn and restart in place match a session's model (and base URL) back to its profile, so a
  gateway session comes back on its gateway.
- A profile's `contextLimit` sets the context bar's window, and its `ssh` block is where the
  [SSH status bridge](#ssh-status-bridge) finds its hosts.

Two kinds:

- **Claude** (`kind: "anthropic"`) sets `ANTHROPIC_MODEL` (for example a Claude Opus, Sonnet or Haiku
  model id) against the normal endpoint.
- **Gateway** (`kind: "gateway"`) also sets `ANTHROPIC_BASE_URL`, so Claude Code talks to an
  **Anthropic-Messages-compatible endpoint**: a [LiteLLM](https://docs.litellm.ai/) proxy (which
  translates to Gemini, OpenAI and others), or a local or remote server (Ollama, vLLM, LM Studio,
  optionally behind LiteLLM). Set `baseUrl`, the `model` id your gateway expects, and optionally
  `smallFastModel` / `headers`.

**No API keys are stored.** A profile names an **environment variable** in `authTokenEnv` (for
example `MY_LITELLM_KEY`). The spawned **login shell** expands `$MY_LITELLM_KEY` at launch, so the
key lives in your shell (`~/.zshrc` or a secrets manager), never in `cc-config.json` and never in
Shepherd's process.

```json
{
  "spawn": { "provider": "claude-opus" },
  "providers": [
    { "id": "claude-opus", "label": "Claude Opus", "kind": "anthropic", "model": "claude-opus-4-8" },
    { "id": "gemini", "label": "Gemini (LiteLLM)", "kind": "gateway",
      "baseUrl": "http://localhost:4000", "model": "gemini-2.5-pro", "authTokenEnv": "MY_LITELLM_KEY" }
  ]
}
```

**Limits.** Every Shepherd control keeps working because the **harness is still Claude Code**; only
the backend model changes. A non-Claude backend may ignore Claude-specific behaviour (effort,
thinking), but slash commands, hooks and approvals are Claude Code client features and still
work. A session's **base URL is fixed at launch**: switching the *model* within a provider is live
through `/model`, but switching the *provider* means a **new session**. Running a *different agent
CLI* (aider, gemini-cli) is out of scope: those have no hook system, so tiles and approvals couldn't
work. A per-provider `contextLimit` sets the context bar's window
([Usage and cost](usage-and-cost.md#context-fullness-bar)).

## Find-only audit

The **🔍 Audit (find-only)** chip in the New session dialog is a built-in preset: it spawns an
auditor in the folder you picked that can **look** and **write down what it finds**, and nothing
else. It reads the code (Read, Grep, Glob) and drives the running app in a headless Playwright
browser (isolated profile, 1280×800 viewport). The only file it can write is its findings file,
`~/.cc-audit/<project>/AUDIT-FINDINGS.md`, outside the repo, so the audited checkout never
changes. An initial task, if you type one, becomes its focus; with none, it audits the whole
project.

It launches with `--permission-mode dontAsk` and
`--allowedTools=Read Grep Glob mcp__playwright__* Edit(//<findings file>)`: anything not allowed is
refused rather than asked. Claude Code applies `Edit(path)` rules to every file-writing tool, so
that one rule is the auditor's one writable path (a `Write(path)` rule is ignored). Its launch files
live in `~/.claude/cc-audit/<project>/` (`settings.json`, `mcp.json`, and `playwright/` for the
files Playwright names itself), where the auditor can't rewrite them. Claude Code protects every
`.claude` folder under `dontAsk`, which is also why the findings file lives in `~/.cc-audit/`
instead.

A PreToolUse hook that answers "allow" overrides `dontAsk`: Shepherd's gate, an
auto-allow pattern or your **Approve** on the card can do that. A deny rule wins over any hook, so
`--settings` carries the rules that must hold whatever the gate says:

- **deny** `Bash`, `NotebookEdit`, Playwright's `browser_run_code_unsafe` (it runs arbitrary code
  in the MCP server), and `Edit(//<folder>/**)` for the audited folder and its repo root;
- **a PreToolUse hook** that denies any Playwright call naming a `filename`. Claude Code hands MCP
  servers its working folder as their root, so a snapshot or screenshot saved by name would land in
  the repo. Without a name, the result comes back to the auditor and Playwright's own files go to
  `playwright/`.

Outside the repo, a write the gate or you approve can still go through; inside it, nothing can.
MCP servers are strict (`--strict-mcp-config`): only Playwright, none of yours.

**Findings format**: one line per finding, numbered in the order found, and a section for what
works:

```markdown
# Audit findings — /Users/you/Code/shop
- [ ] [HIGH] AUD-001 Checkout button does nothing on /cart (app.js:40): click it, nothing is posted
- [ ] [LOW] AUD-002 Footer "Terms" link 404s
## Already works
- Login with a valid account
```

Severities are `CRITICAL`, `HIGH`, `MEDIUM` and `LOW`. The findings file imports into the project's
**My List** tab with its `TODO.md` ([My List](fleet.md#my-list)): each finding becomes a verify-me
item with a **🔍 severity** chip (the id in its tooltip), and re-syncs when the file changes. A
finding is never marked done from an `[x]` in the file: an auditor fixes nothing, and the
checkbox stays yours (a [checklist run](fleet.md#my-list) you start on a finding is the one thing
that can check it, as **✓ by run**). Lines under **Already works**, and checkboxes that aren't `[SEV] AUD-NNN`
findings, are left out. `uninstall.sh --purge` removes the launch files (`~/.claude/cc-audit/`) and
leaves your findings in `~/.cc-audit/`.

## MCPs and Skills

**🔌 MCPs & Skills** (☰ menu) is a read-only catalogue of what's installed for Claude Code:

- **MCP servers**, read from `~/.claude.json` (the user-scope `mcpServers` plus every project's,
  de-duplicated; a server defined in both shows `user+project`). Each row shows scope, transport and
  the command or URL; **environment values are never shown**. **Re-check** runs `claude mcp list`
  through your login shell (on demand only, never on a timer) to add the claude.ai connectors and live
  **connected / failed / needs-auth** health, cached for the next open.
- **Skills**: your `~/.claude/skills` (SKILL.md) and `~/.claude/commands` (`/slash` files), plus a
  pinned list of Claude Code's built-in skills, each with its `/command` and description.
- **CLI tools**: the external programs Shepherd shells out to, each marked **installed** or
  **missing** with its resolved path: `jq` (the one required dependency), `ripgrep` and `fd` (search
  and folder-scan accelerators; when missing, the row names the fallback, `grep` or `find`), `rsync`
  (the SSH status bridge), and `ffmpeg` + `whisper-cli` (the Stream Deck voice key).

It is read-only: Shepherd never edits your MCP config, skills or tools.

### How often each skill works

Under each skill that has run, the viewer shows **N runs · x% ok**. A run is one Skill tool call or
one `/skill` typed as a prompt (built-in commands like `/compact` or `/model` are not runs). They are
read from the transcripts of the sessions on the panel, their subagents included, by the same
background pass as [Where the time went](usage-and-cost.md#where-the-time-went): never on the refresh
tick, and nothing at all while `timeLost.enabled` is off.

For each run Shepherd keeps:

- **the goal**: the prompt that started the turn (for a `/skill`, what you typed after it);
- **the span**: from the call to the last record Claude Code stamped with that skill;
- **the outcome**: [how the turn ended](fleet.md#statuses), counting only what it did from
  the call on. A run still going has no outcome yet.

**done** and **made progress** count as ok; **blocked**, **did nothing** and an interrupted turn
count as not ok. **needs follow-up**, **only planned** and a run still going aren't counted either
way, so the rate is over the runs that were judged. A skill a subagent calls itself is a run, labelled
when the subagent answers; a subagent's work under its parent's skill belongs to the parent's run.

Click the chip to list a skill's newest 30 runs: when each ran, what it did, how long it took and in
which session. **ok** and **not ok** label a run yourself (click your label again to clear it). Your
label always wins over the derived one. Labels are kept in `~/.claude/cc-skill-labels.json`: your data,
which no session clean-up touches and `uninstall.sh` removes only with `--purge`. Skills that ran but
have no card here (a plugin's) are listed under **Skills · other runs**.

## Remote Control (claude.ai and mobile)

Claude Code's own **Remote Control** lets you drive a *local* session from claude.ai or the Claude
app. Shepherd can turn it on for you (⚙ Settings → Spawn → **Claude Code Remote Control**; on by
default). This is separate from Kitty's `kitty @` remote control, which is how Shepherd itself types
into Kitty windows.

- **On spawn** (`remoteControl.onSpawn`): sessions Shepherd spawns launch with `--remote-control`.
  Only **local, native-Anthropic** sessions: Remote Control needs a claude.ai login and rejects
  gateway and SSH providers, so the flag is skipped for those.
- **On startup** (`remoteControl.sweepOnStartup`): when Shepherd starts, it types `/rc` into
  already-running idle or finished local **terminal** sessions (Kitty / Terminal), so Remote Control
  is re-armed after a restart. It skips sessions mid-turn or waiting on you, and never types `/rc`
  into a VS Code or Cursor tab (its slash menu once turned `/rc` into another command).
- **Every card shows whether its session is in** (2026-10-22). Claude Code's own session file
  (`~/.claude/sessions/<pid>.json`) carries a `bridgeSessionId` while a session is connected; a card
  whose session has none shows **⊘ no Remote Control**. A **VS Code or Cursor tab** that stays out for
  90 seconds, while idle or finished and **alone in its window**, gets `/remote-control` typed once
  (extension 2.1.257 or newer, which lists that command). Never twice: a second `/remote-control`
  disconnects. A tab in a window shared with other sessions keeps the chip, since Shepherd won't type
  into a shared window; type `/remote-control` there yourself. The same `sweepOnStartup` switch turns
  this off, and `remoteControl.dryRun` records it without typing.
- **Sessions you start yourself** aren't Shepherd-spawned. Claude Code's `remoteControlAtStartup`
  setting (in `~/.claude/settings.json`, or `/config` → **Enable Remote Control for all sessions**)
  connects them as they start; the installer's
  [default Claude Code settings](install.md#what-the-install-sets-up) turn it on where you haven't set
  it. Tabs VS Code restores together can still come back out (three did on 2026-10-16), which is what
  the chip and the `/remote-control` fix above are for.

> **Security: this is on by default.** A session with Remote Control can be driven from your
> claude.ai account, so anyone with access to that account (or the Claude mobile app) can type into
> a **local** shell session. That widens the trust boundary from "whoever is at this machine" to
> "whoever can reach my claude.ai". Turn `remoteControl.onSpawn` / `sweepOnStartup` off in ⚙ Settings
> if that's broader than you want.

### Start sessions from your phone

Remote Control on its own lets you drive sessions that are already running. To **start** one from the
Claude app, turn its project on: right-click the project's card → **Phone can start sessions here** →
**Turn on**. It is off by default, per project (2026-12-07).

> **Security: anyone signed in to your claude.ai account can then start Claude sessions on this Mac.**
> With a project turned on, a session can be *started*, not just driven, in that project's main
> checkout from claude.ai or the Claude app. Claude Code's own help adds that your claude.ai projects
> can ask Claude to work in that folder too. Those sessions run as you, with your files, credentials
> and shell. Turn it on only for projects where that is acceptable, and off when you don't need it.

- **What runs.** One `claude remote-control --spawn same-dir --name <folder>` per project, in its main
  checkout. It uses the newest claude the VS Code (or Cursor) extension bundles, which is what your
  sessions run (`phoneSpawn.claudeBin` overrides it). It runs through your login shell, so its sessions
  get the same PATH as a terminal. Its output goes to `~/.claude/cc-phone/<folder>-<id>.log`.
- **same-dir, not worktree.** Every session you start from the app begins in the main checkout, like a
  tab you open there. Your CLAUDE.md's worktree rule applies to it as to any other session: a unit
  enters its own `.claude/worktrees/<slug>`, so it keeps Shepherd's naming, leases and merge flow.
  Claude's `--spawn worktree` mode was decided against (2026-12-07): it names and places worktrees
  itself, outside that convention, and removes them when the server stops.
- **Options.** Claude pre-creates one session when the server starts, so the app has somewhere to type
  at once. `phoneSpawn.preCreate: false` turns that off. `phoneSpawn.capacity` caps how many sessions
  run at once (Claude's default is 32).
- **On the card.** The chip reads **📱 phone** while the server runs (its pid and uptime are in the
  tooltip), or 📱 starting…, 📱 restarting in Ns, 📱 phone failed. The sessions it starts are ordinary
  Claude Code sessions, so their hooks give them cards; those cards say **📱 from phone**. They have no
  window on this Mac, so Shepherd never types into them: nudge, clear, close and the rest are refused.
  Held approvals and questions still answer on the card. Answer and end them in the app.
- **Kept running.** If the server exits on its own, Shepherd restarts it after 5 seconds, then 10, 20
  and so on up to 5 minutes. A run of 10 minutes or more resets the count. After 8 exits in a row
  Shepherd stops retrying and shows one toast. The chip's tooltip then shows the server's last line
  (not signed in, a folder never trusted, and so on). Turn it off and on to try again.
- **Reloads.** The server's pid is kept in `~/.claude/cc-phone/<folder>-<id>.pid`. After a Hammerspoon
  reload, Shepherd checks that pid with `ps` before it starts anything: the same process, the same
  start time, a `remote-control` command. A reload never starts a second server.
- **Turning it off** (the same menu → **Turn off**) sends SIGTERM to that one server, after the same
  check, and to nothing else (D-3). Claude Code then ends the sessions that server started.
  `uninstall.sh` stops the servers the same way, and `--purge` removes `~/.claude/cc-phone`.
- **A folder Claude Code hasn't trusted yet** can't be asked about, because the server has no
  terminal. Run `claude` there once first.
- Not yet checked end to end from a phone: the flags and their behaviour were read from the 2.1.337
  CLI, never run against claude.ai.

## SSH status bridge

A provider can carry `ssh: {"host": "devbox", "user": "me"}`: its sessions (when `spawn.provider` names
it) run `claude` on the remote machine inside a local terminal. With **⚙ Settings → Spawn → SSH status bridge** on, Shepherd also
pulls each such host's remote `~/.claude/cc-status/` with rsync (every `bridge.intervalSeconds`;
key-based auth required), so those remote sessions show as **⇄ tiles** with live status.

- Remote tiles are **headless only**: Approve and Deny travel back over ssh as nonce-bound decision
  files (the verb and nonce only; a deny's typed reason stays local). Keystroke actions (nudge, stop,
  clear, …) are disabled.
- Remote staleness gets `bridge.staleSlackSeconds` of slack for sync lag, and a stalled sync shows
  "bridge offline" on the tile.
- The remote machine needs this repo's `make install` run on it.
- It is off by default, and **not yet verified on real hardware**.
