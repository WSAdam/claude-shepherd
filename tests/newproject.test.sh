#!/usr/bin/env bash
# newproject.test.sh - ~/.claude/cc-newproject.sh, behind the New session dialog's Start new project
# wizard (2026-12-07). `owners` says which GitHub accounts a new repo can go under; `create` makes the
# folder, its first commit on main and, when asked, the GitHub repo -- checking the repo name is free
# BEFORE anything is made. Side-effect-free: a fake gh (CC_GH) keeps its "GitHub" in a temp dir as
# bare repos, and git runs under a private global config.
source "$(dirname "$0")/lib.sh"

TMP="$(mktemp_dir)"
trap 'rm -rf "$TMP"' EXIT
S="$ROOT/cc-newproject.sh"

export HOME="$TMP/home" GIT_CONFIG_GLOBAL="$TMP/gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
git config --file "$GIT_CONFIG_GLOBAL" user.email me@example.invalid
git config --file "$GIT_CONFIG_GLOBAL" user.name Me

# ---- the fake gh: state under $FAKE_GH, every call logged to $FAKE_GH/calls ----
export FAKE_GH="$TMP/gh"
mkdir -p "$TMP/bin" "$FAKE_GH/orgs" "$FAKE_GH/repos" "$FAKE_GH/remotes"
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_GH/calls"
if [ -e "$FAKE_GH/offline" ]; then echo "error connecting to api.github.com" >&2; exit 1; fi
if [ -e "$FAKE_GH/signedout" ]; then
  echo "To get started with GitHub CLI, please run:  gh auth login" >&2; exit 4
