#!/usr/bin/env bash
# Tests quick-merge.sh against a stub gh and a throwaway git repo. Run: ./quick-merge.test.sh
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/repo" "$tmp/scripts"
cp "$src/quick-merge.sh" "$src/security-scan.sh" "$src/settings.sh" "$tmp/scripts/"; script=$tmp/scripts/quick-merge.sh
# stub move.sh: logs each move to $tmp/moved; refuses the issues listed in $tmp/nomove
cat >"$tmp/scripts/move.sh" <<EOF
#!/usr/bin/env bash
grep -qx "\$1" "$tmp/nomove" 2>/dev/null && { echo "#\$1 is not on the board and wasn't added: it is closed"; exit 1; }
echo "\$1 \$2" >>"$tmp/moved"; echo "#\$1 → \$2"
EOF
chmod +x "$tmp/scripts/move.sh"

# stub gh: answers from $tmp/pr.json, $tmp/diff and $tmp/repo.json; logs merges and comments
cat >"$tmp/bin/gh" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
  "pr view") cat "$tmp/pr.json" ;;
  "pr diff") cat "$tmp/diff" ;;
  "repo view") jq -r "\${@: -1}" "$tmp/repo.json" ;;
  "pr merge") grep -qx -- "\$4" "$tmp/reject" 2>/dev/null && exit 1; echo "\$*" >"$tmp/merged" ;;
  "pr comment") [[ -e "$tmp/nocomment" ]] && exit 1; echo "\$*" >"$tmp/comment" ;;
  "api --paginate") jq -r "\${@: -1}" "$tmp/commits.json" ;;
  "api graphql") [[ " \$* " == *" n=7 "* && " \$* " == *" owner={owner} "* && " \$* " == *" name={repo} "* ]] || exit 1
    jq -r '{data: {repository: {nameWithOwner: "o/r", defaultBranchRef: {name: "main"}, pullRequest: {baseRefName: (env.gqlbase // .baseRefName), closingIssuesReferences: {nodes: .closingIssuesReferences}}}}}' "$tmp/pr.json" | jq -r "\${@: -1}" ;;
esac
EOF
chmod +x "$tmp/bin/gh"
# stub sleep: no wait; closes every closing issue when $tmp/closelater exists
cat >"$tmp/bin/sleep" <<EOF
#!/usr/bin/env bash
[[ -e "$tmp/closelater" ]] && jq '.closingIssuesReferences |= map(.state = "CLOSED")' "$tmp/pr.json" >"$tmp/q" && mv "$tmp/q" "$tmp/pr.json"
exit 0
EOF
chmod +x "$tmp/bin/sleep"
export PATH="$tmp/bin:$PATH"

cd "$tmp/repo"
git init -q && git config user.email t@t && git config user.name t && git config core.autocrlf false
mkdir -p .github/workflows
printf 'on:\n  pull_request:\n  push:\n    branches: [main]\njobs: {}\n' >.github/workflows/ci.yml
git add . && git commit -qm init && git update-ref refs/remotes/origin/main HEAD

rev='{"context":"flow/review","state":"SUCCESS"}'
green='[{"name":"test","conclusion":"SUCCESS"},{"context":"ext","state":"SUCCESS"},'"$rev"']'
pr() { # pr ADDITIONS FILES... (additions only size the PR, which no item judges) ; title, PR body, commit body, file count, draft, review, checks
  # from $title $prbody $body $changed $draft $review $checks
  jq -n --argjson a "$1" --arg t "${title:-feat(flow): small}" --arg pb "${prbody:-}" --arg b "${body:-}" \
    --argjson c "${changed:-$(($# - 1))}" --argjson d "${draft:-false}" --arg r "${review:-}" \
    --argjson k "${checks:-$green}" --argjson n "${ncommits:-1}" --arg h "${headoid:-abc123}" --argjson cl "${closes:-[]}" --argjson op "${open:-[]}" \
    '{additions: $a, deletions: 0, title: $t, body: $pb, baseRefName: "main", headRefOid: $h,
      isDraft: $d, reviewDecision: $r, statusCheckRollup: $k, mergeCommit: {oid: "def456"}, closingIssuesReferences: ($cl | map({number: ., state: (if . as $i | $op | index($i) then "OPEN" else "CLOSED" end), repository: {nameWithOwner: "o/r"}})),
      changedFiles: $c, files: ($ARGS.positional | map({path: .})),
      commits: [range($n) | {messageHeadline: $t, messageBody: $b}]}' --args "${@:2}" >"$tmp/pr.json"
}
fail=0
expect() { # expect VERDICT [FAILING-ITEM]
  out=$("$script" 7)
  if ! grep -qx "verdict: $1" <<<"$out" || { [[ -n ${2:-} ]] && ! grep -q "^fail $2" <<<"$out"; }; then
    echo "FAIL ($1 ${2:-}):"; echo "$out"; fail=1
  fi
}

