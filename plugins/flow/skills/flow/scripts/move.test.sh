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
  "api graphql") { echo -n "add "; tr '\n' ' ' <<<"\$*"; echo; } >>"$tmp/log"; echo NEWITEM ;;
  "project item-edit") echo "edit \$*" >>"$tmp/log" ;;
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
