#!/usr/bin/env bash
#
# install.sh - idempotent first-run setup for Claude Shepherd.
#
# Copies the hook scripts + pure core into ~/.claude and the dashboard into
# ~/.hammerspoon, merges our hooks into ~/.claude/settings.json (backing up
# first), ensures the dofile in ~/.hammerspoon/init.lua, and builds the
# Shepherd.app Dock launcher. SAFE TO RE-RUN: a second run is a no-op.
#
# The files it copies, and which of them are hooks, come from SHIPPED (one line per file).
#
# The hook merge, per matcher group of EVERY event in settings-hooks.json: a script of ours
# that the event doesn't run yet is added -- into the group we already own with that matcher
# (never a user's own group), or else as a group of its own carrying the template's matcher.
# So an upgrade gains a new script on an event it already has AND a new per-tool/per-error
# group on any event, and a re-run changes nothing. A script counts as wired by its name
# anywhere in the event (the path and arguments may differ between releases). Matching our
# exact names (not a bare "cc-" substring) avoids colliding with a user's own cc-prefixed
# hook; it is an UNANCHORED substring, so a contrived my-cc-status.sh would be a false
# positive -- acceptable next to the old bare-"cc-" net.
#
# Env overrides (used by tests/install.test.sh to stay hermetic):
#   CC_INSTALL_CLAUDE_DIR, CC_INSTALL_HS_DIR, CC_INSTALL_NO_APP,
#   CC_INSTALL_HAMMERSPOON_APP (path probed for Hammerspoon.app)
#
# Pre-flight test gate: before ANYTHING is copied or merged, `make test` must pass
# (2026-09-15: the copy used to run first, so a red suite still put untested hook
# scripts where the already-wired hooks run them). Bypass with `--skip-tests` or
# CC_INSTALL_SKIP_TESTS=1 (tests/install.test.sh exports the latter so its own
# install.sh calls don't recurse back into the suite).

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
CLAUDE_DIR="${CC_INSTALL_CLAUDE_DIR:-$HOME/.claude}"
HS_DIR="${CC_INSTALL_HS_DIR:-$HOME/.hammerspoon}"
SETTINGS="$CLAUDE_DIR/settings.json"
TEMPLATE="$HERE/settings-hooks.json"
INIT="$HS_DIR/init.lua"
DOFILE_LINE='dofile(os.getenv("HOME") .. "/.hammerspoon/claude-dashboard.lua")'

have_jq() { command -v jq >/dev/null 2>&1; }
have() { command -v "$1" >/dev/null 2>&1; }
have_lua() { command -v lua >/dev/null 2>&1; }
HAMMERSPOON_APP="${CC_INSTALL_HAMMERSPOON_APP:-/Applications/Hammerspoon.app}"
have_hammerspoon() { [ -d "$HAMMERSPOON_APP" ]; }

# Offer to `brew install` a missing tool when interactive (a tty on /dev/tty); otherwise
# just print the command. $2 = "--cask" for a cask. Never fails the caller.
offer_brew_install() {
  local tool="$1" cask="${2:-}" label
  label="brew install ${cask:+$cask }$tool"
  if have brew; then
    if [ -t 1 ] && [ -r /dev/tty ]; then
      printf '      install %s now with Homebrew? [y/N] ' "$tool"
      read -r ans </dev/tty 2>/dev/null || ans=""
      case "$ans" in
        y|Y) brew install ${cask:+$cask} "$tool" && printf '      ✅ installed %s\n' "$tool" \
               || printf '      ⚠️  %s failed — run it by hand\n' "$label";;
        *)   printf '      skipped — enable later with: %s\n' "$label";;
      esac
    else
      printf '      to enable: %s\n' "$label"
    fi
  else
    printf '      Homebrew not found — install %s, then it is auto-detected\n' "$tool"
  fi
}