pr 10 src/a.go;                                  expect "quick merge"
draft=true pr 10 src/a.go;                       expect "needs review" "not a draft"
review=CHANGES_REQUESTED pr 10 src/a.go;         expect "needs review" "no changes requested"
checks='[{"name":"test","conclusion":"FAILURE"}]' pr 10 src/a.go; expect "needs review" "CI green (not green: test)"
checks='[{"name":"test","status":"IN_PROGRESS","conclusion":""}]' pr 10 src/a.go; expect "needs review" "CI green (not green: test)"
checks='[{"context":"ext","state":"PENDING"}]' pr 10 src/a.go; expect "needs review" "CI green (not green: ext)"
checks='[{"name":"lint","conclusion":"SKIPPED"},'"$rev"']' pr 10 src/a.go; expect "quick merge"
checks='[]' pr 10 src/a.go;                      expect "needs review" "CI green (not green: no checks reported)"
# flow/review is the independent review's own item, not CI
checks="[$rev]" pr 10 src/a.go;                  expect "needs review" "CI green (not green: no checks reported)"
checks='[{"name":"test","conclusion":"SUCCESS"}]' pr 10 src/a.go; expect "needs review" "flow/review success on head (missing)"
checks='[{"name":"test","conclusion":"SUCCESS"},{"context":"flow/review","state":"PENDING"}]' pr 10 src/a.go
expect "needs review" "flow/review success on head (pending)"
checks='[{"name":"test","conclusion":"SUCCESS"},{"context":"flow/review","state":"FAILURE"}]' pr 10 src/a.go
expect "needs review" "flow/review success on head (failure)"
out=$("$script" 7); grep -q '^pass CI green$' <<<"$out" || { echo "FAIL a failed review counted as red CI:"; echo "$out"; fail=1; }
pr 10 src/a.go; out=$("$script" 7); grep -qx 'pass flow/review success on head' <<<"$out" || { echo "FAIL no review pass line:"; echo "$out"; fail=1; }
# size is not blast radius: a big PR passing every other item quick-merges
pr 1000 src/a.go;                                expect "quick merge"
grep -q 'changed lines' <<<"$out" && { echo "FAIL size line printed:"; echo "$out"; fail=1; }
pr 10 .github/workflows/ci.yml;                  expect "needs review" "no CI config changed"
pr 10 go.sum;                                    expect "needs review" "no dependency manifest"
pr 10 web/pnpm-lock.yaml;                        expect "needs review" "no dependency manifest"
for f in Dockerfile Dockerfile.prod docker/app.Dockerfile build/app.dockerfile Containerfile; do
  pr 10 "$f";                                    expect "needs review" "no Dockerfile changed"
done
pr 10 docs/dockerfile-notes.md;                  expect "quick merge"
pr 10 gradle.lockfile;                           expect "needs review" "no dependency manifest"
# a file-set filter that can't run fails its items, never passes them
chmod -x "$tmp/scripts/security-scan.sh"
pr 10 go.sum 2>/dev/null;                        expect "needs review" "no dependency manifest" 2>/dev/null
expect "needs review" "no Dockerfile changed" 2>/dev/null
chmod +x "$tmp/scripts/security-scan.sh"
pr 10 db/migrations/001_init.sql;                expect "needs review" "no migration files"
pr 10 db/schema.sql;                             expect "needs review" "no data or schema migration"
title='feat(api)!: drop v1' pr 10 src/a.go;      expect "needs review" "not a breaking change"
body='BREAKING CHANGE: v1 is gone' pr 10 src/a.go; expect "needs review" "not a breaking change"
prbody=$'Drops v1.\n\nBREAKING CHANGE: v1 is gone' pr 10 src/a.go; expect "needs review" "not a breaking change"
title='fix(ui): avoid a breaking change in tooltip' pr 10 src/a.go; expect "quick merge"
changed=101 pr 10 src/a.go;                      expect "needs review" "every changed file listed (1 of 101)"
printf 'diff --git a/CHANGELOG.md b/CHANGELOG.md\n+++ b/CHANGELOG.md\n+- **Breaking:** drop v1\n' >"$tmp/diff"
pr 10 CHANGELOG.md;                              expect "needs review" "no breaking CHANGELOG entry"
printf 'diff --git a/CHANGELOG.md b/CHANGELOG.md\n+++ b/CHANGELOG.md\n+- add quick merge\n' >"$tmp/diff"
pr 10 CHANGELOG.md;                              expect "quick merge"
rm "$tmp/diff"  # the stub's gh pr diff now fails, as GitHub does over its size limit
pr 10 CHANGELOG.md;                              expect "needs review" "no breaking CHANGELOG entry (diff unreadable)"


