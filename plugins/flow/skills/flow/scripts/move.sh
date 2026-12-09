#!/usr/bin/env bash
# shellcheck disable=SC2016  # $ in the quoted GraphQL is its own, not the shell's
# Moves issue N's card to COLUMN, using the ids board.sh cached.
# An open issue of the repo with no card is added to the board first.
# Usage: move.sh N "COLUMN"
set -euo pipefail
here=$(dirname "$0")
. "$here/lib.sh"
# board.sh with its stdout shown when it fails (exit 2 names the project ids to choose from)
board() { local out rc=0; out=$("$here/board.sh") || rc=$?; [[ $rc == 0 ]] || { [[ -z $out ]] || echo "$out"; exit "$rc"; }; }
n=${1:?usage: move.sh N COLUMN}; col=${2:?usage: move.sh N COLUMN}
read -r field opt < <(awk -F'\t' -v c="$col" '$3 == c { print $1, $2 }' "$dir/status" 2>/dev/null) || true
if [[ -z ${opt:-} ]]; then rm -f "$dir/status"; board
  read -r field opt < <(awk -F'\t' -v c="$col" '$3 == c { print $1, $2 }' "$dir/status") || true; fi
[[ -n ${opt:-} ]] || { echo "No column \"$col\". Columns: $(cut -f3 "$dir/status" | paste -sd,)"; exit 1; }
item() { awk -F'\t' -v n="$n" '$1 == n { print $8 }' "$dir/board.tsv" 2>/dev/null; }
it=$(item)
[[ -n $it ]] || { board; it=$(item); }
if [[ -z $it ]]; then
  # only a 404 or 410 means there is no such issue; any other failure is reported as is
  info=$(gh api "repos/$repo/issues/$n" \
    --jq '[if .pull_request then "pr" else "issue" end, .state, .node_id] | @tsv' 2>&1) ||
    { [[ $info == *"HTTP 404"* || $info == *"HTTP 410"* ]] || { echo "#$n: can't look it up: $info"; exit 1; }; info=; }
  read -r kind state node <<<"$info" || true
  why=
  case ${kind:-}:${state:-} in
    issue:open) ;;
    issue:*) why="it is $state" ;;
    pr:*) why="it is a pull request" ;;
    *) why="$repo has no issue #$n" ;;
  esac
  [[ -z $why ]] || { echo "#$n is not on the board and wasn't added: $why"; exit 1; }
  # adding returns the existing item when its card is archived, still archived: unarchive it
  added=$(gh api graphql -f project="$(<"$dir/project")" -f content="$node" -f query='
    mutation($project: ID!, $content: ID!) {
      addProjectV2ItemById(input: {projectId: $project, contentId: $content}) { item { id isArchived } } }' \
    --jq '.data.addProjectV2ItemById.item | [.id, .isArchived] | @tsv')
  IFS=$'\t' read -r it archived <<<"$added"
  if [[ $archived == true ]]; then
    gh api graphql -f project="$(<"$dir/project")" -f item="$it" -f query='
      mutation($project: ID!, $item: ID!) {
        unarchiveProjectV2Item(input: {projectId: $project, itemId: $item}) { item { id } } }' >/dev/null ||
      { echo "#$n is on the board but archived, and unarchiving it failed. Run move.sh $n \"$col\" again."; exit 1; }
  else new=1; fi
  echo "#$n added to the board"
fi
gh project item-edit --project-id "$(<"$dir/project")" --id "$it" --field-id "$field" --single-select-option-id "$opt" >/dev/null || {
  rc=$?; [[ -z ${new:-} ]] || echo "#$n was added to the board without a column. Run move.sh $n \"$col\" again to fix it."; exit "$rc"; }
echo "#$n → $col"