# Tooling status: jq (required) + the rg/fd accelerators (optional — they make fleet search
# and the spawn modal's folder scan faster/gitignore-aware, but degrade to grep/find when
# absent). Offers to brew-install a missing accelerator ONLY when interactive (a tty on
# /dev/tty); otherwise just prints the command. Read-only probing; never hard-fails on an
# optional tool. Reused by `make doctor` via `install.sh --tools-only`.
tooling_check() {
  echo "🔧 Tooling check:"
  if have_jq; then printf '   ✅ %-4s %s\n' jq "$(command -v jq)"
  else printf '   ❌ %-4s MISSING (required) — install: brew install jq\n' jq; fi
  # lua + node run the test suite (the pre-flight gate); required unless you --skip-tests
  # (2026-09-15: node was never named, so a machine without it hit "command not found")
  for t in lua node; do
    if have "$t"; then printf '   ✅ %-4s %s\n' "$t" "$(command -v "$t")"
    else printf '   ❌ %-4s MISSING (required to run the tests) — install: brew install %s\n' "$t" "$t"; fi
  done
  # Hammerspoon hosts the panel itself — probed on disk, not on PATH
  if have_hammerspoon; then printf '   ✅ %-4s %s\n' hs "$HAMMERSPOON_APP"
  else
    printf '   ❌ %-4s Hammerspoon.app MISSING (required) — the panel needs it\n' hs
    offer_brew_install hammerspoon --cask
  fi
  # tool:fallback pairs (optional accelerators)
  for entry in rg:grep fd:find; do
    tool="${entry%%:*}"; fb="${entry##*:}"
    if have "$tool"; then
      printf '   ✅ %-4s %s\n' "$tool" "$(command -v "$tool")"
    else
      printf '   ⚠️  %-4s missing — degrades to %s\n' "$tool" "$fb"
      offer_brew_install "$tool"
    fi
  done
}

# `install.sh --tools-only` (or CC_TOOLS_ONLY=1): just run the tooling check and exit
# (powers `make doctor`). Defined before any copy/merge so it never touches your config.
if [ "${1:-}" = "--tools-only" ] || [ -n "${CC_TOOLS_ONLY:-}" ]; then tooling_check; exit 0; fi

SKIP_TESTS=0
for arg in "$@"; do [ "$arg" = "--skip-tests" ] && SKIP_TESTS=1; done
[ -n "${CC_INSTALL_SKIP_TESTS:-}" ] && SKIP_TESTS=1

# Pre-flight gate (step 1): prove the code works BEFORE anything is copied into
# ~/.claude / ~/.hammerspoon or merged into settings.json / init.lua. A hard abort here
# leaves nothing behind. A missing `lua` or `node` (the suite needs both) is treated the
# same as a failing test: we cannot verify, so we do not touch your config.
run_test_gate() {
  if [ "$SKIP_TESTS" -eq 1 ]; then
    echo "⏭️  pre-flight tests skipped (--skip-tests)"
    return 0
  fi
  local missing=0 t
  for t in lua node; do
    if ! have "$t"; then
      echo "❌ cannot verify: $t not found — install it (brew install $t) or re-run with --skip-tests"
      missing=1
    fi
  done
  [ "$missing" -eq 1 ] && exit 1
  echo "🧪 running pre-flight tests..."
  # The run is kept in a log, and a failure is summarised at the end (2026-09-17: the one failing
  # test sat thousands of lines above "SOME TESTS FAILED" on a coworker's screen).
  local log="${CC_INSTALL_TEST_LOG:-${TMPDIR:-/tmp}/shepherd-install-tests.log}"
  make -C "$HERE" test 2>&1 | tee "$log"
  if [ "${PIPESTATUS[0]}" -ne 0 ]; then
    echo "❌ pre-flight tests failed — aborting before touching your settings.json/init.lua."
    echo "   Failing:"
    # -a: a log with a stray NUL is still text (2026-09-17: grep printed "Binary file matches")
    grep -aE '^(FAIL - |lua: |node: )|: error:|^Error' "$log" | head -n 40 | sed 's/^/     /'
    echo "   Full test log: $log"
    echo "   Fix the failures above, or re-run with --skip-tests to bypass."
    exit 1
  fi
  echo "✅ pre-flight tests passed"
}

mkdir -p "$CLAUDE_DIR" "$HS_DIR"

# Atomic file install: cp to a dot-prefixed temp in the destination dir, then mv
# (same-dir rename) over the target. A plain `cp src dst` rewrites dst IN PLACE
# (same inode, O_TRUNC): bash reads scripts lazily from its open fd, so a hook
# mid-execution — e.g. a cc-approve.sh waiter blocked in its 120s poll loop with
# the teardown still unread — would resume at its saved byte offset inside the
# NEW content and execute garbled half-lines. rename swaps the directory entry;
# running readers keep the old inode until they exit. Dot-prefix keeps the temp
# out of the cc-*.sh chmod glob below.
install_file() {
  local src="$1" dstdir="$2" base
  base="$(basename "$src")"
  cp "$src" "$dstdir/.$base.tmp.$$" && mv -f "$dstdir/.$base.tmp.$$" "$dstdir/$base"
}