# --merge picks merge commit, then squash, then rebase, on the checked head, and prints
# the method, the merge commit and the revert command that undoes that method
ncommits=2 pr 10 src/a.go
# a rebase drops the PR's merge commits, so its revert skips them
echo '[{"sha":"c1","parents":[{}]},{"sha":"m1","parents":[{},{}]},{"sha":"c2","parents":[{}]}]' >"$tmp/commits.json"
for c in '{"mergeCommitAllowed":true,"squashMergeAllowed":true,"rebaseMergeAllowed":true}|merge|git revert -m 1 def456' \
         '{"mergeCommitAllowed":false,"squashMergeAllowed":true,"rebaseMergeAllowed":true}|squash|git revert def456' \
         '{"mergeCommitAllowed":false,"squashMergeAllowed":false,"rebaseMergeAllowed":true}|rebase|git revert def456 def456~1'; do
  IFS='|' read -r allowed method revert <<<"$c"
  echo "$allowed" >"$tmp/repo.json"; rm -f "$tmp/merged" "$tmp/comment"
  out=$("$script" --merge 7)
  [[ $(<"$tmp/merged") == "pr merge 7 --$method --match-head-commit abc123" ]] || { echo "FAIL merge method $method: $(<"$tmp/merged")"; fail=1; }
  for l in "method: $method" "merge commit: def456" "revert: $revert"; do
    grep -qxF "$l" <<<"$out" || { echo "FAIL $method output lacks '$l':"; echo "$out"; fail=1; }
  done
  # the human's pick posts no announcement
  [[ ! -e $tmp/comment ]] || { echo "FAIL --merge commented: $(<"$tmp/comment")"; fail=1; }
done
echo '{"mergeCommitAllowed":false,"squashMergeAllowed":false,"rebaseMergeAllowed":false}' >"$tmp/repo.json"
rm -f "$tmp/merged"
if "$script" --merge 7 >/dev/null || [[ -e $tmp/merged ]]; then echo "FAIL merged with no method allowed"; fail=1; fi

# a ruleset refusing merge commits falls through to squash
echo '{"mergeCommitAllowed":true,"squashMergeAllowed":true,"rebaseMergeAllowed":false}' >"$tmp/repo.json"
echo --merge >"$tmp/reject"; rm -f "$tmp/merged"
"$script" --merge 7 >/dev/null
[[ $(<"$tmp/merged") == "pr merge 7 --squash --match-head-commit abc123" ]] || { echo "FAIL fallback: $(<"$tmp/merged")"; fail=1; }
rm "$tmp/reject"

# --merge refuses a PR that no longer passes
rm -f "$tmp/merged"; pr 10 go.sum
if "$script" --merge 7 >/dev/null || [[ -e $tmp/merged ]]; then echo "FAIL merged a needs-review PR"; fail=1; fi

# --merge refuses a PR whose head has no flow/review success
rm -f "$tmp/merged"; checks='[{"name":"test","conclusion":"SUCCESS"}]' pr 10 src/a.go
if "$script" --merge 7 >/dev/null || [[ -e $tmp/merged ]]; then echo "FAIL merged an unreviewed head"; fail=1; fi

