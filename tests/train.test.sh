#!/usr/bin/env bash
# train.test.sh - a merge train's one run, against real git (2026-12-14, US-233).
# The batch review: five units each rebased and ran the 3.6-minute suite one after another. A train
# stacks the units that are ready together on the base in Shepherd's own scratch worktree, copies the
# repo's .worktreeinclude files, runs the test command once, and removes the worktree with git. This
# runs the REAL script core.trainStackCmd builds, in a throwaway repo.

. "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
REPO="$TMP/repo"; SCRATCH="$TMP/scratch/train-t1"
mkdir -p "$TMP/scratch"
g() { git -C "$REPO" -c user.email=t@example.invalid -c user.name=t "$@"; }
git init -q -b main "$REPO"
printf 'line one\n' > "$REPO/a.txt"
printf '.env\n' > "$REPO/.gitignore"
printf '.env\n' > "$REPO/.worktreeinclude"
g add -A && g commit -qm base
printf 'SECRET=1\n' > "$REPO/.env"
BASE="$(g rev-parse HEAD)"
# u1 changes a.txt and adds b.txt; u2 adds c.txt; u3 changes the same line of a.txt as u1 (conflicts)
g checkout -qb u1 && printf 'line one, by u1\n' > "$REPO/a.txt" && printf 'b\n' > "$REPO/b.txt" && g add -A && g commit -qm u1
U1="$(g rev-parse HEAD)"
g checkout -q main && g checkout -qb u2 && printf 'c\n' > "$REPO/c.txt" && g add -A && g commit -qm u2
U2="$(g rev-parse HEAD)"
g checkout -q main && g checkout -qb u3 && printf 'line one, by u3\n' > "$REPO/a.txt" && g add -A && g commit -qm u3
U3="$(g rev-parse HEAD)"
g checkout -q main
COMMON="$(cd "$REPO" && git rev-parse --path-format=absolute --git-common-dir)"

# script <command>: the train's script for u1, u3, u2 (in that order) on the base
script() {
  SPEC_COMMON="$COMMON" SPEC_MAIN="$REPO" SPEC_SCRATCH="$SCRATCH" SPEC_BASE="$BASE" SPEC_CMD="$1" \
  SPEC_U1="$U1" SPEC_U2="$U3" SPEC_U3="$U2" lua -e '
    local core = dofile(os.getenv("ROOT") .. "/cc-core.lua")
    io.write(core.trainStackCmd({ commonDir = os.getenv("SPEC_COMMON"), mainRoot = os.getenv("SPEC_MAIN"),
      scratch = os.getenv("SPEC_SCRATCH"), baseSha = os.getenv("SPEC_BASE"), command = os.getenv("SPEC_CMD"),
      units = { { sha = os.getenv("SPEC_U1") }, { sha = os.getenv("SPEC_U2") }, { sha = os.getenv("SPEC_U3") } } }) or "")'
}
export ROOT
S="$(script 'test -f .env && test -f b.txt && test -f c.txt && grep -q "by u1" a.txt && echo "ok | 3 passed | 0 failed"')"
assert_eq "the train's script is built" "yes" "$([ -n "$S" ] && echo yes || echo no)"
# 2026-12-14: GitHub CI (no git identity configured) failed every unit's cherry-pick -- "please tell
# me who you are" -- so the train applied nothing. Run as a machine with no identity: an empty HOME,
# no system config, no identity in the environment.
NOID="$TMP/noid-home"; mkdir -p "$NOID"
noid() { env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL -u EMAIL \
  HOME="$NOID" XDG_CONFIG_HOME="$NOID/.config" GIT_CONFIG_NOSYSTEM=1 \
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true "$@"; }   # never a guessed identity, as on Linux CI
out="$(cd "$REPO" && noid bash -c "$S" 2>&1)"; rc=$?
assert_eq "units that stack cleanly are picked on the base, in order" "yes yes" \
  "$(printf '%s' "$out" | grep -q '^@@unit 1 ok$' && echo yes || echo no) $(printf '%s' "$out" | grep -q '^@@unit 3 ok$' && echo yes || echo no)"
assert_eq "...a unit that conflicts with them is left out, not half-applied" "yes" \
  "$(printf '%s' "$out" | grep -q '^@@unit 2 conflict$' && echo yes || echo no)"
assert_eq "...the repo's .worktreeinclude files are copied in, and the test command runs once on the combined code" "yes 0" \
  "$(printf '%s' "$out" | grep -q '^ok | 3 passed | 0 failed$' && echo yes || echo no) $rc"
tree="$(printf '%s' "$out" | sed -n 's/^@@tree //p')"
assert_eq "...it prints the tree it tested: the base with u1 and u2 on top" "a.txt b.txt c.txt line one, by u1" \
  "$(g ls-tree --name-only "$tree" | grep -v gitignore | grep -v worktreeinclude | tr '\n' ' ')$(g cat-file -p "$tree:a.txt")"
assert_eq "...and removes its worktree with git, leaving no trace" "gone 1" \
  "$([ -e "$SCRATCH" ] && echo there || echo gone) $(g worktree list | wc -l | tr -d ' ')"
assert_eq "...the main checkout untouched" "main  $BASE" "$(g branch --show-current) $(g status --porcelain | tr -d '\n') $(g rev-parse HEAD)"
assert_eq "...and no rm -rf anywhere in it" "no" "$(printf '%s' "$S" | grep -q 'rm -rf' && echo yes || echo no)"

# Shepherd runs a gate through the login shell ($SHELL -l -c: zsh on Adam's Mac)
if command -v zsh >/dev/null 2>&1; then
  outz="$(cd "$REPO" && noid zsh -c "$S" 2>&1)"; rcz=$?
  assert_eq "...the same under zsh, the shell Shepherd runs it in" "0 yes" \
    "$rcz $(printf '%s' "$outz" | grep -q '^ok | 3 passed | 0 failed$' && echo yes || echo no)"
fi

S2="$(script 'echo "FAILED | 2 passed | 1 failed"; exit 1')"
out2="$(cd "$REPO" && noid bash -c "$S2" 2>&1)"; rc2=$?
assert_eq "a red test fails the train (its exit code), and the worktree still goes" "1 gone" \
  "$rc2 $([ -e "$SCRATCH" ] && echo there || echo gone)"

finish
