#!/usr/bin/env bash
# shellcheck disable=SC1091,SC2016,SC2154  # lib.sh sets $dir; $ in GraphQL is not the shell's
# Duplicates an issue with an approved agent brief into twins A and B: same body, same
# brief comment, both on the board in the ready column. Each harness/model builds one twin.
# Run from a clone of the target repo. Usage: twin.sh N   (READY_COLUMN, default Todo)
set -euo pipefail
flow=$(cd "$(dirname "$0")/../../plugins/flow/skills/flow/scripts" && pwd)
n=${1:?usage: twin.sh N}
. "$flow/lib.sh"
"$flow/board.sh" >/dev/null  # caches the project id

src=$(gh issue view "$n" --json title,body,labels,comments)
brief=$(jq -r '[.comments[] | select(.body | test("## Agent Brief"))] | last | .body // empty' <<<"$src")
[[ -n $brief ]] || { echo "#$n has no Agent Brief comment: triage it and approve the brief first"; exit 1; }
title=$(jq -r .title <<<"$src")
labels=$(jq -r '[.labels[].name | select(. != "needs-design" and . != "needs-info")] | join(",")' <<<"$src")
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
printf '%s\n' "$brief" >"$tmp/brief.md"

for t in A B; do
  { printf 'Twin %s of #%s for a model comparison: same contract, built independently. Do not merge before both twins are scored.\n\n' "$t" "$n"
    jq -r .body <<<"$src"; } >"$tmp/body.md"
  url=$(gh issue create --title "$title [$t]" --body-file "$tmp/body.md" ${labels:+--label "$labels"})
  m=${url##*/}
  gh issue comment "$m" --body-file "$tmp/brief.md" >/dev/null
  gh api graphql -f query='mutation($p:ID!,$c:ID!){addProjectV2ItemById(input:{projectId:$p,contentId:$c}){item{id}}}' \
    -F p="$(<"$dir/project")" -F c="$(gh issue view "$m" --json id -q .id)" >/dev/null
  # the board lags a fresh add by a few seconds
  for _ in 1 2 3 4 5; do "$flow/move.sh" "$m" "${READY_COLUMN:-Todo}" 2>/dev/null && break; sleep 3; done
  echo "twin $t: #$m $url"
done
