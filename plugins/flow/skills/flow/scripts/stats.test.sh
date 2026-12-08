#!/usr/bin/env bash
# Tests stats.sh against a stub gh in a throwaway git repo. Run: ./stats.test.sh
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/repo"

# stub gh: replays fixtures and logs every call
cat >"$tmp/bin/gh" <<EOF2
#!/usr/bin/env bash
{ echo "\$*" | tr '\n' ' '; echo; } >>"$tmp/calls"
case "\$*" in
  "repo view"*) echo o/r ;;
  "api graphql"*projectsV2*) ;;  # board.sh looking for the project: none
  "api graphql"*) cat "$tmp/issues.json" ;;
  *"/issues/comments?"*) cat "$tmp/comments.json" ;;
  *"/commits/"*"/statuses"*) a="\$*"; sha=\${a##*/commits/}; cat "$tmp/status-\${sha%%/*}.json" 2>/dev/null || echo '[]' ;;
  *) echo "unexpected gh \$*" >&2; exit 1 ;;
esac
EOF2
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

cd "$tmp/repo" && git init -q
cache=$tmp/repo/.git/andboson-flow; mkdir -p "$cache"
echo PROJ >"$cache/project"

fail=0
bad() { echo "FAIL: $1"; echo "$out"; fail=1; }
# has LINE: the report has this line, runs of spaces squeezed
has() { tr -s ' ' <<<"$out" | grep -qxF -- "$1" || bad "no line: $1"; }

# issue N REASON CLOSED_AT [COLUMN=TIME...]: one closed issue and its card moves
issue() {
  local n=$1 reason=$2 closed=$3; shift 3
  printf '%s\n' "$@" | jq -Rn --argjson n "$n" --arg r "$reason" --arg c "$closed" '{
    number: $n, stateReason: $r, closedAt: $c,
    timelineItems: {nodes: [inputs | select(. != "") | split("=") | {status: .[0], createdAt: .[1], project: {id: "PROJ"}}]},
    closedByPullRequestsReferences: {nodes: []}}'
}
# pr SHA OPENED MERGED: adds the merged PR to the issue on stdin
pr() { jq --arg s "$1" --arg o "$2" --arg m "$3" '.closedByPullRequestsReferences.nodes += [{state: "MERGED", createdAt: $o, mergedAt: $m, headRefOid: $s}]'; }
# status SHA CONTEXT:STATE=TIME...: the head's status history
status() {
  local sha=$1; shift
  printf '%s\n' "$@" | jq -Rn '[inputs | split("=") | {context: (.[0] | split(":")[0]), state: (.[0] | split(":")[1]), created_at: .[1]}]' >"$tmp/status-$sha.json"
}
page() { jq -s '{data: {repository: {issues: {nodes: .}}}}'; }
run() { out=$("$src/stats.sh" "$@" 2>&1); }
echo '[]' >"$tmp/comments.json"

# stages. #1 has every end; #2 skips To Review and has no flow/review; #3 was never built by a PR;
# #4 was not planned; #5 closed before the window. Two pages, as --paginate prints them.
d=2026-03-02
{ { issue 1 COMPLETED ${d}T20:00:00Z "To Refine=${d}T10:00:00Z" "Todo=${d}T11:00:00Z" "In Progress=${d}T11:10:00Z" "Todo=${d}T11:20:00Z" \
      | pr aaa ${d}T12:10:00Z ${d}T15:00:00Z | pr ccc ${d}T18:00:00Z ${d}T19:00:00Z  # a later fix: ignored
  issue 2 COMPLETED ${d}T20:00:00Z "To Refine=${d}T10:00:00Z" "Todo=${d}T13:00:00Z" "In Progress=${d}T13:30:00Z" \
      | pr bbb ${d}T13:40:00Z ${d}T14:00:00Z; } | page
  { issue 3 COMPLETED ${d}T20:00:00Z "Todo=${d}T11:00:00Z" "In Progress=${d}T11:20:00Z"
  issue 4 NOT_PLANNED ${d}T20:00:00Z "To Refine=${d}T01:00:00Z" "Todo=${d}T11:00:00Z"
  issue 5 COMPLETED 2026-02-20T00:00:00Z "To Refine=2026-02-01T00:00:00Z" "Todo=2026-02-19T00:00:00Z"; } | page; } >"$tmp/issues.json"
# earliest flow/review success counts; failures and other contexts don't
status aaa flow/review:success=${d}T14:00:00Z flow/review:success=${d}T12:40:00Z flow/review:failure=${d}T12:20:00Z ci:success=${d}T12:15:00Z

