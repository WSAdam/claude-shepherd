#!/usr/bin/env bash
# cc-newproject.sh - start a new project: its folder, its first commit and its GitHub repo (2026-12-07).
#
#   cc-newproject.sh owners
#   cc-newproject.sh create --dir <abs folder> --name <project name>
#                           [--github <owner>/<repo> [--visibility private|public]]
#   cc-newproject.sh --help
#
# Behind the New session dialog's Start new project wizard. `owners` says where a new repo can go:
# the GitHub account gh is signed in as, then the orgs it is an active member of, each with whether
# it may create a repo there (an org admin always may; a member only if the org allows it) and which
# visibilities. `create` makes the folder (and any missing parent), writes README.md, .gitignore and
# .gitattributes, commits them on main and, with --github, creates the repo (private unless told
# otherwise) and pushes that commit to it.
#
# Nothing is made until every check that can refuse has passed: the folder must be absolute and new
# or empty, and with --github the name must be one GitHub accepts and FREE under that owner -- asked
# before the folder exists, so a taken name or an unreachable GitHub leaves nothing behind. Once the
# local project is made, a failure to create or push the repo does NOT undo it: the answer says
# what failed, and the panel still starts the session.
#
# Both print ONE JSON object on stdout.
#   owners  {ok, user, orgs: [{login, role, canCreate, canPrivate, canPublic}]} | {ok: false, why}
#   create  {ok: true, dir, name, git: {ok, why}, github: null | {ok, repo, visibility, url, why}}
#           | {ok: false, refused: "folder"|"github"|"args", why}
# Exit codes: 0 answered (owners), or the project was made (create); 2 refused or bad usage.
# CC_GH names the gh binary (the tests' fake); the panel runs this from hs.task, so PATH is minimal.
set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH:-/usr/bin:/bin}"
GH="${CC_GH:-gh}"

usage() {
  cat <<'EOF'
cc-newproject.sh owners
cc-newproject.sh create --dir <abs folder> --name <project name> [--github <owner>/<repo> [--visibility private|public]]

Start a new project.
  owners   where a new GitHub repo can go: your account, then your orgs, each saying whether you
           may create a repo there.
  create   make the folder, its README.md, .gitignore and .gitattributes and a first commit on main;
           with --github, also create the repo (private by default) and push that commit. A taken
           repo name, a folder that already has files, or a GitHub that can't be reached refuses
           before anything is made.
One JSON object on stdout. Exit 0 answered / made, 2 refused.
EOF
}

first_line() { printf '%s' "$1" | sed -n '/[^[:space:]]/{p;q;}' | cut -c1-300; }

# ---- owners ----
owners() {
  if ! command -v "$GH" >/dev/null 2>&1; then
    jq -n '{ok: false, why: "gh isn'"'"'t installed -- brew install gh, then gh auth login"}'
    return 0
  fi
  local user_json err
  err="$(mktemp)"
  if ! user_json="$("$GH" api user 2>"$err")"; then
    local why; why="$(first_line "$(cat "$err")")"
    rm -f "$err"
    case "$why" in
      *"auth login"*|*"not logged"*|*"401"*) why="gh isn't signed in -- run gh auth login" ;;
      "") why="gh couldn't reach GitHub" ;;
      *) why="gh couldn't reach GitHub: $why" ;;
    esac
    jq -n --arg why "$why" '{ok: false, why: $why}'
    return 0
  fi
  local user
  user="$(printf '%s' "$user_json" | jq -r '.login // empty' 2>/dev/null)"
  if [ -z "$user" ]; then
    rm -f "$err"
    jq -n '{ok: false, why: "gh answered without an account name"}'
    return 0
  fi
  # active memberships only (a pending invite can't create anything yet); a failure here still
  # answers with the account alone
  local members
  members="$("$GH" api user/memberships/orgs --paginate 2>"$err" \
    | jq -c '.[] | select(.state == "active") | {login: .organization.login, role: .role}' 2>/dev/null)"
  local orgs="[]" line login role settings
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    login="$(printf '%s' "$line" | jq -r '.login')"
    role="$(printf '%s' "$line" | jq -r '.role')"
    # unreadable settings (SSO, a hidden field) read as allowed: the create itself says if not
    settings="$("$GH" api "orgs/$login" 2>/dev/null)" || settings='{}'
    orgs="$(jq -c --argjson o "$(printf '%s' "$settings" | jq -c '.' 2>/dev/null || echo '{}')" \
      --arg login "$login" --arg role "$role" '
      def allowed($k): if $role == "admin" then true else ($o[$k] | if . == null then true else . end) end;
      . + [{login: $login, role: $role,
            canCreate: allowed("members_can_create_repositories"),
            canPrivate: (allowed("members_can_create_repositories") and allowed("members_can_create_private_repositories")),
            canPublic: (allowed("members_can_create_repositories") and allowed("members_can_create_public_repositories"))}]' \
      <<<"$orgs")"
  done <<<"$members"
  rm -f "$err"
  jq -n --arg user "$user" --argjson orgs "$orgs" '{ok: true, user: $user, orgs: $orgs}'
}

