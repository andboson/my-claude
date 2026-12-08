#!/usr/bin/env bash
# shellcheck disable=SC2016  # $ in the quoted GraphQL and jq is theirs, not the shell's
# Audits the repo for the flow's prerequisites, or fixes one board gap.
# Usage: init.sh            one "pass|fail <check>: <detail>" line per check; read-only
#        init.sh projects   the owner's Projects: number, id, title
#        init.sh link N     links the owner's Project N to the repo and caches it for board.sh
#        init.sh create     creates a Project named after the repo, links it, sets its Status options
#        init.sh options    adds the missing Status options to the cached project
#        init.sh labels     creates the missing labels
set -euo pipefail
here=$(dirname "$0")
. "$here/lib.sh"
owner=${repo%/*}
columns=("To Refine" Todo "In Progress" "To Review" Done)
labels=(needs-design needs-info wontfix)
root=$(git rev-parse --show-toplevel)

linked() {
  gh api graphql -f owner="$owner" -f name="${repo#*/}" -f query='
    query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) {
      projectsV2(first: 20) { nodes { id number title } } } }' |
    jq -r '.data.repository.projectsV2.nodes[] | [.number, .id, .title] | @tsv'
}
project() { if [[ -s $dir/project ]]; then cat "$dir/project"; else linked | cut -f2; fi; }
field() {
  gh api graphql -F id="$1" -f query='
    query($id: ID!) { node(id: $id) { ... on ProjectV2 { field(name: "Status") {
      ... on ProjectV2SingleSelectField { id options { id name color description } } } } } }'
}
missing_labels() { comm -23 <(printf '%s\n' "${labels[@]}" | sort) <(gh label list --limit 500 --json name | jq -r '.[].name' | sort); }
cache() { echo "$1" >"$dir/project"; rm -f "$dir/status" "$dir/board.tsv"; }