# The shipped files: SHIPPED's names carrying tag $1 (claude, hs or hook). Data lines start with
# a letter or digit; everything else is a comment.
shipped() {
  awk -v t="$1" '$1 ~ /^[A-Za-z0-9]/ { for (i = 2; i <= NF; i++) if ($i == t) { print $1; next } }' "$HERE/SHIPPED"
}
CLAUDE_FILES=""; HS_FILES=""; HOOK_RE=""
if [ -r "$HERE/SHIPPED" ]; then
  CLAUDE_FILES="$(shipped claude | tr '\n' ' ')"
  HS_FILES="$(shipped hs | tr '\n' ' ')"
  # Our hook scripts as one regex for jq: cc-status\.sh|cc-approve\.sh|...
  HOOK_RE="$(shipped hook | sed 's/\./\\./g' | paste -sd '|' -)"
fi
if [ -z "$CLAUDE_FILES" ] || [ -z "$HS_FILES" ] || [ -z "$HOOK_RE" ]; then
  echo "❌ SHIPPED is missing or empty in the checkout ($HERE) — aborting before touching anything."
  exit 1
fi

# Skills (2026-12-05): a SHIPPED file tagged `skill` is skills/<name>/..., and goes to the SAME
# path under ~/.claude (the files above are copied by basename, which would have dropped a
# SKILL.md loose into ~/.claude). Whose a skill folder is, is said by the marker below in its
# installed SKILL.md: a ~/.claude/skills/<name> that has a SKILL.md without it (someone's own skill
# of that name) or that is a symlink (a skill kept in its author's repo) is never written into,
# and uninstall.sh never removes it.
SKILL_MARK="shepherd-skill"
SKILL_FILES=""
[ -r "$HERE/SHIPPED" ] && SKILL_FILES="$(shipped skill | tr '\n' ' ')"
skill_root() { printf '%s' "$1" | cut -d/ -f1-2; }   # skills/<name>
# The checkout's side, checked before anything is copied: every listed file is there and is
# skills/<name>/..., and each skill's own SKILL.md is listed and carries the marker -- without it
# the NEXT install would take Shepherd's own skill for someone else's and stop updating it.
skills_precheck() {
  local f root seen=" "
  for f in $SKILL_FILES; do
    case "$f" in
      skills/*/*) ;;
      *) echo "❌ SHIPPED tags $f as a skill, but a skill file is skills/<name>/... — aborting before touching anything."
         return 1 ;;
    esac
    if [ ! -r "$HERE/$f" ]; then
      echo "❌ $f is missing from the checkout ($HERE) — aborting before touching anything."
      return 1
    fi
    root="$(skill_root "$f")"
    case "$seen" in *" $root "*) continue ;; esac
    seen="$seen$root "
    case " $SKILL_FILES " in
      *" $root/SKILL.md "*) ;;
      *) echo "❌ SHIPPED lists files of $root but not $root/SKILL.md — aborting before touching anything."
         return 1 ;;
    esac
    if ! grep -q "$SKILL_MARK" "$HERE/$root/SKILL.md" 2>/dev/null; then
      echo "❌ $root/SKILL.md lacks the $SKILL_MARK marker (a later install couldn't tell the skill was Shepherd's) — aborting before touching anything."
      return 1
    fi
  done
  return 0
}
# Copy them, each skill's SKILL.md first so an interrupted install is still recognisably ours.
install_skills() {
  local f root dst ours=" " theirs=" " ordered=""
  for f in $SKILL_FILES; do [ "$f" = "$(skill_root "$f")/SKILL.md" ] && ordered="$ordered $f"; done
  for f in $SKILL_FILES; do [ "$f" = "$(skill_root "$f")/SKILL.md" ] || ordered="$ordered $f"; done
  for f in $ordered; do
    root="$(skill_root "$f")"; dst="$CLAUDE_DIR/$root"
    case "$ours$theirs" in
      *" $root "*) ;;
      *)
        if [ -L "$dst" ] || { [ -e "$dst/SKILL.md" ] && ! grep -q "$SKILL_MARK" "$dst/SKILL.md" 2>/dev/null; }; then
          theirs="$theirs$root "
          echo "⚠️  $dst exists and isn't Shepherd's — left alone (Shepherd's skill of that name was not installed)"
        else
          ours="$ours$root "
        fi ;;
    esac
    case "$theirs" in *" $root "*) continue ;; esac
    mkdir -p "$CLAUDE_DIR/$(dirname "$f")" \
      && install_file "$HERE/$f" "$CLAUDE_DIR/$(dirname "$f")" \
      || { echo "❌ couldn't copy $f -> $CLAUDE_DIR/$(dirname "$f")"; return 1; }
  done
  [ "$ours" = " " ] || echo "✅ copied skills -> $CLAUDE_DIR/skills/ ($(printf '%s' "$ours" | sed 's|skills/||g; s|^ *||; s| *$||'))"
  return 0
}
# `install.sh --skills-only`: just the skills -- `make install`'s share of that job, so the rule
# above lives in one place. Copies nothing else and never touches settings.json.
if [ "${1:-}" = "--skills-only" ]; then
  skills_precheck || exit 1
  install_skills || exit 1
  exit 0
fi

# 0. Every file we ship must be in the checkout, or we'd wire a hook to a file that
# doesn't exist (2026-09-15: a missing cc-ask.sh printed "copied" and "install complete").
for f in $CLAUDE_FILES $HS_FILES settings-hooks.json; do
  if [ ! -r "$HERE/$f" ]; then
    echo "❌ $f is missing from the checkout ($HERE) — aborting before touching anything."
    exit 1
  fi
done
skills_precheck || exit 1

# 1. Pre-flight test gate — nothing below this line runs if the suite is red.
run_test_gate

# 2. Scripts + core -> ~/.claude ; dashboard + core -> ~/.hammerspoon. Only the scripts we
# ship get +x: a user's own cc-*.sh in ~/.claude is theirs to mode.
for f in $CLAUDE_FILES; do
  install_file "$HERE/$f" "$CLAUDE_DIR" || { echo "❌ couldn't copy $f -> $CLAUDE_DIR"; exit 1; }
  case "$f" in *.sh) chmod +x "$CLAUDE_DIR/$f" ;; esac
done
for f in $HS_FILES; do
  install_file "$HERE/$f" "$HS_DIR" || { echo "❌ couldn't copy $f -> $HS_DIR"; exit 1; }
done
echo "✅ copied hook scripts + core -> $CLAUDE_DIR ; dashboard -> $HS_DIR"
# 2b. Skills -> ~/.claude/skills/<name>/ (never into a same-named skill that isn't Shepherd's)
install_skills || exit 1

# Follow a symlink chain to the real file (a dotfiles-managed settings.json is a link;
# 2026-09-15: renaming over the link replaced it with a plain file and the dotfiles copy
# never got the hooks). Relative link targets resolve against the link's own directory.
resolve_link() {
  local p="$1" t n=0
  while [ -L "$p" ] && [ "$n" -lt 40 ]; do
    t="$(readlink "$p")"
    case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
    n=$((n + 1))
  done
  printf '%s' "$p"
}

# 3. Merge hooks into settings.json (back up first; idempotent append-if-missing).
if have_jq; then
  if [ ! -f "$SETTINGS" ]; then
    jq --argjson tmpl "$(cat "$TEMPLATE")" -n '{hooks: $tmpl.hooks}' > "$SETTINGS"
    echo "✅ wrote hooks to new $SETTINGS"
  elif ! jq -e . "$SETTINGS" >/dev/null 2>&1; then
    echo "⚠️  couldn't parse $SETTINGS — leaving it; merge $TEMPLATE by hand"
  else
    merge_err="$CLAUDE_DIR/.settings.merge.err.$$"
    merged="$(jq --argjson tmpl "$(cat "$TEMPLATE")" --arg hook_re "$HOOK_RE" '
      # Give an existing cc-approve.sh hook entry the 130s timeout it needs
      # (the gate polls up to 120s; Claude Code'\''s 60s default would kill it
      # mid-wait). Idempotent; a value at or above 130 passes through, a lower one
      # (2026-09-15: an old 60 was kept, and the wait was killed halfway) is raised.
      def patch_approve:
        if ((.command? // "") | test("cc-approve\\.sh"))
           and (((.timeout? // 0) | if type == "number" then . else 0 end) < 130)
        then . + {timeout: 130} else . end;
      # SHAPE-PRESERVING migration over every event group (including ones we
      # do not own). Invariants — pinned by install.test.sh'\''s "shape:" checks:
      #   * object-valued event groups pass through the type=="array" guard;
      #   * stray non-object array elements survive: `.hooks?` on a string
      #     suppresses to EMPTY, and an `if` yielding empty makes `map` DROP
      #     the element — `(.hooks? // null)` turns that into null instead.
      def migrate_timeout:
        with_entries(.value |= (if type == "array" then map(
          if ((.hooks? // null) | type) == "array"
          then .hooks |= map(patch_approve)
          else . end)
        else . end));
      # The script of ours (a SHIPPED hook) an entry runs, or null.
      def script_of:
        (.command? // null) as $c
        | if ($c | type) == "string"
          then ([ $c | capture("(?<n>" + $hook_re + ")").n ] | first)
          else null end;
      # A group'\''s entries, when it is a real group: an object holding a hooks list.
      def entries: if type == "object" and ((.hooks? // null) | type) == "array" then .hooks[] else empty end;
      # "", "*" and no matcher all mean every tool (every error, every notification).
      def mkey: (if type == "object" then (.matcher? // "") else "" end) | if . == "*" then "" else . end;
      # 2026-11-19 (mining round 4, muster): an entry of ours that is EXACTLY a template command
      # for this event minus its trailing arguments (a cc-popup.sh entry wired before its
      # approval/complete argument existed) is upgraded to that command. Matched by script name
      # alone, the merge below read it as wired and left it on every run. Any other command a
      # user wrote is left alone.
      def upgrade_args($tc):
        if type == "object" and ((.command? // null) | type) == "string" and (script_of != null)
        then .command as $c
          | ([ $tc[] | select(startswith($c + " ")) ] | first) as $t
          | if $t != null then .command = $t else . end
        else . end;
      .hooks //= {}
      | reduce ($tmpl.hooks | to_entries[]) as $e (.;
          # An event group that is not a list (a hand-edited object) is left exactly as
          # it is -- 2026-09-15: `[]` on it made the filter fail and the valid file was
          # reported as unparseable. The shell warns about it after the merge.
          if ((.hooks[$e.key] // []) | type) != "array" then .
          else
            ([ $e.value[] | entries | .command? | select(type == "string") ]) as $tc
            | .hooks[$e.key] |= (if type == "array" then map(if type == "object" and ((.hooks? // null) | type) == "array"
                                    then .hooks |= map(upgrade_args($tc)) else . end) else . end)
            |
            # Per template group (2026-09-28: the per-entry upgrade knew only
            # cc-(status|approve|popup).sh and only PreToolUse'\''s per-tool groups were
            # migrated, so a new script on an event we already own, or a new matcher group
            # on any other event, never reached an existing install). Its scripts the
            # event does not run yet go into the group WE own with the same matcher --
            # never a user'\''s own group, never a group with another matcher (a per-tool
            # hook dropped into the matcher-"" group would run for every tool) -- or, with
            # no such group, in a group of their own carrying the template'\''s matcher.
            .hooks[$e.key] = reduce $e.value[] as $g ((.hooks[$e.key] // []);
              . as $grps
              | ($g | mkey) as $m
              | [ $g.hooks[] | script_of as $n
                  | select($n != null and ([ $grps[] | entries | script_of ] | any(. == $n) | not)) ] as $missing
              | if ($missing | length) == 0 then .
                else
                  ([ range(0; length) as $i
                     | select(($grps[$i] | mkey) == $m
                              and ([ $grps[$i] | entries | script_of | select(. != null) ] | length) > 0)
                     | $i ] | first) as $i
                  | if $i == null then . + [ $g + {hooks: $missing} ]
                    else .[$i].hooks += $missing end
                end)
          end)
      | .hooks |= migrate_timeout
    ' "$SETTINGS" 2>"$merge_err")"
    if [ -z "$merged" ]; then
      echo "⚠️  hook merge failed on $SETTINGS — leaving it; merge $TEMPLATE by hand"
      sed 's/^/      jq: /' "$merge_err"
    # Compare through jq's printer on both sides (2026-09-15: the raw file was compared
    # with jq's re-serialisation, so a fully wired file in any other layout was rewritten
    # and backed up on every run).
    elif [ "$merged" = "$(jq . "$SETTINGS")" ]; then
      echo "✅ hooks already present in $SETTINGS (no change)"
    else
      cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
      # Write-temp + rename, not `> "$SETTINGS"`: live Claude Code processes
      # re-read settings.json, and an in-place truncate+write lets one read a
      # half-written file. Same-dir mv is an atomic rename -- in the REAL file's
      # directory, so a symlinked settings.json stays a link to an updated file.
      real="$(resolve_link "$SETTINGS")"
      printf '%s\n' "$merged" > "$(dirname "$real")/.settings.json.tmp.$$" \
        && mv -f "$(dirname "$real")/.settings.json.tmp.$$" "$real"
      echo "✅ merged hooks into $SETTINGS (backup made)"
    fi
    rm -f "$merge_err"
    # Events we ship hooks for whose group is not a list were left alone above; say so,
    # or the user believes those hooks are wired.
    if [ -n "$merged" ]; then
      for ev in $(printf '%s' "$merged" | jq -r --argjson tmpl "$(cat "$TEMPLATE")" \
          '[ ($tmpl.hooks | keys[]) as $k | select((.hooks[$k] // []) | type != "array") | $k ] | .[]'); do
        echo "⚠️  hooks.$ev in $SETTINGS is an object, not a list — its Shepherd hooks weren't wired; make it a list and re-run"
      done
    fi
  fi
else
  echo "⚠️  jq not found — install jq, then merge $TEMPLATE into $SETTINGS"
fi

# 3a. Retired hooks (2026-11-19): a hook script Shepherd no longer ships is unwired from settings.json
# and its leftover copy deleted, so an upgraded install doesn't keep running it. cc-resume.sh went
# with resume at the limit reset (Adam pruned it). Only the entries that run it go; a group left
# with none goes too; nothing else is touched. uninstall.sh strips the same names.
RETIRED_HOOKS="cc-resume.sh"
RETIRED_RE="$(printf '%s\n' $RETIRED_HOOKS | sed 's/\./\\./g' | paste -sd '|' -)"
if have_jq && [ -f "$SETTINGS" ] && jq -e . "$SETTINGS" >/dev/null 2>&1; then
  stripped="$(jq --arg re "$RETIRED_RE" '
    def retired: ((.command? // "") | type == "string") and ((.command? // "") | test($re));
    if (.hooks | type) != "object" then . else
      .hooks |= with_entries(
        if (.value | type) != "array" then . else
          .value |= map(if (type == "object") and ((.hooks? | type) == "array") and any(.hooks[]; retired)
                        then (.hooks |= map(select(retired | not)))
                             | (if (.hooks | length) == 0 then empty else . end)
                        else . end)
        end)
    end' "$SETTINGS" 2>/dev/null)"
  if [ -n "$stripped" ] && [ "$stripped" != "$(jq . "$SETTINGS")" ]; then
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
    real="$(resolve_link "$SETTINGS")"
    printf '%s\n' "$stripped" > "$(dirname "$real")/.settings.json.tmp.$$" \
      && mv -f "$(dirname "$real")/.settings.json.tmp.$$" "$real"
    echo "✅ unwired retired hooks ($RETIRED_HOOKS) from $SETTINGS (backup made)"
  fi
fi
for f in $RETIRED_HOOKS; do rm -f "$CLAUDE_DIR/$f"; done

# 3b. The Claude Code settings the worktree flow relies on (defaults/claude-settings.json:
# worktrees branch from HEAD, Remote Control at startup, push notifications, effort, and the
# permission deny rules that enforce the methodology's secrets rules) -- each scalar added only
# where the user has no value of their own (2026-09-17: a coworker's fresh install should work
# like Adam's machine without overriding anything they chose).
# permissions.deny is merged as a UNION, not by the scalar walk: `paths(scalars)` addresses an
# array element by INDEX, so a user with a deny list of their own would keep theirs at index 0 and
# never get ours, and a shorter list would be interleaved by index. Their entries keep their place
# at the front; ours are appended only where absent; no duplicates either way.
# attribution (2026-12-07: Adam never wants AI attribution in a commit or PR) is ONE choice, added
# whole or not at all: only to a settings.json with neither `attribution` nor the older
# includeCoAuthoredBy. The leaf walk filled pr/sessionUrl around a user's own commit text, and a
# boolean `attribution` (valid: false = all off) threw inside getpath and the catch dropped EVERY
# default.
DEFAULT_CLAUDE_SETTINGS="$HERE/defaults/claude-settings.json"
if have_jq && [ -r "$DEFAULT_CLAUDE_SETTINGS" ] && [ -f "$SETTINGS" ] && jq -e . "$SETTINGS" >/dev/null 2>&1; then
  filled="$(jq --argjson d "$(cat "$DEFAULT_CLAUDE_SETTINGS")" '
    . as $orig
    | ($d.permissions.deny // []) as $ours
    | try (
        (reduce ($d | paths(type != "object" and type != "array")
                    | select(.[0:2] != ["permissions", "deny"] and .[0] != "attribution")) as $p (.;
           if getpath($p) == null then setpath($p; $d | getpath($p)) else . end))
        | (if $d.attribution == null or has("attribution") or has("includeCoAuthoredBy") then .
           else .attribution = $d.attribution end)
        | (try getpath(["permissions", "deny"]) catch "unreadable") as $theirs
        | if ($ours | length) == 0 or $theirs == "unreadable"
             or ($theirs != null and ($theirs | type) != "array")
          then .
          else setpath(["permissions", "deny"];
                 reduce ((($theirs // []) + $ours) | .[]) as $rule ([];
                   if any(.[]; . == $rule) then . else . + [$rule] end))
          end)
      catch $orig' "$SETTINGS" 2>/dev/null)"
  if [ -n "$filled" ] && [ "$filled" != "$(jq . "$SETTINGS")" ]; then
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
    real="$(resolve_link "$SETTINGS")"
    printf '%s\n' "$filled" > "$(dirname "$real")/.settings.json.tmp.$$" \
      && mv -f "$(dirname "$real")/.settings.json.tmp.$$" "$real"
    echo "✅ added Shepherd's default Claude Code settings you hadn't set (backup made)"
  fi
fi

# 3c. Shepherd's own settings: Adam's (defaults/cc-config.json) on a machine that has none.
DEFAULT_CC_CONFIG="$HERE/defaults/cc-config.json"
USER_CC_CONFIG="$CLAUDE_DIR/cc-config.json"
if [ ! -e "$USER_CC_CONFIG" ] && [ -r "$DEFAULT_CC_CONFIG" ]; then
  install_file "$DEFAULT_CC_CONFIG" "$CLAUDE_DIR" \
    && echo "✅ wrote Shepherd's default settings -> $USER_CC_CONFIG"
# ...and on an UPGRADE, each setting added only where the user has no value of their own --
# the same scalar walk 3b does for the Claude Code settings (2026-09-19: an existing config
# used to be skipped whole, so a machine that installed Shepherd before a feature shipped
# never saw its shipped default, and three of them contradict the in-code fallback --
# spawn.editor vscode/terminal, spawn.live true/false, ledger.enabled true/false. A coworker
# who pulled a newer Shepherd kept launching sessions into a terminal that never really
# started). Their own value always wins, `false` included; a config we can't parse is left
# exactly as it is, typo and all, rather than rewritten.
elif have_jq && [ -r "$DEFAULT_CC_CONFIG" ] && [ -f "$USER_CC_CONFIG" ] \
     && jq -e . "$USER_CC_CONFIG" >/dev/null 2>&1; then
  # paths(type != "object" and type != "array"), not paths(scalars): jq's `scalars` emits the
  # value itself, so a shipped `false` is FALSY and paths(scalars) silently skips it -- every
  # off-by-default setting we ship would never reach a machine that lacks the key.
  cc_filled="$(jq --argjson d "$(cat "$DEFAULT_CC_CONFIG")" '
    . as $orig
    | try (reduce ($d | paths(type != "object" and type != "array")) as $p (.;
             if getpath($p) == null then setpath($p; $d | getpath($p)) else . end))
      catch $orig' "$USER_CC_CONFIG" 2>/dev/null)"
  if [ -n "$cc_filled" ] && [ "$cc_filled" != "$(jq . "$USER_CC_CONFIG")" ]; then
    cp "$USER_CC_CONFIG" "$USER_CC_CONFIG.bak.$(date +%s)"
    real_cc="$(resolve_link "$USER_CC_CONFIG")"
    printf '%s\n' "$cc_filled" > "$(dirname "$real_cc")/.cc-config.json.tmp.$$" \
      && mv -f "$(dirname "$real_cc")/.cc-config.json.tmp.$$" "$real_cc" \
      && echo "✅ added Shepherd settings you hadn't set (backup made)"
  fi
fi

# 3d. The methodology Claude sessions follow with Shepherd (methodology/CLAUDE.md) goes into
# ~/.claude/CLAUDE.md between two marker lines: appended once, replaced on a re-install, and
# skipped for a CLAUDE.md that already keeps the worktree workflow by hand (Adam's own).
METHODOLOGY="$HERE/methodology/CLAUDE.md"
MD="$CLAUDE_DIR/CLAUDE.md"
MARK_START='<!-- shepherd-methodology:start (written by the Shepherd installer; re-installing replaces this block) -->'
MARK_END='<!-- shepherd-methodology:end -->'
if [ -r "$METHODOLOGY" ]; then
  if [ -f "$MD" ] && grep -q 'shepherd-methodology:start' "$MD"; then
    tmpmd="$(dirname "$(resolve_link "$MD")")/.CLAUDE.md.tmp.$$"
    awk -v s="$MARK_START" -v e="$MARK_END" -v src="$METHODOLOGY" '
      /shepherd-methodology:start/ { print s; while ((getline l < src) > 0) print l; skip = 1; next }
      /shepherd-methodology:end/   { print e; skip = 0; next }
      !skip { print }' "$MD" > "$tmpmd"
    if cmp -s "$tmpmd" "$MD"; then rm -f "$tmpmd"; echo "✅ Shepherd methodology already current in $MD"
    else mv -f "$tmpmd" "$(resolve_link "$MD")"; echo "✅ updated the Shepherd methodology block in $MD"; fi
  elif [ -f "$MD" ] && grep -q '^## Parallel Worktree Workflow' "$MD"; then
    echo "✅ $MD already has the worktree workflow -- Shepherd methodology not added"
  else
    {
      if [ -s "$MD" ]; then
        cat "$MD"
        [ -n "$(tail -c1 "$MD")" ] && printf '\n'
        printf '\n'
      fi
      printf '%s\n' "$MARK_START"; cat "$METHODOLOGY"; printf '%s\n' "$MARK_END"
    } > "$CLAUDE_DIR/.CLAUDE.md.tmp.$$"
    real="$MD"; [ -e "$MD" ] && real="$(resolve_link "$MD")"
    mv -f "$CLAUDE_DIR/.CLAUDE.md.tmp.$$" "$real"
    echo "✅ added the Shepherd methodology to $MD"
  fi
fi

# 4. Ensure init.lua dofiles the dashboard. Any non-comment line that loads it counts
# (a user may load it their own way; a second load would double every hotkey and timer),
# a commented-out one does not (2026-09-15: a bare grep counted it and never re-added).
if [ ! -f "$INIT" ] || ! grep -v '^[[:space:]]*--' "$INIT" | grep -Fq "claude-dashboard.lua"; then
  # A pre-existing init.lua may lack a trailing newline; appending straight onto
  # its last line would glue the dofile into invalid Lua (breaking the user's
  # whole config). Separate first. ($() strips a trailing \n, so non-empty
  # output from tail -c1 means the last byte is NOT a newline.)
  if [ -s "$INIT" ] && [ -n "$(tail -c1 "$INIT")" ]; then printf '\n' >> "$INIT"; fi
  printf '%s\n' "$DOFILE_LINE" >> "$INIT"
  echo "✅ added dofile to $INIT"
else
  echo "✅ dofile already in $INIT"
fi

# 5. Build the Dock launcher (skipped in tests). Hand-rolled bundle -- no
# osacompile dependency (see app/build-app.sh for why applets were dropped).
if [ -z "${CC_INSTALL_NO_APP:-}" ]; then
  make -C "$HERE" app || echo "⚠️  Shepherd.app build skipped"
fi

# 5b. The companion VS Code extension (vscode-bridge/): lets Shepherd close one exact
# Claude tab without keystrokes. Local package + VS Code's own CLI, warn-only.
if [ -z "${CC_INSTALL_NO_BRIDGE:-}" ]; then
  make -C "$HERE" --no-print-directory tab-bridge || echo "⚠️  Shepherd tab bridge install skipped"
fi

# 6. Tooling check (jq required; rg/fd optional accelerators). Non-interactive when no tty,
# so tests and `make setup` never block; re-runnable any time via `make doctor`.
tooling_check

echo "ℹ️  Kitty users: Shepherd can auto-enable remote control in kitty.conf (Settings)."
echo "✅ install complete — open/reload Hammerspoon to start the panel."