# ---- create ----
refuse() { # <why> <step>
  jq -n --arg why "$1" --arg step "$2" '{ok: false, refused: $step, why: $why}'
  printf 'cc-newproject: %s\n' "$1" >&2
  exit 2
}

create() {
  local dir="" name="" github="" visibility="private"
  while [ $# -gt 0 ]; do
    case "$1" in
      --dir) dir="${2:-}"; shift ;;
      --name) name="${2:-}"; shift ;;
      --github) github="${2:-}"; shift ;;
      --visibility) visibility="${2:-}"; shift ;;
      *) refuse "unknown argument: $1" args ;;
    esac
    shift
  done
  case "$dir" in /*) ;; *) refuse "the project folder must be an absolute path" args ;; esac
  dir="${dir%/}"
  [ -n "$name" ] || refuse "the project needs a name" args
  if [ -n "$github" ]; then
    # GitHub's own rules: an owner is letters, digits and single hyphens (39 at most); a repo name
    # is letters, digits, '.', '-' and '_' (100 at most) and never just dots
    printf '%s' "$github" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]{0,38})/[A-Za-z0-9._-]{1,100}$' \
      || refuse "\"$github\" isn't a GitHub owner/repo name (letters, digits, . - _ only)" github
    case "${github#*/}" in .|..) refuse "\"$github\" isn't a GitHub repo name" github ;; esac
    case "$visibility" in private|public) ;; *) refuse "visibility must be private or public" github ;; esac
  fi
  if [ -e "$dir" ] || [ -L "$dir" ]; then
    [ -d "$dir" ] && [ ! -L "$dir" ] || refuse "$dir already exists and isn't a folder" folder
    [ -z "$(ls -A "$dir" 2>/dev/null)" ] || refuse "$dir already has files in it -- pick another name, or open it with Open existing" folder
  fi
  if [ -n "$github" ]; then
    command -v "$GH" >/dev/null 2>&1 || refuse "gh isn't installed, so no GitHub repo can be made" github
    local out rc
    out="$("$GH" api "repos/$github" 2>&1 >/dev/null)"; rc=$?
    if [ "$rc" -eq 0 ]; then refuse "$github already exists on GitHub -- pick another repo name" github; fi
    case "$out" in
      *"HTTP 404"*|*"Not Found"*) ;;   # free
      *) refuse "couldn't check GitHub for $github: $(first_line "$out")" github ;;
    esac
  fi

  # ---- everything that could refuse has passed: make it ----
  mkdir -p "$dir" 2>/dev/null || refuse "couldn't create $dir" folder
  printf '# %s\n' "$name" > "$dir/README.md"
  printf '%s\n' '.DS_Store' '.env' '.claude/worktrees/' '.claude/settings.local.json' > "$dir/.gitignore"
  printf '%s\n' 'TODO.md merge=union' > "$dir/.gitattributes"
  local git_ok=true git_why=""
  if ! out="$(git init -q "$dir" 2>&1 && git -C "$dir" symbolic-ref HEAD refs/heads/main 2>&1 \
              && git -C "$dir" add -A 2>&1 && git -C "$dir" commit -q -m "Start $name" 2>&1)"; then
    git_ok=false; git_why="$(first_line "$out")"
  fi

  local gh_json="null"
  if [ -n "$github" ]; then
    if [ "$git_ok" != true ]; then
      gh_json="$(jq -n --arg repo "$github" --arg vis "$visibility" \
        '{ok: false, repo: $repo, visibility: $vis, url: null, why: "no first commit to push, so no repo was made"}')"
    else
      local errf; errf="$(mktemp)"
      if "$GH" repo create "$github" "--$visibility" --source "$dir" --remote origin --push >/dev/null 2>"$errf"; then
        gh_json="$(jq -n --arg repo "$github" --arg vis "$visibility" \
          '{ok: true, repo: $repo, visibility: $vis, url: ("https://github.com/" + $repo), why: null}')"
      else
        gh_json="$(jq -n --arg repo "$github" --arg vis "$visibility" --arg why "$(first_line "$(cat "$errf")")" \
          '{ok: false, repo: $repo, visibility: $vis, url: null, why: (if $why == "" then "gh repo create failed" else $why end)}')"
      fi
      rm -f "$errf"
    fi
  fi
  jq -n --arg dir "$dir" --arg name "$name" --argjson gitok "$git_ok" --arg gitwhy "$git_why" --argjson gh "$gh_json" \
    '{ok: true, dir: $dir, name: $name, git: {ok: $gitok, why: (if $gitwhy == "" then null else $gitwhy end)}, github: $gh}'
  exit 0
}

case "${1:-}" in
  owners) owners ;;
  create) shift; create "$@" ;;
  -h|--help|help) usage ;;
  *) usage >&2; exit 2 ;;
esac