# mode: suggest unless AGENTS.md or CLAUDE.md on the base branch holds the exact setting line
onbase() { git add -A && git commit -qm setting && git update-ref refs/remotes/origin/main HEAD; }
mode() { # mode MODE CASE
  out=$("$script" 7); grep -qx "mode: $1" <<<"$out" || { echo "FAIL $2, mode:"; echo "$out"; fail=1; }
}
pr 10 src/a.go
mode suggest "no setting"
echo 'flow quick merge: automatic' >AGENTS.md
mode suggest "setting only in the checkout, not on the base branch"
echo '`flow quick merge: automatic`' >AGENTS.md; onbase
mode suggest "inexact setting line"
for f in AGENTS.md CLAUDE.md; do
  rm -f AGENTS.md CLAUDE.md; printf '# Repo\r\n\r\nflow quick merge: automatic\r\n' >"$f"; onbase
  mode automatic "setting in $f (CRLF)"
done

# #81: quick_merge in .flow.yml on the base branch; the old line is the fallback, the file wins
rm -f AGENTS.md CLAUDE.md; onbase
printf 'quick_merge: automatic\n' >.flow.yml
mode suggest ".flow.yml only in the checkout, not on the base branch"
onbase; mode automatic ".flow.yml on the base branch"
printf '# flow\r\n\r\nboard: github\r\nquick_merge: automatic # we trust CI\r\n' >.flow.yml; onbase
mode automatic ".flow.yml with CRLF, comments and a blank line"
printf 'quick_merge: yes\n' >.flow.yml; onbase
mode suggest "an unknown value"
printf 'quick_merge: suggest\n' >.flow.yml; echo 'flow quick merge: automatic' >AGENTS.md; onbase
mode suggest ".flow.yml wins over the old line"
printf 'board: github\n' >.flow.yml; onbase
mode automatic "the old line when .flow.yml lacks the key"
# the setting comes from the PR's head commit, not from the checkout the caller is on
rm -f .flow.yml AGENTS.md CLAUDE.md; onbase
git checkout -q -b prhead; printf 'quick_merge: automatic\n' >.flow.yml; git add -A; git commit -qm "pr sets it"
prhead=$(git rev-parse HEAD); git checkout -q -; rm -f .flow.yml
pr 10 src/a.go
mode suggest "checkout without the setting, PR head unknown"
headoid=$prhead pr 10 src/a.go
mode automatic "PR head sets it while the checkout does not"
pr 10 src/a.go
rm -f .flow.yml AGENTS.md; printf '# Repo\r\n\r\nflow quick merge: automatic\r\n' >CLAUDE.md; onbase  # the state the tests below expect

# --merge --announce merges and comments, only in automatic mode
echo '{"mergeCommitAllowed":false,"squashMergeAllowed":true,"rebaseMergeAllowed":false}' >"$tmp/repo.json"
rm -f "$tmp/merged" "$tmp/comment"
out=$("$script" --merge --announce 7)
[[ -e $tmp/merged ]] || { echo "FAIL --announce did not merge:"; echo "$out"; fail=1; }
[[ $(<"$tmp/comment") == "pr comment 7 --body Merged automatically by flow: quick merge passed (awaiting merge, small blast radius, two-way door) on abc123. Revert: git revert def456." ]] \
  || { echo "FAIL announcement: $(<"$tmp/comment")"; fail=1; }
# a failing checklist item: no merge, no comment, even in automatic mode
rm -f "$tmp/merged" "$tmp/comment"; checks='[{"name":"test","conclusion":"FAILURE"},'"$rev"']' pr 10 src/a.go
if "$script" --merge --announce 7 >/dev/null || [[ -e $tmp/merged || -e $tmp/comment ]]; then echo "FAIL auto-merged a failing PR"; fail=1; fi
# the announcement failing doesn't fail a merge that went through
rm -f "$tmp/merged"; pr 10 src/a.go; touch "$tmp/nocomment"
out=$("$script" --merge --announce 7) && grep -qx "merge commit: def456" <<<"$out" || { echo "FAIL failed announcement failed the merge:"; echo "$out"; fail=1; }
rm "$tmp/nocomment"
# a merge queue takes the PR without a merge commit: no announcement
rm -f "$tmp/merged" "$tmp/comment"; pr 10 src/a.go; jq '.mergeCommit = null' "$tmp/pr.json" >"$tmp/q" && mv "$tmp/q" "$tmp/pr.json"
out=$("$script" --merge --announce 7)
grep -qx 'merge commit: none yet' <<<"$out" && [[ ! -e $tmp/comment ]] || { echo "FAIL queued merge:"; echo "$out"; fail=1; }
# the flags go before M
if "$script" --merge 7 --announce 2>/dev/null; then echo "FAIL took --announce after M"; fail=1; fi
# suggest mode: --announce refuses before merging
rm -f CLAUDE.md "$tmp/merged" "$tmp/comment"; onbase; pr 10 src/a.go
if "$script" --merge --announce 7 >/dev/null || [[ -e $tmp/merged || -e $tmp/comment ]]; then echo "FAIL auto-merged in suggest mode"; fail=1; fi
# #70: --pickup merges and comments in suggest mode too, and still refuses a needs-review PR
rm -f "$tmp/merged" "$tmp/comment"
out=$("$script" --merge --pickup 7) && [[ -e $tmp/merged ]] || { echo "FAIL --pickup did not merge in suggest mode:"; echo "$out"; fail=1; }
[[ $(<"$tmp/comment") == "pr comment 7 --body Merged automatically by flow: quick merge passed (awaiting merge, small blast radius, two-way door) on abc123. Revert: git revert def456." ]] \
  || { echo "FAIL --pickup announcement: $(<"$tmp/comment")"; fail=1; }
