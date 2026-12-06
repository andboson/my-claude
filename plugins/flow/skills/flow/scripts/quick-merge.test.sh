#!/usr/bin/env bash
# Tests quick-merge.sh against a stub gh and a throwaway git repo. Run: ./quick-merge.test.sh
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/quick-merge.sh
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/repo"

# stub gh: answers from $tmp/pr.json, $tmp/diff and $tmp/repo.json; logs merges
cat >"$tmp/bin/gh" <<EOF
#!/usr/bin/env bash
case "\$1 \$2" in
  "pr view") cat "$tmp/pr.json" ;;
  "pr diff") cat "$tmp/diff" ;;
  "repo view") jq -r "\${@: -1}" "$tmp/repo.json" ;;
  "pr merge") grep -qx -- "\$4" "$tmp/reject" 2>/dev/null && exit 1; echo "\$*" >"$tmp/merged" ;;
esac
EOF
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

cd "$tmp/repo"
git init -q && git config user.email t@t && git config user.name t
mkdir -p .github/workflows
printf 'on:\n  pull_request:\n  push:\n    branches: [main]\njobs: {}\n' >.github/workflows/ci.yml
git add . && git commit -qm init && git update-ref refs/remotes/origin/main HEAD

rev='{"context":"flow/review","state":"SUCCESS"}'
green='[{"name":"test","conclusion":"SUCCESS"},{"context":"ext","state":"SUCCESS"},'"$rev"']'
pr() { # pr ADDITIONS FILES... (additions only size the PR, which no item judges) ; title, PR body, commit body, file count, draft, review, checks
  # from $title $prbody $body $changed $draft $review $checks
  jq -n --argjson a "$1" --arg t "${title:-feat(flow): small}" --arg pb "${prbody:-}" --arg b "${body:-}" \
    --argjson c "${changed:-$(($# - 1))}" --argjson d "${draft:-false}" --arg r "${review:-}" \
    --argjson k "${checks:-$green}" \
    '{additions: $a, deletions: 0, title: $t, body: $pb, baseRefName: "main", headRefOid: "abc123",
      isDraft: $d, reviewDecision: $r, statusCheckRollup: $k,
      changedFiles: $c, files: ($ARGS.positional | map({path: .})),
      commits: [{messageHeadline: $t, messageBody: $b}]}' --args "${@:2}" >"$tmp/pr.json"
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


# --merge picks merge commit, then squash, then rebase, on the checked head
pr 10 src/a.go
for c in '{"mergeCommitAllowed":true,"squashMergeAllowed":true,"rebaseMergeAllowed":true} merge' \
         '{"mergeCommitAllowed":false,"squashMergeAllowed":true,"rebaseMergeAllowed":true} squash' \
         '{"mergeCommitAllowed":false,"squashMergeAllowed":false,"rebaseMergeAllowed":true} rebase'; do
  echo "${c% *}" >"$tmp/repo.json"; rm -f "$tmp/merged"
  "$script" --merge 7 >/dev/null
  [[ $(<"$tmp/merged") == "pr merge 7 --${c##* } --match-head-commit abc123" ]] || { echo "FAIL merge method ${c##* }: $(<"$tmp/merged")"; fail=1; }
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
git update-ref -d refs/remotes/origin/main
pr 10 src/a.go;                                  expect "needs review" "merging triggers no release or tag (origin/main not found)"

((fail == 0)) && echo "all quick-merge tests passed"
exit "$fail"
