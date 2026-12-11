#!/usr/bin/env bash
# Checks whether ready PR M qualifies for a quick merge: awaiting merge (not a
# draft, no changes requested, CI green, flow/review success on the head), a
# small blast radius and a two-way door. Prints one "pass|fail <item>" line per
# checklist item, then the head commit checked, the repo's quick-merge mode
# ("mode: automatic" when .flow.yml at the root of the PR's head commit sets quick_merge: automatic,
# or, still, AGENTS.md or CLAUDE.md there holds the line "flow quick merge: automatic"; see
# settings.sh; else "mode: suggest"), and "verdict: quick merge"
# or "verdict: needs review". Exits 0 either way.
# With --merge, re-runs the checks and, only on a quick-merge verdict, merges the
# checked head by the first method the repo allows that GitHub accepts: merge
# commit, then squash, then rebase. Then prints the method, the merge commit and
# the command that reverts it, and moves the card of each issue the PR closes to
# Done ("#N → Done", or a warning that keeps the exit status). Run --merge only
# on the human's pick of "Merge PR #M".
# With --merge --announce, the automatic merge: refuses unless the mode is
# automatic, merges as --merge does, then posts the "Merged automatically by flow"
# comment on the PR. --merge --pickup is pickup's merge of a small-lane PR: the same
# in either mode, since running pickup is the human's standing yes (ADR 0005).
# ponytail: --pickup trusts its caller to have checked the small lane, since a brief
# has no machine-readable lane field; add one and check it here if a misread merges.
# Usage: quick-merge.sh M | quick-merge.sh --merge [--announce|--pickup] M
set -euo pipefail
. "$(dirname "$0")/settings.sh"

