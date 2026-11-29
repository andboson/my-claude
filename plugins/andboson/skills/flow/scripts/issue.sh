#!/usr/bin/env bash
# Prints issue N's body and comments, from this clone's cache while the issue is unchanged.
# With SINCE (the updatedAt you already read), prints only "unchanged" when nothing changed.
# Usage: issue.sh N [SINCE]
set -euo pipefail
. "$(dirname "$0")/lib.sh"
n=${1:?usage: issue.sh N [SINCE]}
upd=$(gh issue view "$n" --json updatedAt -q .updatedAt)
if [[ $upd == "${2:-}" ]]; then echo "#$n unchanged since $upd"; exit 0; fi
f=$dir/issue-$n.md
if [[ -s $f && $(head -1 "$f") == "updatedAt: $upd" ]]; then cat "$f"; exit 0; fi
gh issue view "$n" --json number,title,state,labels,body,comments,updatedAt --jq '
  "updatedAt: \(.updatedAt)\n# #\(.number) \(.title) [\(.state)] labels: \([.labels[].name] | join(","))\n\n\(.body)\n"
  + ([.comments[] | "\n--- comment by \(.author.login) at \(.createdAt)\n\(.body)\n"] | join(""))' | tee "$f"
