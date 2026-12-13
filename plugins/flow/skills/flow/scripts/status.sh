#!/usr/bin/env bash
# Sets the flow/review status on the checked-out head, so an agent never retypes a SHA
# (they come out mangled). The description is cut to GitHub's 140 characters. A HEAD with commits
# GitHub doesn't have (unpushed) can't take a status: it stops and says so, not with GitHub's bare 422.
# Usage: status.sh pending|success|failure|error "<why>"
set -euo pipefail
case ${1:-} in pending|success|failure|error) ;; *) echo "usage: status.sh pending|success|failure|error <why>" >&2; exit 2 ;; esac
sha=$(git rev-parse HEAD)
if ! err=$(gh api -X POST "repos/{owner}/{repo}/statuses/$sha" -f context=flow/review -f state="$1" -f description="${2:0:140}" 2>&1 >/dev/null); then
  up=$(git rev-parse -q --verify '@{u}' 2>/dev/null) && ahead=$(git rev-list --count "$up..HEAD") && ((ahead > 0)) &&
    echo "failure: HEAD $sha has $ahead unpushed commit(s), so GitHub has no such commit: push them, or check out the PR head and set the status there" >&2 && exit 1
  echo "$err" >&2; exit 1
fi
echo "flow/review $1 on $sha"