run --since 2026-03-01 || bad "exit $?"
has 'completed issues since 2026-03-01: 3'
has 'stage median total issues'
has 'refining 2h 0m 4h 0m 2'          # 1h and 3h: even count, mean of the middle two
has 'ready 20m 1h 0m 3'               # 10m, 30m, 20m
has 'building 35m 1h 10m 2'           # 1h and 10m; #3 has no PR
has 'verifying 30m 30m 1'             # 12:10 -> 12:40
has 'awaiting merge 2h 20m 2h 20m 1'  # 12:40 -> 15:00

# no data at all
echo '' | page >"$tmp/issues.json"
run --since 2026-03-01
for s in refining ready building verifying 'awaiting merge'; do has "$s - - 0"; done

# default window: 4 weeks
ago() { jq -nr --argjson d "$1" 'now - $d*86400 | floor | todate'; }
{ issue 1 COMPLETED "$(ago 20)"; issue 2 COMPLETED "$(ago 35)"; } | page >"$tmp/issues.json"
before=$(ago 28 | cut -c1-10)
run
# either date, if midnight passed during the run
grep -qxE "completed issues since ($before|$(ago 28 | cut -c1-10)): 1" <<<"$out" || bad "default window"

# no cached project and board.sh can't pick one: say why
rm "$cache/project"
if run; then bad "ran without a project"; elif [[ $out != *'Expected one project'* ]]; then bad "board.sh's reason is lost"; fi
echo PROJ >"$cache/project"

# bad arguments
for a in '--since 2026-3-1' '--since 2026-02-30' '--since' '--since yesterday' '--days 3'; do
  # shellcheck disable=SC2086  # split into arguments
  if run $a; then bad "accepted: $a"; elif [[ $out != 'usage: stats.sh [--since YYYY-MM-DD]' ]]; then bad "no usage for: $a"; fi
done

# blocked: comments headed Blocked: posted in the window, on issues
comment() { jq -n --arg u "https://github.com/o/r/$1" --arg at "$2" --arg b "$3" '{html_url: $u, created_at: $at, body: $b}'; }
{ comment 'issues/7#c1' ${d}T01:00:00Z $'Blocked: no access to the registry\n\nTried twice.'
  comment 'issues/8#c2' ${d}T02:00:00Z $'**Blocked:**\r\n\r\nWhich column wins?\r\nBranch x'
  comment 'issues/9#c3' ${d}T03:00:00Z $'> *This was generated by AI.*\n\n## Blocked: flaky test'
  comment 'issues/10#c4' ${d}T04:00:00Z $'## Agent Brief\n\n**Blocked:** the number of comments'
  comment 'pull/11#c5' ${d}T05:00:00Z 'Blocked: on a PR'
  comment 'issues/12#c6' 2026-02-01T00:00:00Z 'Blocked: edited later, posted before the window'; } | jq -s . >"$tmp/comments.json"
run --since 2026-03-01
has 'blocked: 3'
has ' #7 Blocked: no access to the registry'
has ' #8 Blocked: Which column wins?'
has ' #9 Blocked: flaky test'
[[ $out != *'#10 '* && $out != *'#11 '* && $out != *'#12 '* ]] || bad "counted a comment that isn't a blocker"
echo '[]' >"$tmp/comments.json"
run --since 2026-03-01
has 'blocked: 0'

# throughput: completed issues per ISO week, empty weeks as 0, not planned left out
{ issue 1 COMPLETED 2026-03-02T00:00:00Z; issue 2 COMPLETED 2026-03-08T23:00:00Z
  issue 3 NOT_PLANNED 2026-03-10T00:00:00Z; issue 4 COMPLETED 2026-03-16T00:00:00Z; } | page >"$tmp/issues.json"
run --since 2026-03-01
has 'completed per week:'
has ' 2026-W09 0'   # the window's first, partial week
has ' 2026-W10 2'
has ' 2026-W11 0'
has ' 2026-W12 1'
has " $(jq -nr 'now | strftime("%G-W%V")') 0"

# read-only: only queries and GETs
if grep -vE '^(repo view|api graphql|api --paginate repos/)' "$tmp/calls" || grep -qE 'mutation|(^| )(-X|--method)( |$)|api --paginate .* -[fF] ' "$tmp/calls"; then
  bad "stats.sh wrote to GitHub"
fi

[[ $fail == 0 ]] && echo "ok"
exit $fail
