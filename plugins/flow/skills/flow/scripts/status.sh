#!/usr/bin/env bash
# Sets the flow/review status on the checked-out head, so an agent never retypes a SHA
# (they come out mangled). The description is cut to GitHub's 140 characters.
# Usage: status.sh pending|success|failure|error "<why>"
set -euo pipefail
case ${1:-} in pending|success|failure|error) ;; *) echo "usage: status.sh pending|success|failure|error <why>" >&2; exit 2 ;; esac
sha=$(git rev-parse HEAD)
gh api -X POST "repos/{owner}/{repo}/statuses/$sha" -f context=flow/review -f state="$1" -f description="${2:0:140}" >/dev/null
echo "flow/review $1 on $sha"
