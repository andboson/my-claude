#!/usr/bin/env bash
# Tests move.sh against a stub gh and board.sh in a throwaway git repo. Run: ./move.test.sh
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/scripts" "$tmp/repo"
cp "$src/move.sh" "$src/lib.sh" "$tmp/scripts/"

# stub gh: issues from $tmp/issues/N.json (missing = 404); logs adds and edits to $tmp/log
mkdir "$tmp/issues"
cat >"$tmp/bin/gh" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
  "repo view") echo o/r ;;
  "api repos/o/r/issues/"*) n=\${2##*/}; [[ \$n != 500 ]] || { echo "gh: Server Error (HTTP 502)" >&2; exit 1; }
    f="$tmp/issues/\$n.json"; [[ -f \$f ]] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; jq -r "\${@: -1}" "\$f" ;;
  "api graphql") { echo -n "add "; tr '\n' ' ' <<<"\$*"; echo; } >>"$tmp/log"
    [[ "\$*" != *unarchiveProjectV2Item* ]] || { [[ ! -f "$tmp/unarchfail" ]] || exit 1; exit 0; }
    printf 'NEWITEM\t%s\n' "\$(cat "$tmp/archived" 2>/dev/null || echo false)" ;;
  "project item-edit") [[ ! -f "$tmp/editfail" ]] || { echo "gh: boom" >&2; exit 1; }; echo "edit \$*" >>"$tmp/log" ;;
esac
EOF
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

cd "$tmp/repo" && git init -q
cache=$tmp/repo/.git/andboson-flow; mkdir -p "$cache"
echo PROJ >"$cache/project"
printf 'FIELD\tOPT1\tTo Refine\nFIELD\tOPT2\tIn Progress\n' >"$tmp/status"; cp "$tmp/status" "$cache/status"
# stub board.sh: the cached board is the board; refetches the columns move.sh dropped
printf '#!/usr/bin/env bash\n[[ -s %q ]] || cp %q %q\n' "$cache/status" "$tmp/status" "$cache/status" >"$tmp/scripts/board.sh"
chmod +x "$tmp/scripts/"*.sh
printf '5\trefine\tTo Refine\t\t\t\t\tITEM5\tOn board\n' >"$cache/board.tsv"
issue() { jq -n --arg s "$2" --argjson pr "${3:-null}" '{state: $s, node_id: "NODE", pull_request: $pr}' >"$tmp/issues/$1.json"; }
issue 7 open; issue 8 closed; issue 9 open '{"url": "x"}'

fail=0
run() { : >"$tmp/log"; out=$("$tmp/scripts/move.sh" "$@" 2>&1) && rc=0 || rc=$?; }
bad() { echo "FAIL: $1"; echo "$out"; cat "$tmp/log"; fail=1; }

# on the board: moves it, adds nothing
run 5 "In Progress"
{ [[ $rc == 0 && $out == '#5 → In Progress' ]]; } || bad "on-board move"
{ grep -q 'edit .*--id ITEM5 .*OPT2' "$tmp/log" && ! grep -q '^add' "$tmp/log"; } || bad "on-board edit"

# open issue not on the board: adds it, moves the returned item
run 7 "To Refine"
{ [[ $rc == 0 && $out == $'#7 added to the board\n#7 → To Refine' ]]; } || bad "add output"
{ grep -q '^add .*addProjectV2ItemById' "$tmp/log" && grep -q 'PROJ' "$tmp/log" && grep -q 'NODE' "$tmp/log"; } || bad "add call"
{ grep -q 'edit .*--id NEWITEM .*OPT1' "$tmp/log"; } || bad "edit uses the returned item id"

# archived card: the add returns it archived; it is unarchived before the move
echo true >"$tmp/archived"
run 7 "To Refine"
{ [[ $rc == 0 ]] && grep -q 'item=NEWITEM.*unarchiveProjectV2Item' "$tmp/log" && grep -q 'edit .*--id NEWITEM' "$tmp/log"; } || bad "archived card unarchived"
touch "$tmp/unarchfail"; run 7 "To Refine"
{ [[ $rc != 0 && $out == *"unarchiving it failed"* ]]; } || bad "unarchive failure"
rm "$tmp/unarchfail" "$tmp/archived"
run 7 "To Refine"; { ! grep -q unarchive "$tmp/log"; } || bad "unarchived a live card"

# move fails after an add: says so and exits non-zero; a failed move on the board stays quiet
touch "$tmp/editfail"
run 7 "To Refine"
{ [[ $rc != 0 && $out == *"added to the board without a column"* && $out == *"move.sh 7"* ]]; } || bad "failed move after add"
run 5 "In Progress"
{ [[ $rc != 0 && $out != *"without a column"* ]]; } || bad "failed move on board"
rm "$tmp/editfail"

# several projects: board.sh's message comes through, exit code kept
mv "$tmp/scripts/board.sh" "$tmp/board.ok"
printf '#!/usr/bin/env bash\necho "Expected one project, found: two"; exit 2\n' >"$tmp/scripts/board.sh"; chmod +x "$tmp/scripts/board.sh"
rm "$cache/status"; run 7 "To Refine"
{ [[ $rc == 2 && $out == *"Expected one project"* ]]; } || bad "several projects"
mv "$tmp/board.ok" "$tmp/scripts/board.sh"; cp "$tmp/status" "$cache/status"

# closed issue, PR, unknown number: non-zero, nothing added or moved
for n in 8 9 404; do
  run "$n" "To Refine"
  { [[ $rc != 0 && $out == *"#$n is not on the board"* ]]; } || bad "#$n refused"
  { [[ ! -s $tmp/log ]]; } || bad "#$n touched the board"
done
run 8 "To Refine"; { [[ $out == *closed* ]]; } || bad "closed reason"
run 9 "To Refine"; { [[ $out == *"pull request"* ]]; } || bad "PR reason"
run 404 "To Refine"; { [[ $out == *"no issue"* ]]; } || bad "missing reason"

# a failed lookup isn't reported as a missing issue
run 500 "To Refine"
{ [[ $rc != 0 && $out == *"HTTP 502"* && $out != *"no issue"* && ! -s $tmp/log ]]; } || bad "lookup failure"

# unknown column: unchanged message, nothing added
run 7 "Nope"
{ [[ $rc != 0 && $out == 'No column "Nope". Columns: To Refine,In Progress' && ! -s $tmp/log ]]; } || bad "unknown column"

[[ $fail == 0 ]] && echo "ok"
exit $fail
