#!/usr/bin/env bash
# Checks whether ready PR M qualifies for a quick merge: awaiting merge (not a
# draft, no changes requested, CI green, flow/review success on the head), a
# small blast radius and a two-way door. Prints one "pass|fail <item>" line per
# checklist item, then the head commit checked, and "verdict: quick merge" or "verdict: needs review".
# Exits 0 either way.
# With --merge, re-runs the checks and, only on a quick-merge verdict, merges the
# checked head by the first method the repo allows that GitHub accepts: merge
# commit, then squash, then rebase. Run --merge only on the human's pick of
# "Merge PR #M".
# Usage: quick-merge.sh M | quick-merge.sh --merge M
set -euo pipefail

if [[ ${1:-} == --merge ]]; then
  m=${2:?usage: quick-merge.sh --merge M}
  out=$("$0" "$m")
  grep -qx 'verdict: quick merge' <<<"$out" || { printf '%s\nNot merged.\n' "$out"; exit 1; }
  head=$(sed -n 's/^head: //p' <<<"$out")
  for method in $(gh repo view --json mergeCommitAllowed,squashMergeAllowed,rebaseMergeAllowed --jq '
    [if .mergeCommitAllowed then "merge" else empty end, if .squashMergeAllowed then "squash" else empty end,
     if .rebaseMergeAllowed then "rebase" else empty end] | join(" ")'); do
    # a ruleset (linear history, say) can refuse a method the repo allows: try the next
    if gh pr merge "$m" "--$method" --match-head-commit "$head"; then
      echo "#$m merged (--$method)"; exit 0
    fi
  done
  echo "#$m not merged: no allowed merge method succeeded"; exit 1
fi

m=${1:?usage: quick-merge.sh M}
pr=$(gh pr view "$m" --json additions,deletions,changedFiles,files,title,body,commits,baseRefName,headRefOid,isDraft,reviewDecision,statusCheckRollup)
files=$(jq -r '.files[].path' <<<"$pr")
verdict="quick merge"
# none ITEM REGEX [-i]: passes when no line of stdin matches REGEX
none() {
  if grep -qE ${3:+"$3"} "$2"; then echo "fail $1"; verdict="needs review"; else echo "pass $1"; fi
}

echo "Awaiting merge"
# the head may have moved since the human saw the verdict: --merge re-checks it here
none "not a draft" '^true$' <<<"$(jq .isDraft <<<"$pr")"
none "no changes requested" '^CHANGES_REQUESTED$' <<<"$(jq -r '.reviewDecision // ""' <<<"$pr")"
# a check run carries conclusion ("" while running), a status context carries state
# flow/review is the verify agent's status, checked on its own below, not CI
ci=$(jq '[.statusCheckRollup[]? | select(.context != "flow/review")]' <<<"$pr")
red=$(jq -r '[.[] | select((if (.conclusion // "") != "" then .conclusion else .state // "PENDING" end)
  | IN("SUCCESS", "NEUTRAL", "SKIPPED") | not) | .name // .context] | join(", ")' <<<"$ci")
# no checks yet (a head pushed seconds ago) is not green
[[ $(jq length <<<"$ci") -gt 0 ]] || red="no checks reported"
none "CI green${red:+ (not green: $red)}" . <<<"$red"
# the rollup is the head's, so a push after the review leaves this missing
review=$(jq -r '[.statusCheckRollup[]? | select(.context == "flow/review") | .state // "missing" | ascii_downcase][0] // "missing"' <<<"$pr")
[[ $review == success ]] && review=""
none "flow/review success on head${review:+ ($review)}" . <<<"$review"

echo "Small blast radius"
# gh lists at most 100 files; an unlisted one could be CI config or a lockfile
if [[ $(jq '.changedFiles == (.files | length)' <<<"$pr") != true ]]; then
  echo "fail every changed file listed ($(jq -r '"\(.files | length) of \(.changedFiles)"' <<<"$pr"))"
  verdict="needs review"
fi
lines=$(jq '.additions + .deletions' <<<"$pr")
if ((lines <= 200)); then echo "pass ≤ 200 changed lines ($lines)"
else echo "fail ≤ 200 changed lines ($lines)"; verdict="needs review"; fi
none "no CI config changed" \
  '^\.github/|(^|/)(\.gitlab-ci\.yml|\.circleci/|\.travis\.yml|Jenkinsfile|azure-pipelines\.yml|\.buildkite/)' -i <<<"$files"
none "no dependency manifest or lockfile changed" \
  '(^|/)(go\.(mod|sum)|package\.json|[^/]*lock[^/]*\.(json|yaml|yml|toml)|[^/]*\.lock|Cargo\.toml|pyproject\.toml|requirements[^/]*\.txt|Pipfile|Gemfile|composer\.json|pom\.xml|build\.gradle[^/]*)$' -i <<<"$files"
none "no migration files" 'migrat' -i <<<"$files"

echo "Two-way door"
# a type with "!" in the title or a commit headline, or a BREAKING CHANGE footer
none "not a breaking change (title, body, commits)" '^[a-z]+(\([^)]*\))?!:|^BREAKING[ -]CHANGE:' \
  < <(jq -r '.title, .body, .commits[].messageHeadline, .commits[].messageBody' <<<"$pr")
if grep -qiE '(^|/)CHANGELOG[^/]*$' <<<"$files"; then
  none "no breaking CHANGELOG entry" '^\+.*breaking' -i < <(gh pr diff "$m" | awk '
    /^diff --git/ { cl = tolower($0) ~ /changelog/ } cl && /^\+[^+]/')
else echo "pass no breaking CHANGELOG entry"; fi
none "no data or schema migration" 'migrat|(^|/)schema\.[a-z]+$|\.sql$' -i <<<"$files"
# ponytail: a base-branch workflow using release tooling counts when a merge can
# start it: on push, pull_request(_target) or workflow_run. Dispatch- and
# schedule-only ones don't; a tag-only push one still fails. Misses a release
# started outside the workflows (a bot)
base=$(jq -r .baseRefName <<<"$pr")
git fetch -q origin "$base" 2>/dev/null || true
if ! git rev-parse -q --verify "origin/$base" >/dev/null; then
  echo "fail merging triggers no release or tag (origin/$base not found)"; verdict="needs review"
else
release=$(git grep -lE 'gh release|create-release|action-gh-release|goreleaser|semantic-release|release-please|changesets/action|git tag|push.*--tags|npm publish' \
  "origin/$base" -- .github/workflows 2>/dev/null | while IFS= read -r f; do
    grep -qE "^[\"']?on[\"']?:.*(push|pull_request|workflow_run)|^[[:space:]]+(push|pull_request(_target)?|workflow_run):" \
      <<<"$(git show "$f")" && echo "${f#*:}"; done || true)
none "merging triggers no release or tag${release:+ (${release//$'\n'/, })}" . <<<"$release"
fi

echo "head: $(jq -r .headRefOid <<<"$pr")"
echo "verdict: $verdict"
