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
# #52: the quick-merge mode is stated where the merge gate is
section() { awk -v h="## $2" '$0 == h { on = 1; next } on && /^## / { exit } on' "$skills/$1/SKILL.md"; }
has() { grep -qF -- "$3" <<<"$(section "$1" "$2")" || { echo "FAIL: $1's $2 section lacks: $3"; fail=1; }; }
has flow Gates '`flow quick merge: automatic`'
has flow Authorization 'automatic mode'
has flow "Quick merge" '`scripts/quick-merge.sh --merge --announce M`'
has flow "Quick merge" 'Merged automatically by flow'
has flow '`/flow pickup`' '`scripts/quick-merge.sh --merge --announce M`'
has flow '`/flow` with no issue' '`scripts/quick-merge.sh --merge --announce M`'
for t in '"When a PR passes quick merge, should flow merge it?"' '`pass quick merge: suggest`' 'flow quick merge: automatic'; do
  grep -qF -- "$t" "$skills/init/SKILL.md" || { echo "FAIL: init lacks: $t"; fail=1; }
done
if bare=$(grep -rn --exclude=skills.test.sh "gh issue view" "$(dirname "$skills")" | grep -v -- '--json'); then
  echo "FAIL: bare gh issue view:"; echo "$bare"; fail=1
fi
[[ $fail == 0 ]] && echo "ok"
exit $fail