rm -f "$tmp/merged" "$tmp/comment"; pr 10 go.sum
if "$script" --merge --pickup 7 >/dev/null || [[ -e $tmp/merged || -e $tmp/comment ]]; then echo "FAIL --pickup merged a needs-review PR"; fail=1; fi
pr 10 src/a.go

# after a merge, each issue the PR closes has its card moved to Done
echo '{"mergeCommitAllowed":true,"squashMergeAllowed":false,"rebaseMergeAllowed":false}' >"$tmp/repo.json"
moved() { # moved CASE EXPECTED: the moves logged, one "N Done" per line
  [[ $(cat "$tmp/moved" 2>/dev/null) == "$2" ]] || { echo "FAIL $1, moved:"; cat "$tmp/moved" 2>/dev/null || true; echo "$out"; fail=1; }
}
rm -f "$tmp/moved"; closes='[3,4]' pr 10 src/a.go
out=$("$script" --merge 7) && grep -qx '#3 → Done' <<<"$out" && grep -qx '#4 → Done' <<<"$out" || { echo "FAIL no Done lines:"; echo "$out"; fail=1; }
moved "merge" $'3 Done\n4 Done'
# the automatic merge moves them too
rm -f "$tmp/moved"; printf 'flow quick merge: automatic\n' >AGENTS.md; onbase
out=$("$script" --merge --announce 7) || { echo "FAIL --announce with closing issues:"; echo "$out"; fail=1; }
moved "announce" $'3 Done\n4 Done'
rm AGENTS.md; onbase
# an issue of another repo the PR closes is not this board's: no move
rm -f "$tmp/moved"; closes='[3]' pr 10 src/a.go
jq '.closingIssuesReferences += [{number: 9, state: "CLOSED", repository: {nameWithOwner: "o/other"}}]' "$tmp/pr.json" >"$tmp/q" && mv "$tmp/q" "$tmp/pr.json"
out=$("$script" --merge 7) || { echo "FAIL cross-repo closing issue:"; echo "$out"; fail=1; }
moved "cross-repo closing issue" "3 Done"
# a PR into a branch other than the default closes no issue: no move
rm -f "$tmp/moved"; closes='[3]' pr 10 src/a.go
out=$(gqlbase=feat/base "$script" --merge 7) || { echo "FAIL non-default base:"; echo "$out"; fail=1; }
moved "non-default base" ""
# a PR that closes no issue: no move, no warning
rm -f "$tmp/moved"; pr 10 src/a.go
out=$("$script" --merge 7) && ! grep -q warning <<<"$out" || { echo "FAIL no closing issue:"; echo "$out"; fail=1; }
moved "no closing issue" ""
# a failed move warns and keeps the merge's exit 0; the other card still moves
rm -f "$tmp/moved"; echo 3 >"$tmp/nomove"; closes='[3,4]' pr 10 src/a.go
out=$("$script" --merge 7) && grep -qx "warning: #3's card was not moved to Done" <<<"$out" || { echo "FAIL failed move:"; echo "$out"; fail=1; }
moved "failed move" "4 Done"
rm "$tmp/nomove"
# an issue the merge left open is skipped with a note: no add, no move
rm -f "$tmp/moved"; closes='[3,4]' open='[4]' pr 10 src/a.go
out=$("$script" --merge 7) && grep -qx 'warning: #4 is still open: its card was not moved' <<<"$out" || { echo "FAIL open closing issue:"; echo "$out"; fail=1; }
moved "open closing issue" "3 Done"
# an issue GitHub closes a moment after the merge is asked again, then moved
rm -f "$tmp/moved"; touch "$tmp/closelater"; closes='[3,4]' open='[4]' pr 10 src/a.go
out=$("$script" --merge 7) || { echo "FAIL late-closed issue:"; echo "$out"; fail=1; }
moved "late-closed issue" $'3 Done\n4 Done'
rm "$tmp/closelater"
# a failed lookup of the closing issues warns and keeps exit 0
rm -f "$tmp/moved"; pr 10 src/a.go; jq '.closingIssuesReferences = 5' "$tmp/pr.json" >"$tmp/q" && mv "$tmp/q" "$tmp/pr.json"
out=$("$script" --merge 7) && grep -q '^warning: ' <<<"$out" || { echo "FAIL failed lookup:"; echo "$out"; fail=1; }
moved "failed lookup" ""
# refused, failed or queued merges move no card
rm -f "$tmp/moved"; closes='[3]' pr 10 go.sum
"$script" --merge 7 >/dev/null && { echo "FAIL merged a needs-review PR"; fail=1; }
moved "refused merge" ""
closes='[3]' pr 10 src/a.go; echo --merge >"$tmp/reject"
"$script" --merge 7 >/dev/null && { echo "FAIL merged with every method rejected"; fail=1; }
moved "failed merge" ""
rm "$tmp/reject"; jq '.mergeCommit = null' "$tmp/pr.json" >"$tmp/q" && mv "$tmp/q" "$tmp/pr.json"
out=$("$script" --merge 7)
moved "queued merge" ""