# Status = the five columns in board order, keeping existing options' ids, then any extra columns;
# a Project without a Status field gets one
set_options() {
  local f; f=$(field "$1")
  jq -n --arg p "$1" --argjson f "$f" --args '$f.data.node.field as $fd | ($fd.options // []) as $old
    | ($old | map({(.name): .}) | add // {}) as $have
    | ([$ARGS.positional[] | $have[.] // {name: ., color: "GRAY", description: ""}]
       + [$old[] | select(.name | IN($ARGS.positional[]) | not)]) as $o
    | if $fd.id then
        { query: "mutation($f: ID!, $o: [ProjectV2SingleSelectFieldOptionInput!]!) { updateProjectV2Field(input: {fieldId: $f, singleSelectOptions: $o}) { clientMutationId } }",
          variables: { f: $fd.id, o: $o } }
      else
        { query: "mutation($p: ID!, $o: [ProjectV2SingleSelectFieldOptionInput!]!) { createProjectV2Field(input: {projectId: $p, dataType: SINGLE_SELECT, name: \"Status\", singleSelectOptions: $o}) { clientMutationId } }",
          variables: { p: $p, o: $o } }
      end' "${columns[@]}" |
    gh api graphql --input - >/dev/null
}

# words in backticks and link targets that name a path; deliberately ignores commands with spaces
refs() {
  grep -oE '`[^`]+`|\]\([^)]+\)' "$1" | sed -E 's/^`//; s/`$//; s/^\]\(//; s/\)$//' |
    sed -E 's/[#?].*$//; s/:[0-9]+$//; s#^\./##; s#/+$##' | grep -vE '[[:space:]*]|://|^[-$<~/@]|^$' | sort -u || true
}
join() { local sep=$1 r='' x; shift; for x; do r+=${r:+$sep}$x; done; echo "$r"; }
exists() { [[ -e $root/$1 || -e $(dirname "$2")/$1 ]]; }
# ponytail: a ref counts as a path if it has a slash and a file extension or an existing first segment;
# bare names (`SKILL.md`) and owner/repo slugs are skipped, so a deleted bare file goes unflagged
stale() { # stale DOC CHECK
  local doc=$1 p out=() gone=() undoc=() d
  while read -r p; do
    [[ -n $p ]] || continue
    [[ $p =~ \.[A-Z][A-Za-z0-9]*$ ]] && continue # a Go symbol, `internal/auth.Middleware`
    if [[ $p == */* ]] && { [[ $p =~ \.[a-z]{1,5}$ ]] || exists "${p%%/*}" "$doc"; }; then
      exists "$p" "$doc" || gone+=("$p")
    fi
  done < <(refs "$doc")
  # a glossary, or a file that only imports another (`@AGENTS.md`), needn't list directories
  if [[ $2 != glossary ]] && ! grep -qE '^@[^[:space:]]+$' "$doc"; then
    while read -r d; do # the name as a whole word: `src` isn't in `my-src-tools`
      grep -qE "(^|[^[:alnum:]_-])${d//./\\.}([^[:alnum:]_-]|\$)" "$doc" || undoc+=("$d/")
    done < <(git -C "$root" ls-files | cut -s -d/ -f1 | grep -v '^\.' | sort -u)
  fi
  ((${#gone[@]})) && out+=("missing $(join ", " "${gone[@]}")")
  ((${#undoc[@]})) && out+=("undocumented $(join ", " "${undoc[@]}")")
  if ((${#out[@]})); then echo "fail stale ${doc#"$root"/}: $(join "; " "${out[@]}")"
  else echo "pass stale ${doc#"$root"/}"; fi
}

ci() { # the repo's files matching NAMES, in any case
  local f d
  for f; do d=$(dirname "$f"); [[ $d == . ]] && d=$root || d=$root/$d
    find "$d" -maxdepth 1 -type f -iname "$(basename "$f")" 2>/dev/null || true; done
}
doc() { # doc CHECK NAMES...: passes when any NAME exists, in any case; then checks each for staleness
  local check=$1 f found; shift
  mapfile -t found < <(ci "$@")
  if ((${#found[@]})); then echo "pass $check: $(join ", " "${found[@]#"$root"/}")"
    for f in "${found[@]}"; do stale "$f" "$check"; done
  else echo "fail $check: none of $*"; fi
}

check() {
  doc steering AGENTS.md CLAUDE.md llms.md .cursorrules .github/copilot-instructions.md
  doc architecture ARCHITECTURE.md 'docs/architecture*'
  doc glossary GLOSSARY.md GLOSSARY-MAP.md

  # the active account's token, as gh sends it; not `gh auth status`, which lists every account
  # exact `project`: `read:project` can't write the board
  if gh api -i user 2>/dev/null | grep -i '^x-oauth-scopes:' | cut -d: -f2- | tr ',' '\n' | tr -d ' \r' | grep -qx project; then echo "pass scope: gh has the project scope"
  else echo "fail scope: gh lacks the project scope; run: gh auth refresh -s project"; fi

  local ids n
  ids=$(project 2>/dev/null || true); n=$(grep -c . <<<"$ids" || true)
  if ((n == 1)); then echo "pass project: $ids"
  elif ((n == 0)); then echo "fail project: no Project linked to $repo"
  else echo "fail project: $n Projects linked to $repo, pick one"; fi

  if ((n == 1)); then
    local miss
    if ! miss=$(field "$ids" | jq -r --args '[.data.node.field.options // [] | .[].name] as $h
      | [$ARGS.positional[] | select(IN($h[]) | not)] | join(", ")' "${columns[@]}"); then
      echo "fail status: cannot read Project $ids; if it was deleted, remove $dir/project and rerun"
    elif [[ -z $miss ]]; then echo "pass status: ${columns[*]}"; else echo "fail status: missing $miss"; fi
  else echo "fail status: no project to check"; fi

  local ml; mapfile -t ml < <(missing_labels)
  if ((${#ml[@]} == 0)); then echo "pass labels: ${labels[*]}"; else echo "fail labels: missing $(join ", " "${ml[@]}")"; fi

  # the same setting line quick-merge.sh reads; informational, so always pass
  local settings; settings=$(cat "$root/AGENTS.md" "$root/CLAUDE.md" 2>/dev/null | tr -d '\r' || true)
  if grep -qxF 'flow quick merge: automatic' <<<"$settings"; then echo "pass quick merge: automatic"
  else echo "pass quick merge: suggest"; fi

  # read by review.sh, from AGENTS.md only; informational, so always pass
  local review=''
  if [[ -f $root/AGENTS.md ]]; then review=$("$here/review.sh" setting <"$root/AGENTS.md"); fi
  echo "pass review: ${review:-built-in}"

  echo "manual workflows: Item added → To Refine; Auto-add for $repo issues; Pull request linked to issue → To Review; Item closed → Done (Project → Workflows, UI only)"
}

link() { # link NUMBER: link the owner's Project and cache its id
  local id
  id=$(gh project list --owner "$owner" --limit 500 --format json | jq -r --argjson n "$1" '.projects[] | select(.number == $n) | .id')
  [[ -n $id ]] || { echo "No Project $1 owned by $owner" >&2; exit 1; }
  linked | cut -f1 | grep -qx "$1" || gh project link "$1" --owner "$owner" --repo "$repo" >/dev/null
  cache "$id"; echo "linked Project $1 ($id) to $repo"
}

case ${1:-check} in
  check) check ;;
  projects) gh project list --owner "$owner" --limit 500 --format json | jq -r '.projects[] | [.number, .id, .title] | @tsv' ;;
  link) link "${2:?usage: init.sh link N}" ;;
  create)
    p=$(gh project create --owner "$owner" --title "${repo#*/}" --format json)
    gh project link "$(jq -r .number <<<"$p")" --owner "$owner" --repo "$repo" >/dev/null ||
      { echo "Created Project $(jq -r .number <<<"$p") but could not link it; retry with: init.sh link $(jq -r .number <<<"$p")" >&2; exit 1; }
    cache "$(jq -r .id <<<"$p")"; set_options "$(jq -r .id <<<"$p")"
    echo "created and linked Project $(jq -r .number <<<"$p") with Status: ${columns[*]}" ;;
  options) id=$(project); [[ $(grep -c . <<<"$id") == 1 ]] || { echo "No single project to fix" >&2; exit 1; }
    set_options "$id"; rm -f "$dir/status"; echo "Status: ${columns[*]}" ;;
  labels)
    for l in $(missing_labels); do gh label create "$l" >/dev/null; echo "created label $l"; done ;;
  *) sed -n '3,9p' "$0" >&2; exit 1 ;;
esac