fi
case "$1" in
  api)
    case "$2" in
      user) cat "$FAKE_GH/user.json" ;;
      user/memberships/orgs) cat "$FAKE_GH/memberships.json" ;;
      orgs/*) f="$FAKE_GH/orgs/${2#orgs/}.json"
              [ -r "$f" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; cat "$f" ;;
      repos/*) [ -e "$FAKE_GH/repos/${2#repos/}" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
               printf '{"full_name":"%s"}\n' "${2#repos/}" ;;
      *) echo "fake gh: unknown api $2" >&2; exit 1 ;;
    esac ;;
  repo)
    [ "$2" = "create" ] || exit 1
    repo="$3"; shift 3; src=""; remote=""; vis=""; push=0
    while [ $# -gt 0 ]; do
      case "$1" in
        --private|--public) vis="${1#--}" ;;
        --source) src="$2"; shift ;; --remote) remote="$2"; shift ;; --push) push=1 ;;
      esac; shift
    done
    if [ -e "$FAKE_GH/createfail" ]; then
      echo "GraphQL: Name already exists on this account (createRepository)" >&2; exit 1
    fi
    mkdir -p "$FAKE_GH/repos/${repo%/*}" "$FAKE_GH/remotes/${repo%/*}"
    printf '%s\n' "$vis" > "$FAKE_GH/repos/$repo"
    git init -q --bare "$FAKE_GH/remotes/$repo.git"
    git -C "$src" remote add "$remote" "$FAKE_GH/remotes/$repo.git"
    [ "$push" = 1 ] && git -C "$src" push -q -u "$remote" HEAD 2>/dev/null
    echo "https://github.com/$repo" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$TMP/bin/gh"
export CC_GH="$TMP/bin/gh"

printf '{"login":"me-dev"}\n' > "$FAKE_GH/user.json"
cat > "$FAKE_GH/memberships.json" <<'EOF'
[{"state":"active","role":"member","organization":{"login":"acme"}},
 {"state":"active","role":"admin","organization":{"login":"keystone"}},
 {"state":"pending","role":"member","organization":{"login":"invited-co"}},
 {"state":"active","role":"member","organization":{"login":"locked-co"}},
 {"state":"active","role":"member","organization":{"login":"no-public"}}]
EOF
printf '{"login":"acme","members_can_create_repositories":true,"members_can_create_private_repositories":true,"members_can_create_public_repositories":true}\n' > "$FAKE_GH/orgs/acme.json"
printf '{"login":"keystone","members_can_create_repositories":false}\n' > "$FAKE_GH/orgs/keystone.json"
printf '{"login":"locked-co","members_can_create_repositories":false}\n' > "$FAKE_GH/orgs/locked-co.json"
printf '{"login":"no-public","members_can_create_repositories":true,"members_can_create_private_repositories":true,"members_can_create_public_repositories":false}\n' > "$FAKE_GH/orgs/no-public.json"

# ---- owners ----
O="$TMP/owners.json"
bash "$S" owners > "$O"; rc=$?
assert_eq "owners: answers with exit 0" 0 "$rc"
assert_json "owners: names the account gh is signed in as" "$O" '.user' "me-dev"
assert_json "owners: lists the orgs you're an active member of, in GitHub's order" "$O" '[.orgs[].login] | join(",")' "acme,keystone,locked-co,no-public"
assert_json "owners: an org that lets members create repos says so" "$O" '.orgs[0].canCreate' "true"
assert_json "owners: an org admin can create there whatever the member setting says" "$O" '.orgs[1].canCreate' "true"
assert_json "owners: an org that doesn't let members create repos says so" "$O" '.orgs[2].canCreate' "false"
assert_json "owners: an org that allows private repos only says public is out" "$O" '[.orgs[3].canPrivate, .orgs[3].canPublic] | map(tostring) | join(",")' "true,false"
assert_json "owners: ok" "$O" '.ok' "true"

touch "$FAKE_GH/signedout"
bash "$S" owners > "$O"; rc=$?
assert_eq "owners, signed out: still answers (exit 0)" 0 "$rc"
assert_json "owners, signed out: not ok" "$O" '.ok' "false"
assert_json "owners, signed out: says to sign in" "$O" '.why | test("gh auth login")' "true"
rm -f "$FAKE_GH/signedout"

CC_GH="$TMP/no-such-gh" bash "$S" owners > "$O"
assert_json "owners, gh missing: says gh isn't installed" "$O" '.why | test("isn.t installed")' "true"

# ---- create: the happy path, with a private repo under an org ----
P="$TMP/work"; mkdir -p "$P"
R="$TMP/create.json"
: > "$FAKE_GH/calls"
bash "$S" create --dir "$P/Alpha App" --name "Alpha App" --github acme/alpha-app --visibility private > "$R"; rc=$?
assert_eq "create: exit 0" 0 "$rc"
assert_json "create: ok" "$R" '.ok' "true"
assert_json "create: reports the folder" "$R" '.dir' "$P/Alpha App"
assert_eq "create: the folder has a README naming the project" "# Alpha App" "$(head -1 "$P/Alpha App/README.md" 2>/dev/null)"
assert_eq "create: .gitignore keeps .env and worktrees out" "yes" \
  "$(grep -qx '.env' "$P/Alpha App/.gitignore" && grep -qx '.claude/worktrees/' "$P/Alpha App/.gitignore" && echo yes)"
assert_eq "create: .gitattributes merges TODO.md appends from parallel branches" "TODO.md merge=union" \
  "$(cat "$P/Alpha App/.gitattributes" 2>/dev/null)"
assert_eq "create: the first commit is on main" "main" "$(git -C "$P/Alpha App" symbolic-ref --short HEAD 2>/dev/null)"
assert_eq "create: ...and holds the three files" ".gitattributes .gitignore README.md" \
  "$(git -C "$P/Alpha App" ls-tree --name-only HEAD | tr '\n' ' ' | sed 's/ $//')"
assert_eq "create: ...with nothing left uncommitted" "" "$(git -C "$P/Alpha App" status --porcelain)"
assert_eq "create: the repo was made private" "private" "$(cat "$FAKE_GH/repos/acme/alpha-app" 2>/dev/null)"
assert_eq "create: the first commit is pushed to it" "$(git -C "$P/Alpha App" rev-parse HEAD)" \
  "$(git -C "$FAKE_GH/remotes/acme/alpha-app.git" rev-parse main 2>/dev/null)"
assert_eq "create: origin points at it" "$FAKE_GH/remotes/acme/alpha-app.git" "$(git -C "$P/Alpha App" remote get-url origin 2>/dev/null)"
assert_json "create: reports the repo's url" "$R" '.github.url' "https://github.com/acme/alpha-app"
assert_json "create: ...and that it worked" "$R" '.github.ok' "true"
assert_eq "create: GitHub was asked whether the name was free BEFORE the repo was made" "api repos/acme/alpha-app|repo create" \
  "$(cut -d' ' -f1-2 "$FAKE_GH/calls" | sed -n '1p;2p' | tr '\n' '|' | sed 's/|$//')"

# ---- public, and a parent folder that doesn't exist yet ----
bash "$S" create --dir "$P/new/parent/beta" --name beta --github me-dev/beta --visibility public > "$R"
assert_json "create: a missing parent folder is made too" "$R" '.ok' "true"
assert_eq "create: public when asked" "public" "$(cat "$FAKE_GH/repos/me-dev/beta" 2>/dev/null)"

# ---- no GitHub: a local project only ----
: > "$FAKE_GH/calls"
bash "$S" create --dir "$P/local-only" --name local-only > "$R"; rc=$?
assert_eq "create, no GitHub: exit 0" 0 "$rc"
assert_json "create, no GitHub: no github part" "$R" '.github' "null"
assert_eq "create, no GitHub: still a first commit on main" "main" "$(git -C "$P/local-only" symbolic-ref --short HEAD 2>/dev/null)"
assert_eq "create, no GitHub: gh is never called" "" "$(cat "$FAKE_GH/calls")"

# ---- refusals: nothing is made ----
mkdir -p "$FAKE_GH/repos/acme"; printf 'private\n' > "$FAKE_GH/repos/acme/taken"
bash "$S" create --dir "$P/taken" --name taken --github acme/taken > "$R"; rc=$?
assert_eq "taken repo name: refused (exit 2)" 2 "$rc"
assert_json "taken repo name: says so" "$R" '.why | test("acme/taken already exists")' "true"
assert_json "taken repo name: points at the GitHub step" "$R" '.refused' "github"
assert_absent "taken repo name: no folder was made" "$P/taken"

touch "$FAKE_GH/offline"
bash "$S" create --dir "$P/offline" --name offline --github acme/offline > "$R"; rc=$?
rm -f "$FAKE_GH/offline"
assert_eq "GitHub unreachable: refused (exit 2)" 2 "$rc"
assert_json "GitHub unreachable: says it couldn't check" "$R" '.why | test("couldn.t check")' "true"
assert_absent "GitHub unreachable: no folder was made" "$P/offline"

mkdir -p "$P/full"; printf 'keep me\n' > "$P/full/notes.txt"
bash "$S" create --dir "$P/full" --name full > "$R"; rc=$?
assert_eq "a folder with files in it: refused (exit 2)" 2 "$rc"
assert_json "a folder with files in it: points at the name step" "$R" '.refused' "folder"
assert_eq "a folder with files in it: its files are untouched" "notes.txt" "$(ls -A "$P/full")"

mkdir -p "$P/hidden"; : > "$P/hidden/.env"
bash "$S" create --dir "$P/hidden" --name hidden > "$R"; rc=$?
assert_eq "a folder holding only a dotfile is not empty: refused" 2 "$rc"

mkdir -p "$P/empty"
bash "$S" create --dir "$P/empty" --name empty > "$R"; rc=$?
assert_eq "an existing EMPTY folder is used" 0 "$rc"

bash "$S" create --dir "relative/x" --name x > "$R"; rc=$?
assert_eq "a relative folder: refused" 2 "$rc"
assert_absent "a relative folder: nothing made" "$PWD/relative"

bash "$S" create --dir "$P/badrepo" --name badrepo --github "acme/has space" > "$R"; rc=$?
assert_eq "a repo name GitHub won't take: refused" 2 "$rc"
assert_absent "a repo name GitHub won't take: no folder" "$P/badrepo"

bash "$S" create --dir "$P/badvis" --name badvis --github acme/badvis --visibility internal > "$R"; rc=$?
assert_eq "a visibility other than private/public: refused" 2 "$rc"

CC_GH="$TMP/no-such-gh" bash "$S" create --dir "$P/nogh" --name nogh --github acme/nogh > "$R"; rc=$?
assert_eq "GitHub asked for but gh missing: refused" 2 "$rc"
assert_absent "GitHub asked for but gh missing: no folder" "$P/nogh"

# ---- the repo can't be made after the local project is: the project stays, the answer says why ----
touch "$FAKE_GH/createfail"
bash "$S" create --dir "$P/gamma" --name gamma --github acme/gamma > "$R"; rc=$?
rm -f "$FAKE_GH/createfail"
assert_eq "GitHub create fails: the local project is still made (exit 0)" 0 "$rc"
assert_json "GitHub create fails: ok (the project exists)" "$R" '.ok' "true"
assert_json "GitHub create fails: github not ok" "$R" '.github.ok' "false"
assert_json "GitHub create fails: gh's own words" "$R" '.github.why | test("Name already exists")' "true"
assert_eq "GitHub create fails: the commit is there" "main" "$(git -C "$P/gamma" symbolic-ref --short HEAD 2>/dev/null)"

# ---- usage ----
bash "$S" bogus > /dev/null 2>&1; rc=$?
assert_eq "an unknown command: exit 2" 2 "$rc"
bash "$S" --help > "$TMP/help" 2>&1; rc=$?
assert_eq "--help: exit 0" 0 "$rc"

finish
