#!/usr/bin/env bash
# Checks the flow skills read issues with issue.sh, never a bare `gh issue view`.
# Run: ./skills.test.sh
# shellcheck disable=SC2016  # backticks are Markdown
set -euo pipefail
skills=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
step() { grep -m1 "^1\. \*\*$2\.\*\*" "$skills/$1/SKILL.md"; }
for s in "implement Start" "triage Context"; do
  read -r skill name <<<"$s"
  step "$skill" "$name" | grep -qF '`../flow/scripts/issue.sh N`' \
    || { echo "FAIL: $skill's $name step doesn't read the issue with ../flow/scripts/issue.sh N"; fail=1; }
done
if bare=$(grep -rn --exclude=skills.test.sh "gh issue view" "$(dirname "$skills")" | grep -v -- '--json'); then
  echo "FAIL: bare gh issue view:"; echo "$bare"; fail=1
fi
[[ $fail == 0 ]] && echo "ok"
exit $fail
