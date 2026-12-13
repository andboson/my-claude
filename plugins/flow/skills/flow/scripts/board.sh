#!/usr/bin/env bash
# shellcheck disable=SC2016  # $ in the quoted GraphQL and jq is theirs, not the shell's
# Prints the repo's board in one GraphQL call, one issue per line in board order
# (the order cards are dragged into within each column), and caches every item in board.tsv.
# ponytail: reads the last 30 comments per card; a brief buried deeper reads as none. Raise it if that bites.
# Cache columns: number state column labels prs issue_updated card_updated item_id title brief
# Stdout drops item_id, puts brief after prs, shows card_updated only on open issues (- when closed), and folds
# issues closed over 7 days ago, card in Done and no open PR, into one trailing
# `closed: N older than 7 days` line; other old closed issues print in full, to show drift.
# prs: #PR:draft|ready|merged|closed:<ci rollup>:<review decision>
# brief: `brief` when a comment is headed "Agent Brief" (review.sh's rule), else -; - on closed issues
set -euo pipefail
. "$(dirname "$0")/lib.sh"

if [[ ! -s $dir/project ]]; then
  ids=$(gh api graphql -F owner="${repo%/*}" -F name="${repo#*/}" -f query='
    query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) {
      projectsV2(first: 10) { nodes { id title } }
      issues(last: 20) { nodes { projectItems(first: 5) { nodes { project { id title } } } } }
    } }' --jq '.data.repository | [.issues.nodes[].projectItems.nodes[].project] as $used
      | (if ($used | length) > 0 then $used else .projectsV2.nodes end)
      | unique_by(.id)[] | [.id, .title] | @tsv')  # prefer the project the issues are on
  if [[ $(grep -c . <<<"$ids" || true) -ne 1 ]]; then
    printf 'Expected one project for %s, found:\n%s\nWrite the chosen id to %s/project\n' "$repo" "${ids:-none}" "$dir"
    exit 2
  fi
  cut -f1 <<<"$ids" >"$dir/project"
fi

if [[ ! -s $dir/status ]]; then
  gh api graphql -F id="$(<"$dir/project")" -f query='
    query($id: ID!) { node(id: $id) { ... on ProjectV2 { field(name: "Status") {
      ... on ProjectV2SingleSelectField { id options { id name } } } } } }' \
    --jq '.data.node.field as $f | $f.options[] | [$f.id, .id, .name] | @tsv' >"$dir/status"
fi

gh api graphql --paginate -F id="$(<"$dir/project")" -f query='
  query($id: ID!, $endCursor: String) { node(id: $id) { ... on ProjectV2 {
    items(first: 100, after: $endCursor, orderBy: {field: POSITION, direction: ASC}) {
      pageInfo { hasNextPage endCursor }
      nodes { id updatedAt
        status: fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
        content { ... on Issue { number title state stateReason updatedAt closedAt
          repository { nameWithOwner }
          labels(first: 10) { nodes { name } }
          comments(last: 30) { nodes { body } }
          closedByPullRequestsReferences(first: 3, includeClosedPrs: true) { nodes {
            number state isDraft reviewDecision
            commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } } } } } } } } } }' \
  --jq ".data.node.items.nodes[] | select(.content.repository.nameWithOwner == \"$repo\") |
    [ .content.number,
      .content.state + (if .content.stateReason == \"NOT_PLANNED\" then \"/not-planned\" else \"\" end),
      (.status.name // \"-\"),
      ([.content.labels.nodes[].name] | join(\",\") | if . == \"\" then \"-\" else . end),
      ([.content.closedByPullRequestsReferences.nodes[] |
        \"#\(.number):\(if .state == \"OPEN\" then (if .isDraft then \"draft\" else \"ready\" end) else (.state | ascii_downcase) end):\(.commits.nodes[0].commit.statusCheckRollup.state // \"nochecks\" | ascii_downcase):\(.reviewDecision // \"-\" | ascii_downcase)\"]
        | join(\" \") | if . == \"\" then \"-\" else . end),
      .content.updatedAt, .updatedAt, .id, .content.title,
      (if .content.state == \"OPEN\" and any(.content.comments.nodes[]; .body | test(\"(?m)^#+ *Agent Brief\")) then \"brief\" else \"-\" end),
      (if .content.state != \"OPEN\" and .content.closedAt != null and .content.closedAt < (now - 7 * 86400 | todate)
        and .status.name == \"Done\" and all(.content.closedByPullRequestsReferences.nodes[]; .state != \"OPEN\")
        then 1 else 0 end) ] | @tsv" |
  awk -F'\t' -v OFS='\t' -v tsv="$dir/board.tsv" '
    BEGIN { printf "" >tsv }
    { print $1, $2, $3, $4, $5, $6, $7, $8, $9, $10 >tsv }
    $11 == 1 { old++; next }
    { print $1, $2, $3, $4, $5, $10, $6, ($2 == "OPEN" ? $7 : "-"), $9 }
    END { if (old) print "closed: " old " older than 7 days" }'
