#!/usr/bin/env bash
# Moves issue N's card to COLUMN, using the ids board.sh cached.
# Usage: move.sh N "COLUMN"
set -euo pipefail
here=$(dirname "$0")
. "$here/lib.sh"
n=${1:?usage: move.sh N COLUMN}; col=${2:?usage: move.sh N COLUMN}
item() { awk -F'\t' -v n="$n" '$1 == n { print $8 }' "$dir/board.tsv" 2>/dev/null; }
it=$(item)
[[ -n $it ]] || { "$here/board.sh" >/dev/null; it=$(item); }
[[ -n $it ]] || { echo "#$n is not on the board"; exit 1; }
read -r field opt < <(awk -F'\t' -v c="$col" '$3 == c { print $1, $2 }' "$dir/status") || true
if [[ -z ${opt:-} ]]; then rm -f "$dir/status"; "$here/board.sh" >/dev/null
  read -r field opt < <(awk -F'\t' -v c="$col" '$3 == c { print $1, $2 }' "$dir/status") || true; fi
[[ -n ${opt:-} ]] || { echo "No column \"$col\". Columns: $(cut -f3 "$dir/status" | paste -sd,)"; exit 1; }
gh project item-edit --project-id "$(<"$dir/project")" --id "$it" --field-id "$field" --single-select-option-id "$opt" >/dev/null
echo "#$n → $col"
