#!/usr/bin/env bash
# shellcheck disable=SC2016  # $ in the quoted GraphQL and jq is theirs, not the shell's
# Prints the flow's numbers for issues closed as completed since a date (default 4 weeks ago):
# time per state, `Blocked:` comments (all issues) and completed issues per week. Read-only on GitHub (ADR 0007).
# Usage: stats.sh [--since YYYY-MM-DD]
set -euo pipefail

usage() { echo "usage: stats.sh [--since YYYY-MM-DD]" >&2; exit 1; }
case $# in
  0) since=$(jq -nr 'now - 28*86400 | strftime("%Y-%m-%d")') ;;
  2) [[ $1 == --since && $2 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || usage
     # the round trip rejects dates like 02-30
     jq -ne --arg d "$2" '$d + "T00:00:00Z" | fromdate | todate[:10] == $d' >/dev/null 2>&1 || usage
     since=$2 ;;
  *) usage ;;
esac
here=$(dirname "$0")
. "$here/lib.sh"
# board.sh writes only this clone's cache; it explains its failures on stdout
[[ -s $dir/project ]] || out=$("$here/board.sh") || { echo "$out" >&2; exit 2; }
from=${since}T00:00:00Z

# ponytail: first 100 card moves and 10 PRs per issue, nested pages not followed; only first entries matter
issues=$(gh api graphql --paginate -F owner="${repo%/*}" -F name="${repo#*/}" -F since="$from" -f query='
  query($owner: String!, $name: String!, $since: DateTime!, $endCursor: String) { repository(owner: $owner, name: $name) {
    issues(first: 50, after: $endCursor, states: CLOSED, filterBy: {since: $since}) {
      pageInfo { hasNextPage endCursor }
      nodes { number stateReason closedAt
        timelineItems(first: 100, itemTypes: [PROJECT_V2_ITEM_STATUS_CHANGED_EVENT]) { nodes {
          ... on ProjectV2ItemStatusChangedEvent { createdAt status project { id } } } }
        closedByPullRequestsReferences(first: 10, includeClosedPrs: true) { nodes {
          state createdAt mergedAt headRefOid } } } } } }' |
  jq -s --arg from "$from" '[.[].data.repository.issues.nodes[]
    | select(.stateReason == "COMPLETED" and .closedAt >= $from)
    | .pr = ([.closedByPullRequestsReferences.nodes[] | select(.state == "MERGED")] | min_by(.mergedAt))]')

# the earliest flow/review success on each merged head; the REST list keeps the whole history
reviewed='{}'
for sha in $(jq -r '.[].pr.headRefOid // empty' <<<"$issues"); do
  at=$(gh api --paginate "repos/{owner}/{repo}/commits/$sha/statuses?per_page=100" |
    jq -rs '[add[] | select(.context == "flow/review" and .state == "success") | .created_at] | min // empty')
  reviewed=$(jq --arg s "$sha" --arg at "$at" 'if $at == "" then . else .[$s] = $at end' <<<"$reviewed")
done

# ponytail: the default column names; read a mapping here if a repo renames them
jq -r --arg since "$since" --arg project "$(<"$dir/project")" --argjson reviewed "$reviewed" '
  def entered($c): [.timelineItems.nodes[] | select(.project.id == $project and .status == $c) | .createdAt] | min;
  # a missing end, or ends out of order, leaves the issue out of that stage
  def span($a; $b): if $a == null or $b == null or $b < $a then empty else ($b | fromdate) - ($a | fromdate) end;
  def dur: if . >= 86400 then "\(. / 86400 | floor)d \(. % 86400 / 3600 | floor)h"
    elif . >= 3600 then "\(. / 3600 | floor)h \(. % 3600 / 60 | floor)m"
    else "\(. / 60 | floor)m" end;
  def median: sort | (.[(length - 1) / 2 | floor] + .[length / 2 | floor]) / 2 | floor;
  def pad($n): . + " " * ($n - length);
  def row: (.[0] | pad(16)) + (.[1] | pad(10)) + (.[2] | pad(10)) + .[3];
  map(entered("To Refine") as $refine | entered("Todo") as $todo | entered("In Progress") as $build
    | .pr.createdAt as $opened | $reviewed[.pr.headRefOid // ""] as $ok
    | {refining: [span($refine; $todo)], ready: [span($todo; $build)], building: [span($build; $opened)],
       verifying: [span($opened; $ok)], "awaiting merge": [span($ok; .pr.mergedAt)]}) as $spans
  | "completed issues since \($since): \(length)", "",
    (["stage", "median", "total", "issues"] | row),
    (("refining", "ready", "building", "verifying", "awaiting merge") as $s
      | [$spans[][$s][]] | [$s] + (if length == 0 then ["-", "-"] else [(median | dur), (add | dur)] end) + [length | tostring]
      | row)
' <<<"$issues"

# blockers: issue comments headed Blocked:, past any quoted AI banner. A Blocked: line further
# down (a brief, a report) is not one.
comments=$(gh api --paginate "repos/{owner}/{repo}/issues/comments?since=$from&per_page=100")
echo
jq -rs --arg from "$from" '[add[] | select(.created_at >= $from and (.html_url | test("/issues/")))
  | [.body | split("\n")[] | gsub("\r"; "") | select(test("^\\s*(>|$)") | not)] as $l
  | select($l[0] // "" | test("^[*#_ ]*Blocked:"))
  | ($l[0] | sub("^[*#_ ]+"; "") | sub("^Blocked:[*_ ]*"; "")) as $first
  | "  #\(.html_url | capture("/issues/(?<n>[0-9]+)").n) Blocked: \(if $first == "" then $l[1] // "" else $first end)"]
  | "blocked: \(length)", .[]' <<<"$comments"

printf '\ncompleted per week:\n'
jq -r --arg from "$from" '
  def week: strftime("%G-W%V");
  [.[].closedAt | fromdate | week] as $closed
  | [range($from | fromdate; (now / 86400 | floor) * 86400 + 1; 86400) | week] | unique[]
  | . as $w | "  \($w)  \([$closed[] | select(. == $w)] | length)"' <<<"$issues"