if [[ ${1:-} == --merge ]]; then
  announce="" anymode=""
  case ${2:-} in --announce) announce=1; shift ;; --pickup) announce=1 anymode=1; shift ;; esac
  (($# == 2)) || { echo "usage: quick-merge.sh --merge [--announce|--pickup] M" >&2; exit 2; }
  m=$2
  out=$("$0" "$m")
  grep -qx 'verdict: quick merge' <<<"$out" || { printf '%s\nNot merged.\n' "$out"; exit 1; }
  if [[ -n $announce && -z $anymode ]] && ! grep -qx 'mode: automatic' <<<"$out"; then
    printf '%s\nNot merged: the mode is not automatic.\n' "$out"; exit 1
  fi
  head=$(sed -n 's/^head: //p' <<<"$out")
  for method in $(gh repo view --json mergeCommitAllowed,squashMergeAllowed,rebaseMergeAllowed --jq '
    [if .mergeCommitAllowed then "merge" else empty end, if .squashMergeAllowed then "squash" else empty end,
     if .rebaseMergeAllowed then "rebase" else empty end] | join(" ")'); do
    # a ruleset (linear history, say) can refuse a method the repo allows: try the next
    if gh pr merge "$m" "--$method" --match-head-commit "$head"; then
      # the merge is done: nothing after this may fail the run
      sha=$(gh pr view "$m" --json mergeCommit | jq -r '.mergeCommit.oid // ""') || sha=""
      if [[ -z $sha ]]; then
        # a merge queue takes the PR without merging it yet: nothing to announce
        printf '#%s queued, not merged yet (--%s)\nmethod: %s\nmerge commit: none yet\n' "$m" "$method" "$method"; exit 0
      fi
      case $method in
        merge) revert="git revert -m 1 $sha" ;;
        squash) revert="git revert $sha" ;;
        # a rebase replays the PR's non-merge commits onto the base, the last one at $sha
        # ponytail: GitHub lists at most 250 PR commits, and a commit already on the
        # base is dropped from the replay; either makes this revert miss or overshoot
        rebase)
          n=$(gh api --paginate "repos/{owner}/{repo}/pulls/$m/commits?per_page=100" \
            --jq '.[] | select(.parents | length == 1) | .sha' | wc -l) || n=0
          revert="git revert $sha"
          for ((i = 1; i < n; i++)); do revert+=" $sha~$i"; done ;;
      esac
      printf '#%s merged (--%s)\nmethod: %s\nmerge commit: %s\nrevert: %s\n' "$m" "$method" "$method" "$sha" "$revert"
      # the board's Item closed workflow may be off: move each closed issue's card here
      # gh pr view has no closingIssuesReferences before gh 2.6x: ask GraphQL; keep this repo's issues only,
      # and none when the base isn't the default branch, since then merging closes no issue
      # ponytail: first 50 closing issues only; paginate if a PR ever closes more
      closing() { # "N STATE" per issue; asks again while one is open: GitHub closes them a moment after the merge
        local out try
        for try in 1 2 3 4 5; do
          # shellcheck disable=SC2016  # $ in the quoted GraphQL and jq is theirs, not the shell's
          out=$(gh api graphql -F owner='{owner}' -F name='{repo}' -F n="$m" -f query='
            query($owner: String!, $name: String!, $n: Int!) { repository(owner: $owner, name: $name) {
              nameWithOwner defaultBranchRef { name } pullRequest(number: $n) { baseRefName closingIssuesReferences(first: 50) {
                nodes { number state repository { nameWithOwner } } } } } }' \
            --jq '.data.repository as $r | select($r.pullRequest.baseRefName == $r.defaultBranchRef.name)
              | $r.pullRequest.closingIssuesReferences.nodes[]
              | select(.repository.nameWithOwner == $r.nameWithOwner) | "\(.number) \(.state)"') || return 1
          [[ $out == *" OPEN"* && $try -lt 5 ]] || break
          sleep 2
        done
        echo "$out"
      }
      if closes=$(closing); then
        while read -r n state; do
          [[ -n $n ]] || continue # no closing issue: one empty line
          # an issue the merge left open has no Done card; move.sh would add it to the board
          if [[ $state != CLOSED ]]; then echo "warning: #$n is still open: its card was not moved"; continue; fi
          "$(dirname "$0")/move.sh" "$n" Done </dev/null || echo "warning: #$n's card was not moved to Done"
        done <<<"$closes"
      else echo "warning: the issues PR #$m closes were not found; their cards were not moved to Done"; fi
      if [[ -n $announce ]]; then
        gh pr comment "$m" --body "Merged automatically by flow: quick merge passed (awaiting merge, small blast radius, two-way door) on $head. Revert: $revert." \
          || echo "warning: the merge announcement was not posted"
      fi
      exit 0
    fi
  done
  echo "#$m not merged: no allowed merge method succeeded"; exit 1
fi

m=${1:?usage: quick-merge.sh M}
pr=$(gh pr view "$m" --json changedFiles,files,title,body,commits,baseRefName,headRefOid,isDraft,reviewDecision,statusCheckRollup)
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
none "no CI config changed" \
  '^\.github/|(^|/)(\.gitlab-ci\.yml|\.circleci/|\.travis\.yml|Jenkinsfile|azure-pipelines\.yml|\.buildkite/)' -i <<<"$files"
# the same file sets the security scan runs on
# ponytail: by name, so a change to only a linked Dockerfile's target passes; resolve
# the head's links here, as security-scan.sh does, if that matters
scan=$(dirname "$0")/security-scan.sh
# assigned first: a filter that fails inside a here-string would pass its item
deps=$("$scan" deps <<<"$files") || deps="filter failed"
none "no dependency manifest or lockfile changed" . <<<"$deps"
docker=$("$scan" dockerfiles <<<"$files") || docker="filter failed"
none "no Dockerfile changed" . <<<"$docker"
none "no migration files" 'migrat' -i <<<"$files"

echo "Two-way door"
# a type with "!" in the title or a commit headline, or a BREAKING CHANGE footer
none "not a breaking change (title, body, commits)" '^[a-z]+(\([^)]*\))?!:|^BREAKING[ -]CHANGE:' \
  < <(jq -r '.title, .body, .commits[].messageHeadline, .commits[].messageBody' <<<"$pr")
if grep -qiE '(^|/)CHANGELOG[^/]*$' <<<"$files"; then
  # a diff gh can't read (over GitHub's size limit, say) can't be checked: fail it
  if d=$(gh pr diff "$m"); then
    none "no breaking CHANGELOG entry" '^\+.*breaking' -i < <(awk '
      /^diff --git/ { cl = tolower($0) ~ /changelog/ } cl && /^\+[^+]/' <<<"$d")
  else echo "fail no breaking CHANGELOG entry (diff unreadable)"; verdict="needs review"; fi
else echo "pass no breaking CHANGELOG entry"; fi
none "no data or schema migration" 'migrat|(^|/)schema\.[a-z]+$|\.sql$' -i <<<"$files"
# ponytail: a base-branch workflow using release tooling counts when a merge can
# start it: on push, pull_request(_target) or workflow_run. Dispatch- and
# schedule-only ones don't; a tag-only push one still fails. Misses a release
# started outside the workflows (a bot). Only the top-level `on:` block is read,
# so a job's `push: true` input is no trigger
base=$(jq -r .baseRefName <<<"$pr")
git fetch -q origin "$base" 2>/dev/null || true
if ! git rev-parse -q --verify "origin/$base" >/dev/null; then
  echo "fail merging triggers no release or tag (origin/$base not found)"; verdict="needs review"
else
release=$(git grep -lE 'gh release|create-release|action-gh-release|goreleaser|semantic-release|release-please|changesets/action|git tag|push.*--tags|npm publish' \
  "origin/$base" -- .github/workflows 2>/dev/null | while IFS= read -r f; do
    grep -qE "^[\"']?on[\"']?:.*(push|pull_request|workflow_run)|^[[:space:]]+(push|pull_request(_target)?|workflow_run):" \
      <<<"$(git show "$f" | awk '/^["'"'"']?on["'"'"']?:/ {t=1; print; next} /^[^[:space:]#]/ {t=0} t')" && echo "${f#*:}"; done || true)
none "merging triggers no release or tag${release:+ (${release//$'\n'/, })}" . <<<"$release"
fi

echo "head: $(jq -r .headRefOid <<<"$pr")"
# the setting is read from the PR's head commit, so the checkout the caller happens
# to be on doesn't decide it (see ADR 0014); HEAD when that commit can't be fetched
ref=$(jq -r .headRefOid <<<"$pr")
git cat-file -e "$ref^{commit}" 2>/dev/null || git fetch -q origin "pull/$m/head" 2>/dev/null || true
git cat-file -e "$ref^{commit}" 2>/dev/null || ref=HEAD
if [[ $(base_setting "$ref" quick_merge) == automatic ]]; then echo "mode: automatic"; else echo "mode: suggest"; fi
echo "verdict: $verdict"