# without --merge it never merges
rm -f "$tmp/merged"; pr 10 src/a.go; "$script" 7 >/dev/null
[[ ! -e $tmp/merged ]] || { echo "FAIL check merged"; fail=1; }

printf 'on:\n  push:\n    branches: [main]\njobs:\n  r:\n    steps:\n      - uses: googleapis/release-please-action@v4\n' >.github/workflows/release.yml
git add . && git commit -qm release && git update-ref refs/remotes/origin/main HEAD
pr 10 src/a.go;                                  expect "needs review" "merging triggers no release or tag (.github/workflows/release.yml)"
git rm -q .github/workflows/release.yml
printf 'on:\n  pull_request:\n    types: [closed]\njobs:\n  r:\n    steps:\n      - uses: softprops/action-gh-release@v2\n' >.github/workflows/on-merge.yml
git add . && git commit -qm on-merge && git update-ref refs/remotes/origin/main HEAD
pr 10 src/a.go;                                  expect "needs review" "merging triggers no release or tag (.github/workflows/on-merge.yml)"
git rm -q .github/workflows/on-merge.yml
printf '"on":\n    workflow_dispatch:\n    schedule:\n      - cron: "0 0 * * 1"\njobs:\n  r:\n    steps:\n      - run: goreleaser release\n' >.github/workflows/manual.yml
git add . && git commit -qm manual && git update-ref refs/remotes/origin/main HEAD
pr 10 src/a.go;                                  expect "quick merge"
printf '"on":\n    push:\n      branches: [main]\njobs:\n  r:\n    steps:\n      - run: goreleaser release\n' >.github/workflows/manual.yml
git add . && git commit -qm quoted && git update-ref refs/remotes/origin/main HEAD
pr 10 src/a.go;                                  expect "needs review" "merging triggers no release or tag (.github/workflows/manual.yml)"
printf 'on:\n  release:\n    types: [released]\njobs:\n  r:\n    steps:\n      - run: goreleaser release\n      - uses: docker/build-push-action@v6\n        with:\n          push: true\n' >.github/workflows/manual.yml
git add . && git commit -qm jobinput && git update-ref refs/remotes/origin/main HEAD
pr 10 src/a.go;                                  expect "quick merge"
git update-ref -d refs/remotes/origin/main
pr 10 src/a.go;                                  expect "needs review" "merging triggers no release or tag (origin/main not found)"

((fail == 0)) && echo "all quick-merge tests passed"
exit "$fail"
