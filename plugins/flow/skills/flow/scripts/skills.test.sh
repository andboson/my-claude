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
# #32: as the flow's subagent, implement leaves review to the verify agent; standalone it still reviews
impl() { grep -m1 "^[0-9]\. \*\*$1\.\*\*" "$skills/implement/SKILL.md"; }
need() { grep -qF -- "$2" <<<"$(impl "$1")" || { echo "FAIL: implement's $1 step lacks: $2"; fail=1; }; }
need Review 'Started by `/flow` as its subagent: skip this step'
need Review '`andboson:go-review`'
need Review '`code-review`'
need "Hand over" 'Started by `/flow` as its subagent: the `## Review findings` heading with nothing under it'
need "Hand over" 'the single line `None.`'
if bare=$(grep -rn --exclude=skills.test.sh "gh issue view" "$(dirname "$skills")" | grep -v -- '--json'); then
  echo "FAIL: bare gh issue view:"; echo "$bare"; fail=1
fi
[[ $fail == 0 ]] && echo "ok"
exit $fail
