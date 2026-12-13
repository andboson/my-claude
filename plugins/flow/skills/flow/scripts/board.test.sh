#!/usr/bin/env bash
# Tests board.sh against a stub gh in a throwaway git repo. Run: ./board.test.sh
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/repo"

# stub gh: the items query applies its --jq to $tmp/items.json, as gh does per page.
# ponytail: system jq stands in for gh's gojq (now|todate checked live); run gojq here if they ever differ.
cat >"$tmp/bin/gh" <<EOF2
#!/usr/bin/env bash
case "\$1 \$2" in
  "repo view") echo o/r ;;
  "api graphql") while [[ \$1 != --jq ]]; do shift; done; jq -r "\$2" "$tmp/items.json" ;;
  *) echo "unexpected gh \$*" >&2; exit 1 ;;
esac
EOF2
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

cd "$tmp/repo" && git init -q
cache=$tmp/repo/.git/andboson-flow; mkdir -p "$cache"
echo PROJ >"$cache/project"; printf 'F\tO\tTodo\n' >"$cache/status"

# item N STATE CLOSED_DAYS_AGO [REASON] [REPO] [COLUMN] [OPEN_PR] [COMMENT]: one project item, closed that
# many days ago (- = open), in COLUMN (default Done when closed, Todo when open), closed by OPEN_PR if given,
# with one comment COMMENT if given
item() {
  jq -n --argjson n "$1" --arg s "$2" --arg d "$3" --arg r "${4:-COMPLETED}" --arg repo "${5:-o/r}" --arg col "${6:-}" --arg pr "${7:-}" --arg cm "${8:-}" '{
    id: "PVTI_item\($n)", updatedAt: "2026-01-\($n + 100 | tostring | .[1:])T00:00:00Z",
    status: {name: (if $col != "" then $col elif $s == "OPEN" then "Todo" else "Done" end)},
    content: {number: $n, title: "Issue \($n)", state: $s, stateReason: (if $s == "OPEN" then null else $r end),
      updatedAt: "2026-02-\($n + 100 | tostring | .[1:])T00:00:00Z",
      closedAt: (if $d == "-" then null else (now - ($d | tonumber) * 86400 | todate) end),
      repository: {nameWithOwner: $repo}, labels: {nodes: []}, comments: {nodes: (if $cm == "" then [] else [{body: $cm}] end)},
      closedByPullRequestsReferences: {nodes: (if $pr == "" then [] else [{number: ($pr | tonumber), state: "OPEN",
        isDraft: false, reviewDecision: null, commits: {nodes: []}}] end)}}}'
}
board() { jq -s '{data: {node: {items: {nodes: .}}}}' >"$tmp/items.json"; out=$("$src/board.sh"); }

fail=0
bad() { echo "FAIL: $1"; echo "$out"; fail=1; }

# board order: open, old closed, recent closed, old not-planned, reopened with an old closedAt,
# old closed off Done, old closed with an open PR, open, another repo's issue
board < <(item 5 OPEN -; item 3 CLOSED 8; item 2 CLOSED 1; item 4 CLOSED 30 NOT_PLANNED; item 7 OPEN 30
  item 8 CLOSED 20 "" o/r "In Progress"; item 9 CLOSED 20 "" o/r Done 90; item 1 OPEN - "" o/r "" "" $'## Agent Brief\n\n**Category:** bug'
  item 6 OPEN - "" o/other; item 10 OPEN - "" o/r "" "" "see the Agent Brief on #1"; item 11 CLOSED 1 "" o/r "" "" '# Agent Brief')

[[ $out != *PVTI_* ]] || bad "stdout has item ids"
[[ $(cut -f8 "$cache/board.tsv" | tr '\n' ' ') == 'PVTI_item5 PVTI_item3 PVTI_item2 PVTI_item4 PVTI_item7 PVTI_item8 PVTI_item9 PVTI_item1 PVTI_item10 PVTI_item11 ' ]] || bad "board.tsv lost items or ids: $(cat "$cache/board.tsv")"
[[ $(awk -F'\t' '{print NF}' "$cache/board.tsv" | sort -u) == 10 ]] || bad "board.tsv not 10 columns"
want=$(printf '%s\n' \
  $'5\tOPEN\tTodo\t-\t-\t-\t2026-02-05T00:00:00Z\t2026-01-05T00:00:00Z\tIssue 5' \
  $'2\tCLOSED\tDone\t-\t-\t-\t2026-02-02T00:00:00Z\t-\tIssue 2' \
  $'7\tOPEN\tTodo\t-\t-\t-\t2026-02-07T00:00:00Z\t2026-01-07T00:00:00Z\tIssue 7' \
  $'8\tCLOSED\tIn Progress\t-\t-\t-\t2026-02-08T00:00:00Z\t-\tIssue 8' \
  $'9\tCLOSED\tDone\t-\t#90:ready:nochecks:-\t-\t2026-02-09T00:00:00Z\t-\tIssue 9' \
  $'1\tOPEN\tTodo\t-\t-\tbrief\t2026-02-01T00:00:00Z\t2026-01-01T00:00:00Z\tIssue 1' \
  $'10\tOPEN\tTodo\t-\t-\t-\t2026-02-10T00:00:00Z\t2026-01-10T00:00:00Z\tIssue 10' \
  $'11\tCLOSED\tDone\t-\t-\t-\t2026-02-11T00:00:00Z\t-\tIssue 11' \
  'closed: 2 older than 7 days')
[[ $out == "$want" ]] || bad "stdout: want
$want"

# no old closed issues: no summary line
board < <(item 2 CLOSED 6; item 1 OPEN -)
[[ $out != *closed:* && $(wc -l <<<"$out") == 2 ]] || bad "summary line without old issues"

[[ $fail == 0 ]] && echo "ok"
exit $fail
